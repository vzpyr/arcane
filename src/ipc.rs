use std::io::{BufRead, BufReader, Write};
use std::os::unix::fs::PermissionsExt;
use std::os::unix::io::AsRawFd;
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::PathBuf;
use std::time::Duration;

use serde::{Deserialize, Serialize};

use crate::env::get_xdg_runtime_dir;

#[derive(Debug, Serialize, Deserialize)]
pub struct IpcRequest {
    pub version: u32,
    pub action: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub message: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub payload: Option<String>,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct IpcResponse {
    pub version: u32,
    pub ok: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub error: Option<String>,
}

pub fn get_runtime_dir() -> Result<PathBuf, String> {
    let xdg_dir = get_xdg_runtime_dir().ok_or_else(|| "XDG_RUNTIME_DIR is not set".to_string())?;
    let path = PathBuf::from(xdg_dir).join("arcane");

    if !path.exists() {
        std::fs::create_dir_all(&path).map_err(|e| {
            format!(
                "Failed to create runtime directory {}: {}",
                path.display(),
                e
            )
        })?;
    }
    std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o700))
        .map_err(|e| format!("Failed to set permissions on {}: {}", path.display(), e))?;

    Ok(path)
}

pub fn lock_path(display: &str) -> Result<PathBuf, String> {
    let runtime_dir = get_runtime_dir()?;
    Ok(runtime_dir.join(format!("{}.lock", display)))
}

pub fn socket_path(display: &str) -> Result<PathBuf, String> {
    let runtime_dir = get_runtime_dir()?;
    Ok(runtime_dir.join(format!("{}.sock", display)))
}

pub fn resolve_display(requested: Option<&str>) -> String {
    if let Some(d) = requested {
        return d.to_string();
    }
    if let Some(d) = crate::env::get_wayland_display() {
        return d;
    }
    if let Ok(dir) = get_runtime_dir()
        && let Ok(entries) = std::fs::read_dir(&dir)
    {
        let mut socks = Vec::new();
        for entry in entries.flatten() {
            let path = entry.path();
            if path.extension().and_then(|e| e.to_str()) == Some("sock")
                && let Some(stem) = path.file_stem().and_then(|s| s.to_str())
            {
                socks.push(stem.to_string());
            }
        }
        if socks.len() == 1 {
            return socks.remove(0);
        }
    }
    "wayland-0".to_string()
}

pub struct InstanceLock {
    _file: std::fs::File,
    pub display: String,
}

impl InstanceLock {
    pub fn acquire(display: &str) -> Result<Self, String> {
        let lock_file = lock_path(display)?;

        use std::os::unix::fs::OpenOptionsExt;
        let file = std::fs::OpenOptions::new()
            .read(true)
            .write(true)
            .create(true)
            .truncate(false)
            .mode(0o600)
            .open(&lock_file)
            .map_err(|e| format!("Failed to open lock file {}: {}", lock_file.display(), e))?;

        let fd = file.as_raw_fd();
        let ret = unsafe { libc::flock(fd, libc::LOCK_EX | libc::LOCK_NB) };
        if ret != 0 {
            let err = std::io::Error::last_os_error();
            if err.raw_os_error() == Some(libc::EWOULDBLOCK)
                || err.raw_os_error() == Some(libc::EAGAIN)
            {
                return Err(format!(
                    "Another Arcane instance is already running on Wayland display '{}'",
                    display
                ));
            }
            return Err(format!(
                "Failed to acquire flock on {}: {}",
                lock_file.display(),
                err
            ));
        }

        Ok(Self {
            _file: file,
            display: display.to_string(),
        })
    }
}

impl Drop for InstanceLock {
    fn drop(&mut self) {
        if let Ok(p) = lock_path(&self.display) {
            let _ = std::fs::remove_file(p);
        }
    }
}

pub struct InstanceSocket {
    pub listener: UnixListener,
    pub path: PathBuf,
}

impl InstanceSocket {
    pub fn bind(display: &str) -> Result<Self, String> {
        let sock_path = socket_path(display)?;

        if sock_path.exists() {
            crate::logging::warn(
                "Removing stale socket file",
                Some("ipc"),
                Some(&sock_path.display().to_string()),
            );
            let _ = std::fs::remove_file(&sock_path);
        }

        let listener = UnixListener::bind(&sock_path)
            .map_err(|e| format!("Failed to bind IPC socket {}: {}", sock_path.display(), e))?;

        std::fs::set_permissions(&sock_path, std::fs::Permissions::from_mode(0o600)).map_err(
            |e| {
                format!(
                    "Failed to set permissions on {}: {}",
                    sock_path.display(),
                    e
                )
            },
        )?;

        listener
            .set_nonblocking(true)
            .map_err(|e| format!("Failed to set non-blocking on IPC socket: {}", e))?;

        Ok(Self {
            listener,
            path: sock_path,
        })
    }
}

