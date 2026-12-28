use std::path::PathBuf;

fn main() {
    println!("cargo:rerun-if-changed=resources/hogwatch.exe.manifest");
    let target_os = std::env::var("CARGO_CFG_TARGET_OS").unwrap_or_default();
    let target_env = std::env::var("CARGO_CFG_TARGET_ENV").unwrap_or_default();
    if target_os == "windows" && target_env == "msvc" {
        if let Ok(dir) = std::env::var("CARGO_MANIFEST_DIR") {
            let manifest = PathBuf::from(dir)
                .join("resources")
                .join("hogwatch.exe.manifest");
            if manifest.exists() {
                println!("cargo:rustc-link-arg-bins=/MANIFEST:EMBED");
                println!(
                    "cargo:rustc-link-arg-bins=/MANIFESTINPUT:{}",
                    manifest.display()
                );
            }
        }
    }
}
