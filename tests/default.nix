{
  pkgs,
  dioxus,
  rustToolchain,
}:
let
  inherit (dioxus) lib;
  app = lib.projectArgs {
    root = ./fixtures/app;
    workspace = ./fixtures;
  };
  standalone = lib.projectArgs {
    root = ./fixtures/standalone;
    src = ./fixtures;
  };
  desktop = lib.projectArgs {
    root = ./desktop;
    platform = "desktop";
  };
  platformFor =
    project:
    lib.platformFromCargoLock {
      inherit pkgs;
      inherit (project.cargoLock) lockFile;
    };
  platform = platformFor app;
  portable = platform.overrideScope (_: _: { inherit rustToolchain; });
  servers = portable.buildDioxusBundles {
    args = app // {
      platform = "server";
    };
    targets = with portable.targets; [
      aarch64-linux-glibc
      aarch64-darwin
    ];
  };
  portableWeb = portable.buildDioxusBundle (
    app
    // {
      fullstack = true;
      server.target = portable.targets.x86_64-linux-musl;
      client.buildFeatures = [ "web" ];
    }
  );
  fullstack = platform.buildDioxusBundle (app // { fullstack = true; });
  split = platform.buildDioxusPackage (
    app
    // {
      pname = "split";
      platform = "web";
      fullstack = true;
      buildProfile = "integration";
      client = {
        cargoPackage = "frontend";
        buildFeatures = [ "browser" ];
      };
      server = {
        cargoPackage = "backend";
        buildFeatures = [ "api" ];
      };
    }
  );
  webArgs = standalone // {
    fullstack = false;
    basePath = "/docs/";
  };
  web = (platformFor standalone).buildDioxusBundle webArgs;
  ssg = platform.buildDioxusBundle (
    app
    // {
      ssg = true;
      buildFeatures = [ "ssg" ];
    }
  );
  server = platform.buildDioxusPackage (app // { platform = "server"; });
  realWorld = import ./real-world.nix { inherit pkgs dioxus; };
  templateFlake = (import ../templates/default/flake.nix).outputs {
    inherit dioxus;
    inherit (dioxus.inputs) nixpkgs;
  };
  template = templateFlake.packages.${pkgs.stdenv.hostPlatform.system}.default;
  desktopPackage = (platformFor desktop).buildDioxusPackage desktop;
  installers = (platformFor desktop).buildDioxusBundle (
    desktop
    // {
      packageTypes = [
        "deb"
        "rpm"
      ];
    }
  );
  # Simulate the dx 0.7 fallback: ignore the optimizer's exit status.
  brokenOptimizer = platform.overrideScope (
    _: prev: {
      binaryen = pkgs.writeShellScriptBin "wasm-opt" "exit 42";
      dioxusCli = (pkgs.writeShellScriptBin "dx" "wasm-opt || true") // {
        inherit (prev.dioxusCli) version;
      };
    }
  );
