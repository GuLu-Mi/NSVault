use crate::update_release::{clean_installed, latest_in, stage_installer, Release, REPO};
use serde_json::{json, Value};
use std::{os::windows::{ffi::OsStringExt, process::CommandExt}, path::PathBuf, process::Command, sync::Mutex};
use tauri::Manager;
use windows_sys::Win32::System::SystemInformation::GetSystemDirectoryW;

#[derive(Default)]
pub struct UpdateState(Mutex<Option<Release>>);

fn curl() -> Result<Command, String> {
    let mut buffer = [0u16; 32768];
    let len = unsafe { GetSystemDirectoryW(buffer.as_mut_ptr(), buffer.len() as u32) } as usize;
    if len == 0 || len >= buffer.len() { return Err("Windows system directory unavailable".into()); }
    let dir = PathBuf::from(std::ffi::OsString::from_wide(&buffer[..len]));
    let mut cmd = Command::new(dir.join("curl.exe"));
    cmd.creation_flags(0x08000000).args(["--disable", "--fail", "--silent", "--show-error", "--location",
        "--proto", "=https", "--proto-redir", "=https", "--connect-timeout", "15",
        "--user-agent", concat!("NSVault-Windows/", env!("CARGO_PKG_VERSION"))]);
    Ok(cmd)
}

fn find_latest() -> Result<Option<Release>, String> {
    let mut latest: Option<Release> = None;
    for page in 1.. {
        let output = curl()?.args(["--max-time","30","--header","Accept: application/vnd.github+json"])
            .arg(format!("https://api.github.com/repos/{REPO}/releases?per_page=100&page={page}"))
            .output().map_err(|e| e.to_string())?;
        if !output.status.success() { return Err("Release check failed".into()); }
        let items: Vec<Value> = serde_json::from_slice(&output.stdout).map_err(|e| e.to_string())?;
        if let Some(found) = latest_in(&items) {
            if latest.as_ref().is_none_or(|old| old.version < found.version) { latest = Some(found); }
        }
        if items.len() < 100 { break; }
    }
    Ok(latest)
}

#[tauri::command]
pub async fn check_update(app: tauri::AppHandle, state: tauri::State<'_, UpdateState>) -> Result<Value, String> {
    let installed = app.package_info().version.clone();
    let cache = app.path().app_cache_dir().map_err(|e| e.to_string())?;
    let current = installed.clone();
    let latest = tauri::async_runtime::spawn_blocking(move || {
        clean_installed(&cache, &current);
        find_latest()
    }).await.map_err(|e| e.to_string())??;
    let response = match &latest {
        None => json!({"state":"unpublished"}),
        Some(r) if r.version <= installed => json!({"state":"current"}),
        Some(r) => json!({"state":"available", "version":r.version.to_string()}),
    };
    *state.0.lock().map_err(|e| e.to_string())? = latest.filter(|r| r.version > installed);
    Ok(response)
}

fn launch_installer(release: &Release, cache: PathBuf) -> Result<(), String> {
    let installer = stage_installer(release, &cache, |partial| {
        let status = curl()?.args(["--max-time", "900", "--max-filesize"])
            .arg(release.size.to_string()).arg("--output").arg(partial)
            .arg(&release.url).status().map_err(|e| e.to_string())?;
        if status.success() { Ok(()) } else { Err("Download failed".to_owned()) }
    })?;
    Command::new(installer).args(["/P", "/UPDATE", "/R"]).spawn().map_err(|e| e.to_string())?;
    Ok(())
}

#[tauri::command]
pub async fn install_update(app: tauri::AppHandle, state: tauri::State<'_, UpdateState>, version: String) -> Result<(), String> {
    let cache = app.path().app_cache_dir().map_err(|e| e.to_string())?;
    let candidate = {
        let mut saved = state.0.lock().map_err(|e| e.to_string())?;
        if saved.as_ref().is_none_or(|r| r.version.to_string() != version) { return Err("Check for updates again".into()); }
        saved.take().unwrap()
    };
    let retry = candidate.clone();
    let result = tauri::async_runtime::spawn_blocking(move || launch_installer(&candidate, cache))
        .await.map_err(|e| e.to_string())?;
    if result.is_ok() { app.exit(0); } else { *state.0.lock().map_err(|e| e.to_string())? = Some(retry); }
    result
}
