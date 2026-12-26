{
  inputs = {
    dioxus.url = "github:sagikazarmark/dioxus.nix";
    nixpkgs.follows = "dioxus/nixpkgs";
  };
  outputs =
    { dioxus, nixpkgs, ... }:
    let
      project = dioxus.lib.projectArgs { root = ./.; };
    in
    {
      packages =
        nixpkgs.lib.genAttrs
          [
            "x86_64-linux"
            "aarch64-linux"
            "aarch64-darwin"
          ]
          (
            system:
            let
              platform = dioxus.lib.platformFromCargoLock {
                pkgs = nixpkgs.legacyPackages.${system};
                inherit (project.cargoLock) lockFile;
              };
            in
            {
              default = platform.buildDioxusBundle (project // { platform = "web"; });
            }
          );
    };
}
