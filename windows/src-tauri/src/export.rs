use std::ffi::OsString;
use std::fs::{self, OpenOptions};
use std::io::Write;
use std::os::windows::ffi::OsStringExt;
use std::path::PathBuf;
use std::time::{SystemTime, UNIX_EPOCH};
use windows_sys::Win32::UI::Controls::Dialogs::{
    CommDlgExtendedError, GetSaveFileNameW, OFN_EXPLORER, OFN_NOCHANGEDIR, OFN_OVERWRITEPROMPT,
    OFN_PATHMUSTEXIST, OPENFILENAMEW,
};

#[tauri::command]
pub fn save_json_export(
    window: tauri::WebviewWindow,
    kind: &str,
    data: String,
) -> Result<Option<String>, String> {
    let name = match kind {
        "backup" => "NSVault-collection.json",
        "diagnostics" => "NSVault-diagnostics.json",
        _ => return Err("invalid export type".into()),
    };
    let mut filename = vec![0u16; 32768];
    let name: Vec<u16> = name.encode_utf16().collect();
    filename[..name.len()].copy_from_slice(&name);
    let filter: Vec<u16> = "JSON (*.json)\0*.json\0\0".encode_utf16().collect();
    let extension: Vec<u16> = "json\0".encode_utf16().collect();
    let owner = window.hwnd().map_err(|error| error.to_string())?;
    let mut dialog = OPENFILENAMEW {
        lStructSize: std::mem::size_of::<OPENFILENAMEW>() as u32,
        hwndOwner: owner.0,
        lpstrFilter: filter.as_ptr(),
        nFilterIndex: 1,
        lpstrFile: filename.as_mut_ptr(),
        nMaxFile: filename.len() as u32,
        lpstrDefExt: extension.as_ptr(),
        Flags: OFN_EXPLORER | OFN_OVERWRITEPROMPT | OFN_PATHMUSTEXIST | OFN_NOCHANGEDIR,
        ..Default::default()
    };
    if unsafe { GetSaveFileNameW(&mut dialog) } == 0 {
        let code = unsafe { CommDlgExtendedError() };
        return if code == 0 { Ok(None) } else { Err(format!("save dialog error {code}")) };
    }

    let end = filename.iter().position(|&character| character == 0).ok_or("invalid path")?;
    let path = PathBuf::from(OsString::from_wide(&filename[..end]));
    let stamp = SystemTime::now().duration_since(UNIX_EPOCH).map_err(|error| error.to_string())?;
    let temporary = path.with_file_name(format!(".nsvault-{}-{}.tmp", std::process::id(), stamp.as_nanos()));
    let mut file = OpenOptions::new().write(true).create_new(true).open(&temporary)
        .map_err(|error| error.to_string())?;
    let written = file.write_all(data.as_bytes()).and_then(|()| file.sync_all());
    drop(file);
    if let Err(error) = written.and_then(|()| fs::rename(&temporary, &path)) {
        let _ = fs::remove_file(&temporary);
        return Err(error.to_string());
    }
    Ok(Some(path.to_string_lossy().into_owned()))
}
