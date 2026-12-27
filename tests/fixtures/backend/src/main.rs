#[cfg(any(target_arch = "wasm32", not(feature = "api")))]
compile_error!("expected the api feature on the native server");

fn main() {
    dioxus::launch(frontend::view);
}
