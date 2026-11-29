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

pub const RELEASE_ENGINE_LIB: &str = "libflutter_linux_gtk.so";

pub const EMBEDDER_ENGINE_LIB: &str = "libflutter_engine.so";

pub const JIT_ENGINE_LIB: &str = "libflutter_engine.so";

pub fn aot_engine_lib(dir: &Path) -> Option<&'static str> {
    if dir.join(EMBEDDER_ENGINE_LIB).is_file() {
        Some(EMBEDDER_ENGINE_LIB)
    } else if dir.join(RELEASE_ENGINE_LIB).is_file() {
        Some(RELEASE_ENGINE_LIB)
    } else {
        None
    }
}

pub fn load_aot_engine(dir: &Path) -> Result<(), String> {
    match aot_engine_lib(dir) {
        Some(EMBEDDER_ENGINE_LIB) => crate::flutter_sys::load(&dir.join(EMBEDDER_ENGINE_LIB)),
        _ => crate::flutter_sys::load_release(&dir.join(RELEASE_ENGINE_LIB)),
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum EngineKind {
    Jit,
    Aot,
}

impl EngineKind {
    pub fn label(self) -> &'static str {
        match self {
            EngineKind::Jit => "JIT",
            EngineKind::Aot => "AOT",
        }
    }
}

#[derive(Debug, Clone)]
pub struct CustomEngine {
    pub dir: PathBuf,
    pub revision: String,
}

pub fn ensure_release_engine_for_revision(
    engine_revision: &str,
    sdk_root: Option<&Path>,
) -> Result<PathBuf, String> {
    let cache_dir = crate::env::cache_dir()
        .join("engines")
        .join(format!("{}-release", engine_revision));
    let engine_path = cache_dir.join(RELEASE_ENGINE_LIB);
    let icu_path = cache_dir.join("icudtl.dat");

    if aot_engine_lib(&cache_dir).is_some() && icu_path.exists() {
        return Ok(cache_dir);
    }

    std::fs::create_dir_all(&cache_dir).map_err(|e| {
        format!(
            "Failed to create release engine cache directory {}: {}",
            cache_dir.display(),
            e
        )
    })?;

    if aot_engine_lib(&cache_dir).is_none() {
        let sdk_engine = sdk_root
            .filter(|root| {
                std::fs::read_to_string(root.join("bin/internal/engine.version"))
                    .map(|version| version.trim() == engine_revision)
                    .unwrap_or(false)
            })
            .map(|root| {
                root.join("bin/cache/artifacts/engine/linux-x64-release")
                    .join(RELEASE_ENGINE_LIB)
            })
            .filter(|path| path.is_file());

        if let Some(sdk_engine) = sdk_engine {
            crate::logging::info(
                "Copying release Flutter engine from SDK",
                Some("engine"),
                Some(&format!("revision: {}", engine_revision)),
            );
            std::fs::copy(&sdk_engine, &engine_path).map_err(|e| {
                format!(
                    "Failed to copy release Flutter engine from {}: {}",
                    sdk_engine.display(),
                    e
                )
            })?;
        } else {
            crate::logging::info(
                "Fetching matching release Flutter engine",
                Some("engine"),
                Some(&format!("revision: {}", engine_revision)),
            );

            let url = format!(
                "https://storage.googleapis.com/flutter_infra_release/flutter/{}/linux-x64-release/linux-x64-flutter-gtk.zip",
                engine_revision
            );
            let zip_dest = cache_dir.join("release-gtk.zip");
            let response = ureq::get(&url).call().map_err(|e| {
                format!(
                    "Failed to download release Flutter engine for revision {}: {}",
                    engine_revision, e
                )
            })?;
            let mut reader = response.into_reader();
            let mut file = std::fs::File::create(&zip_dest)
                .map_err(|e| format!("Failed to create temporary archive: {}", e))?;
            std::io::copy(&mut reader, &mut file)
                .map_err(|e| format!("Failed to write downloaded engine: {}", e))?;

            let file = std::fs::File::open(&zip_dest)
                .map_err(|e| format!("Failed to open release engine archive: {}", e))?;
            let mut archive = zip::ZipArchive::new(file)
                .map_err(|e| format!("Failed to read release engine archive: {}", e))?;
            let mut entry = archive.by_name(RELEASE_ENGINE_LIB).map_err(|e| {
                format!(
                    "Release engine archive is missing {}: {}",
                    RELEASE_ENGINE_LIB, e
                )
            })?;
            let mut out = std::fs::File::create(&engine_path)
                .map_err(|e| format!("Failed to create release engine file: {}", e))?;
            std::io::copy(&mut entry, &mut out)
                .map_err(|e| format!("Failed to extract release engine: {}", e))?;
            let _ = std::fs::remove_file(&zip_dest);
        }
    }

    if !icu_path.exists() {
        let sdk_icu = sdk_root
            .map(|root| root.join("bin/cache/artifacts/engine/linux-x64/icudtl.dat"))
            .filter(|path| path.is_file());

        if let Some(sdk_icu) = sdk_icu {
            std::fs::copy(&sdk_icu, &icu_path).map_err(|e| {
                format!("Failed to copy ICU data from {}: {}", sdk_icu.display(), e)
            })?;
        } else {
            let debug_dir = ensure_engine_for_revision(engine_revision, sdk_root)?;
            std::fs::copy(debug_dir.join("icudtl.dat"), &icu_path)
                .map_err(|e| format!("Failed to copy ICU data into release cache: {}", e))?;
        }
    }

    let _ = std::fs::write(cache_dir.join("engine.version"), engine_revision);

    Ok(cache_dir)
}

pub fn ensure_engine_for_revision(
    engine_revision: &str,
    sdk_root: Option<&Path>,
) -> Result<PathBuf, String> {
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

    if !engine_path.exists() {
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
        let mut archive = zip::ZipArchive::new(file)
            .map_err(|e| format!("Failed to read engine archive: {}", e))?;
        archive
            .extract(&cache_dir)
            .map_err(|e| format!("Failed to extract engine archive: {}", e))?;
        let _ = std::fs::remove_file(&zip_dest);
    }

    if !icu_path.exists() {
        let copied = if let Some(root) = sdk_root {
            let sdk_icu = root.join("bin/cache/artifacts/engine/linux-x64/icudtl.dat");
            if sdk_icu.exists() {
                std::fs::copy(&sdk_icu, &icu_path).is_ok()
            } else {
                false
            }
        } else {
            false
        };

        if !copied {
            let artifacts_url = format!(
                "https://storage.googleapis.com/flutter_infra_release/flutter/{}/linux-x64/artifacts.zip",
                engine_revision
            );
            let zip_dest = cache_dir.join("artifacts.zip");
            let response = ureq::get(&artifacts_url).call().map_err(|e| {
                format!(
                    "Failed to download Flutter artifacts for revision {}: {}",
                    engine_revision, e
                )
            })?;
            let mut reader = response.into_reader();
            let mut file = std::fs::File::create(&zip_dest)
                .map_err(|e| format!("Failed to create temporary artifacts archive: {}", e))?;
            std::io::copy(&mut reader, &mut file)
                .map_err(|e| format!("Failed to write downloaded artifacts: {}", e))?;

            let file = std::fs::File::open(&zip_dest)
                .map_err(|e| format!("Failed to open artifacts archive: {}", e))?;
            let mut archive = zip::ZipArchive::new(file)
                .map_err(|e| format!("Failed to read artifacts archive: {}", e))?;
            for i in 0..archive.len() {
                let mut entry = archive.by_index(i).map_err(|e| e.to_string())?;
                if entry.name() == "icudtl.dat" {
                    let mut out = std::fs::File::create(&icu_path).map_err(|e| e.to_string())?;
                    std::io::copy(&mut entry, &mut out).map_err(|e| e.to_string())?;
                    break;
                }
            }
            let _ = std::fs::remove_file(&zip_dest);
        }
    }

    let _ = std::fs::write(cache_dir.join("engine.version"), engine_revision);

    Ok(cache_dir)
}

pub fn resolve_and_verify_sdk() -> Result<SdkInfo, String> {
    let flutter_bin = find_flutter_binary()?;
    let sdk_root = derive_sdk_root(&flutter_bin)?;
    let engine_revision = get_sdk_engine_revision(&flutter_bin, &sdk_root)?;

    Ok(SdkInfo {
        flutter_bin,
        sdk_root,
        engine_revision,
    })
}

pub fn resolve_sdk_override(path: &Path) -> Result<SdkInfo, String> {
    if path.as_os_str().is_empty() {
        return Err("SDK path must not be empty".to_string());
    }

    if !path.exists() {
        return Err(format!("SDK path does not exist: {}", path.display()));
    }

    if !path.is_dir() {
        return Err(format!("SDK path is not a directory: {}", path.display()));
    }

    let sdk_root = fs::canonicalize(path)
        .map_err(|e| format!("Failed to canonicalize SDK path {}: {}", path.display(), e))?;

    let flutter_bin = sdk_root.join("bin/flutter");
    let metadata = fs::metadata(&flutter_bin).map_err(|_| {
        format!(
            "{}: not a Flutter SDK (bin/flutter not found)",
            sdk_root.display()
        )
    })?;
    if !metadata.is_file() || metadata.permissions().mode() & 0o111 == 0 {
        return Err(format!(
            "{}: bin/flutter is not an executable file",
            sdk_root.display()
        ));
    }

    let engine_version_file = sdk_root.join("bin/internal/engine.version");
    let revision = fs::read_to_string(&engine_version_file)
        .map_err(|_| {
            format!(
                "{}: not a Flutter SDK (bin/internal/engine.version not found)",
                sdk_root.display()
            )
        })?
        .trim()
        .to_string();

    if revision.is_empty() {
        return Err(format!(
            "{}: bin/internal/engine.version is empty",
            sdk_root.display()
        ));
    }

    Ok(SdkInfo {
        flutter_bin,
        sdk_root,
        engine_revision: revision,
    })
}

pub fn resolve_engine_override(path: &Path, kind: EngineKind) -> Result<CustomEngine, String> {
    if path.as_os_str().is_empty() {
        return Err("engine path must not be empty".to_string());
    }

    if !path.exists() {
        return Err(format!("engine path does not exist: {}", path.display()));
    }

    if !path.is_dir() {
        return Err(format!(
            "engine path is not a directory: {}",
            path.display()
        ));
    }

    let dir = fs::canonicalize(path).map_err(|e| {
        format!(
            "Failed to canonicalize engine path {}: {}",
            path.display(),
            e
        )
    })?;

    let required = match kind {
        EngineKind::Jit => JIT_ENGINE_LIB,
        EngineKind::Aot => aot_engine_lib(&dir).ok_or_else(|| {
            format!(
                "{}: missing {} or {} required for {} mode",
                dir.display(),
                EMBEDDER_ENGINE_LIB,
                RELEASE_ENGINE_LIB,
                kind.label()
            )
        })?,
    };
    let lib_path = dir.join(required);
    if !lib_path.is_file() {
        return Err(format!(
            "{}: missing {} required for {} mode",
            dir.display(),
            required,
            kind.label()
        ));
    }

    let icu_path = dir.join("icudtl.dat");
    if !icu_path.is_file() {
        return Err(format!("{}: missing icudtl.dat", dir.display()));
    }

    let version_file = dir.join("engine.version");
    let revision = fs::read_to_string(&version_file)
        .map_err(|_| {
            format!(
                "{}: missing engine.version (cannot verify engine revision)",
                dir.display()
            )
        })?
        .trim()
        .to_string();

    if revision.is_empty() {
        return Err(format!("{}: engine.version is empty", dir.display()));
    }

    Ok(CustomEngine { dir, revision })
}
