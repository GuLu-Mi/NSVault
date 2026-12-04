fn main() {
    println!("cargo:rerun-if-changed=../../sync");
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("windows") {
        let python = if cfg!(windows) { "python" } else { "python3" };
        let status = std::process::Command::new(python)
            .args(["../../sync/build.py", "windows", "binaries/vault-sync.exe"])
            .status().expect("Build the local sync service");
        assert!(status.success(), "Local sync service build failed");
    }
    tauri_build::build()
}
