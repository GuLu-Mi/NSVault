use std::io::{BufRead, BufReader, Write};
use std::os::windows::process::CommandExt;
use std::process::{Child, ChildStdout, Command, Stdio};
use std::sync::Mutex;
use tauri::Manager;

struct Service { child: Child, output: BufReader<ChildStdout> }
impl Drop for Service {
    fn drop(&mut self) { let _ = self.child.kill(); let _ = self.child.wait(); }
}
#[derive(Default)]
pub struct LocalSync(Mutex<Option<Service>>);

#[tauri::command]
pub async fn local_sync(app: tauri::AppHandle, payload: String) -> Result<String,String> {
    tauri::async_runtime::spawn_blocking(move || {
        let state=app.state::<LocalSync>();
        let mut guard=state.0.lock().map_err(|_| "sync")?;
        if guard.is_none() {
            let exe=app.path().resource_dir().map_err(|_|"path")?.join("binaries/vault-sync.exe");
            let mut child=Command::new(exe).arg(app.path().app_local_data_dir().map_err(|_|"path")?.join("sync"))
                .arg(std::env::var("COMPUTERNAME").unwrap_or_else(|_|"Windows".into()))
                .creation_flags(0x08000000).stdin(Stdio::piped()).stdout(Stdio::piped()).spawn().map_err(|_|"start")?;
            let output=BufReader::new(child.stdout.take().ok_or("pipe")?);
            *guard=Some(Service{child,output});
        }
        let service=guard.as_mut().ok_or("sync")?;
        if payload.contains('\n') || payload.len()>24*1024*1024 { return Err("invalid".to_string()); }
        let mut line=String::new();
        let result=(|| -> std::io::Result<usize> {
            let input=service.child.stdin.as_mut().unwrap();
            writeln!(input,"{}",payload)?;input.flush()?;service.output.read_line(&mut line)
        })();
        match result {Ok(n) if n>0=>Ok(line),_=>{*guard=None;Err("sync".to_string())}}
    }).await.map_err(|_|"sync".to_string())?
}
