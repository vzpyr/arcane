//! AOT bundle manifest definition and verification.
//!
//! Every AOT bundle contains a `manifest.json` at its root:
//! `{"format": 1, "engine": "<pinned_revision>"}`
//! Unknown fields are strictly forbidden (`#[serde(deny_unknown_fields)]`).

use std::path::Path;
use serde::{Deserialize, Serialize};

use crate::env::PINNED_ENGINE_REVISION;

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
        Self::new(PINNED_ENGINE_REVISION)
    }

    /// Reads and validates a manifest from the given bundle directory.
    /// Fails if the file cannot be read, if deserialization fails (extra/missing fields),
    /// if format version != 1, or if the engine revision doesn't match the pinned engine.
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

        let manifest: Self = serde_json::from_slice(&bytes).map_err(|e| {
            format!("Failed to parse bundle manifest {}: {}", path.display(), e)
        })?;

        if manifest.format != MANIFEST_FORMAT_VERSION {
            return Err(format!(
                "Unsupported manifest format version {} (expected {}) in {}",
                manifest.format,
                MANIFEST_FORMAT_VERSION,
                path.display()
            ));
        }

        if manifest.engine != PINNED_ENGINE_REVISION {
            return Err(format!(
                "Engine revision mismatch in {}: bundle built for {}, host requires {}",
                path.display(),
                manifest.engine,
                PINNED_ENGINE_REVISION
            ));
        }

        Ok(manifest)
    }

    /// Writes the manifest to `<bundle_dir>/manifest.json`.
    pub fn write_to_dir(&self, bundle_dir: &Path) -> Result<(), String> {
        let path = bundle_dir.join(MANIFEST_FILENAME);
        let json = serde_json::to_string_pretty(self)
            .map_err(|e| format!("Failed to serialize manifest: {}", e))?;

        std::fs::write(&path, json)
            .map_err(|e| format!("Failed to write {}: {}", path.display(), e))?;

        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_manifest_roundtrip() {
        let temp = std::env::temp_dir().join("test_shellhost_manifest_roundtrip");
        std::fs::create_dir_all(&temp).unwrap();

        let manifest = BundleManifest::for_pinned_engine();
        manifest.write_to_dir(&temp).unwrap();

        let read = BundleManifest::read_and_validate(&temp).unwrap();
        assert_eq!(manifest, read);

        std::fs::remove_dir_all(&temp).ok();
    }

    #[test]
    fn test_manifest_reject_missing_field() {
        let temp = std::env::temp_dir().join("test_shellhost_manifest_missing");
        std::fs::create_dir_all(&temp).unwrap();

        // Missing engine
        std::fs::write(temp.join(MANIFEST_FILENAME), r#"{"format": 1}"#).unwrap();
        let res = BundleManifest::read_and_validate(&temp);
        assert!(res.is_err());
        assert!(res.unwrap_err().contains("missing field `engine`"));

        // Missing format
        std::fs::write(
            temp.join(MANIFEST_FILENAME),
            format!(r#"{{"engine": "{}"}}"#, PINNED_ENGINE_REVISION),
        )
        .unwrap();
        let res = BundleManifest::read_and_validate(&temp);
        assert!(res.is_err());
        assert!(res.unwrap_err().contains("missing field `format`"));

        std::fs::remove_dir_all(&temp).ok();
    }

    #[test]
    fn test_manifest_reject_extra_field() {
        let temp = std::env::temp_dir().join("test_shellhost_manifest_extra");
        std::fs::create_dir_all(&temp).unwrap();

        let json = format!(
            r#"{{"format": 1, "engine": "{}", "extra": "forbidden"}}"#,
            PINNED_ENGINE_REVISION
        );
        std::fs::write(temp.join(MANIFEST_FILENAME), json).unwrap();

        let res = BundleManifest::read_and_validate(&temp);
        assert!(res.is_err());
        assert!(res.unwrap_err().contains("unknown field `extra`"));

        std::fs::remove_dir_all(&temp).ok();
    }

    #[test]
    fn test_manifest_reject_wrong_format_version() {
        let temp = std::env::temp_dir().join("test_shellhost_manifest_wrong_format");
        std::fs::create_dir_all(&temp).unwrap();

        let json = format!(
            r#"{{"format": 2, "engine": "{}"}}"#,
            PINNED_ENGINE_REVISION
        );
        std::fs::write(temp.join(MANIFEST_FILENAME), json).unwrap();

        let res = BundleManifest::read_and_validate(&temp);
        assert!(res.is_err());
        assert!(res.unwrap_err().contains("Unsupported manifest format version 2"));

        std::fs::remove_dir_all(&temp).ok();
    }

    #[test]
    fn test_manifest_reject_mismatched_revision() {
        let temp = std::env::temp_dir().join("test_shellhost_manifest_wrong_rev");
        std::fs::create_dir_all(&temp).unwrap();

        let json = r#"{"format": 1, "engine": "wrong_revision_hash"}"#;
        std::fs::write(temp.join(MANIFEST_FILENAME), json).unwrap();

        let res = BundleManifest::read_and_validate(&temp);
        assert!(res.is_err());
        let err = res.unwrap_err();
        assert!(err.contains("Engine revision mismatch"));
        assert!(err.contains("wrong_revision_hash"));
        assert!(err.contains(PINNED_ENGINE_REVISION));

        std::fs::remove_dir_all(&temp).ok();
    }
}
