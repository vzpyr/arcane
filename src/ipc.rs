//! IPC protocol and server/client implementation for shellhost.
//!
//! Protocol: Newline-delimited JSON with `version: 1`.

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
}

#[derive(Debug, Serialize, Deserialize)]
pub struct IpcResponse {
    pub version: u32,
    pub ok: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub error: Option<String>,
}

/// Returns the shellhost runtime directory ($XDG_RUNTIME_DIR/shellhost)
/// creating it with mode 0700 if it does not exist.
pub fn get_runtime_dir() -> Result<PathBuf, String> {
    let xdg_dir = get_xdg_runtime_dir()
        .ok_or_else(|| "XDG_RUNTIME_DIR is not set".to_string())?;
    let path = PathBuf::from(xdg_dir).join("shellhost");

    if !path.exists() {
        std::fs::create_dir_all(&path)
            .map_err(|e| format!("Failed to create runtime directory {}: {}", path.display(), e))?;
    }
    std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o700))
        .map_err(|e| format!("Failed to set permissions on {}: {}", path.display(), e))?;

    Ok(path)
}

/// Returns the lock file path for a given Wayland display.
pub fn lock_path(display: &str) -> Result<PathBuf, String> {
    let runtime_dir = get_runtime_dir()?;
    Ok(runtime_dir.join(format!("{}.lock", display)))
}

/// Returns the socket path for a given Wayland display.
pub fn socket_path(display: &str) -> Result<PathBuf, String> {
    let runtime_dir = get_runtime_dir()?;
    Ok(runtime_dir.join(format!("{}.sock", display)))
}