in
{
  inherit
    web
    fullstack
    ssg
    server
    ;
  desktop = desktopPackage;
  evaluation = import ./eval.nix {
    inherit
      pkgs
      dioxus
      app
      standalone
      desktop
      ;
  };
  artifacts = pkgs.runCommand "check-dioxus-bundles" { } ''
    ${pkgs.python3}/bin/python ${./check_bundles.py} ${web} ${fullstack} ${ssg}
    ${pkgs.python3}/bin/python ${./check_bundles.py} \
      ${server}/libexec/hello-fullstack ${server}/bin/hello-fullstack
    touch "$out"
  '';
  optimizerFailure = pkgs.testers.testBuildFailure' {
    drv = brokenOptimizer.buildDioxusBundle app;
    expectedBuilderLogEntries = [ "dioxus.nix: wasm-opt failed with status 42" ];
  };
  # A platform can be reused for another project. Check the actual source lock.
  bindgenMismatch = pkgs.testers.testBuildFailure' {
    drv = platform.buildDioxusBundle standalone;
    expectedBuilderLogEntries = [
      "Cargo.lock requires wasm-bindgen 0.2.127, found wasm-bindgen 0.2.130"
    ];
  };
}
// pkgs.lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin {
  nativeArtifacts = pkgs.runCommand "check-dioxus-app" { } ''
    cd ${desktopPackage}/Applications/DesktopAssets.app/Contents
    ${pkgs.python3}/bin/python - <<'PY'
    import plistlib
    with open("Info.plist", "rb") as f:
        info = plistlib.load(f)
    assert info["CFBundleExecutable"] == "desktop-assets"
    assert info["CFBundleIdentifier"] == "org.example.desktop-assets"
    PY
    test -x MacOS/desktop-assets
    cmp ${./desktop/message.txt} Resources/assets/message-*.txt
    touch "$out"
  '';
}
// pkgs.lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
  inherit installers;
  nativeArtifacts =
    pkgs.runCommand "check-dioxus-native" { nativeBuildInputs = [ pkgs.libarchive ]; }
      ''
        ${desktopPackage}/bin/desktop-assets | grep -Fx 'Hello from the desktop bundle'
        mkdir deb rpm
        bsdtar -xOf ${installers}/*.deb 'data.tar*' | bsdtar -xf - -C deb
        bsdtar -xf ${installers}/*.rpm -C rpm
        for root in deb/usr rpm/usr; do
          test -x "$root/bin/desktop-assets"
          grep -Fx 'Exec=desktop-assets' "$root/share/applications/desktop-assets.desktop"
          cmp ${./desktop/message.txt} "$root"/lib/DesktopAssets/assets/message-*.txt
        done
        touch "$out"
      '';
}
// pkgs.lib.optionalAttrs (pkgs.stdenv.hostPlatform.system == "x86_64-linux") {
  inherit split template;
  inherit (realWorld) sqliteRepr devWidgets desktopRuntime;
  reproducibility =
    let
      rebuilt = (platformFor standalone).buildDioxusBundle (
        webArgs
        // {
          cacheDependencies = true;
          preBuild = ''
            test -n "$(find standalone/target -name 'libdioxus-*.rlib' -print -quit)"
            touch before-build
          '';
          postBuild = ''
            test -z "$(find standalone/target -name 'libdioxus-*.rlib' -newer before-build -print -quit)"
          '';
        }
      );
    in
    assert web.drvPath != rebuilt.drvPath;
    assert rebuilt.cargoArtifacts.drvPath == ((platformFor standalone).buildDepsOnly webArgs).drvPath;
    pkgs.runCommand "compare-dioxus-web-builds" { } ''
      diff -r ${web} ${rebuilt}
      touch "$out"
    '';
  browser =
    let
      python = pkgs.python3.withPackages (ps: [ ps.playwright ]);
    in
    pkgs.runCommand "check-dioxus-browser"
      {
        FONTCONFIG_FILE = pkgs.makeFontsConf { fontDirectories = [ pkgs.dejavu_fonts ]; };
      }
      ''
        export HOME="$TMPDIR"
        cp ${./check_bundles.py} check_bundles.py
        cp ${./browser.py} browser.py
        mkdir site
        ln -s ${web}/public site/docs
        ${python}/bin/python browser.py ${pkgs.lib.getExe pkgs.chromium} \
          site ${template}/public ${split}/bin/split \
          ${realWorld.sqliteRepr}/public ${realWorld.devWidgets}/public
        touch "$out"
      '';
  inherit portableWeb;
  portableLinux = servers.aarch64-linux-glibc;
  portableDarwin = servers.aarch64-darwin;
  # PRoot works on runners that disallow nested user namespaces.
  portableRuntime = pkgs.runCommand "check-portable-server" { } ''
    mkdir -p root/{dev,proc,app}
    ${pkgs.python3}/bin/python ${./check_bundles.py} ${web} ${portableWeb} ${ssg} \
      ${pkgs.lib.getExe pkgs.proot} -r "$PWD/root" -b /dev -b /proc \
      -b ${portableWeb}:/app -w / /app/server
    touch "$out"
  '';
}
