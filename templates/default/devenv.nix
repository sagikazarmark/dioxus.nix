{ config, inputs, ... }:
let
  project = inputs.dioxus.lib.projectArgs { root = ./.; };
in
{
  imports = [ inputs.dioxus.devenvModules.default ];
  dioxus = {
    enable = true;
    web.enable = true;
    inherit (project.cargoLock) lockFile;
  };
  outputs.app = config.dioxus.platform.buildDioxusBundle project;
}
