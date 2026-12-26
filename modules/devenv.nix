dioxus:
{
  config,
  lib,
  pkgs,
  inputs,
  multiverse,
  ...
}:
let
  cfg = config.dioxus;
  rust = config.languages.rust;
  toolchain = rust.toolchainPackage;
  # buildRustPackage uses these attributes to restrict meta.platforms. The
  # aggregate toolchain from devenv/rust-overlay doesn't always carry them.
  rustPlatform = pkgs.makeRustPlatform {
    cargo = toolchain;
    rustc = toolchain // {
      targetPlatforms = toolchain.targetPlatforms or lib.platforms.all;
      badTargetPlatforms = toolchain.badTargetPlatforms or [ ];
    };
  };
  platform = dioxus.platformFromCargoLock (
    {
      inherit pkgs rustPlatform;
      rustToolchain = toolchain;
      inherit (cfg) lockFile;
      multiverse = if inputs ? nixpkgs-multiverse then multiverse else null;
    }
    // lib.filterAttrs (_: value: value != null) {
      inherit (cfg) dioxusCli wasmBindgenCli tailwindCli;
    }
  );
  packageOption =
    description:
    lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = null;
      inherit description;
    };
in
{
  options.dioxus = {
    enable = lib.mkEnableOption "Dioxus development with the project's locked tools";
    lockFile = lib.mkOption {
      type = lib.types.path;
      description = "Cargo.lock of the application's Cargo workspace.";
    };
    web.enable = lib.mkEnableOption "the WebAssembly tools for web and fullstack applications";
    dioxusCli = packageOption "Override the Dioxus CLI selected from Cargo.lock.";
    wasmBindgenCli = packageOption "Supply a wasm-bindgen CLI matching Cargo.lock exactly.";
    tailwindCli = packageOption "Optional Tailwind CSS CLI to expose to dx.";
    platform = lib.mkOption {
      type = lib.types.raw;
      readOnly = true;
      description = "Dioxus platform using the shell's Rust toolchain and CLI packages.";
    };
  };
  config = lib.mkIf cfg.enable {
    languages.rust.enable = lib.mkDefault true;
    languages.rust.targets = lib.mkIf (
      cfg.web.enable && rust.channel != "nixpkgs" && rust.toolchainFile == null
    ) [ "wasm32-unknown-unknown" ];
    dioxus.platform = platform;
    packages =
      (
        if cfg.web.enable then
          [
            platform.dx
            platform.wasmBindgenCli
            platform.binaryen
            platform.lld
          ]
        else
          [ platform.dxNative ]
      )
      ++ [ platform.esbuild ]
      ++ lib.optional (cfg.tailwindCli != null) cfg.tailwindCli;
  };
}
