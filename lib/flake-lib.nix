{
  lib,
  # Non-flake callers use the same source pin as the flake, lazily.
  portableRustLib ?
    let
      lock = builtins.fromJSON (builtins.readFile ../flake.lock);
      inherit (lock.nodes.${lock.nodes.root.inputs.portable-rust}.locked)
        owner
        repo
        rev
        narHash
        ;
      src = builtins.fetchTarball {
        url = "https://github.com/${owner}/${repo}/archive/${rev}.tar.gz";
        sha256 = narHash;
      };
    in
    import (src + "/lib/flake-lib.nix") { inherit lib; },
}:
let
  # Keep lookups lazy: a native application never needs the Wasm tools.
  versionsFromCargoLock =
    {
      lockFile ? null,
      lockFileContents ? null,
      ...
    }:
    assert lib.assertMsg (
      (lockFile == null) != (lockFileContents == null)
    ) "dioxus.nix: provide exactly one of lockFile and lockFileContents";
    let
      contents = if lockFile == null then lockFileContents else builtins.readFile lockFile;
      packages = (builtins.fromTOML contents).package;
      lookup =
        name:
        let
          matches = builtins.filter (p: p.name == name) packages;
          candidates = map (p: "${p.version} (${p.source or "path"})") matches;
        in
        if matches == [ ] then
          null
        else if builtins.length matches == 1 then
          builtins.head matches
        else
          throw "dioxus.nix: ambiguous ${name} in Cargo.lock: ${lib.concatStringsSep ", " candidates}";
      dx = lookup "dioxus";
      wasm = lookup "wasm-bindgen";
      source =
        p:
        if p == null || p.source or null == "registry+https://github.com/rust-lang/crates.io-index" then
          null
        else
          p.source or "path";
    in
    {
      dioxus = dx.version or null;
      wasmBindgen = wasm.version or null;
      # A version alone does not identify a patched or non-crates.io dependency.
      dioxusSource = source dx;
      wasmBindgenSource = source wasm;
    };

  resolveTools =
    {
      pkgs,
      versions,
      multiverse ? null,
    }:
    let
      resolve =
        {
          crate,
          version,
          source,
          names,
          override,
        }:
        let
          exact = p: p != null && p.version or null == version;
          local = map (name: (pkgs.buildPackages or pkgs).${name} or null) names;
          historical = lib.optionals (multiverse != null) (
            map (name: multiverse.${name}.${version} or null) names
          );
          missing = throw "dioxus.nix: no ${crate} CLI matching ${version}; supply ${override} or update your Nixpkgs/Multiverse input";
        in
        if version == null then
          throw "dioxus.nix: missing ${crate} in Cargo.lock; supply ${override}"
        else if source != null then
          throw "dioxus.nix: ${crate} ${version} comes from ${source}; supply ${override} explicitly"
        else
          lib.findFirst exact (lib.findFirst exact missing historical) local;
    in
    {
      dioxusCli = resolve {
        crate = "dioxus";
        version = versions.dioxus or null;
        source = versions.dioxusSource or null;
        names = [ "dioxus-cli" ];
        override = "dioxusCli";
      };
      wasmBindgenCli = resolve {
        crate = "wasm-bindgen";
        version = versions.wasmBindgen or null;
        source = versions.wasmBindgenSource or null;
        names = [
          "wasm-bindgen-cli_${lib.replaceStrings [ "." ] [ "_" ] versions.wasmBindgen}"
          "wasm-bindgen-cli"
        ];
        override = "wasmBindgenCli";
      };
    };

  makeDioxusPlatform =
    { pkgs, ... }@args:
    let
      tools = pkgs.buildPackages;
    in
    pkgs.callPackage ./. (
      {
        inherit (portableRustLib) makePortableRustPlatform makeCargoArtifacts;
        inherit (tools)
          zig
          binaryen
          esbuild
          lld
          runCommand
          writeShellScriptBin
          makeWrapper
          ;
      }
      // removeAttrs args [ "pkgs" ]
    );
in
{
  inherit versionsFromCargoLock resolveTools makeDioxusPlatform;
  inherit (portableRustLib) makePortableRustPlatform mkTarget targets;
  projectArgs = import ./project-args.nix { inherit lib; };

  platformFromCargoLock =
    {
      pkgs,
      lockFile ? null,
      lockFileContents ? null,
      multiverse ? null,
      ...
    }@args:
    let
      versions = versionsFromCargoLock { inherit lockFile lockFileContents; };
      tools = resolveTools { inherit pkgs versions multiverse; };
      overrides = removeAttrs args [
        "lockFile"
        "lockFileContents"
        "multiverse"
      ];
      selected = tools // overrides;
    in
    # Validate the lockfile arguments even if both tool lookups are overridden.
    builtins.seq versions (
      makeDioxusPlatform (
        selected
        // {
          wasmBindgenCli =
            if selected.wasmBindgenCli.version == versions.wasmBindgen then
              selected.wasmBindgenCli
            else
              throw "dioxus.nix: wasmBindgenCli ${selected.wasmBindgenCli.version} does not match Cargo.lock (${toString versions.wasmBindgen})";
        }
      )
    );
}
