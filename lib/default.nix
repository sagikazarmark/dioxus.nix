{
  lib,
  buildPackages,
  newScope,
  makePortableRustPlatform,
  rustPlatform,
  rustToolchain ? null,
  zig ? buildPackages.zig,
  dioxusCli ? buildPackages.dioxus-cli,
  wasmBindgenCli ? buildPackages.wasm-bindgen-cli or null,
  binaryen ? buildPackages.binaryen,
  esbuild ? buildPackages.esbuild,
  lld ? buildPackages.lld,
  tailwindCli ? null,
  runCommand,
  writeShellScriptBin,
  makeWrapper,
}:
lib.makeScope newScope (
  self:
  let
    portableRust = makePortableRustPlatform {
      pkgs = buildPackages;
      inherit (self) rustPlatform rustToolchain zig;
    };
    # dx 0.7 can succeed after a failed optimization. Record even a transient
    # failure, without changing how wasm-opt behaves in an interactive shell.
    wasmOpt = writeShellScriptBin "wasm-opt" ''
      ${self.binaryen}/bin/wasm-opt "$@" || {
        status=$?
        if [[ -n ''${DX_OPT_FAILURE:-} ]]; then echo "$status" > "$DX_OPT_FAILURE"; fi
        exit "$status"
      }
    '';
    wrapDx =
      web:
      let
        tools = [
          self.esbuild
        ]
        ++ lib.optional (self.tailwindCli != null) self.tailwindCli
        ++ lib.optionals web [
          self.wasmBindgenCli
          wasmOpt
          self.lld
        ];
      in
      runCommand "dx-${self.dioxusCli.version}${lib.optionalString web "-web"}"
        {
          nativeBuildInputs = [ makeWrapper ];
          inherit (self.dioxusCli) version;
          meta.mainProgram = "dx";
        }
        ''
          makeWrapper ${self.dioxusCli}/bin/dx "$out/bin/dx" \
            --set NO_DOWNLOADS 1 --set DX_TELEMETRY_ENABLED false \
            ${lib.optionalString web "--set-default CARGO_TARGET_WASM32_UNKNOWN_UNKNOWN_LINKER wasm-ld"} \
            --prefix PATH : ${lib.makeBinPath tools}
        '';
    build = self.callPackage ./build.nix { };
  in
  {
    inherit
      rustPlatform
      rustToolchain
      zig
      portableRust
      dioxusCli
      wasmBindgenCli
      binaryen
      esbuild
      lld
      tailwindCli
      ;
    inherit (portableRust) mkTarget targets;
    dx = wrapDx true;
    dxNative = wrapDx false;
    buildDioxusBundle = build "bundle";
    buildDioxusPackage = build "package";
    buildDioxusBundles =
      { args, targets }:
      let
        names = map (t: t.name) targets;
      in
      assert lib.assertMsg (
        names != [ ] && lib.unique names == names
      ) "buildDioxusBundles: supply a nonempty list of distinct targets";
      assert lib.assertMsg (
        !(args ? target || args ? server.target)
      ) "buildDioxusBundles: the matrix sets target";
      lib.listToAttrs (
        map (
          target: lib.nameValuePair target.name (self.buildDioxusBundle (args // { inherit target; }))
        ) targets
      );
  }
)
