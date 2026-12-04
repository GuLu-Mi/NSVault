// A shell link can arrive before the WebView is ready or while a form is being edited.
use std::{ffi::c_void, ptr::null, sync::{Mutex, OnceLock}, thread, time::Duration};
use tauri::Manager;
use windows_sys::Win32::{
    Foundation::{CloseHandle, GetLastError, ERROR_ALREADY_EXISTS, HWND, LPARAM, LRESULT, WPARAM},
    System::{DataExchange::COPYDATASTRUCT, Threading::CreateMutexW},
    UI::{Shell::{DefSubclassProc, SetWindowSubclass}, WindowsAndMessaging::{
        FindWindowW, IsIconic, SendMessageTimeoutW, SetForegroundWindow, ShowWindow,
        SMTO_ABORTIFHUNG, SW_RESTORE, WM_COPYDATA,
    }},
};

static PENDING: Mutex<Option<String>> = Mutex::new(None);
static APP: OnceLock<tauri::AppHandle> = OnceLock::new();
const MESSAGE_TAG: usize = 0x4e53564c;
const MAX_BYTES: usize = 2048;

fn is_entry(text: &str) -> bool {
    text.len() <= MAX_BYTES && text.starts_with("nsvault://collection/add?")
}

#[tauri::command]
pub fn take_entry_link() -> Option<String> {
    PENDING.lock().ok()?.take()
}

unsafe extern "system" fn receive(window: HWND, message: u32, w: WPARAM, l: LPARAM, _id: usize, _data: usize) -> LRESULT {
    if message == WM_COPYDATA && l != 0 {
        // Windows copies WM_COPYDATA payloads into this process for the duration of SendMessage.
        let packet = &*(l as *const COPYDATASTRUCT);
        if packet.dwData == MESSAGE_TAG && !packet.lpData.is_null() && (1..=MAX_BYTES).contains(&(packet.cbData as usize)) {
            let bytes = std::slice::from_raw_parts(packet.lpData.cast::<u8>(), packet.cbData as usize);
            if let Ok(link) = std::str::from_utf8(bytes) {
                if is_entry(link) {
                    if let Ok(mut pending) = PENDING.lock() { *pending = Some(link.to_owned()); }
                    if let Some(window) = APP.get().and_then(|app| app.get_webview_window("main")) {
                        let _ = window.eval("window.dispatchEvent(new Event('nsvault-entry'))");
                    }
                    return 1;
                }
            }
        }
    }
    DefSubclassProc(window, message, w, l)
}

pub fn attach(app: &mut tauri::App) -> Result<(), Box<dyn std::error::Error>> {
    let window = app.get_webview_window("main").ok_or("Main window missing")?;
    APP.set(app.handle().clone()).ok();
    if unsafe { SetWindowSubclass(window.hwnd()?.0, Some(receive), MESSAGE_TAG, 0) } == 0 {
        return Err(std::io::Error::last_os_error().into());
    }
    Ok(())
}

pub fn should_launch() -> bool {
    let link = std::env::args_os().skip(1).filter_map(|s| s.into_string().ok()).find(|s| is_entry(s));
    let lock_name: Vec<u16> = "Local\\app.nsvault.preview.window".encode_utf16().chain(Some(0)).collect();
    let lock = unsafe { CreateMutexW(null(), 0, lock_name.as_ptr()) };
    if lock.is_null() || unsafe { GetLastError() } != ERROR_ALREADY_EXISTS {
        if let Ok(mut pending) = PENDING.lock() { *pending = link; }
        // The primary process owns the named handle until Windows closes it at exit.
        return true;
    }
    unsafe { CloseHandle(lock); }
    let class: Vec<u16> = "NSVaultMainWindow".encode_utf16().chain(Some(0)).collect();
    for _ in 0..80 {
        let window = unsafe { FindWindowW(class.as_ptr(), null()) };
        if !window.is_null() {
            let delivered = link.as_ref().is_none_or(|value| {
                let packet = COPYDATASTRUCT { dwData: MESSAGE_TAG, cbData: value.len() as u32, lpData: value.as_ptr() as *mut c_void };
                let mut result = 0;
                unsafe { SendMessageTimeoutW(window, WM_COPYDATA, 0, &packet as *const _ as isize, SMTO_ABORTIFHUNG, 200, &mut result); }
                result == 1
            });
            if delivered {
                unsafe {
                    if IsIconic(window) != 0 { ShowWindow(window, SW_RESTORE); }
                    SetForegroundWindow(window);
                }
                break;
            }
        }
        thread::sleep(Duration::from_millis(100));
    }
    false
}
