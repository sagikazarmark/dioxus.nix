use dioxus::prelude::*;

// The server renders a disabled button. Only the hydrated client can enable it.
pub fn view() -> Element {
    let mut ready = use_signal(|| false);
    let mut count = use_signal(|| 0);
    use_effect(move || ready.set(true));
    rsx! {
        h1 { {shared::TITLE} }
        button {
            disabled: !ready(),
            onclick: move |_| count += 1,
            "Clicks: {count}"
        }
    }
}
