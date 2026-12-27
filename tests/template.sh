#!/usr/bin/env bash
# Test the checkout, including changes in a PR, rather than GitHub's main.
set -euo pipefail
root=$(git rev-parse --show-toplevel)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

nix flake new -t "$root" "$work/app"
cd "$work/app"
flake=$(nix build --override-input dioxus "$root" --no-write-lock-file --no-link --print-out-paths)
shell=$(devenv build --override-input dioxus "git+file:$root" outputs.app | jq -er '."outputs.app"')

for out in "$flake" "$shell"; do
  test -s "$out/public/index.html"
  test -s "$out"/public/assets/*.js
  test -s "$out"/public/assets/*.wasm
  test ! -e "$out/server"
done
