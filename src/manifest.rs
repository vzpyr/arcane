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

        let pinned = pinned_engine_revision();
        if manifest.engine != pinned {
            return Err(format!(
                "Engine revision mismatch in {}: bundle built for {}, host requires {}",
                path.display(),
                manifest.engine,
                pinned
            ));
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
