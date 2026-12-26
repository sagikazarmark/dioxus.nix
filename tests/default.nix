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
  web = (platformFor standalone).buildDioxusBundle (standalone // { fullstack = false; });
  ssg = platform.buildDioxusBundle (
    app
    // {
      ssg = true;
      buildFeatures = [ "ssg" ];
    }
  );
  server = platform.buildDioxusPackage (app // { platform = "server"; });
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
    ${pkgs.python3}/bin/python ${./check-bundles.py} ${web} ${fullstack} ${ssg}
    test -x ${server}/bin/hello-fullstack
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
// pkgs.lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
  inherit installers;
  desktop = desktopPackage;
  nativeArtifacts = pkgs.runCommand "check-dioxus-native" { } ''
    ${desktopPackage}/bin/desktop-assets | grep -Fx 'Hello from the desktop bundle'
    test -s ${installers}/*.deb
    test -s ${installers}/*.rpm
    touch "$out"
  '';
}
// pkgs.lib.optionalAttrs (pkgs.stdenv.hostPlatform.system == "x86_64-linux") {
  inherit portableWeb;
  portableLinux = servers.aarch64-linux-glibc;
  portableDarwin = servers.aarch64-darwin;
  # Only the deployment tree, /dev and /proc are visible to the server.
  portableRuntime = pkgs.runCommand "check-portable-server" { } ''
    ${pkgs.python3}/bin/python ${./check-bundles.py} ${web} ${portableWeb} ${ssg} \
      ${pkgs.lib.getExe pkgs.bubblewrap} --die-with-parent --proc /proc --dev /dev \
      --ro-bind ${portableWeb} /app --chdir / /app/server
    touch "$out"
  '';
}
