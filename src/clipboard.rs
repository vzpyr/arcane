use std::fs::File;
use std::io::Read;
use std::os::fd::{FromRawFd, RawFd};
use std::sync::{Arc, Mutex};

#[derive(Debug, Default, Clone)]
pub struct DataControlOfferData {
    pub mime_types: Arc<Mutex<Vec<String>>>,
}

#[derive(Debug, Clone)]
pub struct DataControlSourceData {
    pub text: Arc<String>,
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
