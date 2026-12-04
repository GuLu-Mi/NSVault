#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

#[cfg(windows)]
mod updates;
#[cfg(windows)]
mod entry_link;
#[cfg(any(windows, test))]
mod update_release;

fn main() {
    #[cfg(windows)]
    if !entry_link::should_launch() { return; }
    let builder = tauri::Builder::default();
    #[cfg(windows)]
    let builder = builder.manage(updates::UpdateState::default())
        .setup(entry_link::attach)
        .invoke_handler(tauri::generate_handler![updates::check_update, updates::install_update, entry_link::take_entry_link])
        .plugin(tauri::plugin::Builder::<_, ()>::new("project-link")
        .on_navigation(|_, url| {
            if matches!(url.host_str(),Some("tauri.localhost" | "localhost" | "127.0.0.1")) || !matches!(url.scheme(), "https" | "http") {
                return true;
            }
            let source = matches!(url.host_str(),Some("docs.google.com" | "www.nintendo.co.jp" | "www.nintendo.com" | "www.layton.jp" | "www.spike-chunsoft.co.jp"));
            if url.scheme() != "https" || !(source || url.as_str() == "https://github.com/GuLu-Mi/NSVault") {
                return false;
            }
            use std::ptr::{null, null_mut};
            use windows_sys::Win32::UI::{Shell::ShellExecuteW, WindowsAndMessaging::SW_SHOWNORMAL};
            let address: Vec<u16> = url.as_str().encode_utf16().chain(Some(0)).collect();
            // Use the user's default HTTPS handler; keep the collection window in place.
            unsafe { ShellExecuteW(null_mut(), null(), address.as_ptr(), null(), null(), SW_SHOWNORMAL); }
            false
        })
        .build());
    builder
        .run(tauri::generate_context!())
        .expect("Could not start NS Vault");
}
