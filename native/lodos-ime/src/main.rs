//! `lodos-ime`: connects the Android IME bridge socket to zwp_input_method_v2.

#[cfg(feature = "wl")]
fn main() {
    use lodos_ime::client::{socket_path, Client};

    let path = socket_path();
    let (client, rx) = match Client::connect(&path) {
        Ok(v) => v,
        Err(e) => {
            eprintln!("lodos-ime: connect {}: {e}", path.display());
            std::process::exit(1);
        }
    };
    if let Err(e) = lodos_ime::im::run(&client, rx) {
        eprintln!("lodos-ime: {e}");
        std::process::exit(1);
    }
}

#[cfg(not(feature = "wl"))]
fn main() {
    eprintln!("lodos-ime: built without wl");
    std::process::exit(2);
}
