# Hello, Dioxus

Run `nix build` and serve `result/public/` with a static HTTP server. For
example: `nix shell nixpkgs#python3 -c python -m http.server -d result/public`.

With [devenv](https://devenv.sh), run `devenv shell`, then `dx serve --web`.
Use `devenv build outputs.app` to build with the shell's toolchain. Commit
`devenv.lock` if you use devenv.

If you rename the package in `Cargo.toml`, run `cargo update --workspace`
and commit `Cargo.lock`. In a Git repository, add new files to the index so
they are visible to Nix.
