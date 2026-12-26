"""Check the staged lockfile, including when Cargo dependencies came from cargoHash."""
import subprocess
import sys
import tomllib

with open("Cargo.lock", "rb") as f:
    packages = tomllib.load(f)["package"]


def version(name):
    matches = [p for p in packages if p["name"] == name]
    if len(matches) != 1:
        found = ", ".join(p["version"] for p in matches) or "none"
        sys.exit(f"dioxus.nix: expected one {name} in Cargo.lock, found {found}")
    return matches[0]["version"]


dx = sys.argv[1]
locked = version("dioxus")
if locked != dx:
    print(f"warning: Cargo.lock has dioxus {locked}, using dx {dx}", file=sys.stderr)

if len(sys.argv) > 2:
    required = version("wasm-bindgen")
    installed = subprocess.check_output(["wasm-bindgen", "--version"], text=True).strip()
    if installed != f"wasm-bindgen {required}" or sys.argv[2] != required:
        sys.exit(f"dioxus.nix: Cargo.lock requires wasm-bindgen {required}, "
                 f"found {installed}; set wasmBindgenCli to the exact version")
