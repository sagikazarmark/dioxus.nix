use dioxus::prelude::*;

fn main() {
    dioxus::launch(|| {
        rsx! {
            document::Stylesheet { href: asset!("/assets/main.css") }
            h1 { {shared::TITLE} }
        }
    });
}
