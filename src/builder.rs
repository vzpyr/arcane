//! Build module for compiling AOT bundles from Flutter projects.
//!
//! Output rule:
//! - Replaces only missing, empty, or valid shellhost bundle (`manifest.json` with `format == 1`).
//! - Builds into temporary sibling directory (`.tmp-<name>-<pid>`), writes `manifest.json` last.
//! - Atomic swap using `renameat2(..., RENAME_EXCHANGE)` or fallback rename-aside.
//! - Copies `icudtl.dat` into bundle so it is self-contained.

use std::ffi::CString;
use std::os::unix::ffi::OsStrExt;
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};

use crate::constants::FLUTTER_ASSEMBLE_BASE_ARGS;
use crate::manifest::BundleManifest;
use crate::validation::ValidatedBuildArgs;

pub struct BuildSummary {
    pub duration: Duration,
    pub path: PathBuf,
    pub is_replacement: bool,
}

pub struct TempDirGuard {
    path: PathBuf,
    active: bool,
}

impl TempDirGuard {
    pub fn new(path: PathBuf) -> Self {
        Self { path, active: true }
    }

    pub fn path(&self) -> &Path {
        &self.path
    }

    pub fn disarm(mut self) {
        self.active = false;
    }
}

impl Drop for TempDirGuard {
    fn drop(&mut self) {
        if self.active && self.path.exists() {
            let _ = std::fs::remove_dir_all(&self.path);
        }
    }
}

/// Atomically replaces destination with source.
/// If destination exists, attempts `renameat2(..., RENAME_EXCHANGE)` and removes the old bundle.
/// If `RENAME_EXCHANGE` is not supported, uses the rename-aside pattern.
/// If destination does not exist, uses standard `std::fs::rename`.
pub fn atomic_replace_dir(temp_dir: &Path, dest_dir: &Path) -> Result<(), String> {
    if !dest_dir.exists() {
        std::fs::rename(temp_dir, dest_dir).map_err(|e| {
            format!(
                "Failed to move {} to {}: {}",
                temp_dir.display(),
                dest_dir.display(),
                e
            )
        })?;
        return Ok(());
    }

    // Destination exists: try renameat2 with RENAME_EXCHANGE
    let temp_cstr = CString::new(temp_dir.as_os_str().as_bytes())
        .map_err(|e| format!("Invalid path {}: {}", temp_dir.display(), e))?;
    let dest_cstr = CString::new(dest_dir.as_os_str().as_bytes())
        .map_err(|e| format!("Invalid path {}: {}", dest_dir.display(), e))?;

    let ret = unsafe {
        libc::renameat2(
            libc::AT_FDCWD,
            temp_cstr.as_ptr(),
            libc::AT_FDCWD,
            dest_cstr.as_ptr(),
            libc::RENAME_EXCHANGE,
        )
    };

    if ret == 0 {
        // Atomic exchange succeeded! `temp_dir` now points to the old bundle.
        let _ = std::fs::remove_dir_all(temp_dir);
        Ok(())
    } else {
        // Fallback: rename-aside pattern
        let parent = dest_dir.parent().unwrap_or_else(|| Path::new("."));
        let file_name = dest_dir
            .file_name()
            .and_then(|n| n.to_str())
            .unwrap_or("bundle");
        let aside = parent.join(format!(".old-{}-{}", file_name, std::process::id()));

        // 1. Rename dest to aside
        std::fs::rename(dest_dir, &aside).map_err(|e| {
            format!(
                "Failed to rename aside {} to {}: {}",
                dest_dir.display(),
                aside.display(),
                e
            )
        })?;

        // 2. Rename temp to dest
        if let Err(e) = std::fs::rename(temp_dir, dest_dir) {
            // Restore aside
            let _ = std::fs::rename(&aside, dest_dir);
            return Err(format!(
                "Failed to move {} to {}: {}",
                temp_dir.display(),
                dest_dir.display(),
                e
            ));
        }

        // 3. Clean up aside
        let _ = std::fs::remove_dir_all(&aside);
        Ok(())
    }
}

