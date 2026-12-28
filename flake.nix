{
  description = "Build Dioxus applications with Nixpkgs' Rust platform";
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  inputs.rust-overlay = {
    url = "github:oxalica/rust-overlay";
    inputs.nixpkgs.follows = "nixpkgs";
  };
  inputs.portable-rust = {
    url = "github:sagikazarmark/portable-rust.nix/v0.3.0";
    inputs.nixpkgs.follows = "nixpkgs";
    inputs.rust-overlay.follows = "rust-overlay";
  };

  outputs =
    {
      self,
      nixpkgs,
      rust-overlay,
      portable-rust,
    }:
    let
      eachSystem = nixpkgs.lib.genAttrs [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];
    in
    {
      lib = import ./lib/flake-lib.nix {
        inherit (nixpkgs) lib;
        portableRustLib = portable-rust.lib;
      };
      overlays.default = final: _: {
        dioxusPlatform = self.lib.makeDioxusPlatform { pkgs = final; };
      };
      devenvModules.default = import ./modules/devenv.nix self.lib;
      templates.default = {
        path = ./templates/default;
        description = "A Dioxus web application";
      };
      formatter = eachSystem (system: nixpkgs.legacyPackages.${system}.nixfmt);
      checks = eachSystem (
        system:
        import ./tests {
          pkgs = nixpkgs.legacyPackages.${system};
          dioxus = self;
          rustToolchain =
            (rust-overlay.lib.mkRustBin { } nixpkgs.legacyPackages.${system}).stable.latest.minimal;
        }
      );
    };
}
