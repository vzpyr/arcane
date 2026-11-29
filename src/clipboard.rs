use std::collections::HashMap;
use std::fs::File;
use std::io::{Read, Write};
use std::os::fd::{AsRawFd, FromRawFd, OwnedFd, RawFd};
use std::sync::{Arc, Mutex};

use wayland_client::protocol::wl_data_offer::WlDataOffer;
use wayland_client::protocol::wl_data_source::WlDataSource;
use wayland_protocols_wlr::data_control::v1::client::{
    zwlr_data_control_offer_v1::ZwlrDataControlOfferV1,
    zwlr_data_control_source_v1::ZwlrDataControlSourceV1,
};

pub type MimeData = Arc<Mutex<HashMap<String, Vec<u8>>>>;

#[derive(Debug, Default)]
pub struct DataSourceData {
    pub id: u64,
    pub mime_data: MimeData,
}

#[derive(Debug, Default)]
pub struct DataOfferData {
    pub id: Arc<Mutex<u64>>,
    pub mime_types: Arc<Mutex<Vec<String>>>,
}

#[derive(Debug, Default)]
pub struct DataDeviceData {
    pub id: u64,
}

pub struct DataSourceState {
    pub source: WlDataSource,
    pub mime_data: MimeData,
}

pub struct DataOfferState {
    pub offer: WlDataOffer,
    pub mime_types: Arc<Mutex<Vec<String>>>,
}

#[derive(Debug, Default)]
pub struct DataControlOfferData {
    pub id: Arc<Mutex<u64>>,
    pub mime_types: Arc<Mutex<Vec<String>>>,
}

#[derive(Debug, Default)]
pub struct DataControlSourceData {
    pub id: u64,
    pub mime_data: MimeData,
}

pub struct DataControlSourceState {
    pub source: ZwlrDataControlSourceV1,
    pub mime_data: MimeData,
}

pub struct DataControlOfferState {
    pub offer: ZwlrDataControlOfferV1,
    pub mime_types: Arc<Mutex<Vec<String>>>,
}

pub fn read_pipe_bytes(read_fd: RawFd) -> Option<Vec<u8>> {
    let mut pfd = libc::pollfd {
        fd: read_fd,
        events: libc::POLLIN,
        revents: 0,
    };
    let ret = unsafe { libc::poll(&mut pfd, 1, 150) };
    if ret <= 0 {
        unsafe { libc::close(read_fd) };
        return None;
    }
    let mut file = unsafe { File::from_raw_fd(read_fd) };
    let mut buf = Vec::new();
    let _ = file.read_to_end(&mut buf);
    Some(buf)
}

pub fn read_pipe_string(read_fd: RawFd) -> Option<String> {
    let bytes = read_pipe_bytes(read_fd)?;
    String::from_utf8(bytes).ok()
}

pub fn create_pipe() -> Option<(RawFd, RawFd)> {
    let mut fds = [0; 2];
    let res = unsafe { libc::pipe2(fds.as_mut_ptr(), libc::O_CLOEXEC) };
    if res == 0 {
        Some((fds[0], fds[1]))
    } else {
        None
    }
}

pub fn write_owned_fd(fd: OwnedFd, bytes: &[u8]) {
    let raw = fd.as_raw_fd();
    unsafe {
        let flags = libc::fcntl(raw, libc::F_GETFL);
        if flags >= 0 && (flags & libc::O_NONBLOCK) != 0 {
            libc::fcntl(raw, libc::F_SETFL, flags & !libc::O_NONBLOCK);
        }
    }
    let mut file = File::from(fd);
    let _ = file.write_all(bytes);
    let _ = file.flush();
}

pub fn write_mime_data(mime_data: &MimeData, mime: &str, fd: OwnedFd) {
    let bytes = mime_data
        .lock()
        .ok()
        .and_then(|data| data.get(mime).cloned())
        .unwrap_or_default();
    if bytes.len() <= 65_536 {
        write_owned_fd(fd, &bytes);
        return;
    }
    std::thread::spawn(move || {
        write_owned_fd(fd, &bytes);
    });
}

pub fn text_mime_types() -> [&'static str; 4] {
    [
        "text/plain;charset=utf-8",
        "text/plain",
        "UTF8_STRING",
        "STRING",
    ]
}

pub fn pick_text_mime(mimes: &[String]) -> Option<&str> {
    for candidate in text_mime_types() {
        if mimes.iter().any(|mime| mime == candidate) {
            return Some(candidate);
        }
    }
    mimes
        .iter()
        .find(|mime| mime.starts_with("text/"))
        .map(|mime| mime.as_str())
}
