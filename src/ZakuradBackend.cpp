#include "ZakuradBackend.h"

#include "logos_sdk.h"

#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QStringList>

#include <cmath>

namespace {
constexpr int kPollMs = 2000;
constexpr int kStartTimeoutMs = 30000;
constexpr int kStopTimeoutMs = 40000;
constexpr int kPruneTimeoutMs = 120000;
constexpr int kLogLines = 80;

QString toJson(const QVariantMap& m) {
    return QString::fromUtf8(QJsonDocument(QJsonObject::fromVariantMap(m)).toJson(QJsonDocument::Compact));
}
QString describe(const QString& e) { return e.isEmpty() ? QStringLiteral("unknown error") : e; }
QString describe(const logos::CallError& e) { return describe(QString::fromStdString(e.message)); }

// The module refuses a setting of the wrong type, and a JSON number arrives here as a double.
QVariantMap integral(QVariantMap m) {
    for (auto it = m.begin(); it != m.end(); ++it) {
        const double d = it->toDouble();
        if (it->typeId() == QMetaType::Double && std::floor(d) == d) *it = QVariant::fromValue<qint64>(qint64(d));
    }
    return m;
}

// Zakura's lines are "2026-10-08T03:01:52.132456Z  INFO span: crate::module: message";
// keep the time of day, the level and the message.
QString compactLog(const QString& raw) {
    static const QRegularExpression line(QStringLiteral(
        "^\\d{4}-\\d\\d-\\d\\dT(\\d\\d:\\d\\d:\\d\\d)\\S*\\s+(TRACE|DEBUG|INFO|WARN|ERROR)\\s+(.*)$"));
    static const QRegularExpression target(QStringLiteral("^.*?(?:[a-z_][a-z0-9_]*::)+[a-z_][a-z0-9_]*: "));
    QStringList out;
    for (const QString& l : raw.trimmed().split(u'\n')) {
        const auto m = line.match(l);
        if (!m.hasMatch()) { out << l; continue; }
        QString msg = m.captured(3);
        msg.remove(target);
        out << m.captured(1) + QStringLiteral("  ") + m.captured(2).leftJustified(5) + QStringLiteral("  ") + msg;
    }
    return out.join(u'\n');
}
}

ZakuradBackend::ZakuradBackend(QObject* parent) : ZakuradBackendSimpleSource(parent) {
    setNetwork(QStringLiteral("testnet"));
    setNetworksJson(QStringLiteral("[\"mainnet\",\"testnet\"]"));
}

void ZakuradBackend::onContextReady() {
    // The callback runs on the IPC read stack, so it only queues.
    modules().zakurad_module.onZakuradStateChanged([this](QString payload) {
        QTimer::singleShot(0, this, [this, payload] {
            applyStatus(QJsonDocument::fromJson(payload.toUtf8()).object().toVariantMap());
        });
    });
    m_poll = new QTimer(this);
    m_poll->setInterval(kPollMs);
    connect(m_poll, &QTimer::timeout, this, [this] { poll(); });
    m_poll->start();
    probeRegtest();
    loadConfig();
    poll();
}

void ZakuradBackend::applyStatus(QVariantMap st) {
    QString state = st.value("state").toString();
    if (state.isEmpty()) return;
    if (m_stopping && state == QLatin1String("running")) state = QStringLiteral("stopping");
    st.insert("state", state);
    setState(state);
    setStatusJson(toJson(st));
    const QString running = st.value("network").toString().toLower();
    if (!running.isEmpty() && state != QLatin1String("stopped") && running != network()) {
        setNetwork(running);
        setConfigJson({});
        setPruneResultJson({});
        loadConfig();
    }
}

void ZakuradBackend::poll() {
    if (!isContextReady()) return;
    modules().zakurad_module.statusAsyncResult([this](logos::AsyncResult<QVariantMap> r) {
        if (!r.ok()) { setState(QStringLiteral("unavailable")); return; }
        applyStatus(r.value);
    });
    modules().zakurad_module.logTailAsyncResult(kLogLines, [this](logos::AsyncResult<QString> r) {
        if (r.ok()) setLogText(compactLog(r.value));
    });
}

void ZakuradBackend::probeRegtest() {
    modules().zakurad_module.defaultConfigAsyncResult(QStringLiteral("regtest"), [this](logos::AsyncResult<QVariantMap> r) {
        if (r.ok() && !r.value.isEmpty()) setNetworksJson(QStringLiteral("[\"mainnet\",\"testnet\",\"regtest\"]"));
    });
}

void ZakuradBackend::loadConfig() {
    if (!isContextReady()) return;
    const QString n = network();
    modules().zakurad_module.getConfigAsyncResult(n, [this, n](logos::AsyncResult<QVariantMap> r) {
        if (r.ok() && n == network()) setConfigJson(toJson(r.value));
    });
}

void ZakuradBackend::selectNetwork(QString n) {
    if (n == network()) return;
    setNetwork(n);
    setConfigJson({});
    setPruneResultJson({});
    setLastError({});
    loadConfig();
}

void ZakuradBackend::saveConfig(QString configJson) {
    if (!isContextReady()) return;
    const QString n = network();
    const QVariantMap cfg = integral(QJsonDocument::fromJson(configJson.toUtf8()).object().toVariantMap());
    modules().zakurad_module.configureAsyncResult(n, cfg, [this, n](logos::AsyncResult<LogosResult> r) {
        if (!r.ok()) { setLastError(describe(r.error)); return; }
        if (!r.value.success) { setLastError(describe(r.value.error.toString())); return; }
        setLastError({});
        if (n == network()) setConfigJson(toJson(r.value.value.toMap()));
    });
}

void ZakuradBackend::start() {
    if (!isContextReady() || busy()) return;
    setBusy(true);
    setLastError({});
    modules().zakurad_module.startAsyncResult(network(), [this](logos::AsyncResult<LogosResult> r) {
        setBusy(false);
        if (!r.ok()) setLastError(describe(r.error));
        else if (!r.value.success) setLastError(describe(r.value.error.toString()));
        poll();
    }, Timeout(kStartTimeoutMs));
}

void ZakuradBackend::stop() {
    if (!isContextReady() || busy()) return;
    setBusy(true);
    m_stopping = true;
    modules().zakurad_module.stopAsyncResult([this](logos::AsyncResult<LogosResult> r) {
        setBusy(false);
        m_stopping = false;
        if (!r.ok()) setLastError(describe(r.error));
        poll();
    }, Timeout(kStopTimeoutMs));
}

void ZakuradBackend::pruneState(bool dryRun) {
    if (!isContextReady() || busy()) return;
    setBusy(true);
    setLastError({});
    setPruneResultJson({});
    modules().zakurad_module.pruneStateAsyncResult(network(), dryRun, [this](logos::AsyncResult<LogosResult> r) {
        setBusy(false);
        if (!r.ok()) {
            setLastError(describe(r.error));
            return;
        }
        if (!r.value.success) {
            setLastError(describe(r.value.error.toString()));
            return;
        }
        setLastError({});
        setPruneResultJson(toJson(r.value.value.toMap()));
        poll();
    }, Timeout(kPruneTimeoutMs));
}

void ZakuradBackend::refresh() {
    loadConfig();
    poll();
}