impl Drop for InstanceSocket {
    fn drop(&mut self) {
        let _ = std::fs::remove_file(&self.path);
    }
}

pub fn verify_peer_uid(stream: &UnixStream) -> bool {
    let fd = stream.as_raw_fd();
    let mut ucred = std::mem::MaybeUninit::<libc::ucred>::uninit();
    let mut len = std::mem::size_of::<libc::ucred>() as libc::socklen_t;

    let ret = unsafe {
        libc::getsockopt(
            fd,
            libc::SOL_SOCKET,
            libc::SO_PEERCRED,
            ucred.as_mut_ptr() as *mut libc::c_void,
            &mut len,
        )
    };

    if ret != 0 {
        return false;
    }

    let cred = unsafe { ucred.assume_init() };
    let current_uid = unsafe { libc::getuid() };
    cred.uid == current_uid
}

pub fn send_ipc_payload(
    display: &str,
    request: &IpcRequest,
    timeout: Duration,
) -> Result<IpcResponse, String> {
    let sock_path = socket_path(display)?;

    if !sock_path.exists() {
        return Err(format!(
            "No running instance found for Wayland display '{}'",
            display
        ));
    }

    let mut stream = UnixStream::connect(&sock_path).map_err(|e| {
        format!(
            "Failed to connect to Arcane instance on display '{}': {}",
            display, e
        )
    })?;

    stream.set_nonblocking(false).ok();
    stream.set_read_timeout(Some(timeout)).ok();
    stream.set_write_timeout(Some(timeout)).ok();

    let mut json = serde_json::to_string(request)
        .map_err(|e| format!("Failed to serialize IPC request: {}", e))?;
    json.push('\n');

    stream
        .write_all(json.as_bytes())
        .map_err(|e| format!("Failed to write to IPC socket: {}", e))?;
    stream
        .flush()
        .map_err(|e| format!("Failed to flush IPC socket: {}", e))?;

    let mut reader = BufReader::new(stream);
    let mut line = String::new();
    reader
        .read_line(&mut line)
        .map_err(|e| format!("Failed to read response from IPC socket: {}", e))?;

    if line.trim().is_empty() {
        return Err("Empty response received from Arcane instance".to_string());
    }

    let response: IpcResponse = serde_json::from_str(&line)
        .map_err(|e| format!("Invalid JSON response from Arcane instance: {}", e))?;

    Ok(response)
}

pub fn send_ipc_request(
    display: &str,
    action: &str,
    timeout: Duration,
) -> Result<IpcResponse, String> {
    let request = IpcRequest {
        version: 1,
        action: action.to_string(),
        message: None,
        payload: None,
    };
    send_ipc_payload(display, &request, timeout)
}

use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};

pub static RELOAD_BUSY: AtomicBool = AtomicBool::new(false);
pub static LAST_RELOAD_TIME_SECS: AtomicU64 = AtomicU64::new(0);

pub fn mark_reload_finished() {
    RELOAD_BUSY.store(false, Ordering::SeqCst);
    let now_secs = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0);
    LAST_RELOAD_TIME_SECS.store(now_secs, Ordering::SeqCst);
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum IpcActionOutcome {
    Handled,
    Done,
}

pub fn send_ipc_response(stream: &mut UnixStream, response: &IpcResponse) {
    if let Ok(mut resp_json) = serde_json::to_string(response) {
        resp_json.push('\n');
        let _ = stream.write_all(resp_json.as_bytes());
        let _ = stream.flush();
    }
}

