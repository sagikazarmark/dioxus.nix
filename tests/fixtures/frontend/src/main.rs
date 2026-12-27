#[cfg(not(all(target_arch = "wasm32", feature = "browser")))]
compile_error!("expected the browser feature on the Wasm client");

fn main() {
    dioxus::launch(frontend::view);
}
