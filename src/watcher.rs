//! Inotify-based recursive watcher for Flutter project files.
//!
//! Watches `lib/` (and subdirectories) and `pubspec.yaml` with debouncing.

use std::ffi::CString;
use std::os::unix::ffi::OsStrExt;
use std::os::unix::io::{AsRawFd, RawFd};
use std::path::Path;
use std::time::{Duration, Instant};

pub struct ProjectWatcher {
    inotify_fd: RawFd,
    watch_descriptors: Vec<i32>,
    pub last_event: Option<Instant>,
    pub debounce_duration: Duration,
}

impl ProjectWatcher {
    pub fn new(project_dir: &Path) -> Result<Self, String> {
        let inotify_fd = unsafe { libc::inotify_init1(libc::IN_NONBLOCK | libc::IN_CLOEXEC) };
        if inotify_fd < 0 {
            return Err(format!(
                "Failed to initialize inotify: {}",
                std::io::Error::last_os_error()
            ));
        }

        let mut watcher = Self {
            inotify_fd,
            watch_descriptors: Vec::new(),
            last_event: None,
            debounce_duration: Duration::from_millis(100),
        };

        // Watch lib/ and subdirectories
        let lib_dir = project_dir.join("lib");
        if lib_dir.exists() {
            watcher.add_watch_recursive(&lib_dir)?;
        }

        // Watch pubspec.yaml
        let pubspec = project_dir.join("pubspec.yaml");
        if pubspec.exists() {
            watcher.add_watch_file(&pubspec)?;
        }

        crate::logging::debug(
            "File watcher initialized",
            Some("watcher"),
            Some(&format!(
                "watching {} paths with 100ms debounce",
                watcher.watch_descriptors.len()
            )),
        );

        Ok(watcher)
    }

    fn add_watch_path(&mut self, path: &Path, mask: u32) -> Result<(), String> {
        let c_path = CString::new(path.as_os_str().as_bytes())
            .map_err(|e| format!("Invalid path for watch {}: {}", path.display(), e))?;

        let wd = unsafe { libc::inotify_add_watch(self.inotify_fd, c_path.as_ptr(), mask) };
        if wd < 0 {
            return Err(format!(
                "Failed to add watch for {}: {}",
                path.display(),
                std::io::Error::last_os_error()
            ));
        }
        self.watch_descriptors.push(wd);
        Ok(())
    }

    fn add_watch_file(&mut self, path: &Path) -> Result<(), String> {
        let mask = libc::IN_MODIFY | libc::IN_ATTRIB | libc::IN_CLOSE_WRITE;
        self.add_watch_path(path, mask)
    }

    fn add_watch_dir(&mut self, path: &Path) -> Result<(), String> {
        let mask = libc::IN_MODIFY
            | libc::IN_CREATE
            | libc::IN_DELETE
            | libc::IN_MOVED_TO
            | libc::IN_MOVED_FROM
            | libc::IN_CLOSE_WRITE;
        self.add_watch_path(path, mask)
    }

    fn add_watch_recursive(&mut self, dir: &Path) -> Result<(), String> {
        self.add_watch_dir(dir)?;
        if let Ok(entries) = std::fs::read_dir(dir) {
            for entry in entries.flatten() {
                let p = entry.path();
                if p.is_dir() {
                    let _ = self.add_watch_recursive(&p);
                }
            }
        }
        Ok(())
    }

    /// Drains inotify events and updates `last_event` timestamp if any event occurred.
    pub fn poll_events(&mut self) -> bool {
        let mut buf = [0u8; 4096];
        let mut had_events = false;

        loop {
            let ret = unsafe {
                libc::read(
                    self.inotify_fd,
                    buf.as_mut_ptr() as *mut libc::c_void,
                    buf.len(),
                )
            };
            if ret > 0 {
                had_events = true;
                self.last_event = Some(Instant::now());
            } else {
                break;
            }
        }

        had_events
    }

    /// Checks if a debounce period has elapsed since the last event.
    /// If so, resets `last_event` and returns true.
    pub fn check_debounced(&mut self) -> bool {
        if let Some(last) = self.last_event {
            if last.elapsed() >= self.debounce_duration {
                self.last_event = None;
                return true;
            }
        }
        false
    }
}

impl AsRawFd for ProjectWatcher {
    fn as_raw_fd(&self) -> RawFd {
        self.inotify_fd
    }
}

impl Drop for ProjectWatcher {
    fn drop(&mut self) {
        for wd in &self.watch_descriptors {
            unsafe { libc::inotify_rm_watch(self.inotify_fd, *wd) };
        }
        unsafe { libc::close(self.inotify_fd) };
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_watcher_lifecycle_and_debounce() {
        let temp = std::env::temp_dir().join("test_shellhost_watcher");
        std::fs::create_dir_all(&temp).unwrap();
        let lib_dir = temp.join("lib");
        std::fs::create_dir_all(&lib_dir).unwrap();
        let main_file = lib_dir.join("main.dart");
        std::fs::write(&main_file, "// initial").unwrap();
        let pubspec = temp.join("pubspec.yaml");
        std::fs::write(&pubspec, "name: test").unwrap();

        let mut watcher = ProjectWatcher::new(&temp).expect("watcher should init");

        // Initially no event
        assert!(!watcher.poll_events());
        assert!(!watcher.check_debounced());

        // Modify a watched file
        std::fs::write(&main_file, "// modified").unwrap();

        // Small sleep for inotify event to arrive
        std::thread::sleep(Duration::from_millis(20));

        assert!(watcher.poll_events());
        assert!(watcher.last_event.is_some());

        // Immediately checking debounced should be false (100ms hasn't passed)
        assert!(!watcher.check_debounced());

        // Sleep to exceed 100ms debounce
        std::thread::sleep(Duration::from_millis(110));

        assert!(watcher.check_debounced());
        // Second check should be false because it was consumed
        assert!(!watcher.check_debounced());

        drop(watcher);
        std::fs::remove_dir_all(&temp).ok();
    }
}
