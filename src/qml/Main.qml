import QtQuick
import QtQuick.Layouts

import Logos.Theme
import Logos.Controls

Item {
    id: root
    objectName: "zakuradRoot"

    readonly property var backend: (typeof logos !== "undefined" && logos) ? logos.module("zakurad_ui") : null
    readonly property bool ready: backend !== null

    function j(raw, fallback) { try { return raw ? JSON.parse(raw) : fallback } catch (e) { return fallback } }
    readonly property var networks: ready ? j(backend.networksJson, ["mainnet", "testnet"]) : ["mainnet", "testnet"]
    readonly property var st: ready ? j(backend.statusJson, ({})) : ({})
    readonly property bool cfgRead: ready && backend.configJson !== ""
    readonly property var cfg: cfgRead ? j(backend.configJson, ({})) : ({})
    readonly property var pruneRes: (ready && backend.pruneResultJson) ? j(backend.pruneResultJson, ({})) : ({})
    readonly property string nodeState: ready ? backend.state : "unavailable"
    readonly property bool running: nodeState === "running"
    readonly property bool stopped: nodeState === "stopped" || nodeState === "failed" || nodeState === "unavailable"
    readonly property bool active: nodeState === "starting" || running

    function num(v) { const n = Number(v); return (v === undefined || v === null || v === "" || !isFinite(n)) ? -1 : n }
    readonly property real height_: num(st.height)
    readonly property real estimated: num(st.estimatedHeight)
    readonly property real finalized: num(st.finalizedHeight)
    readonly property int peers: num(st.peers)
    readonly property int lowestRetained: num(st.lowestRetainedHeight)
    readonly property real diskBytes: num(st.diskUsageBytes)
    readonly property int tipSlack: 10
    readonly property int minPeers: 3

    function syncState(height, estimate, peerCount) {
        if (height >= 0 && estimate > 0 && estimate - height <= root.tipSlack)
            return peerCount > 0 ? "synced" : "nopeers"
        if (peerCount < root.minPeers) return "waiting"
        return "syncing"
    }
    readonly property bool regtest: ready && backend.network === "regtest"
    readonly property string sync: !running ? "" : regtest ? "synced" : syncState(height_, estimated, peers)
    readonly property bool synced: sync === "synced"
    readonly property bool estimateKnown: height_ >= 0 && estimated > 0
    readonly property real progress: synced ? 1 : (estimateKnown ? Math.min(1, height_ / estimated) : 0)
    readonly property real percent: num(st.syncPercent) >= 0 ? num(st.syncPercent) : progress * 100

    function syncLabel(s) {
        if (s === "synced") return "Synced"
        if (s === "nopeers") return "No peers"
        if (s === "waiting") return "Waiting for peers"
        return s === "syncing" ? "Syncing" : ""
    }
    function stateColour(s) {
        if (s === "running") return Theme.palette.success
        if (s === "starting" || s === "stopping") return Theme.palette.info
        if (s === "failed" || s === "unavailable") return Theme.palette.error
        return Theme.palette.textTertiary
    }
    function fmtNum(n) { return n < 0 ? "—" : Number(n).toLocaleString(Qt.locale(), "f", 0) }
    function fmtBytes(b) {
        if (b < 0) return "—"
        if (b >= 1073741824) return (b / 1073741824).toFixed(2) + " GiB"
        if (b >= 1048576) return (b / 1048576).toFixed(1) + " MiB"
        if (b >= 1024) return (b / 1024).toFixed(1) + " KiB"
        return Math.round(b) + " B"
    }
    function fmtUptime(s) {
        const secs = s || 0
        const h = Math.floor(secs / 3600)
        const m = Math.floor((secs % 3600) / 60)
        return h > 0 ? (h + "h " + m + "m") : (m + "m " + (secs % 60) + "s")
    }

    // ---- what the node opens to other programs ----
    readonly property var portNames: ({ indexer: "Zakura indexer gRPC", jsonRpc: "JSON-RPC",
                                        health: "health endpoint", adminRpc: "admin RPC" })
    readonly property var portNotes: ({ indexer: ": no TLS and no authentication.",
                                        jsonRpc: ": no TLS; callers need the cookie in the cache directory." })
    readonly property var openPorts: {
        const e = active && st.rpcExposed ? st.rpcExposed : ({})
        const out = []
        for (const k in e)
            if (typeof e[k] === "string" && e[k] !== "") out.push({ key: k, name: portNames[k] || k, addr: e[k] })
        return out
    }
    readonly property bool exposed: openPorts.length > 0
    function exposedLine() {
        return root.exposed ? root.openPorts.map(function (p) { return p.name + " on " + p.addr }).join(" · ")
                            : "Nothing. The wallet reaches the node over Logos IPC."
    }
    function exposedNotice() {
        return root.openPorts.map(function (p) { return p.name + " on " + p.addr + (root.portNotes[p.key] || ".") }).join("\n")
               + "\nAny program on this computer can reach them, and so can web pages in a browser on this computer."
    }
    function loopback(a) {
        return /^(127\.\d{1,3}\.\d{1,3}\.\d{1,3}|\[::1\]|localhost)(:\d+)?$/.test(String(a || "").trim().toLowerCase())
    }
    function suggested(kind) {
        if (kind === "indexer") return "127.0.0.1:9068"
        if (!root.ready) return "127.0.0.1:18233"
        if (backend.network === "mainnet") return "127.0.0.1:8233"
        return backend.network === "regtest" ? "127.0.0.1:28233" : "127.0.0.1:18233"
    }

    // ---- the settings form ----
    readonly property var storageModes: ["pruned", "archive"]
    readonly property var p2pStacks: ["legacy", "dual", "zakura"]
    property string formStorageMode: "pruned"
    property string formP2pStack: "legacy"
    property bool indexerOn: false
    property bool rpcOn: false
    property string confirmKind: ""

    function minRetention() {
        return (root.ready && backend.network === "regtest") ? 1001 : 10000
    }

    function loadForm() {
        cacheDirField.text = cfg.cacheDir || ""
        listenField.text = cfg.listenAddr || ""
        zakuraListenField.text = cfg.zakuraListenAddr || ""
        peersField.text = cfg.peersetInitialTargetSize !== undefined ? String(cfg.peersetInitialTargetSize) : ""
        logFilterField.text = cfg.logFilter || ""
        minerField.text = cfg.minerAddress || ""
        root.formStorageMode = (cfg.storageMode === "archive") ? "archive" : "pruned"
        retentionField.text = cfg.txRetention !== undefined ? String(cfg.txRetention) : String(root.minRetention())
        root.formP2pStack = (cfg.p2pStack === "dual" || cfg.p2pStack === "zakura") ? cfg.p2pStack : "legacy"
        indexerField.text = cfg.exposeIndexer || ""
        rpcField.text = cfg.exposeJsonRpc || ""
        root.indexerOn = !!cfg.exposeIndexer
        root.rpcOn = !!cfg.exposeJsonRpc
    }
    onCfgChanged: loadForm()

    readonly property bool retentionValid: root.formStorageMode !== "pruned"
        || (/^[1-9]\d*$/.test(retentionField.text.trim()) && parseInt(retentionField.text.trim(), 10) >= root.minRetention())
    readonly property bool formValid: cacheDirField.text.trim() !== ""
        && listenField.text.trim() !== ""
        && zakuraListenField.text.trim() !== ""
        && logFilterField.text.trim() !== ""
        && /^[1-9]\d*$/.test(peersField.text.trim())
        && root.retentionValid
        && (!root.indexerOn || indexerField.text.trim() !== "")
        && (!root.rpcOn || rpcField.text.trim() !== "")

    function saveForm() {
        const c = {
            cacheDir: cacheDirField.text.trim(),
            listenAddr: listenField.text.trim(),
            zakuraListenAddr: zakuraListenField.text.trim(),
            peersetInitialTargetSize: parseInt(peersField.text.trim(), 10),
            storageMode: root.formStorageMode,
            txRetention: parseInt(retentionField.text.trim(), 10) || root.minRetention(),
            p2pStack: root.formP2pStack,
            logFilter: logFilterField.text.trim(),
            exposeIndexer: root.indexerOn ? indexerField.text.trim() : "",
            exposeJsonRpc: root.rpcOn ? rpcField.text.trim() : ""
        }
        if (backend.network === "regtest") c.minerAddress = minerField.text.trim()
        backend.saveConfig(JSON.stringify(c))
    }

    function toggleExpose(kind) {
        if (kind === "indexer" && root.indexerOn) { root.indexerOn = false; return }
        if (kind === "jsonRpc" && root.rpcOn) { root.rpcOn = false; return }
        root.confirmKind = kind
        exposeDialog.open()
    }
    function confirmExpose() {
        if (root.confirmKind === "indexer") {
            root.indexerOn = true
            if (indexerField.text.trim() === "") indexerField.text = root.suggested("indexer")
        } else if (root.confirmKind === "jsonRpc") {
            root.rpcOn = true
            if (rpcField.text.trim() === "") rpcField.text = root.suggested("jsonRpc")
        }
        exposeDialog.close()
    }

    function pruneSummaryText() {
        if (!pruneRes || pruneRes.ok !== true) return ""
        const prefix = pruneRes.dryRun ? "Dry-run preview: " : "Pruned state: "
        return prefix + fmtNum(pruneRes.prunedHeightCount) + " blocks ("
               + "retained from " + fmtNum(pruneRes.newLowestRetainedHeight)
               + ", tip " + fmtNum(pruneRes.tipHeight) + ")."
    }

    Connections {
        target: (typeof logos !== "undefined") ? logos : null
        ignoreUnknownSignals: true
        function onIntentRequested(requestId, intent, params, requesterName) {
            if (intent !== "zcash.zakura.configure") return
            const n = params && params.network ? String(params.network) : ""
            if (n !== "" && root.networks.indexOf(n) < 0) { logos.respond(requestId, false, ({}), "bad_request"); return }
            if (n !== "" && root.stopped) backend.selectNetwork(n)
            logos.respond(requestId, true, ({}), "")
        }
    }

    Rectangle { anchors.fill: parent; color: Theme.palette.background }

    LogosScrollView {
        anchors.fill: parent
        anchors.margins: 20

        ColumnLayout {
            width: root.width - 40
            spacing: 16

            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                LogosText { text: "Zcash Zakura Node"; font.pixelSize: 22; font.weight: Theme.typography.weightBold }
                LogosBadge { objectName: "stateBadge"; text: root.nodeState || "checking"; color: root.stateColour(root.nodeState) }
                Item { Layout.fillWidth: true }
                LogosText { text: "Network"; color: Theme.palette.textTertiary }
                LogosComboBox {
                    objectName: "networkCombo"
                    model: root.networks
                    enabled: root.ready && root.stopped && !backend.busy
                    currentIndex: Math.max(0, root.networks.indexOf(root.ready ? backend.network : "testnet"))
                    onActivated: function(index) { backend.selectNetwork(root.networks[index]) }
                }
            }

            LogosFrame {
                Layout.fillWidth: true
                backgroundColor: Theme.palette.surfaceRaised
                borderColor: Theme.palette.borderSecondary
                radius: Theme.spacing.radiusLarge
                padding: Theme.spacing.large

                contentItem: ColumnLayout {
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        LogosText {
                            objectName: "heightText"
                            textFormat: Text.PlainText
                            font.weight: Theme.typography.weightBold
                            text: root.running ? "Height " + root.fmtNum(root.height_)
                                                 + (root.estimated > 0 && !root.regtest ? " / " + root.fmtNum(root.estimated) : "")
                                  : root.nodeState === "starting" ? "Starting…"
                                  : root.nodeState === "stopping" ? "Stopping…"
                                  : root.nodeState === "" ? "Checking…" : "Not running"
                        }
                        Item { Layout.fillWidth: true }
                        LogosText {
                            objectName: "syncText"
                            textFormat: Text.PlainText
                            color: root.sync === "waiting" || root.sync === "nopeers" ? Theme.palette.warning : Theme.palette.textTertiary
                            text: root.syncLabel(root.sync)
                                  + (root.running && !root.synced && root.estimateKnown && root.estimated - root.height_ > root.tipSlack
                                     ? " · " + root.fmtNum(root.estimated - root.height_) + " blocks behind" : "")
                        }
                        LogosText {
                            objectName: "syncPercent"
                            visible: root.running && root.estimateKnown && !root.synced
                            textFormat: Text.PlainText
                            text: (Math.floor(root.percent * 10) / 10) + "%"
                        }
                    }

                    LogosProgressBar {
                        objectName: "syncBar"
                        Layout.fillWidth: true
                        value: root.progress
                        trackColor: Theme.palette.borderSecondary
                        indeterminate: root.nodeState === "starting" || (root.running && !root.estimateKnown)
                        fillColor: root.synced ? Theme.palette.success
                                   : (root.sync === "waiting" || root.sync === "nopeers") ? Theme.palette.warning : Theme.palette.info
                    }

                    LogosText {
                        objectName: "waitingText"
                        Layout.fillWidth: true
                        visible: root.sync === "waiting" || root.sync === "nopeers"
                        wrapMode: Text.Wrap
                        textFormat: Text.PlainText
                        color: Theme.palette.textSecondary
                        text: root.sync === "nopeers" ? "No peer connected, so no new block can arrive until Zakura finds one."
                              : (root.peers > 0 ? "Connected to " + root.peers + (root.peers === 1 ? " peer" : " peers")
                                                : "No peer connected yet")
                                + ". Zakura keeps looking for more"
                                + (root.num(root.st.uptimeSecs) < 600 ? "; after a start this has taken up to five minutes." : ".")
                    }

                    GridLayout {
                        Layout.fillWidth: true
                        columns: 4
                        columnSpacing: 20
                        rowSpacing: 4
                        LogosText { text: "Peers"; color: Theme.palette.textTertiary }
                        LogosText { objectName: "peersText"; textFormat: Text.PlainText; text: root.running ? root.fmtNum(root.peers) : "—" }
                        LogosText { text: "Uptime"; color: Theme.palette.textTertiary }
                        LogosText { textFormat: Text.PlainText; text: root.running ? root.fmtUptime(root.st.uptimeSecs) : "—" }
                        LogosText { text: "Finalized"; color: Theme.palette.textTertiary }
                        LogosText { objectName: "finalizedText"; textFormat: Text.PlainText; text: root.running ? root.fmtNum(root.finalized) : "—" }
                        LogosText { text: "Version"; color: Theme.palette.textTertiary }
                        LogosText { Layout.fillWidth: true; elide: Text.ElideRight; textFormat: Text.PlainText; text: root.st.version || "—" }
                        LogosText { text: "Storage"; color: Theme.palette.textTertiary }
                        LogosText {
                            objectName: "storageStatusText"
                            textFormat: Text.PlainText
                            text: root.running
                                  ? ((root.st.storageMode || "pruned") + (root.st.pruned ? " (pruned)" : " (full)"))
                                  : (root.cfg.storageMode || "pruned")
                        }
                        LogosText { text: "Retained from"; color: Theme.palette.textTertiary }
                        LogosText { objectName: "retainedHeightText"; textFormat: Text.PlainText; text: root.running ? root.fmtNum(root.lowestRetained) : "—" }
                        LogosText { text: "Disk usage"; color: Theme.palette.textTertiary }
                        LogosText { objectName: "diskUsageText"; textFormat: Text.PlainText; text: root.running ? root.fmtBytes(root.diskBytes) : "—" }
                        LogosText { text: "P2P stack"; color: Theme.palette.textTertiary }
                        LogosText { objectName: "p2pStackStatusText"; textFormat: Text.PlainText; text: root.running ? (root.st.p2pStack || "legacy") : (root.cfg.p2pStack || "legacy") }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 20
                        LogosText { text: "Cache directory"; color: Theme.palette.textTertiary }
                        LogosText {
                            objectName: "cacheDirText"
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            wrapMode: Text.WrapAnywhere
                            text: (root.active && root.st.cacheDir ? root.st.cacheDir : root.cfg.cacheDir) || "—"
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 20
                        LogosText { text: "Open to other programs"; color: Theme.palette.textTertiary }
                        LogosText {
                            objectName: "exposedText"
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            color: root.exposed ? Theme.palette.warning : Theme.palette.text
                            text: root.active ? root.exposedLine() : "—"
                        }
                    }

                    LogosNotice {
                        objectName: "exposedNotice"
                        Layout.fillWidth: true
                        severity: LogosNotice.Warning
                        shown: root.exposed
                        title: "Ports open to every program on this computer"
                        message: root.exposedNotice()
                    }

                    LogosText {
                        Layout.fillWidth: true
                        visible: root.running && root.num(root.st.chainAgeSecs) > 10
                        textFormat: Text.PlainText
                        color: Theme.palette.textTertiary
                        text: "Status sampled " + root.num(root.st.chainAgeSecs) + " s ago."
                    }

                    LogosText {
                        objectName: "pruneResultText"
                        Layout.fillWidth: true
                        visible: root.pruneSummaryText() !== ""
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        color: Theme.palette.textSecondary
                        text: root.pruneSummaryText()
                    }

                    LogosText {
                        objectName: "errorText"
                        Layout.fillWidth: true
                        visible: text !== ""
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        color: Theme.palette.error
                        text: !root.ready ? "The node module is not available."
                              : root.nodeState === "unavailable" ? "zakurad_module is not answering."
                              : (backend.lastError || root.st.lastError || "")
                    }

                    RowLayout {
                        spacing: 10
                        LogosButton {
                            objectName: "startButton"
                            text: "Start"
                            enabled: root.ready && root.stopped && !backend.busy
                            onClicked: backend.start()
                        }
                        LogosButton {
                            objectName: "stopButton"
                            text: "Stop"
                            enabled: root.ready && root.active && !backend.busy
                            onClicked: backend.stop()
                        }
                        LogosButton {
                            objectName: "prunePreviewButton"
                            text: "Preview prune"
                            enabled: root.ready && root.stopped && !backend.busy && root.formStorageMode === "pruned"
                            onClicked: backend.pruneState(true)
                        }
                        LogosButton {
                            objectName: "pruneApplyButton"
                            text: "Prune now"
                            enabled: root.ready && root.stopped && !backend.busy && root.formStorageMode === "pruned"
                            onClicked: backend.pruneState(false)
                        }
                        LogosSpinner { visible: root.ready && backend.busy; running: visible }
                    }
                }
            }

            LogosText {
                objectName: "mainnetNotice"
                Layout.fillWidth: true
                visible: root.ready && backend.network === "mainnet" && root.stopped
                wrapMode: Text.Wrap
                textFormat: Text.PlainText
                color: Theme.palette.info
                text: (root.formStorageMode === "pruned")
                      ? "Pruned mode retains the latest " + (root.cfg.txRetention !== undefined ? root.cfg.txRetention : "10000")
                        + " blocks in " + (root.cfg.cacheDir || "its cache directory")
                        + ". Historical blocks below the retention window fall back over Tor to enabled public servers when queried."
                      : "Archive mode keeps the whole chain, unpruned (~300+ GB) in "
                        + (root.cfg.cacheDir || "its cache directory") + ". The first sync takes hours to days."
            }

            LogosFrame {
                Layout.fillWidth: true
                backgroundColor: Theme.palette.surfaceRaised
                borderColor: Theme.palette.borderSecondary
                radius: Theme.spacing.radiusLarge
                padding: Theme.spacing.large

                contentItem: ColumnLayout {
                    objectName: "settingsForm"
                    spacing: 8
                    enabled: root.cfgRead && root.stopped && !backend.busy

                    LogosText { text: "Settings for " + (root.ready ? backend.network : "") + " (apply on the next start)"; font.weight: Theme.typography.weightBold }

                    GridLayout {
                        Layout.fillWidth: true
                        columns: 2
                        columnSpacing: 12
                        rowSpacing: 8
                        LogosText { text: "Cache directory"; color: Theme.palette.textTertiary }
                        LogosTextField { id: cacheDirField; objectName: "cacheDirField"; Layout.fillWidth: true }
                        LogosText { text: "Storage mode"; color: Theme.palette.textTertiary }
                        LogosComboBox {
                            objectName: "storageModeCombo"
                            Layout.fillWidth: true
                            model: root.storageModes
                            currentIndex: Math.max(0, root.storageModes.indexOf(root.formStorageMode))
                            onActivated: function(index) { root.formStorageMode = root.storageModes[index] }
                        }
                        LogosText { text: "Tx retention (blocks)"; color: Theme.palette.textTertiary }
                        LogosTextField {
                            id: retentionField
                            objectName: "retentionField"
                            Layout.fillWidth: true
                            enabled: root.formStorageMode === "pruned"
                            placeholderText: String(root.minRetention())
                        }
                        LogosText { text: "P2P stack"; color: Theme.palette.textTertiary }
                        LogosComboBox {
                            objectName: "p2pStackCombo"
                            Layout.fillWidth: true
                            model: root.p2pStacks
                            currentIndex: Math.max(0, root.p2pStacks.indexOf(root.formP2pStack))
                            onActivated: function(index) { root.formP2pStack = root.p2pStacks[index] }
                        }
                        LogosText { text: "Listen address"; color: Theme.palette.textTertiary }
                        LogosTextField { id: listenField; objectName: "listenField"; Layout.fillWidth: true; placeholderText: "where legacy Zcash peers reach this node" }
                        LogosText { text: "Zakura P2P address"; color: Theme.palette.textTertiary }
                        LogosTextField { id: zakuraListenField; objectName: "zakuraListenField"; Layout.fillWidth: true; placeholderText: "where Zakura P2P peers reach this node" }
                        LogosText { text: "Initial peers"; color: Theme.palette.textTertiary }
                        LogosTextField { id: peersField; objectName: "peersField"; Layout.fillWidth: true; placeholderText: "25" }
                        LogosText { text: "Log filter"; color: Theme.palette.textTertiary }
                        LogosTextField { id: logFilterField; objectName: "logFilterField"; Layout.fillWidth: true; placeholderText: "info" }
                        LogosText { visible: root.ready && backend.network === "regtest"; text: "Miner address"; color: Theme.palette.textTertiary }
                        LogosTextField { id: minerField; visible: root.ready && backend.network === "regtest"; Layout.fillWidth: true }
                    }

                    LogosText { Layout.topMargin: 8; text: "Open to other programs on this computer"; font.weight: Theme.typography.weightBold }
                    LogosText {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        color: Theme.palette.textSecondary
                        text: "Off by default. The wallet does not need them: it reaches the node over Logos IPC. "
                            + "Turn one on only for another program on this computer that asks for it."
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12
                        LogosSwitch {
                            objectName: "exposeIndexerSwitch"
                            Layout.preferredWidth: 200
                            text: "Zakura indexer gRPC"
                            checkable: false
                            checked: root.indexerOn
                            onClicked: root.toggleExpose("indexer")
                        }
                        LogosTextField { id: indexerField; objectName: "exposeIndexerField"; Layout.fillWidth: true; enabled: root.indexerOn; placeholderText: root.suggested("indexer") }
                    }
                    LogosText {
                        Layout.fillWidth: true
                        visible: root.indexerOn
                        wrapMode: Text.Wrap
                        color: Theme.palette.warning
                        text: "No TLS and no authentication: any program on this computer, or a web page in a browser here, "
                              + "can read the chain and send transactions through it."
                              + (indexerField.text.trim() !== "" && !root.loopback(indexerField.text) ? " This address is reachable from other computers too." : "")
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12
                        LogosSwitch {
                            objectName: "exposeRpcSwitch"
                            Layout.preferredWidth: 200
                            text: "JSON-RPC"
                            checkable: false
                            checked: root.rpcOn
                            onClicked: root.toggleExpose("jsonRpc")
                        }
                        LogosTextField { id: rpcField; objectName: "exposeRpcField"; Layout.fillWidth: true; enabled: root.rpcOn; placeholderText: root.suggested("jsonRpc") }
                    }
                    LogosText {
                        Layout.fillWidth: true
                        visible: root.rpcOn
                        wrapMode: Text.Wrap
                        color: Theme.palette.warning
                        text: "No TLS. Callers need the cookie Zakura writes in the cache directory, but any program on this computer can reach the port, and so can web pages in a browser here."
                              + (rpcField.text.trim() !== "" && !root.loopback(rpcField.text) ? " This address is reachable from other computers too." : "")
                    }

                    RowLayout {
                        Layout.topMargin: 8
                        LogosButton { objectName: "saveButton"; text: "Save settings"; enabled: root.formValid; onClicked: root.saveForm() }
                        LogosButton { text: "Revert"; onClicked: root.loadForm() }
                    }
                }
            }

            LogosFrame {
                Layout.fillWidth: true
                backgroundColor: Theme.palette.surfaceRaised
                borderColor: Theme.palette.borderSecondary
                radius: Theme.spacing.radiusLarge
                padding: Theme.spacing.large

                contentItem: ColumnLayout {
                    spacing: 6
                    LogosText { text: "Node log"; font.weight: Theme.typography.weightBold }
                    LogosText {
                        objectName: "logText"
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        wrapMode: Text.WrapAnywhere
                        font.family: Theme.typography.mono
                        font.pixelSize: 11
                        color: Theme.palette.textTertiary
                        text: root.ready && backend.logText ? backend.logText : "No log yet."
                    }
                }
            }
        }
    }

    LogosWarningDialog {
        id: exposeDialog
        objectName: "exposeDialog"
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 560)
        title: root.confirmKind === "indexer" ? "Open Zakura indexer gRPC to other programs?" : "Open JSON-RPC to other programs?"
        message: root.confirmKind === "indexer"
                 ? "This opens a TCP port with no TLS and no authentication. Anything that reaches it can read the chain and "
                   + "send transactions through your node: any program on this computer, and web pages open in a browser on "
                   + "this computer. The wallet does not need it."
                 : "This opens a TCP port with no TLS. Callers need the cookie Zakura writes in its cache directory, but any "
                   + "program on this computer can reach the port, and so can web pages open in a browser on this computer. "
                   + "The wallet does not need it."
        onClosed: root.confirmKind = ""
        leftActions: [ LogosButton { text: "Cancel"; onClicked: exposeDialog.close() } ]
        rightActions: [ LogosButton { objectName: "exposeConfirmButton"; text: "Open the port"; onClicked: root.confirmExpose() } ]
    }
}
