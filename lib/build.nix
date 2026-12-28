{
  lib,
  stdenv,
  rustPlatform,
  portableRust,
  rcodesign,
  writeShellScriptBin,
  makeWrapper,
  dioxusCli,
  wasmBindgenCli,
  dx,
  dxNative,
  python3,
  jq,
  pkg-config,
  gtk3,
  webkitgtk_4_1,
  libsoup_3,
  xdotool,
  wrapGAppsHook3,
  linuxdeploy,
  nsis,
}:
kind: depsOnly:
lib.extendMkDerivation {
  constructDrv = rustPlatform.buildRustPackage;
  excludeDrvArgNames = [
    "platform"
    "cargoPackage"
    "bin"
    "dxFlags"
    "client"
    "server"
    "example"
    "buildProfile"
    "buildAllFeatures"
    "renderer"
    "cargoExtraArgs"
    "rustcExtraArgs"
    "keepNames"
    "basePath"
    "injectLoadingScripts"
    "fullstack"
    "ssg"
    "packageTypes"
    "debugSymbols"
    "bundleTools"
    "target"
    "allowedLibraries"
  ];
  extendDrvArgs =
    finalAttrs:
    {
      pname,
      platform ? if kind == "package" then "desktop" else "web",
      cargoPackage ? pname,
      bin ? null,
      cargoRoot ? null,
      buildAndTestSubdir ? cargoRoot,
      buildType ? "release",
      fullstack ? null,
      ssg ? false,
      packageTypes ? [ ],
      bundleTools ? { },
      nativeBuildInputs ? [ ],
      buildInputs ? [ ],
      env ? { },
      meta ? { },
      passthru ? { },
      ...
    }@args:
    let
      web = platform == "web";
      server = platform == "server";
      desktop = builtins.elem platform [
        "desktop"
        "linux"
        "macos"
      ];
      linuxDesktop = desktop && stdenv.hostPlatform.isLinux;
      package = kind == "package";
      # On macOS current_exe() can return the symlink in bin/, so Dioxus
      # looks for bin/public. Launch the server by its actual libexec path.
      wrapServer = package && (server || web) && stdenv.hostPlatform.isDarwin;
      installer = !web && !server && !package;
      useBuild = depsOnly || ssg || server || (!web && package);
      cli = if web then dx else dxNative;
      inherit (lib)
        optional
        optionals
        optionalString
        escapeShellArg
        escapeShellArgs
        ;
      bundlePlatform =
        if platform == "desktop" then
          (if stdenv.hostPlatform.isDarwin then "macos" else "linux")
        else
          platform;
      formats = {
        linux = [
          "deb"
          "rpm"
          "appimage"
        ];
        macos = [
          "macos"
          "dmg"
        ];
        windows = [
          "msi"
          "nsis"
        ];
        android = [
          "apk"
          "aab"
        ];
        ios = [
          "ios"
          "ipa"
        ];
      };
      target = args.target or (args.server.target or null);
      portable = builtins.isAttrs target;
      cross = stdenv.buildPlatform != stdenv.hostPlatform;
      rustTarget =
        if portable then
          target.rustTarget
        else if target != null then
          target
        else if cross && (!web || fullstack == true) then
          stdenv.hostPlatform.rust.rustcTarget
        else
          null;
      strategy = portableRust.forTarget {
        inherit target;
        allowedLibraries = args.allowedLibraries or null;
        extraTargets = optional web "wasm32-unknown-unknown";
      };
      # dx 0.7 re-signs Mach-O files after rewriting asset references.
      # Native macOS builds also lack /usr/bin/codesign in the Nix sandbox.
      darwinTarget =
        if rustTarget == null then
          stdenv.hostPlatform.isDarwin
        else
          lib.hasSuffix "-apple-darwin" rustTarget;
      adhocCodesign = writeShellScriptBin "codesign" ''
        if [[ $# != 4 || $1 != --force || $2 != --sign || $3 != - ]]; then
          echo 'dioxus.nix: only ad hoc signing is supported' >&2
          exit 1
        fi
        exec ${lib.getExe rcodesign} sign "$4"
      '';
      inherit
        (import ./flags.nix { inherit lib; } {
          inherit platform useBuild;
          args = if depsOnly then args // { packageTypes = [ ]; } else args;
          fullstack = if depsOnly && ssg then true else fullstack;
          ssg = !depsOnly && ssg;
          triple = rustTarget;
        })
        flags
        overrides
        ;
      stage = ''
        dxStage="$TMPDIR/dioxus-out"
        mkdir -p "$dxStage"
      '';
      runDx =
        "${cli}/bin/dx ${escapeShellArgs flags} "
        + optionalString (!useBuild) ''--out-dir "$dxStage"''
        + " ${escapeShellArgs overrides}";
      # --json-output is a stream of tracing events. Only the final event
      # describes the completed targets; the others can be very large.
      buildDx = ''
        if ! ${runDx} > "$TMPDIR/dx.log"; then
          jq -Rr 'fromjson? | .message // .json' "$TMPDIR/dx.log" >&2
          exit 1
        fi
      '';
      buildAndStage = buildDx + ''
        artifact=$(jq -Rer 'fromjson? | .json? | fromjson? | .BuildsFinished.client.path // empty' "$TMPDIR/dx.log") || {
          echo 'dioxus.nix: dx did not report a BuildsFinished client path' >&2
          tail -10 "$TMPDIR/dx.log" >&2
          exit 1
        }
        test -d "$artifact"
        ${
          if ssg then
            ''
              cp -R "$artifact" "$dxStage/public"
            ''
          else if bundlePlatform == "macos" then
            ''
              cp -R "$artifact" "$dxStage/"
            ''
          else
            ''
              cp -R "$artifact/." "$dxStage/"
              ${optionalString server ''rm -f "$dxStage/.manifest.json"''}
            ''
        }
      '';
      install =
        if !package then
          ''
            mkdir -p "$out"
            cp -R "$dxStage/." "$out/"
          ''
        else if bundlePlatform == "macos" then
          ''
            mkdir -p "$out/Applications"
            cp -R "$dxStage/"*.app "$out/Applications/"
          ''
        else
          ''
            mkdir -p "$out/bin" "$out/libexec/$pname"
            cp -R "$dxStage/." "$out/libexec/$pname/"
            exe="$out/libexec/$pname/"${
              escapeShellArg (
                if web || server then
                  "server"
                else if bin != null then
                  bin
                else
                  args.example or cargoPackage
              )
            }
            test -x "$exe"
            ${if wrapServer then "makeWrapper" else "ln -s"} "$exe" "$out/bin/$pname"
          '';
    in
    assert lib.assertMsg (builtins.elem buildType [
      "release"
      "debug"
    ]) "dioxus.nix: buildType must be release or debug";
    assert lib.assertMsg (
      !(args ? target && args ? server.target)
    ) "dioxus.nix: set only one of target and server.target";
    assert lib.assertMsg (
      portable || !(args ? allowedLibraries)
    ) "dioxus.nix: allowedLibraries requires a portable target";
    assert lib.assertMsg (
      !portable || (!package && (web || server))
    ) "dioxus.nix: portable targets require a server or fullstack web bundle";
    assert lib.assertMsg (
      !web || target == null || (fullstack == true && !ssg)
    ) "dioxus.nix: web targets require fullstack = true and ssg = false";
    assert lib.assertMsg (!ssg || !cross) "dioxus.nix: SSG runs the server on the build platform";
    assert lib.assertMsg (
      fullstack != false || (args.server or { }) == { }
    ) "dioxus.nix: server options require a server build";
    assert lib.assertMsg (
      !ssg || (web && !package && fullstack != false)
    ) "dioxus.nix: ssg requires a web bundle with a server build";
    assert lib.assertMsg (
      web || fullstack != true
    ) "dioxus.nix: use platform = \"web\" for fullstack builds";
    assert lib.assertMsg (!package || server || desktop || (web && fullstack == true))
      "dioxus.nix: use buildDioxusBundle for static sites and installers; web packages require fullstack = true";
    assert lib.assertMsg
      (
        if depsOnly && installer && packageTypes == [ ] then
          true
        else if installer then
          formats ? ${bundlePlatform}
          && packageTypes != [ ]
          && lib.all (f: builtins.elem f formats.${bundlePlatform}) packageTypes
        else
          packageTypes == [ ]
      )
      "dioxus.nix: specify valid packageTypes only for a native installer (platform: ${bundlePlatform})";
    assert lib.assertMsg (
      bundlePlatform != "linux" || stdenv.hostPlatform.isLinux
    ) "dioxus.nix: Linux packages require Linux";
    assert lib.assertMsg (
      !(builtins.elem bundlePlatform [
        "macos"
        "ios"
      ])
      || stdenv.hostPlatform.isDarwin
    ) "dioxus.nix: Apple packages require Darwin";
    assert lib.assertMsg (
      bundlePlatform != "windows" || (rustTarget != null && lib.hasInfix "-windows-" rustTarget)
    ) "dioxus.nix: specify a Windows target triple and its cross toolchain";
    assert lib.assertMsg (
      bundlePlatform != "android" || (rustTarget != null && lib.hasInfix "android" rustTarget)
    ) "dioxus.nix: specify an Android target triple";
    assert lib.assertMsg (!web || wasmBindgenCli != null) "dioxus.nix: web builds need wasmBindgenCli";
    lib.optionalAttrs portable (
      strategy.defaults
      // lib.optionalAttrs (!depsOnly) (
        strategy.artifactAttrs {
          path = "$out/server";
          release = buildType == "release";
          postFixup = args.postFixup or "";
          postInstallCheck = args.postInstallCheck or "";
        }
      )
    )
    // {
      inherit buildAndTestSubdir;
      doCheck = args.doCheck or false;
      # dx invokes cargo rustc with its own workspace wrapper.
      auditable = !portable && (args.auditable or false);
      nativeBuildInputs = [
        cli
        python3
      ]
      ++ optional useBuild jq
      ++ optional wrapServer makeWrapper
      ++ optional (
        darwinTarget && (server || (web && fullstack != false) || bundlePlatform == "macos")
      ) adhocCodesign
      ++ optional web wasmBindgenCli
      ++ optional linuxDesktop pkg-config
      ++ optional (package && linuxDesktop) wrapGAppsHook3
      ++ nativeBuildInputs;
      buildInputs =
        buildInputs
        ++ optionals linuxDesktop [
          gtk3
          webkitgtk_4_1
          libsoup_3
          xdotool
        ];
      env =
        env
        // lib.optionalAttrs portable strategy.env
        // {
          CARGO_NET_OFFLINE = "true";
          NO_DOWNLOADS = "1";
          DX_TELEMETRY_ENABLED = "false";
        };
      buildPhase =
        args.buildPhase or ''
          export HOME="$TMPDIR/home" DX_HOME="$TMPDIR/dx"
          export CARGO_BUILD_JOBS="$NIX_BUILD_CORES"
          export DX_OPT_FAILURE="$TMPDIR/dx-wasm-opt-failure"
          mkdir -p "$HOME" "$DX_HOME/tools"
          ${optionalString portable strategy.preBuild}
          ${stage}
          ${optionalString installer (
            import ./installer.nix {
              target = bundlePlatform;
              packageTypes = if depsOnly then [ ] else packageTypes;
              inherit
                lib
                depsOnly
                stdenv
                linuxdeploy
                nsis
                bundleTools
                rustTarget
                ;
            }
          )}
          runHook preBuild
          (
            ${optionalString (cargoRoot != null) "cd ${escapeShellArg cargoRoot}"}
            python3 ${./check-lock.py} ${escapeShellArg dioxusCli.version} ${optionalString web (escapeShellArg wasmBindgenCli.version)}
          )
          ${optionalString (web && !portable) ''
            wasmStd=("$(rustc --print target-libdir --target wasm32-unknown-unknown)"/libstd-*.rlib)
            if [[ ! -f "''${wasmStd[0]}" ]]; then
              echo 'dioxus.nix: supply a Rust toolchain with wasm32-unknown-unknown installed' >&2
              exit 1
            fi
          ''}
          (
            ${optionalString (buildAndTestSubdir != null) "cd ${escapeShellArg buildAndTestSubdir}"}
            ${
              if depsOnly then
                buildDx
              else if useBuild then
                buildAndStage
              else
                runDx
            }
          )
          if [[ -f "$DX_OPT_FAILURE" ]]; then
            echo "dioxus.nix: wasm-opt failed with status $(cat "$DX_OPT_FAILURE")" >&2
            exit 1
          fi
          ${
            if depsOnly then
              "rm -rf ${escapeShellArg (if cargoRoot == null then "target/dx" else "${cargoRoot}/target/dx")}"
            else
              optionalString web ''
                test -s "$dxStage/public/index.html"
                ${optionalString (fullstack == true && !ssg) ''test -x "$dxStage/server"''}
                ${optionalString (fullstack == false) ''
                  if [[ -e "$dxStage/server" ]]; then
                    echo 'dioxus.nix: dx detected a fullstack app despite fullstack = false' >&2
                    exit 1
                  fi
                ''}
              ''
          }
          runHook postBuild
        '';
      installPhase =
        args.installPhase or ''
          runHook preInstall
          ${install}
          runHook postInstall
        '';
      meta = lib.optionalAttrs (package && bundlePlatform != "macos") { mainProgram = pname; } // meta;
      passthru =
        passthru
        // {
          inherit platform target;
          dx = cli;
        }
        // lib.optionalAttrs web { inherit wasmBindgenCli; };
    };
}
