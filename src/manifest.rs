use serde::{Deserialize, Serialize};
use std::path::Path;

use crate::env::pinned_engine_revision;

pub const MANIFEST_FILENAME: &str = "manifest.json";
pub const MANIFEST_FORMAT_VERSION: u32 = 1;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub struct BundleManifest {
    pub format: u32,
    pub engine: String,
}

impl BundleManifest {
    pub fn new(engine: impl Into<String>) -> Self {
        Self {
            format: MANIFEST_FORMAT_VERSION,
            engine: engine.into(),
        }
    }

    pub fn for_pinned_engine() -> Self {
        Self::new(pinned_engine_revision())
    }

    pub fn read_and_validate(bundle_dir: &Path) -> Result<Self, String> {
        let path = bundle_dir.join(MANIFEST_FILENAME);
        if !path.exists() {
            return Err(format!(
                "Manifest not found in bundle directory: {}",
                path.display()
            ));
        }

        let bytes = std::fs::read(&path)
            .map_err(|e| format!("Failed to read {}: {}", path.display(), e))?;

        let manifest: Self = serde_json::from_slice(&bytes)
            .map_err(|e| format!("Failed to parse bundle manifest {}: {}", path.display(), e))?;

        if manifest.format != MANIFEST_FORMAT_VERSION {
            return Err(format!(
                "Unsupported manifest format version {} (expected {}) in {}",
                manifest.format,
                MANIFEST_FORMAT_VERSION,
                path.display()
            ));
        }

        let loaded = crate::env::loaded_engine_revision();
        if manifest.engine != loaded {
            let cache_dir = crate::env::cache_dir()
                .join("engines")
                .join(&manifest.engine);
            let has_cached = cache_dir.join("libflutter_engine.so").exists()
                && cache_dir.join("icudtl.dat").exists();
            if has_cached && std::env::var("ARCANE_ENGINE_REEXEC").is_err() {
                use std::os::unix::process::CommandExt;
                if let Ok(exe) = std::env::current_exe() {
                    let mut cmd = std::process::Command::new(exe);
                    cmd.args(std::env::args_os().skip(1));
                    let cur_ld = std::env::var("LD_LIBRARY_PATH").unwrap_or_default();
                    let new_ld = if cur_ld.is_empty() {
                        cache_dir.to_string_lossy().to_string()
                    } else {
                        format!("{}:{}", cache_dir.display(), cur_ld)
                    };
                    cmd.env("LD_LIBRARY_PATH", new_ld);
                    cmd.env("ARCANE_ENGINE_REEXEC", "1");
                    let _ = cmd.exec();
                }
            }
            if manifest.engine != loaded {
                return Err(format!(
                    "Engine revision mismatch in {}: bundle built for {}, host requires {}",
                    path.display(),
                    manifest.engine,
                    loaded
                ));
            }
        }

        Ok(manifest)
    }

    pub fn write_to_dir(&self, bundle_dir: &Path) -> Result<(), String> {
        let path = bundle_dir.join(MANIFEST_FILENAME);
        let json = serde_json::to_string_pretty(self)
            .map_err(|e| format!("Failed to serialize manifest: {}", e))?;

        std::fs::write(&path, json)
            .map_err(|e| format!("Failed to write {}: {}", path.display(), e))?;

        Ok(())
    }
}
