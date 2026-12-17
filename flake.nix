{
  description = "Logos zakurad_ui: run and manage a local Zcash node (Zakura).";

  inputs = {
    logos-module-builder.url = "github:logos-co/logos-module-builder";
    zakurad_module = {
      url = "github:logos-co/logos-zakurad-module";
      inputs.logos-module-builder.follows = "logos-module-builder";
    };
    # contracts/intents.lidl, for the backend's modules().bind_intents(): the
    # file only, so nothing of intents_module is built or bundled.
    logos-intents-module = {
      url = "github:logos-co/logos-intents-module";
      inputs.logos-module-builder.follows = "logos-module-builder";
    };
  };

  outputs = inputs@{ logos-module-builder, ... }:
    let
      module = logos-module-builder.lib.mkLogosQmlModule {
        src = ./.;
        configFile = ./metadata.json;
        flakeInputs = inputs;
      };

      # zcash.zakura.configure through intents_module: the backend module takes deliveries
      # (the glue refuses them all when ZakuradBackend has no deliver()), and its own
      # metadata.json, which intents_module reads, provides the intent as a hand-off.
      intentProvider = system:
        let
          pkgs = logos-module-builder.inputs.nixpkgs.legacyPackages.${system};
          lm = logos-module-builder.inputs.logos-module.packages.${system}.default;
          app = module.packages.${system}.default;
          ext = if pkgs.stdenv.hostPlatform.isDarwin then "dylib" else "so";
        in pkgs.runCommand "zakurad-ui-intent-provider" { nativeBuildInputs = [ pkgs.jq lm ]; } ''
          set -euo pipefail
          plugin=${app}/lib/zakurad_ui_backend_plugin.${ext}
          methods=$(lm methods "$plugin" --json | jq -c '[.[].name]')
          test "$methods" = '["view_endpoint","deliver"]' \
            || { echo "FAIL: the backend module's methods are $methods"; exit 1; }
          rc=0
          grep -aq "has no QString deliver" "$plugin" || rc=$?
          case $rc in
            0) echo "FAIL: ZakuradBackend has no deliver(), so every delivery is refused"; exit 1 ;;
            1) ;;
            *) echo "FAIL: grep failed ($rc)"; exit 1 ;;
          esac
          echo "PASS: the backend module hands deliveries to ZakuradBackend::deliver()"
          jq -e '.provides | any(.intent == "zcash.zakura.configure" and .handoff == true)' \
            ${app}/lib/zakurad_ui_backend/metadata.json > /dev/null \
            || { echo "FAIL: the backend's metadata.json does not provide the hand-off"; exit 1; }
          echo "PASS: the backend's metadata.json provides zcash.zakura.configure"
          touch $out
        '';
    in
    module // {
      checks = builtins.mapAttrs (system: _:
        (module.checks.${system} or { })
        // (if system == "x86_64-windows" then { } else { intent-provider = intentProvider system; }))
        module.packages;
    };
}
