use std::ffi::CString;
use std::os::unix::ffi::OsStrExt;
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};

use crate::constants::FLUTTER_ASSEMBLE_RELEASE_ARGS;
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
        let _ = std::fs::remove_dir_all(temp_dir);
        Ok(())
    } else {
        let parent = dest_dir.parent().unwrap_or_else(|| Path::new("."));
        let file_name = dest_dir
            .file_name()
            .and_then(|n| n.to_str())
            .unwrap_or("bundle");
        let aside = parent.join(format!(".old-{}-{}", file_name, std::process::id()));

        std::fs::rename(dest_dir, &aside).map_err(|e| {
            format!(
                "Failed to rename aside {} to {}: {}",
                dest_dir.display(),
                aside.display(),
                e
            )
        })?;

        if let Err(e) = std::fs::rename(temp_dir, dest_dir) {
            let _ = std::fs::rename(&aside, dest_dir);
            return Err(format!(
                "Failed to move {} to {}: {}",
                temp_dir.display(),
                dest_dir.display(),
                e
            ));
        }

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

    let engine_dir = crate::sdk::ensure_release_engine_for_revision(
        &args.sdk_info.engine_revision,
        Some(&args.sdk_info.sdk_root),
    )?;
    let _ = crate::flutter_sys::load_release(&engine_dir.join(crate::sdk::RELEASE_ENGINE_LIB));

    if !crate::env::is_aot_supported() {
        return Err(
            "AOT build requires an AOT-capable Flutter release engine; the release engine could not be loaded"
                .to_string(),
        );
    }

    let build_args = FLUTTER_ASSEMBLE_RELEASE_ARGS;

    let mut cmd = std::process::Command::new(&args.sdk_info.flutter_bin);
    for arg in build_args {
        cmd.arg(arg);
    }
    cmd.arg("-o").arg(temp_guard.path());
    cmd.current_dir(&args.project_dir);

    crate::logging::run_subprocess(&mut cmd, "flutter assemble", "flutter")
        .map_err(|e| format!("Build failed: {}", e))?;

    let libapp = temp_guard.path().join("lib/libapp.so");
    if libapp.exists() {
        let app_so = temp_guard.path().join("app.so");
        std::fs::copy(&libapp, &app_so)
            .map_err(|e| format!("Failed to copy libapp.so to app.so: {}", e))?;
    }

    let icu_src = engine_dir.join("icudtl.dat");
    if icu_src.exists() {
        std::fs::copy(&icu_src, temp_guard.path().join("icudtl.dat"))
            .map_err(|e| format!("Failed to copy icudtl.dat into bundle: {}", e))?;
    }

    BundleManifest::new(&args.sdk_info.engine_revision).write_to_dir(temp_guard.path())?;

    let temp_path = temp_guard.path().to_path_buf();
    temp_guard.disarm();

    atomic_replace_dir(&temp_path, output_dir)?;

    let duration = start_time.elapsed();
    let action_str = if is_replacement {
        "replaced"
    } else {
        "created"
    };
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
