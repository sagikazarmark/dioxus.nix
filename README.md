# dioxus.nix

[![CI](https://img.shields.io/github/actions/workflow/status/sagikazarmark/dioxus.nix/ci.yaml?style=flat-square)](https://github.com/sagikazarmark/dioxus.nix/actions/workflows/ci.yaml)
[![OpenSSF Scorecard](https://api.securityscorecards.dev/projects/github.com/sagikazarmark/dioxus.nix/badge?style=flat-square)](https://securityscorecards.dev/viewer/?uri=github.com/sagikazarmark/dioxus.nix)

Build [Dioxus](https://dioxuslabs.com/) 0.7 applications with Nixpkgs'
`rustPlatform`. Nix vendors Cargo dependencies and selects the tools from
`Cargo.lock`. `dx` compiles the client and server, processes assets and
produces the deployment tree.

## Quick start

For a new web project:

```sh
nix flake init -t github:sagikazarmark/dioxus.nix
nix build
```

Serve `result/public/` with an HTTP server. The [template](templates/default)
also includes a devenv configuration.

For an existing project, add `dioxus.url = "github:sagikazarmark/dioxus.nix";`
to your flake inputs. Given `pkgs` for your system, the following expression
produces a derivation:

```nix
{ dioxus, pkgs }:
let
  project = dioxus.lib.projectArgs { root = ./.; };
  platform = dioxus.lib.platformFromCargoLock {
    inherit pkgs;
    inherit (project.cargoLock) lockFile;
  };
in
platform.buildDioxusBundle (project // {
  platform = "web";
  fullstack = true;
})
```

Run `result/server` from any directory. Keep `public/` next to it. Omit
`fullstack` to let `dx` detect a server, or set it to `false` to reject a
bundle that includes one. Commit `Cargo.lock` and add all source and asset
files to Git so Nix can see them.

## Cache compiled dependencies

For CI builds, opt in on `buildDioxusBundle` or `buildDioxusPackage`:

```nix
let
  site = platform.buildDioxusBundle (project // {
    platform = "web";
    cacheDependencies = true;
  });
in {
  default = site;
  deps = site.cargoArtifacts;
}
```

`dx` first builds a minimal Cargo workspace generated with Crane. The real
build reuses its compiled dependencies, then processes the application's
assets and produces the requested bundle. Rust source edits can reuse the
dependency build. Changes to the lockfile, features, profile, toolchain or
target can require a new one. The first build also pays for the extra step.

Publish `.#deps` to Cachix if your CI only pushes selected outputs, e.g.
`nix build --no-link --print-out-paths .#deps | cachix push "$CACHIX_CACHE"`.
Pushing the final site alone won't include build-only dependencies.

For explicit reuse pass `cargoArtifacts = platform.buildDepsOnly args;`
with the same project and build settings (specify `platform` for native
packages). `cargoArtifacts = null;` disables caching even when opted in.
Use local sources with a lockfile and the default Cargo target directory.
For web builds, keep the default package name or set `client.cargoPackage`
to the client crate name. Automatic stub generation cannot infer the package
when the selected `cargoPackage` is explicitly `null`.
For fetched sources or projects needing additional configuration, supply a
`dummySrc` containing a minimal buildable workspace with matching manifests,
lockfile and a working Dioxus entry point. This skips automatic stub generation.

## Project layout

`projectArgs` reads the package name and version from `Cargo.toml`, including
`version.workspace = true`. `root` selects the package, `workspace` owns
`Cargo.lock` and `src` includes all files needed by the build.

| Layout | Arguments to `projectArgs` |
| --- | --- |
| Single application | `{ root = ./.; }` |
| Member of the root workspace | `{ root = ./app; workspace = ./.; }` |
| Independent app with a `../shared` dependency | `{ root = ./app; src = ./.; }` |
| Self-contained nested app | `{ root = ./app; }` |

`workspace` defaults to `root`, and `src` to `workspace`. For an independent
app, exclude it from the parent workspace or give it its own `[workspace]`.
Check which manifest owns the lockfile with
`cargo locate-project --workspace --manifest-path app/Cargo.toml`.

The helper sets `pname`, `version`, `cargoPackage`, `src`, `cargoLock.lockFile`
and, for a nested workspace, `cargoRoot` and `buildAndTestSubdir`. It keeps
assets, `.cargo/` and `Dioxus.toml`. Pass `cargoRoot` explicitly when using a
custom filtered source whose original directory can't be inferred.

You can skip the helper and pass standard `buildRustPackage` arguments
directly. The platform's `lockFile` selects tools; the builder's `cargoLock`
controls vendoring. Use `cargoLock.outputHashes` for Git dependencies, or
pass `cargoHash`, `cargoDeps` or `cargoVendorDir` instead of `cargoLock`.
The source still needs a matching `Cargo.lock` for `dx --frozen`.

## Tool selection

`platformFromCargoLock` composes three functions, each usable on its own:

```nix
{ dioxus, pkgs, rustPlatform, multiverse ? null }:
let
  versions = dioxus.lib.versionsFromCargoLock { lockFile = ./Cargo.lock; };
  tools = dioxus.lib.resolveTools { inherit pkgs versions multiverse; };
in
dioxus.lib.makeDioxusPlatform (tools // {
  inherit pkgs rustPlatform;
  inherit (pkgs) binaryen esbuild lld;
})
```

- `versionsFromCargoLock` accepts exactly one of `lockFile` or
  `lockFileContents`. It returns `dioxus`, `wasmBindgen` and, for patched or
  non-crates.io dependencies, `dioxusSource` and `wasmBindgenSource`. Missing
  entries are `null`; ambiguous entries report their candidates.
- `resolveTools` looks up `dioxusCli` and `wasmBindgenCli` lazily. It tries
  exact matches in Nixpkgs first, including versioned attributes such as
  `wasm-bindgen-cli_0_2_130`, then the optional Multiverse index.
- `makeDioxusPlatform` accepts explicit packages without reading a lockfile.
  `rustPlatform` defaults to `pkgs.rustPlatform`. The returned Nixpkgs scope
  exposes its tools, both builders, `dx` for web and `dxNative` for native
  projects. Use `overrideScope` to replace packages. `overlays.default` adds
  `pkgs.dioxusPlatform` with Nixpkgs defaults; non-flake users can use
  `pkgs.callPackage ./path/to/dioxus.nix { }`.

All platform arguments can be passed directly to `platformFromCargoLock`.
Explicit tools take precedence and are required for Git or path sources.
An explicit `dioxusCli` can differ from the `dioxus` crate; the build warns
on mismatch. Web builds require **exactly** the locked `wasm-bindgen` version,
even for overrides. The wrapper puts the selected CLI ahead of Nixpkgs'
bundled fallback. The builder checks the staged lockfile and the installed
CLI again, so a platform can be reused safely across projects. Native builds
skip bindgen resolution.

### Multiverse and missing versions

Add `nixpkgs-multiverse.url = "github:fzakaria/nixpkgs-multiverse";` to
your flake inputs and pass
`multiverse = inputs.nixpkgs-multiverse.multiverse.${system}.versions;`
to `platformFromCargoLock`. The index is pinned by `flake.lock`.

Multiverse only indexes versions packaged in Nixpkgs. For a gap, supply a
compatible `dioxusCli` or build the exact `wasmBindgenCli`. For example,
this is the Nixpkgs recipe for 0.2.130; change the version and both hashes
together for a different release:

```nix
{ pkgs }:
pkgs.buildWasmBindgenCli rec {
  src = pkgs.fetchCrate {
    pname = "wasm-bindgen-cli";
    version = "0.2.130";
    hash = "sha256-9Og1O/6/VC3sc5hBjoIWBErmLW2UHGMsTQO+6+m/dng=";
  };
  cargoDeps = pkgs.rustPlatform.fetchCargoVendor {
    inherit src;
    inherit (src) pname version;
    hash = "sha256-j81sUf1m5yXU4FJfGj7GV+hdqVCV8mRmNb0QIsMCjqw=";
  };
}
```

## Development with devenv

Add the [input](templates/default/devenv.yaml) to `devenv.yaml`, then use:

```nix
{ config, inputs, ... }:
{
  imports = [ inputs.dioxus.devenvModules.default ];
  dioxus = {
    enable = true;
    lockFile = ./Cargo.lock;
    web.enable = true;
  };
  outputs.app = config.dioxus.platform.buildDioxusBundle
    (inputs.dioxus.lib.projectArgs { root = ./.; });
}
```

Use `devenv shell` for `dx serve --web` and `devenv build outputs.app` for
the sandboxed build. The read-only `config.dioxus.platform` uses
`languages.rust.toolchainPackage` for both Cargo and rustc. The module
enables Rust by default and adds the selected tools to `packages`. Cargo
offline mode applies only during builds.

`dioxus.web.enable` defaults to `false`. Enable it for fullstack and SSG too.
Web builds need `wasm32-unknown-unknown`. The pinned Nixpkgs Rust includes
it; the module requests it for rust-overlay channels. If using a toolchain
file, declare the target there. Override `dioxus.dioxusCli`,
`dioxus.wasmBindgenCli` or `dioxus.tailwindCli` with packages as needed.
For Multiverse fallback, run
`devenv inputs add nixpkgs-multiverse github:fzakaria/nixpkgs-multiverse`
and commit `devenv.lock`.

## Builders

| Builder | Arguments | Output |
| --- | --- | --- |
| `buildDioxusBundle` | `platform = "web";` (default) | `public/`, plus `server` for fullstack |
| `buildDioxusBundle` | `platform = "server";` | `server` and any associated assets |
| `buildDioxusBundle` | `ssg = true;` | Prerendered `public/` only |
| `buildDioxusPackage` | `platform = "desktop";` (default) | `bin/<pname>` on Linux, `Applications/*.app` on macOS |
| `buildDioxusPackage` | `platform = "server";` | Native server in `bin/<pname>` |
| `buildDioxusPackage` | `platform = "web"; fullstack = true;` | `bin/<pname>` launches the server beside `public/` in `libexec/<pname>/` |

SSG runs `dx build --fullstack --ssg`. Your server must expose
`/static_routes` and write the prerendered pages to `public/`; see the
[fixture](tests/fixtures/app/src/main.rs). Native Linux desktop builds include
GTK, WebKitGTK and the GApps wrapper.

Both builders accept `cargoPackage`, `bin` or `example`, `buildType` (`"release"`
or `"debug"`), a custom `buildProfile`, `renderer`, `buildFeatures`,
`buildAllFeatures` and `buildNoDefaultFeatures`. Web builds also accept
`basePath`, `keepNames`, `injectLoadingScripts` and `debugSymbols` (off for
releases). Pass additional arguments as lists:

```nix
{
  fullstack = true;
  dxFlags = [ "--verbose" ];
  client = {
    cargoPackage = "frontend";
    buildFeatures = [ "browser" ];
  };
  server = {
    cargoPackage = "backend";
    buildFeatures = [ "postgres" ];
    rustcExtraArgs = [ "-C" "debuginfo=1" ];
  };
}
```

`client` and `server` map to `@client` and `@server --server`. They accept
the package, binary/example, profile, renderer and feature options above,
plus `dxFlags`, `cargoExtraArgs` and `rustcExtraArgs`. Target-specific
features replace shared features in `dx` 0.7. The builder owns offline flags,
output paths, platform selection and signing. It preserves Rust vendoring, patches,
fixups and phase hooks; `doCheck` defaults to `false`. Use `nativeBuildInputs`
and `preBuild` for extra frontend steps with pinned dependencies. Supply
`tailwindCli` on the platform to expose Tailwind to `dx`.

### Portable server bundles

By default, native executables use the package set's libraries and may need
the Nix store. For deployment outside Nix, select a **structured target** on
`buildDioxusBundle`. For example, with `rust-overlay.url = "github:oxalica/rust-overlay";`
in your flake inputs:

```nix
{ dioxus, pkgs, rust-overlay }:
let
  app = dioxus.lib.projectArgs { root = ./.; };
  platform = dioxus.lib.platformFromCargoLock {
    inherit pkgs;
    inherit (app.cargoLock) lockFile;
    rustToolchain = (rust-overlay.lib.mkRustBin { } pkgs).stable.latest.minimal;
  };
in
platform.buildDioxusBundle (app // {
  fullstack = true;
  server.target = platform.targets.aarch64-linux-musl;
})
```

Copy the contents of `result/` together. The server is a static ARM64 Linux
executable; the client still targets `wasm32-unknown-unknown`. For fullstack
web bundles, top-level `target` is shorthand for `server.target`. For a
server alone use `platform = "server"; target = platform.targets.aarch64-linux-musl;`.
SSG must run its server during the build and cannot take a deployment target.

The platform and `dioxus.lib` both expose `targets` and `mkTarget`. Presets
for `x86_64` and `aarch64` include `-linux-musl` (static), `-linux-glibc`
(glibc 2.28+) and `-darwin` (macOS 11.0+). Build several independent trees
with `buildDioxusBundles`, which returns an attribute set keyed by target name:

```nix
platform.buildDioxusBundles {
  args = app // { fullstack = true; };
  targets = with platform.targets; [
    x86_64-linux-musl
    aarch64-linux-musl
    (platform.mkTarget { arch = "aarch64"; glibc = "2.31"; })
    (platform.mkTarget { arch = "aarch64"; os = "darwin"; macos = "13.0"; })
  ];
}
```

Portable builds use `rustToolchain` or `pkgs.rust-bin.stable.latest.minimal`
when the rust-overlay overlay is applied. Rust-overlay toolchains get the
requested standard libraries automatically. Other toolchains must include
them already. `rustPlatform` continues to provide the builder and vendoring.

The [portable-rust.nix library](https://github.com/sagikazarmark/portable-rust.nix) supplies a target-specific Zig
linker to Cargo so `dx` can still process the executable's assets. Prefer
vendored, statically linked native dependencies. Install checks inspect CPU,
loader, linked libraries and minimum OS or libc version. For a portable bundle,
`allowedLibraries` replaces the default library list with shell-style patterns.
Release builds strip debug information and reject Nix store references.
macOS executables use ad
hoc signatures; distribution signing and notarization are separate steps.

For ordinary Cargo binaries and `cdylib` crates, use
`platform.portableRust.buildRustPackage` or create the same independent scope
with `dioxus.lib.makePortableRustPlatform { inherit pkgs rustToolchain; }`.
See the [shared API and PHP extension example](https://github.com/sagikazarmark/portable-rust.nix/blob/v0.3.0/docs/api.md).

For Nix-native cross builds, pass a `pkgsCross` package set. Build tools come
from `buildPackages`; the Rust target defaults to the host platform for native
and explicitly fullstack builds. A **string** `target` passes a raw Rust triple
to `dx` using your own toolchain, linker and SDK, without portable build setup
or checks. Desktop and mobile installers use this route.

### Installers

Use `buildDioxusBundle` with an explicit platform and `packageTypes`, e.g.
`{ platform = "linux"; packageTypes = [ "deb" "rpm" ]; }`. Set
`[bundle].identifier` and `publisher` in `Dioxus.toml` for desktop bundles.
The Linux checks produce `.deb` and `.rpm` files. They may reference the Nix
store; portability to machines without Nix is unverified.

Other formats are experimental. Supply pinned offline inputs through
`bundleTools` and `nativeBuildInputs`, plus the appropriate Rust target,
linker and SDK. Signing is a separate release step.

| Platform | `packageTypes` | Requirements |
| --- | --- | --- |
| `linux` | `appimage` | Linux, `linuxdeploy` (defaults to Nixpkgs), `linuxdeploy-plugin-appimage` on `PATH` |
| `macos` | `macos`, `dmg` | Darwin, `hdiutil` for DMG |
| `windows` | `msi`, `nsis` | Windows `target` triple; `bundleTools.wix` with runnable `candle.exe` and `light.exe` for MSI. For NSIS supply `bundleTools.webview2Offline` (default install mode), `webview2` (bootstrapper), or `webview2 = null;` for Skip or FixedRuntime |
| `android` | `apk`, `aab` | Android `target` triple; `bundleTools` paths `androidSdk`, `androidNdk`, `jdk`, `gradleCache` with wrapper distribution and dependencies |
| `ios` | `ios`, `ipa` | Darwin, `bundleTools.iosSdk`, `xcrun` and device toolchain |

## Checks

`nix flake check` exercises tool selection, independent and workspace builds
with different bindgen pins, optimizer failure handling, installed servers,
asset requests over loopback and nested static routes. Linux checks desktop
assets and unpacks the `.deb` and `.rpm` installers. macOS checks the `.app`
executable, metadata and resources.

On x86_64 Linux, `nix build .#checks.x86_64-linux.browser` runs the browser
checks separately. Playwright loads the starter project, a site served under
`/docs/`, a split fullstack workspace and two pinned upstream apps
([SQLite Repr](https://github.com/torymur/sqlite-repr) and
[Dev Widgets](https://github.com/esimkowitz/dev-widgets)) in Chromium.
It checks rendering, hydration, clicks and stylesheets. The full suite also
renders Dev Widgets in a native WebKit window under Xvfb, compares independent
web builds, cross-compiles ARM64 servers and runs a musl fullstack bundle in
a PRoot filesystem without `/nix/store`.

Run `bash tests/template.sh` to generate the starter project and build it
with both Nix and devenv against the checkout. Use
`nix flake check --no-build --all-systems` to evaluate all declared systems.

GitHub Actions and Depot CI run the checks on x86_64 Linux, ARM64 Linux and
Apple Silicon. Both build ARM64 servers on x86_64 Linux and run them on fresh
Linux and macOS runners without Nix, checking the page and stylesheet over HTTP.