pub fn handle_client_connection<F>(mut stream: UnixStream, mut on_action: F)
where
    F: FnMut(&IpcRequest, &mut UnixStream) -> (IpcActionOutcome, Result<(), String>),
{
    stream.set_nonblocking(false).ok();
    if !verify_peer_uid(&stream) {
        crate::logging::warn(
            "Rejected IPC connection with non-matching UID",
            Some("ipc"),
            None,
        );
        return;
    }

    let mut reader = BufReader::new(&stream);
    let mut line = String::new();
    if reader.read_line(&mut line).is_err() || line.trim().is_empty() {
        return;
    }

    let parsed: Result<IpcRequest, _> = serde_json::from_str(&line);
    match parsed {
        Ok(req) if req.version == 1 => {
            crate::logging::debug(
                "IPC request received",
                Some("ipc"),
                Some(&format!("action: {}", req.action)),
            );
            match req.action.as_str() {
                "ping" => {
                    let resp = IpcResponse {
                        version: 1,
                        ok: true,
                        error: None,
                    };
                    send_ipc_response(&mut stream, &resp);
                }
                "stop" => {
                    let (outcome, res) = on_action(&req, &mut stream);
                    if outcome == IpcActionOutcome::Done {
                        let resp = match res {
                            Ok(()) => IpcResponse {
                                version: 1,
                                ok: true,
                                error: None,
                            },
                            Err(e) => IpcResponse {
                                version: 1,
                                ok: false,
                                error: Some(e),
                            },
                        };
                        send_ipc_response(&mut stream, &resp);
                    }
                }
                "reload" => {
                    if RELOAD_BUSY
                        .compare_exchange(false, true, Ordering::SeqCst, Ordering::SeqCst)
                        .is_err()
                    {
                        let resp = IpcResponse {
                            version: 1,
                            ok: false,
                            error: Some("Reload already in progress (busy)".to_string()),
                        };
                        send_ipc_response(&mut stream, &resp);
                    } else {
                        let (outcome, res) = on_action(&req, &mut stream);
                        if outcome == IpcActionOutcome::Done {
                            mark_reload_finished();
                            let resp = match res {
                                Ok(()) => IpcResponse {
                                    version: 1,
                                    ok: true,
                                    error: None,
                                },
                                Err(e) => IpcResponse {
                                    version: 1,
                                    ok: false,
                                    error: Some(e),
                                },
                            };
                            send_ipc_response(&mut stream, &resp);
                        }
                    }
                }
                "send" => {
                    let (outcome, res) = on_action(&req, &mut stream);
                    if outcome == IpcActionOutcome::Done {
                        let resp = match res {
                            Ok(()) => IpcResponse {
                                version: 1,
                                ok: true,
                                error: None,
                            },
                            Err(e) => IpcResponse {
                                version: 1,
                                ok: false,
                                error: Some(e),
                            },
                        };
                        send_ipc_response(&mut stream, &resp);
                    }
                }
                other => {
                    let resp = IpcResponse {
                        version: 1,
                        ok: false,
                        error: Some(format!("Unknown action '{}'", other)),
                    };
                    send_ipc_response(&mut stream, &resp);
                }
            }
        }
        Ok(req) => {
            let resp = IpcResponse {
                version: 1,
                ok: false,
                error: Some(format!("Unsupported protocol version {}", req.version)),
            };
            send_ipc_response(&mut stream, &resp);
        }
        Err(e) => {
            let resp = IpcResponse {
                version: 1,
                ok: false,
                error: Some(format!("Invalid JSON request: {}", e)),
            };
            send_ipc_response(&mut stream, &resp);
        }
    }
}

pub fn client_send(display: &str, message: &str, payload: Option<&str>) -> Result<(), String> {
    crate::logging::info(
        "Send requested",
        Some("ipc"),
        Some(&format!(
            "message: {}{}",
            message,
            payload
                .map(|p| format!(", payload: {}", p))
                .unwrap_or_default()
        )),
    );
    let request = IpcRequest {
        version: 1,
        action: "send".to_string(),
        message: Some(message.to_string()),
        payload: payload.map(|s| s.to_string()),
    };
    let resp = send_ipc_payload(display, &request, Duration::from_secs(5))?;
    if resp.ok {
        crate::logging::info("Message sent", Some("ipc"), Some(message));
        Ok(())
    } else {
        let err = resp.error.unwrap_or_else(|| "unknown error".to_string());
        Err(format!("Send failed: {}", err))
    }
}

pub fn client_reload(display: &str) -> Result<(), String> {
    crate::logging::info("Reload requested", Some("instance"), None);
    let resp = send_ipc_request(display, "reload", Duration::from_secs(30))?;
    if resp.ok {
        crate::logging::info("Reload finished", Some("instance"), None);
        Ok(())
    } else {
        let err = resp.error.unwrap_or_else(|| "unknown error".to_string());
        Err(format!("Reload failed: {}", err))
    }
}

pub fn client_stop(display: &str) -> Result<(), String> {
    crate::logging::info("Stop requested", Some("instance"), None);
    let resp = send_ipc_request(display, "stop", Duration::from_secs(10))?;
    if !resp.ok {
        let err = resp.error.unwrap_or_else(|| "unknown error".to_string());
        return Err(format!("Stop failed: {}", err));
    }

    let start = std::time::Instant::now();
    let timeout = Duration::from_secs(10);
    while start.elapsed() < timeout {
        if let Ok(lock) = InstanceLock::acquire(display) {
            drop(lock);
            crate::logging::info("Instance stopped", Some("instance"), None);
            return Ok(());
        }
        std::thread::sleep(Duration::from_millis(50));
    }

    Err(format!(
        "Timed out waiting for instance to exit on Wayland display '{}'",
        display
    ))
}
