{ pkgs, dioxus }:
let
  # Both upstream lockfiles use wasm-bindgen 0.2.106. Select it explicitly
  # so evaluating the checks doesn't need to fetch their sources.
  platform = dioxus.lib.makeDioxusPlatform {
    inherit pkgs;
    wasmBindgenCli = pkgs.wasm-bindgen-cli_0_2_106;
  };
  # A desktop-by-default app with a separate Tailwind and daisyUI build.
  # Use the upstream pnpm lock and run the CSS compiler offline before dx.
  devWidgetsArgs = finalAttrs: {
    pname = "dev-widgets";
    version = "0.4.0";
    src = pkgs.fetchFromGitHub {
      owner = "esimkowitz";
      repo = "dev-widgets";
      rev = "b4a96fa5061cb812fd7e1885aba31487b29d54e9";
      hash = "sha256-CNtNQTDHhDIBkE0lkWq8/WNRuHLj641oZTQt33TQCyM=";
    };
    cargoHash = "sha256-Kew/iyhoS0tPB9SEqshOSPSdr+WwTczxSDCsQMBS/MA=";
    nativeBuildInputs = with pkgs; [
      nodejs
      pnpm_10
      pnpmConfigHook
    ];
    pnpmDeps = pkgs.fetchPnpmDeps {
      inherit (finalAttrs) pname version src;
      pnpm = pkgs.pnpm_10;
      fetcherVersion = 3;
      hash = "sha256-4rkQTcsABfRFW9CE8Ar4lhp/xQtY3vV7mvbw1v4yyYA=";
    };
    preBuild = ''
      node_modules/.bin/tailwindcss -i src/main.css -o assets/tailwind.css
    '';
  };
  desktop = platform.buildDioxusPackage (
    finalAttrs:
    devWidgetsArgs finalAttrs
    // {
      # Keep upstream's desktop configuration and render its App inside a
      # test component that exits once WebKit has laid out the widget grid.
      postPatch = "cp ${./desktop-probe.rs} src/main.rs";
      buildInputs = [ pkgs.openssl ];
      env.CARGO_PROFILE_RELEASE_LTO = "false";
      env.CARGO_PROFILE_RELEASE_OPT_LEVEL = "0";
      env.CARGO_PROFILE_RELEASE_CODEGEN_UNITS = "16";
    }
  );
in
{
  # A virtual workspace with a parser crate, a custom index.html and bundled
  # SQLite databases. Build from the UI directory with the workspace lock.
  sqliteRepr = platform.buildDioxusBundle {
    pname = "sqlite-repr";
    version = "0.1.0";
    src = pkgs.fetchFromGitHub {
      owner = "torymur";
      repo = "sqlite-repr";
      rev = "9f6e8fee6a0afdf45574aaf42bc2e279302c4cec";
      hash = "sha256-2O/UMHUEBeMHu96ySEd6D0p1EBUHMmHQbMkCdSuYpTs=";
    };
    cargoHash = "sha256-LHFJlNlFkG9Jf6CBWxblWzZNcm7avZMCfP//b9rw9cg=";
    cargoPackage = "ui";
    buildAndTestSubdir = "ui";
    fullstack = false;
    # The parser still enables a nightly feature stabilized in Rust 1.98.
    postPatch = ''
      substituteInPlace parser/src/lib.rs --replace-fail '#![feature(str_from_utf16_endian)]' ""
    '';
  };

  devWidgets = platform.buildDioxusBundle (
    finalAttrs:
    devWidgetsArgs finalAttrs
    // {
      fullstack = false;
      buildNoDefaultFeatures = true;
      buildFeatures = [ "web" ];
    }
  );

  desktopRuntime =
    pkgs.runCommand "check-dev-widgets-desktop"
      {
        FONTCONFIG_FILE = pkgs.makeFontsConf { fontDirectories = [ pkgs.dejavu_fonts ]; };
      }
      ''
        export HOME="$TMPDIR" XDG_RUNTIME_DIR="$TMPDIR/runtime"
        mkdir -m700 "$XDG_RUNTIME_DIR"
        export GDK_BACKEND=x11 WEBKIT_DISABLE_DMABUF_RENDERER=1
        timeout 45 ${pkgs.xvfb-run}/bin/xvfb-run -a ${desktop}/bin/dev-widgets | grep -Fx 'Rendered Dev Widgets'
        touch "$out"
      '';
}
