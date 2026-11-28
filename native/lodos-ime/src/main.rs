//! `lodos-ime`: connects the Android IME bridge socket to zwp_input_method_v2.

const VERSION: &str = env!("CARGO_PKG_VERSION");

fn print_version_if_asked() {
    if std::env::args().skip(1).any(|a| a == "--version" || a == "-V") {
        println!("lodos-ime {VERSION}");
        std::process::exit(0);
    }
}

#[cfg(feature = "wl")]
fn main() {
    use lodos_ime::client::{socket_path, Client};

    print_version_if_asked();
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
    print_version_if_asked();
    eprintln!("lodos-ime: built without wl");
    std::process::exit(2);
}
