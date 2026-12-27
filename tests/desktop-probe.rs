use dev_widgets::{environment, App};
use dioxus::prelude::*;

fn main() {
    environment::init(|| {
        use_future(|| async {
            let probe = document::eval(
                r#"
                for (;;) {
                    await new Promise(requestAnimationFrame);
                    const grid = document.querySelector(".home-page");
                    if (grid && grid.offsetWidth && grid.innerText.includes("Date Converter")) {
                        return getComputedStyle(grid).display;
                    }
                }
                "#,
            );
            assert_eq!(probe.join::<String>().await.unwrap(), "grid");
            println!("Rendered Dev Widgets");
            std::process::exit(0);
        });
        rsx! { App {} }
    });
}
