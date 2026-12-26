{ pkgs, ... }@args: (import ./lib/flake-lib.nix { inherit (pkgs) lib; }).makeDioxusPlatform args
