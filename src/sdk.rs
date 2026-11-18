//! Flutter SDK resolution and verification module.
//!
//! Governing rule: Finds 'flutter' by scanning entries of PATH only.
//! Verifies the SDK's engine revision against the pinned engine revision.

use std::fs;
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};

use crate::env::{get_path, PINNED_ENGINE_REVISION};

#[derive(Debug, Clone)]
pub struct SdkInfo {
    pub flutter_bin: PathBuf,
    pub sdk_root: PathBuf,
    pub engine_revision: String,
}

/// Resolves the 'flutter' binary by scanning PATH entries only.
pub fn find_flutter_binary() -> Result<PathBuf, String> {
    let path_val = get_path().ok_or_else(|| "PATH environment variable is not set".to_string())?;

    for entry in path_val.split(':') {
        if entry.is_empty() {
            continue;
        }
        let candidate = Path::new(entry).join("flutter");
        if let Ok(metadata) = fs::metadata(&candidate) {
            if metadata.is_file() && (metadata.permissions().mode() & 0o111 != 0) {
                return Ok(candidate);
            }
        }
    }

    Err("Could not find 'flutter' executable in PATH".to_string())
}

/// Derives the SDK root directory from the resolved flutter binary path.
pub fn derive_sdk_root(flutter_bin: &Path) -> Result<PathBuf, String> {
    // Canonicalize to resolve symlinks
    let canonical = fs::canonicalize(flutter_bin)
        .map_err(|e| format!("Failed to canonicalize flutter binary path: {}", e))?;

    let bin_dir = canonical.parent().ok_or_else(|| {
        format!("Invalid flutter binary path (no parent directory): {}", canonical.display())
    })?;

    let sdk_root = bin_dir.parent().ok_or_else(|| {
        format!("Invalid flutter binary path (no SDK root directory): {}", canonical.display())
    })?;

    Ok(sdk_root.to_path_buf())
}

/// Reads the SDK's engine revision using bin/internal/engine.version first,
/// falling back to `flutter --version --machine`.
pub fn get_sdk_engine_revision(flutter_bin: &Path, sdk_root: &Path) -> Result<String, String> {
    let engine_version_file = sdk_root.join("bin/internal/engine.version");
    if engine_version_file.is_file() {
        if let Ok(content) = fs::read_to_string(&engine_version_file) {
            let rev = content.trim().to_string();
            if !rev.is_empty() {
                return Ok(rev);
            }
        }
    }

    // Fall back to machine-readable flutter version output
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

    let json_val: serde_json::Value = serde_json::from_slice(&output.stdout)
        .map_err(|e| format!("Failed to parse 'flutter --version --machine' JSON output: {}", e))?;

    let rev = json_val
        .get("engineRevision")
        .and_then(|v| v.as_str())
        .ok_or_else(|| "engineRevision field missing in 'flutter --version --machine' output".to_string())?;

    Ok(rev.trim().to_string())
}

/// Resolves and validates the Flutter SDK, verifying that its engine revision
/// matches the pinned engine revision.
pub fn resolve_and_verify_sdk() -> Result<SdkInfo, String> {
    let flutter_bin = find_flutter_binary()?;
    let sdk_root = derive_sdk_root(&flutter_bin)?;
    let engine_revision = get_sdk_engine_revision(&flutter_bin, &sdk_root)?;

    if engine_revision != PINNED_ENGINE_REVISION {
        return Err(format!(
            "Flutter SDK engine revision mismatch: expected '{}', found '{}' at {}",
            PINNED_ENGINE_REVISION,
            engine_revision,
            sdk_root.display()
        ));
    }

    Ok(SdkInfo {
        flutter_bin,
        sdk_root,
        engine_revision,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_find_flutter_binary() {
        let res = find_flutter_binary();
        assert!(res.is_ok(), "flutter binary should be found in PATH: {:?}", res.err());
    }

    #[test]
    fn test_resolve_and_verify_sdk() {
        let res = resolve_and_verify_sdk();
        assert!(res.is_ok(), "SDK verification should succeed: {:?}", res.err());
        let info = res.unwrap();
        assert_eq!(info.engine_revision, PINNED_ENGINE_REVISION);
    }
}