pub fn execute_build(args: &ValidatedBuildArgs) -> Result<BuildSummary, String> {
    let output_dir = &args.output_dir;
    let is_replacement = output_dir.exists()
        && output_dir
            .read_dir()
            .map(|mut r| r.next().is_some())
            .unwrap_or(false);

    let parent = output_dir.parent().unwrap_or_else(|| Path::new("."));
    let file_name = output_dir
        .file_name()
        .and_then(|n| n.to_str())
        .unwrap_or("bundle");
    let temp_path = parent.join(format!(".tmp-{}-{}", file_name, std::process::id()));

    if temp_path.exists() {
        let _ = std::fs::remove_dir_all(&temp_path);
    }
    std::fs::create_dir_all(&temp_path).map_err(|e| {
        format!(
            "Failed to create temporary build directory {}: {}",
            temp_path.display(),
            e
        )
    })?;

    let temp_guard = TempDirGuard::new(temp_path);
    let start_time = Instant::now();

    crate::logging::info(
        "Building bundle",
        Some("project"),
        Some(&format!("output: {}", output_dir.display())),
    );

    // 1. Run `flutter assemble`
    let mut cmd = std::process::Command::new(&args.sdk_info.flutter_bin);
    for arg in FLUTTER_ASSEMBLE_BASE_ARGS {
        cmd.arg(arg);
    }
    cmd.arg("-o").arg(temp_guard.path());
    cmd.current_dir(&args.project_dir);

    crate::logging::run_subprocess(&mut cmd, "flutter assemble", "flutter")
        .map_err(|e| format!("Build failed: {}", e))?;

    // 2. Ensure app.so is present at root of bundle
    let libapp = temp_guard.path().join("lib/libapp.so");
    if libapp.exists() {
        let app_so = temp_guard.path().join("app.so");
        std::fs::copy(&libapp, &app_so)
            .map_err(|e| format!("Failed to copy libapp.so to app.so: {}", e))?;
    }

    // 3. Copy icudtl.dat into bundle
    let engine_dir = crate::env::verify_engine_artifacts()?;
    let icu_src = engine_dir.join("icudtl.dat");
    if icu_src.exists() {
        std::fs::copy(&icu_src, temp_guard.path().join("icudtl.dat"))
            .map_err(|e| format!("Failed to copy icudtl.dat into bundle: {}", e))?;
    }

    // 4. Write manifest.json LAST
    BundleManifest::for_pinned_engine().write_to_dir(temp_guard.path())?;

    // 5. Atomic swap into destination
    let temp_path = temp_guard.path().to_path_buf();
    temp_guard.disarm();

    atomic_replace_dir(&temp_path, output_dir)?;

    let duration = start_time.elapsed();
    let action_str = if is_replacement { "replaced" } else { "created" };
    crate::logging::info(
        "Build finished",
        Some("bundle"),
        Some(&format!(
            "duration: {:.2}s, path: {}, status: {}",
            duration.as_secs_f64(),
            output_dir.display(),
            action_str
        )),
    );

    Ok(BuildSummary {
        duration,
        path: output_dir.clone(),
        is_replacement,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_atomic_replace_dir_new_destination() {
        let temp_base = std::env::temp_dir().join("test_shellhost_atomic_new");
        std::fs::create_dir_all(&temp_base).unwrap();

        let src = temp_base.join("temp_src");
        std::fs::create_dir_all(&src).unwrap();
        std::fs::write(src.join("data.txt"), "hello").unwrap();

        let dest = temp_base.join("dest_new");
        assert!(!dest.exists());

        atomic_replace_dir(&src, &dest).unwrap();
        assert!(dest.exists());
        assert_eq!(
            std::fs::read_to_string(dest.join("data.txt")).unwrap(),
            "hello"
        );
        assert!(!src.exists());

        std::fs::remove_dir_all(&temp_base).ok();
    }

    #[test]
    fn test_atomic_replace_dir_existing_destination() {
        let temp_base = std::env::temp_dir().join("test_shellhost_atomic_replace");
        std::fs::create_dir_all(&temp_base).unwrap();

        let dest = temp_base.join("dest_existing");
        std::fs::create_dir_all(&dest).unwrap();
        std::fs::write(dest.join("data.txt"), "old").unwrap();

        let src = temp_base.join("temp_src");
        std::fs::create_dir_all(&src).unwrap();
        std::fs::write(src.join("data.txt"), "new").unwrap();

        atomic_replace_dir(&src, &dest).unwrap();
        assert!(dest.exists());
        assert_eq!(
            std::fs::read_to_string(dest.join("data.txt")).unwrap(),
            "new"
        );
        assert!(!src.exists());

        std::fs::remove_dir_all(&temp_base).ok();
    }

    #[test]
    fn test_temp_dir_guard_cleans_up_on_drop() {
        let temp_base = std::env::temp_dir().join("test_shellhost_guard");
        std::fs::create_dir_all(&temp_base).unwrap();

        let dir = temp_base.join("to_be_cleaned");
        std::fs::create_dir_all(&dir).unwrap();
        assert!(dir.exists());

        {
            let _guard = TempDirGuard::new(dir.clone());
        }
        assert!(!dir.exists());

        std::fs::remove_dir_all(&temp_base).ok();
    }
}
