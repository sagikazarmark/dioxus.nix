{ lib }:
{
  root,
  workspace ? root,
  src ? workspace,
  cargoRoot ? null,
  cargoLock ? { },
  ...
}@args:
let
  manifest = dir: builtins.fromTOML (builtins.readFile (dir + "/Cargo.toml"));
  package = (manifest root).package;
  workspacePath = toString workspace;
  sourcePath = toString src;
  subdir =
    if cargoRoot != null then
      cargoRoot
    else if workspacePath == sourcePath then
      null
    else if lib.hasPrefix "${sourcePath}/" workspacePath then
      lib.removePrefix "${sourcePath}/" workspacePath
    else
      throw "dioxus.nix: workspace must be inside src; set cargoRoot explicitly for a custom source";
  otherVendor = args ? cargoHash || args ? cargoDeps || args ? cargoVendorDir;
in
{
  pname = package.name;
  cargoPackage = package.name;
  version =
    if package.version.workspace or false then
      (manifest workspace).workspace.package.version
    else
      package.version or "0.0.0";
  src =
    if builtins.isPath src then
      lib.cleanSourceWith {
        inherit src;
        filter =
          path: type:
          lib.cleanSourceFilter path type
          && !(
            type == "directory"
            && builtins.elem (baseNameOf path) [
              "target"
              ".direnv"
              ".devenv"
            ]
          );
      }
    else
      src;
}
// lib.optionalAttrs (subdir != null) {
  cargoRoot = subdir;
  buildAndTestSubdir = subdir;
}
// lib.optionalAttrs (!otherVendor) {
  cargoLock =
    lib.optionalAttrs (!(cargoLock ? lockFileContents)) {
      lockFile = workspace + "/Cargo.lock";
    }
    // cargoLock;
}
// removeAttrs args [
  "root"
  "workspace"
  "src"
  "cargoRoot"
  "cargoLock"
]