/// RAII lock for single instance mutual exclusion.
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
            if err.raw_os_error() == Some(libc::EWOULDBLOCK) || err.raw_os_error() == Some(libc::EAGAIN) {
                return Err(format!(
                    "Another shellhost instance is already running on Wayland display '{}'",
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

/// RAII wrapper for the IPC Unix domain socket.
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

        // Permissions 0600
        std::fs::set_permissions(&sock_path, std::fs::Permissions::from_mode(0o600))
            .map_err(|e| format!("Failed to set permissions on {}: {}", sock_path.display(), e))?;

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

/// Verifies that the client connection has the same UID as current process.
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

/// Sends an IPC request from a thin client and returns the response.
pub fn send_ipc_request(display: &str, action: &str, timeout: Duration) -> Result<IpcResponse, String> {
    let sock_path = socket_path(display)?;

    if !sock_path.exists() {
        return Err(format!(
            "No running instance found for Wayland display '{}'",
            display
        ));
    }

    let mut stream = UnixStream::connect(&sock_path)
        .map_err(|e| format!("Failed to connect to shellhost instance on display '{}': {}", display, e))?;

    stream.set_nonblocking(false).ok();
    stream.set_read_timeout(Some(timeout)).ok();
    stream.set_write_timeout(Some(timeout)).ok();

    let request = IpcRequest {
        version: 1,
        action: action.to_string(),
    };

    let mut json = serde_json::to_string(&request)
        .map_err(|e| format!("Failed to serialize IPC request: {}", e))?;
    json.push('\n');

    stream
        .write_all(json.as_bytes())
        .map_err(|e| format!("Failed to write to IPC socket: {}", e))?;
    stream.flush().map_err(|e| format!("Failed to flush IPC socket: {}", e))?;

    let mut reader = BufReader::new(stream);
    let mut line = String::new();
    reader
        .read_line(&mut line)
        .map_err(|e| format!("Failed to read response from IPC socket: {}", e))?;

    if line.trim().is_empty() {
        return Err("Empty response received from shellhost instance".to_string());
    }

    let response: IpcResponse = serde_json::from_str(&line)
        .map_err(|e| format!("Invalid JSON response from shellhost instance: {}", e))?;

    Ok(response)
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

/// Dispatches an incoming client connection on the server side.
pub fn handle_client_connection<F>(mut stream: UnixStream, mut on_action: F)
where
    F: FnMut(&str, &mut UnixStream) -> (IpcActionOutcome, Result<(), String>),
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
                    let (outcome, res) = on_action("stop", &mut stream);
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
                    if RELOAD_BUSY.compare_exchange(false, true, Ordering::SeqCst, Ordering::SeqCst).is_err() {
                        let resp = IpcResponse {
                            version: 1,
                            ok: false,
                            error: Some("Reload already in progress (busy)".to_string()),
                        };
                        send_ipc_response(&mut stream, &resp);
                    } else {
                        let (outcome, res) = on_action("reload", &mut stream);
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

/// Thin client handler for `shellhost reload`.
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

/// Thin client handler for `shellhost stop`.
pub fn client_stop(display: &str) -> Result<(), String> {
    crate::logging::info("Stop requested", Some("instance"), None);
    let resp = send_ipc_request(display, "stop", Duration::from_secs(10))?;
    if !resp.ok {
        let err = resp.error.unwrap_or_else(|| "unknown error".to_string());
        return Err(format!("Stop failed: {}", err));
    }

    // Wait with timeout for the instance to exit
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_calloop_signals_api() {
        use calloop::signals::{Signal, Signals};
        let signals = Signals::new(&[Signal::SIGINT, Signal::SIGTERM]).unwrap();
        let el = calloop::EventLoop::<bool>::try_new().unwrap();
        el.handle()
            .insert_source(signals, |event, _metadata, state| {
                let _sig = event.signal();
                *state = true;
            })
            .unwrap();

        use calloop::generic::Generic;
        use calloop::{Interest, Mode, PostAction};
        let (s1, _s2) = std::os::unix::net::UnixStream::pair().unwrap();
        let source = Generic::new(s1, Interest::READ, Mode::Level);
        el.handle()
            .insert_source(source, |_readiness, _stream, _state| {
                Ok(PostAction::Continue)
            })
            .unwrap();
    }

    #[test]
    fn test_ipc_request_response_serialization() {
        let req = IpcRequest {
            version: 1,
            action: "ping".to_string(),
        };
        let json = serde_json::to_string(&req).unwrap();
        assert_eq!(json, r#"{"version":1,"action":"ping"}"#);

        let resp = IpcResponse {
            version: 1,
            ok: true,
            error: None,
        };
        let resp_json = serde_json::to_string(&resp).unwrap();
        assert_eq!(resp_json, r#"{"version":1,"ok":true}"#);

        let resp_err = IpcResponse {
            version: 1,
            ok: false,
            error: Some("test error".to_string()),
        };
        let resp_err_json = serde_json::to_string(&resp_err).unwrap();
        assert_eq!(resp_err_json, r#"{"version":1,"ok":false,"error":"test error"}"#);
    }

    #[test]
    fn test_instance_lock_single_instance() {
        let display = "test-display-instance-lock";
        let lock1 = InstanceLock::acquire(display).expect("first lock should succeed");
        
        let lock2 = InstanceLock::acquire(display);
        assert!(lock2.is_err());
        let err = lock2.err().unwrap();
        assert!(err.contains("Another shellhost instance is already running"));

        drop(lock1);

        // After drop, lock should succeed again
        let lock3 = InstanceLock::acquire(display);
        assert!(lock3.is_ok());

        // Cleanup
        let p = lock_path(display).unwrap();
        std::fs::remove_file(p).ok();
    }

    #[test]
    fn test_stale_socket_recovery() {
        let display = "test-display-stale-sock";
        let p = socket_path(display).unwrap();
        std::fs::write(&p, "stale").unwrap();
        assert!(p.exists());

        // Binding should detect stale socket, remove it, and bind successfully
        let sock = InstanceSocket::bind(display).expect("socket bind should succeed");
        assert!(sock.path.exists());
        drop(sock);

        // Socket should be unlinked on drop
        assert!(!p.exists());
    }

    #[test]
    fn test_ipc_roundtrip_ping_and_stop() {
        let display = "test-display-ipc-roundtrip";
        let sock = InstanceSocket::bind(display).expect("socket bind");
        let listener = sock.listener.try_clone().unwrap();
        listener.set_nonblocking(false).unwrap();

        let handle = std::thread::spawn(move || {
            // 1. Ping
            let (stream, _) = listener.accept().unwrap();
            handle_client_connection(stream, |_action, _stream| (IpcActionOutcome::Done, Ok(())));

            // 2. Stop
            let (stream, _) = listener.accept().unwrap();
            let mut stopped = false;
            handle_client_connection(stream, |action, _stream| {
                if action == "stop" {
                    stopped = true;
                    (IpcActionOutcome::Done, Ok(()))
                } else {
                    (IpcActionOutcome::Done, Err("expected stop".to_string()))
                }
            });
            stopped
        });

        // Client 1: ping
        let resp = send_ipc_request(display, "ping", Duration::from_secs(1)).unwrap();
        assert!(resp.ok);

        // Client 2: stop
        let resp = send_ipc_request(display, "stop", Duration::from_secs(1)).unwrap();
        assert!(resp.ok);

        let stopped = handle.join().unwrap();
        assert!(stopped);
        drop(sock);
    }

    #[test]
    fn test_concurrent_reload_busy_rejection() {
        let display = "test-display-ipc-busy";
        let sock = InstanceSocket::bind(display).expect("socket bind");
        let listener = sock.listener.try_clone().unwrap();
        listener.set_nonblocking(false).unwrap();

        // Simulate busy reload
        RELOAD_BUSY.store(true, Ordering::SeqCst);

        let handle = std::thread::spawn(move || {
            let (stream, _) = listener.accept().unwrap();
            handle_client_connection(stream, |_action, _stream| (IpcActionOutcome::Done, Ok(())));
        });

        let resp = send_ipc_request(display, "reload", Duration::from_secs(1)).unwrap();
        assert!(!resp.ok);
        assert_eq!(resp.error.as_deref(), Some("Reload already in progress (busy)"));

        handle.join().unwrap();
        RELOAD_BUSY.store(false, Ordering::SeqCst);
        drop(sock);
    }

    #[test]
    fn test_client_stop_no_instance() {
        let display = "test-display-no-instance-stop";
        let res = client_stop(display);
        assert!(res.is_err());
        assert!(res.unwrap_err().contains("No running instance found"));
    }

    #[test]
    fn test_client_reload_no_instance() {
        let display = "test-display-no-instance-reload";
        let res = client_reload(display);
        assert!(res.is_err());
        assert!(res.unwrap_err().contains("No running instance found"));
    }
}
