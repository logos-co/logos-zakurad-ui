{
  description = "Logos zakurad_ui: run and manage a local Zcash node (Zakura).";

  inputs = {
    logos-module-builder.url = "github:logos-co/logos-module-builder";
    zakurad_module = {
      url = "github:logos-co/logos-zakurad-module";
      inputs.logos-module-builder.follows = "logos-module-builder";
    };
  };

  outputs = inputs@{ logos-module-builder, ... }:
    logos-module-builder.lib.mkLogosQmlModule {
      src = ./.;
      configFile = ./metadata.json;
      flakeInputs = inputs;
    };
}
