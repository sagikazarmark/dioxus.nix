use dioxus::prelude::*;

fn main() {
    let builder = dioxus::LaunchBuilder::new();
    #[cfg(all(feature = "ssg", feature = "server"))]
    let builder = builder.with_cfg(
        ServeConfig::builder().incremental(
            dioxus::server::IncrementalRendererConfig::new()
                .static_dir(
                    std::env::current_exe()
                        .unwrap()
                        .parent()
                        .unwrap()
                        .join("public"),
                )
                .clear_cache(false),
        ),
    );
    builder.launch(|| {
        rsx! {
            document::Stylesheet { href: asset!("/assets/main.css") }
            h1 { {shared::TITLE} }
        }
    });
}

#[cfg(feature = "ssg")]
#[server(endpoint = "static_routes")]
async fn static_routes() -> ServerFnResult<Vec<String>> {
    Ok(vec!["/".into(), "/nested/page".into()])
}
