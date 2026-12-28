{
  pkgs,
  dioxus,
  app,
  standalone,
  desktop,
}:
let
  inherit (pkgs) lib;
  inherit (dioxus.lib)
    versionsFromCargoLock
    resolveTools
    platformFromCargoLock
    makeDioxusPlatform
    ;
  fails = x: !(builtins.tryEval x).success;
  inherit (app.cargoLock) lockFile;
  lockFileContents = builtins.readFile lockFile;
  versions = versionsFromCargoLock { inherit lockFileContents; };
  local = resolveTools {
    inherit pkgs versions;
    multiverse = throw "local hits must not evaluate Multiverse";
  };
  historical = resolveTools {
    pkgs.dioxus-cli.version = "0.7.11";
    versions = {
      dioxus = "0.7.10";
      wasmBindgen = "0.2.128";
    };
    multiverse = {
      dioxus-cli."0.7.10".version = "0.7.10";
      wasm-bindgen-cli_0_2_128."0.2.128".version = "0.2.128";
    };
  };
  gap = resolveTools {
    pkgs = { };
    multiverse = { };
    inherit versions;
  };
  patched = ''
    [[package]]
    name = "dioxus"
    version = "0.7.8"
    source = "git+https://example.org/dioxus"
  '';
  patchedPlatform = platformFromCargoLock {
    inherit pkgs;
    lockFileContents = patched;
    dioxusCli = pkgs.dioxus-cli;
  };
  duplicate = versionsFromCargoLock {
    lockFileContents = lockFileContents + ''
      [[package]]
      name = "wasm-bindgen"
      version = "0.2.128"
    '';
  };
  wrong = platformFromCargoLock {
    inherit pkgs lockFile;
    wasmBindgenCli = pkgs.wasm-bindgen-cli_0_2_127;
  };
  explicit = makeDioxusPlatform {
    inherit pkgs;
    inherit (local) dioxusCli wasmBindgenCli;
    inherit (pkgs) rustPlatform binaryen esbuild;
  };
  overridden = explicit.overrideScope (_: _: { wasmBindgenCli = pkgs.wasm-bindgen-cli_0_2_127; });
  native = platformFromCargoLock {
    inherit pkgs;
    inherit (desktop.cargoLock) lockFile;
    wasmBindgenCli = throw "native builds must not evaluate wasmBindgenCli";
  };
  installer = args: (native.buildDioxusBundle (desktop // args)).buildPhase;
  androidDeps = native.buildDepsOnly (
    desktop
    // {
      platform = "android";
      target = "aarch64-linux-android";
      packageTypes = [ "apk" ];
      bundleTools = {
        androidSdk = "/sdk";
        androidNdk = "/ndk";
        jdk = "/jdk";
        gradleCache = throw "dependency builds must not require Gradle packaging tools";
      };
    }
  );
  bundle = args: explicit.buildDioxusBundle (app // args);
  arm = explicit.targets.aarch64-linux-musl;
  custom = explicit.mkTarget {
    arch = "aarch64";
    glibc = "2.31";
  };
  split = bundle {
    fullstack = true;
    client.cargoPackage = "frontend";
    server = {
      cargoPackage = "backend";
      target = arm.rustTarget;
    };
  };
  # Exercise the module without adding devenv as an input of the library.
  shell =
    (lib.evalModules {
      specialArgs = {
        inherit pkgs;
        inputs = { };
        multiverse = throw "Multiverse input is optional";
      };
      modules = [
        dioxus.devenvModules.default
        {
          options = {
            packages = lib.mkOption { type = lib.types.listOf lib.types.package; };
            languages.rust = {
              enable = lib.mkEnableOption "Rust";
              toolchainPackage = lib.mkOption { default = pkgs.rustc; };
              channel = lib.mkOption { default = "stable"; };
              toolchainFile = lib.mkOption { default = null; };
              targets = lib.mkOption { type = lib.types.listOf lib.types.str; };
            };
          };
          config.dioxus = {
            enable = true;
            web.enable = true;
            inherit lockFile;
          };
        }
      ];
    }).config;
  output = shell.dioxus.platform.buildDioxusBundle app;
  inShell = tool: builtins.elem tool.outPath (map (p: p.outPath) shell.packages);
in
assert app.version == "0.1.0" && app.cargoPackage == "hello-fullstack" && !(app ? cargoRoot);
assert standalone.cargoRoot == "standalone" && standalone.buildAndTestSubdir == "standalone";
assert standalone.cargoLock.lockFile == ./fixtures/standalone/Cargo.lock;
assert desktop.cargoLock.lockFile == ./desktop/Cargo.lock && !(desktop ? cargoRoot);
assert versions == versionsFromCargoLock { inherit lockFile; };
assert fails (versionsFromCargoLock {
  inherit lockFile lockFileContents;
});
assert local.dioxusCli.version == "0.7.10" && local.wasmBindgenCli.version == "0.2.130";
assert historical.dioxusCli.version == "0.7.10" && historical.wasmBindgenCli.version == "0.2.128";
assert fails gap.dioxusCli && fails gap.wasmBindgenCli;
assert fails duplicate.wasmBindgen && duplicate.dioxus == "0.7.10";
assert fails
  (platformFromCargoLock {
    inherit pkgs;
    lockFileContents = patched;
  }).dioxusCli;
assert patchedPlatform.dioxusCli.outPath == pkgs.dioxus-cli.outPath;
assert fails wrong.wasmBindgenCli;
assert explicit.dx.outPath != overridden.dx.outPath;
assert (overridden.buildDioxusBundle standalone).dx.outPath == overridden.dx.outPath;
assert (native.buildDioxusPackage desktop).drvPath != "";
assert
  custom.zigTarget == "aarch64-linux-gnu.2.31" && custom.rustTarget == "aarch64-unknown-linux-gnu";
assert fails (
  explicit.mkTarget {
    arch = "aarch64";
    os = "darwin";
    libc = "musl";
  }
);
assert lib.hasInfix
  "@client --package frontend @server --server --target ${arm.rustTarget} --package backend"
  split.buildPhase;
assert fails (bundle { server.dxFlags = [ "--target=bad" ]; }).drvPath;
assert fails (bundle { server.cargoExtraArgs = [ "--quiet" ]; }).drvPath;
assert fails
  (bundle {
    cacheDependencies = true;
    client.cargoPackage = null;
  }).drvPath;
assert fails
  (bundle {
    cacheDependencies = true;
    cargoPackage = null;
  }).drvPath;
assert (bundle { client.cargoPackage = null; }).drvPath != "";
assert lib.hasInfix "ANDROID_HOME=/sdk ANDROID_NDK_HOME=/ndk" androidDeps.buildPhase;
assert lib.hasInfix "JAVA_HOME=/jdk" androidDeps.buildPhase;
assert fails
  (bundle {
    bin = "app";
    example = "app";
  }).drvPath;
assert fails
  (bundle {
    fullstack = true;
    target = arm;
    server.target = arm;
  }).drvPath;
assert fails
  (bundle {
    ssg = true;
    server.target = arm;
  }).drvPath;
assert fails
  (bundle {
    fullstack = false;
    target = arm;
  }).drvPath;
assert fails (
  explicit.buildDioxusBundles {
    args = app;
    targets = [
      arm
      arm
    ];
  }
);
assert fails (
  explicit.buildDioxusBundles {
    args = app // {
      server.target = arm;
    };
    targets = [ arm ];
  }
);
assert fails (explicit.buildDioxusBundle (app // { dxFlags = [ "--out-dir=other" ]; })).drvPath;
assert fails (explicit.buildDioxusBundle (desktop // { packageTypes = [ "apk" ]; })).drvPath;
assert fails (installer {
  platform = "windows";
  target = "x86_64-pc-windows-gnu";
  packageTypes = [ "nsis" ];
  # dx would otherwise try to fetch the default WebView2 installer.
});
assert fails (installer {
  platform = "android";
  target = "aarch64-linux-android";
  packageTypes = [ "apk" ];
});
assert shell.languages.rust.enable && shell.languages.rust.targets == [ "wasm32-unknown-unknown" ];
assert shell.dioxus.platform.portableRust.targets == dioxus.inputs.portable-rust.lib.targets;
assert inShell output.dx && inShell output.wasmBindgenCli;
pkgs.runCommand "dioxus-evaluation" { } "touch $out"
