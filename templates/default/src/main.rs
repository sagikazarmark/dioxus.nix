use dioxus::prelude::*;

fn main() {
    dioxus::launch(|| {
        let mut count = use_signal(|| 0);
        rsx! {
            h1 { "Hello, Dioxus!" }
            button { onclick: move |_| count += 1, "Clicks: {count}" }
        }
    });
}
