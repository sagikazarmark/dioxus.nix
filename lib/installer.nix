# dx 0.7 looks in DX_HOME/tools for installer binaries rather than in PATH.
# The caller supplies proprietary SDKs and caches as pinned, offline inputs.
{
  lib,
  stdenv,
  linuxdeploy,
  nsis,
  target,
  packageTypes,
  depsOnly,
  bundleTools,
  rustTarget,
}:
let
  has = name: builtins.elem name packageTypes;
  required = name: bundleTools.${name} or (throw "dioxus.nix: ${target} needs bundleTools.${name}");
  arch = stdenv.hostPlatform.parsed.cpu.name;
  windowsArch =
    if lib.hasPrefix "aarch64-" rustTarget then
      "arm64"
    else if lib.hasPrefix "i686-" rustTarget then
      "x86"
    else
      "x64";
  inherit (lib) optionalString;
in
assert lib.assertMsg (!(has "nsis") || bundleTools ? webview2Offline || bundleTools ? webview2)
  "dioxus.nix: supply bundleTools.webview2Offline or webview2 for NSIS; set webview2 = null for Skip or FixedRuntime";
optionalString (rustTarget != null) ''
  targetStd=("$(rustc --print target-libdir --target ${lib.escapeShellArg rustTarget})"/libstd-*.rlib)
  if [[ ! -f "''${targetStd[0]}" ]]; then
    echo ${lib.escapeShellArg "dioxus.nix: install Rust standard library for ${rustTarget} in your toolchain"} >&2
    exit 1
  fi
''
+ optionalString (has "appimage") ''
  ln -s ${
    lib.getExe (bundleTools.linuxdeploy or linuxdeploy)
  } "$DX_HOME/tools/linuxdeploy-${arch}.AppImage"
  command -v linuxdeploy-plugin-appimage >/dev/null || {
    echo "dioxus.nix: provide linuxdeploy-plugin-appimage in nativeBuildInputs" >&2
    exit 1
  }
''
+ optionalString (has "nsis") ''
  mkdir -p "$DX_HOME/tools/nsis-3.11"
  ln -s ${lib.getExe (bundleTools.nsis or nsis)} "$DX_HOME/tools/nsis-3.11/makensis"
  ${optionalString (bundleTools.webview2 or null != null) ''
    ln -s ${bundleTools.webview2} "$DX_HOME/tools/MicrosoftEdgeWebview2Setup.exe"
  ''}
  ${optionalString (bundleTools ? webview2Offline) ''
    ln -s ${bundleTools.webview2Offline} "$DX_HOME/tools/MicrosoftEdgeWebView2RuntimeInstaller_${windowsArch}.exe"
  ''}
''
+ optionalString (has "msi") ''
  ln -s ${required "wix"} "$DX_HOME/tools/wix314"
  for exe in candle light; do
    test -x "$DX_HOME/tools/wix314/$exe.exe"
  done
''
+ optionalString (target == "android") ''
  export ANDROID_HOME=${required "androidSdk"} ANDROID_NDK_HOME=${required "androidNdk"}
  export ANDROID_SDK_ROOT="$ANDROID_HOME" JAVA_HOME=${required "jdk"}
  export PATH="$JAVA_HOME/bin:$ANDROID_HOME/platform-tools:$PATH"
  test -x "$JAVA_HOME/bin/java"
  test -d "$ANDROID_HOME/platforms"
  test -d "$ANDROID_NDK_HOME/toolchains"
''
+ optionalString (target == "android" && !depsOnly) ''
  export GRADLE_USER_HOME="$TMPDIR/gradle"
  mkdir -p "$GRADLE_USER_HOME"
  cp -RL ${required "gradleCache"}/. "$GRADLE_USER_HOME/"
  chmod -R u+w "$GRADLE_USER_HOME"
  mkdir -p "$GRADLE_USER_HOME/init.d"
  echo 'gradle.startParameter.offline = true' > "$GRADLE_USER_HOME/init.d/offline.gradle"
  test -d "$GRADLE_USER_HOME/wrapper/dists"
''
+ optionalString (target == "ios") ''
  export SDKROOT=${required "iosSdk"}
  test -d "$SDKROOT"
  command -v xcrun >/dev/null
''
+ optionalString (has "dmg") ''
  command -v hdiutil >/dev/null
''
