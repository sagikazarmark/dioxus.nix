use dioxus::prelude::*;

// Exercise the desktop asset layout without needing a display server.
fn main() {
    let path = asset!("/message.txt").to_string();
    let executable = std::env::current_exe().unwrap();
    let asset = executable
        .parent()
        .unwrap()
        .join(path.trim_start_matches('/'));
    println!("{}", std::fs::read_to_string(asset).unwrap().trim());
}
