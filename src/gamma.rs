use std::collections::{HashMap, HashSet};
use std::ffi::CString;
use std::os::fd::RawFd;
use wayland_client::protocol::wl_output::WlOutput;
use wayland_protocols_wlr::gamma_control::v1::client::{
    zwlr_gamma_control_manager_v1::ZwlrGammaControlManagerV1,
    zwlr_gamma_control_v1::ZwlrGammaControlV1,
};

#[derive(Debug, Clone)]
pub struct GammaControlData {
    pub output_id: i64,
}

pub struct OutputGammaState {
    pub control: ZwlrGammaControlV1,
    pub ramp_size: u32,
    pub output: WlOutput,
}

impl Drop for OutputGammaState {
    fn drop(&mut self) {
        self.control.destroy();
    }
}

pub struct GammaManager {
    pub manager: Option<ZwlrGammaControlManagerV1>,
    pub controls: HashMap<i64, OutputGammaState>,
    pub pending: HashSet<i64>,
    pub pending_ramps: HashMap<i64, Vec<u8>>,
    pub size_waiters: HashMap<i64, Vec<usize>>,
    pub ramp_waiters: HashMap<i64, Vec<usize>>,
}

impl Default for GammaManager {
    fn default() -> Self {
        Self::new(None)
    }
}

impl GammaManager {
    pub fn new(manager: Option<ZwlrGammaControlManagerV1>) -> Self {
        Self {
            manager,
            controls: HashMap::new(),
            pending: HashSet::new(),
            pending_ramps: HashMap::new(),
            size_waiters: HashMap::new(),
            ramp_waiters: HashMap::new(),
        }
    }

    pub fn supported(&self) -> bool {
        self.manager.is_some()
    }
}

pub fn create_memfd(name: &str, size: usize) -> std::io::Result<RawFd> {
    let c_name =
        CString::new(name).map_err(|e| std::io::Error::new(std::io::ErrorKind::InvalidInput, e))?;
    let fd = unsafe { libc::memfd_create(c_name.as_ptr(), libc::MFD_CLOEXEC) };
    if fd < 0 {
        return Err(std::io::Error::last_os_error());
    }
    let res = unsafe { libc::ftruncate(fd, size as libc::off_t) };
    if res < 0 {
        unsafe { libc::close(fd) };
        return Err(std::io::Error::last_os_error());
    }
    Ok(fd)
}

pub fn write_gamma_memfd(bytes: &[u8]) -> std::io::Result<RawFd> {
    let fd = create_memfd("gamma_table", bytes.len())?;
    let mut total_written = 0;
    while total_written < bytes.len() {
        let written = unsafe {
            libc::write(
                fd,
                bytes[total_written..].as_ptr() as *const libc::c_void,
                bytes.len() - total_written,
            )
        };
        if written < 0 {
            let error = std::io::Error::last_os_error();
            if error.kind() == std::io::ErrorKind::Interrupted {
                continue;
            }
            unsafe { libc::close(fd) };
            return Err(error);
        }
        total_written += written as usize;
    }
    let seek_res = unsafe { libc::lseek(fd, 0, libc::SEEK_SET) };
    if seek_res < 0 {
        let error = std::io::Error::last_os_error();
        unsafe { libc::close(fd) };
        return Err(error);
    }
    Ok(fd)
}
