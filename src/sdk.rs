use std::fs;
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};

use crate::env::get_path;

#[derive(Debug, Clone)]
pub struct SdkInfo {
    pub flutter_bin: PathBuf,
    pub sdk_root: PathBuf,
    pub engine_revision: String,
}

pub fn find_flutter_binary() -> Result<PathBuf, String> {
    let path_val = get_path().ok_or_else(|| "PATH environment variable is not set".to_string())?;

    for entry in path_val.split(':') {
        if entry.is_empty() {
            continue;
        }
        let candidate = Path::new(entry).join("flutter");
        if let Ok(metadata) = fs::metadata(&candidate)
            && metadata.is_file()
            && (metadata.permissions().mode() & 0o111 != 0)
        {
            return Ok(candidate);
        }
    }

    Err("Could not find 'flutter' executable in PATH".to_string())
}

pub fn derive_sdk_root(flutter_bin: &Path) -> Result<PathBuf, String> {
    let canonical = fs::canonicalize(flutter_bin)
        .map_err(|e| format!("Failed to canonicalize flutter binary path: {}", e))?;

    let bin_dir = canonical.parent().ok_or_else(|| {
        format!(
            "Invalid flutter binary path (no parent directory): {}",
            canonical.display()
        )
    })?;

    let sdk_root = bin_dir.parent().ok_or_else(|| {
        format!(
            "Invalid flutter binary path (no SDK root directory): {}",
            canonical.display()
        )
    })?;

    Ok(sdk_root.to_path_buf())
}

pub fn get_sdk_engine_revision(flutter_bin: &Path, sdk_root: &Path) -> Result<String, String> {
    let engine_version_file = sdk_root.join("bin/internal/engine.version");
    if engine_version_file.is_file()
        && let Ok(content) = fs::read_to_string(&engine_version_file)
    {
        let rev = content.trim().to_string();
        if !rev.is_empty() {
            return Ok(rev);
        }
    }

    let output = std::process::Command::new(flutter_bin)
        .arg("--version")
        .arg("--machine")
        .output()
        .map_err(|e| format!("Failed to run 'flutter --version --machine': {}", e))?;

    if !output.status.success() {
        return Err(format!(
            "'flutter --version --machine' exited with status: {}",
            output.status
        ));
    }

    let json_val: serde_json::Value = serde_json::from_slice(&output.stdout).map_err(|e| {
        format!(
            "Failed to parse 'flutter --version --machine' JSON output: {}",
            e
        )
    })?;

    let rev = json_val
        .get("engineRevision")
        .and_then(|v| v.as_str())
        .ok_or_else(|| {
            "engineRevision field missing in 'flutter --version --machine' output".to_string()
        })?;

    Ok(rev.trim().to_string())
}

pub fn ensure_engine_for_revision(
    engine_revision: &str,
    sdk_root: &Path,
) -> Result<PathBuf, String> {
    let current_rev = crate::env::loaded_engine_revision();
    if current_rev == engine_revision {
        return crate::env::find_engine_dir();
    }

    let cache_dir = crate::env::cache_dir()
        .join("engines")
        .join(engine_revision);
    let engine_path = cache_dir.join("libflutter_engine.so");
    let icu_path = cache_dir.join("icudtl.dat");

    if engine_path.exists() && icu_path.exists() {
        return Ok(cache_dir);
    }

    std::fs::create_dir_all(&cache_dir).map_err(|e| {
        format!(
            "Failed to create engine cache directory {}: {}",
            cache_dir.display(),
            e
        )
    })?;

    crate::logging::info(
        "Fetching matching Flutter engine",
        Some("engine"),
        Some(&format!("revision: {}", engine_revision)),
    );

    let url = format!(
        "https://storage.googleapis.com/flutter_infra_release/flutter/{}/linux-x64/linux-x64-embedder.zip",
        engine_revision
    );
    let zip_dest = cache_dir.join("embedder.zip");
    let response = ureq::get(&url).call().map_err(|e| {
        format!(
            "Failed to download Flutter engine for revision {}: {}",
            engine_revision, e
        )
    })?;
    let mut reader = response.into_reader();
    let mut file = std::fs::File::create(&zip_dest)
        .map_err(|e| format!("Failed to create temporary archive: {}", e))?;
    std::io::copy(&mut reader, &mut file)
        .map_err(|e| format!("Failed to write downloaded engine: {}", e))?;

    let file = std::fs::File::open(&zip_dest)
        .map_err(|e| format!("Failed to open engine archive: {}", e))?;
    let mut archive =
        zip::ZipArchive::new(file).map_err(|e| format!("Failed to read engine archive: {}", e))?;
    archive
        .extract(&cache_dir)
        .map_err(|e| format!("Failed to extract engine archive: {}", e))?;
    let _ = std::fs::remove_file(&zip_dest);

    let sdk_icu = sdk_root.join("bin/cache/artifacts/engine/linux-x64/icudtl.dat");
    if sdk_icu.exists() {
        let _ = std::fs::copy(&sdk_icu, &icu_path);
    } else if let Ok(dir) = crate::env::find_engine_dir() {
        let _ = std::fs::copy(dir.join("icudtl.dat"), &icu_path);
    }

    let _ = std::fs::write(cache_dir.join("engine.version"), engine_revision);

    Ok(cache_dir)
}

pub fn resolve_and_verify_sdk() -> Result<SdkInfo, String> {
    let flutter_bin = find_flutter_binary()?;
    let sdk_root = derive_sdk_root(&flutter_bin)?;
    let engine_revision = get_sdk_engine_revision(&flutter_bin, &sdk_root)?;

    let loaded = crate::env::loaded_engine_revision();
    if engine_revision != loaded {
        let engine_dir = ensure_engine_for_revision(&engine_revision, &sdk_root)?;
        if std::env::var("ARCANE_ENGINE_REEXEC").is_err() {
            use std::os::unix::process::CommandExt;
            let exe =
                std::env::current_exe().map_err(|e| format!("Failed to get exe path: {}", e))?;
            let mut cmd = std::process::Command::new(exe);
            cmd.args(std::env::args_os().skip(1));
            let cur_ld = std::env::var("LD_LIBRARY_PATH").unwrap_or_default();
            let new_ld = if cur_ld.is_empty() {
                engine_dir.to_string_lossy().to_string()
            } else {
                format!("{}:{}", engine_dir.display(), cur_ld)
            };
            cmd.env("LD_LIBRARY_PATH", new_ld);
            cmd.env("ARCANE_ENGINE_REEXEC", "1");
            let err = cmd.exec();
            return Err(format!(
                "Failed to re-execute with matching engine: {}",
                err
            ));
        }
    }

    Ok(SdkInfo {
        flutter_bin,
        sdk_root,
        engine_revision,
    })
}
