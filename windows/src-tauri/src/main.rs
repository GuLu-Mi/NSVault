#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

#[cfg(windows)]
mod updates;
#[cfg(windows)]
mod sync_service;
#[cfg(windows)]
mod entry_link;
#[cfg(windows)]
mod export;
#[cfg(any(windows, test))]
mod update_release;

#[cfg(windows)]
use std::sync::atomic::{AtomicBool, Ordering};
#[cfg(windows)]
use tauri::Manager;

#[cfg(windows)]
#[derive(Default)]
struct AlbumWindowState(AtomicBool);

#[cfg(windows)]
#[tauri::command]
fn set_album_preview_open(open: bool, state: tauri::State<AlbumWindowState>) {
    state.0.store(open, Ordering::Relaxed);
}

fn main() {
    #[cfg(windows)]
    if !entry_link::should_launch() { return; }
    let builder = tauri::Builder::default();
    #[cfg(windows)]
    let builder = builder.manage(updates::UpdateState::default())
        .manage(sync_service::LocalSync::default())
        .manage(AlbumWindowState::default())
        .on_page_load(|webview, page| {
            if matches!(page.event(), tauri::webview::PageLoadEvent::Started) {
                webview.state::<AlbumWindowState>().0.store(false, Ordering::Relaxed);
            }
        })
        .on_window_event(|window, event| {
            if let tauri::WindowEvent::CloseRequested { api, .. } = event {
                if window.state::<AlbumWindowState>().0.load(Ordering::Relaxed) {
                    if let Some(view) = window.get_webview_window("main") {
                        if view.eval("window.vaultAlbumBack()").is_ok() {
                            api.prevent_close();
                        }
                    }
                }
            }
        })
        .setup(|app| {
            let window = app.get_webview_window("main").ok_or("Main window missing")?;
            window.with_webview(|webview| {
                // Apply to the whole window, including images, media and editable fields.
                let result = unsafe {
                    webview.controller().CoreWebView2()
                        .and_then(|view| view.Settings())
                        .and_then(|settings| settings.SetAreDefaultContextMenusEnabled(false))
                };
                if let Err(error) = result {
                    eprintln!("Could not disable WebView2 context menus: {error}");
                }
            })?;
            entry_link::attach(app)
        })
        .invoke_handler(tauri::generate_handler![set_album_preview_open, sync_service::local_sync, updates::check_update, updates::install_update, entry_link::take_entry_link, export::save_json_export])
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
