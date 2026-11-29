use std::ffi::CString;
use std::os::unix::ffi::OsStrExt;
use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};

use crate::cli::{BuildArgs, Mode, RunArgs};
use crate::env::{get_wayland_display, get_xdg_runtime_dir};
use crate::sdk::{SdkInfo, resolve_and_verify_sdk};

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ValidationError {
    pub is_usage_error: bool,
    pub message: String,
    pub context: String,
    pub detail: String,
}

impl ValidationError {
    pub fn new(
        message: impl Into<String>,
        context: impl Into<String>,
        detail: impl Into<String>,
    ) -> Self {
        Self {
            is_usage_error: false,
            message: message.into(),
            context: context.into(),
            detail: detail.into(),
        }
    }

    pub fn usage(
        message: impl Into<String>,
        context: impl Into<String>,
        detail: impl Into<String>,
    ) -> Self {
        Self {
            is_usage_error: true,
            message: message.into(),
            context: context.into(),
            detail: detail.into(),
        }
    }
}

pub fn validate_input_dir(path: &Path, context: &str) -> Result<PathBuf, ValidationError> {
    let path_str = path.display().to_string();

    if path.as_os_str().is_empty() {
        return Err(ValidationError::new(
            "Path validation failed",
            context,
            "path must not be empty",
        ));
    }

    if path.as_os_str().as_bytes().contains(&0) {
        return Err(ValidationError::new(
            "Path validation failed",
            context,
            format!("{}: path contains NUL byte", path_str),
        ));
    }

    if !path.exists() {
        return Err(ValidationError::new(
            "Path validation failed",
            context,
            format!("{}: directory does not exist", path_str),
        ));
    }

    if !path.is_dir() {
        return Err(ValidationError::new(
            "Path validation failed",
            context,
            format!("{}: path is not a directory", path_str),
        ));
    }

    let canonical = match path.canonicalize() {
        Ok(c) => c,
        Err(e) => {
            return Err(ValidationError::new(
                "Path validation failed",
                context,
                format!("{}: failed to canonicalize: {}", path_str, e),
            ));
        }
    };

    let cstr = match CString::new(canonical.as_os_str().as_bytes()) {
        Ok(c) => c,
        Err(_) => {
            return Err(ValidationError::new(
                "Path validation failed",
                context,
                format!("{}: path contains NUL byte", path_str),
            ));
        }
    };

    let ret = unsafe { libc::access(cstr.as_ptr(), libc::R_OK | libc::X_OK) };
    if ret != 0 {
        let err = std::io::Error::last_os_error();
        return Err(ValidationError::new(
            "Path validation failed",
            context,
            format!(
                "{}: directory is not readable and traversable: {}",
                canonical.display(),
                err
            ),
        ));
    }

    Ok(canonical)
}

pub fn validate_output_dir(
    path: &Path,
    context: &str,
    project_dir: Option<&Path>,
) -> Result<PathBuf, ValidationError> {
    let path_str = path.display().to_string();

    if path.as_os_str().is_empty() {
        return Err(ValidationError::new(
            "Path validation failed",
            context,
            "path must not be empty",
        ));
    }

    if path.as_os_str().as_bytes().contains(&0) {
        return Err(ValidationError::new(
            "Path validation failed",
            context,
            format!("{}: path contains NUL byte", path_str),
        ));
    }

    if path.exists() {
        if !path.is_dir() {
            return Err(ValidationError::new(
                "Path validation failed",
                context,
                format!("{}: output path exists and is not a directory", path_str),
            ));
        }

        let canonical = match path.canonicalize() {
            Ok(c) => c,
            Err(e) => {
                return Err(ValidationError::new(
                    "Path validation failed",
                    context,
                    format!("{}: failed to canonicalize: {}", path_str, e),
                ));
            }
        };

        if let Some(proj) = project_dir {
            if canonical == proj {
                return Err(ValidationError::new(
                    "Path validation failed",
                    context,
                    format!(
                        "{}: output directory cannot be the project directory",
                        canonical.display()
                    ),
                ));
            }
            if proj.starts_with(&canonical) {
                return Err(ValidationError::new(
                    "Path validation failed",
                    context,
                    format!(
                        "{}: output directory cannot be an ancestor of the project directory",
                        canonical.display()
                    ),
                ));
            }
        }

        let cstr = match CString::new(canonical.as_os_str().as_bytes()) {
            Ok(c) => c,
            Err(_) => {
                return Err(ValidationError::new(
                    "Path validation failed",
                    context,
                    format!("{}: path contains NUL byte", path_str),
                ));
            }
        };
        let ret = unsafe { libc::access(cstr.as_ptr(), libc::W_OK | libc::X_OK) };
        if ret != 0 {
            let err = std::io::Error::last_os_error();
            return Err(ValidationError::new(
                "Path validation failed",
                context,
                format!(
                    "{}: output directory is not writable: {}",
                    canonical.display(),
                    err
                ),
            ));
        }

        let read_dir = match std::fs::read_dir(&canonical) {
            Ok(rd) => rd,
            Err(e) => {
                return Err(ValidationError::new(
                    "Path validation failed",
                    context,
                    format!("{}: failed to read directory: {}", canonical.display(), e),
                ));
            }
        };

        let mut entries = read_dir.peekable();
        if entries.peek().is_some()
            && let Err(e) = crate::manifest::BundleManifest::read_and_validate(&canonical)
        {
            return Err(ValidationError::new(
                "Path validation failed",
                context,
                format!(
                    "{}: output directory is non-empty and not a valid Arcane bundle ({})",
                    canonical.display(),
                    e
                ),
            ));
        }

        Ok(canonical)
    } else {
        let mut ancestor = path.parent();
        while let Some(anc) = ancestor {
            if anc.as_os_str().is_empty() || anc == Path::new("") {
                ancestor = Some(Path::new("."));
                break;
            }
            if anc.exists() {
                break;
            }
            ancestor = anc.parent();
        }

        let existing_ancestor = ancestor.unwrap_or_else(|| Path::new("."));
        let canonical_ancestor = match existing_ancestor.canonicalize() {
            Ok(c) => c,
            Err(e) => {
                return Err(ValidationError::new(
                    "Path validation failed",
                    context,
                    format!(
                        "{}: failed to canonicalize parent: {}",
                        existing_ancestor.display(),
                        e
                    ),
                ));
            }
        };

        let cstr = match CString::new(canonical_ancestor.as_os_str().as_bytes()) {
            Ok(c) => c,
            Err(_) => {
                return Err(ValidationError::new(
                    "Path validation failed",
                    context,
                    format!(
                        "{}: parent path contains NUL byte",
                        existing_ancestor.display()
                    ),
                ));
            }
        };
        let ret = unsafe { libc::access(cstr.as_ptr(), libc::W_OK | libc::X_OK) };
        if ret != 0 {
            let err = std::io::Error::last_os_error();
            return Err(ValidationError::new(
                "Path validation failed",
                context,
                format!(
                    "{}: parent directory is not writable: {}",
                    canonical_ancestor.display(),
                    err
                ),
            ));
        }

        let relative = path.strip_prefix(existing_ancestor).unwrap_or(path);
        let result = canonical_ancestor.join(relative);

        if let Some(proj) = project_dir {
            if result == proj {
                return Err(ValidationError::new(
                    "Path validation failed",
                    context,
                    format!(
                        "{}: output directory cannot be the project directory",
                        result.display()
                    ),
                ));
            }
            if proj.starts_with(&result) {
                return Err(ValidationError::new(
                    "Path validation failed",
                    context,
                    format!(
                        "{}: output directory cannot be an ancestor of the project directory",
                        result.display()
                    ),
                ));
            }
        }

        Ok(result)
    }
}

pub fn validate_run_environment(errors: &mut Vec<ValidationError>) {
    match get_xdg_runtime_dir() {
        None => {
            errors.push(ValidationError::new(
                "Environment validation failed",
                "env",
                "XDG_RUNTIME_DIR is not set",
            ));
        }
        Some(val) if val.trim().is_empty() => {
            errors.push(ValidationError::new(
                "Environment validation failed",
                "env",
                "XDG_RUNTIME_DIR is empty",
            ));
        }
        Some(val) => {
            let path = PathBuf::from(&val);
            if !path.exists() {
                errors.push(ValidationError::new(
                    "Environment validation failed",
                    "env",
                    format!("XDG_RUNTIME_DIR '{}' does not exist", val),
                ));
            } else if !path.is_dir() {
                errors.push(ValidationError::new(
                    "Environment validation failed",
                    "env",
                    format!("XDG_RUNTIME_DIR '{}' is not a directory", val),
                ));
            } else {
                match path.metadata() {
                    Ok(meta) => {
                        let uid = meta.uid();
                        let current_uid = unsafe { libc::getuid() };
                        if uid != current_uid {
                            errors.push(ValidationError::new(
                                "Environment validation failed",
                                "env",
                                format!(
                                    "XDG_RUNTIME_DIR '{}' is owned by uid {}, expected {}",
                                    val, uid, current_uid
                                ),
                            ));
                        }
                    }
                    Err(e) => {
                        errors.push(ValidationError::new(
                            "Environment validation failed",
                            "env",
                            format!(
                                "failed to read metadata of XDG_RUNTIME_DIR '{}': {}",
                                val, e
                            ),
                        ));
                    }
                }
            }
        }
    }

    match get_wayland_display() {
        None => {
            errors.push(ValidationError::new(
                "Environment validation failed",
                "env",
                "WAYLAND_DISPLAY is not set",
            ));
        }
        Some(val) if val.trim().is_empty() => {
            errors.push(ValidationError::new(
                "Environment validation failed",
                "env",
                "WAYLAND_DISPLAY is empty",
            ));
        }
        Some(_) => {}
    }
}

#[derive(Debug, Clone)]
pub struct ValidatedRunArgs {
    pub path: PathBuf,
    pub mode: Mode,
    pub watch: bool,
    pub renderer: crate::render::RendererType,
    pub sdk_info: Option<SdkInfo>,
    pub engine_dir: PathBuf,
}

pub fn validate_run(args: &RunArgs) -> Result<ValidatedRunArgs, Vec<ValidationError>> {
    let mut errors = Vec::new();

    validate_run_environment(&mut errors);

    let canonical_path = match validate_input_dir(&args.path, "path") {
        Ok(p) => Some(p),
        Err(e) => {
            errors.push(e);
            None
        }
    };

    let mut detected_mode = args.mode;
    let mut is_standalone_bundle = false;
    if let Some(ref path) = canonical_path {
        let is_project = path.join("pubspec.yaml").exists();
        let has_aot = path.join("app.so").exists() || path.join("lib/libapp.so").exists();
        let has_kernel = path.join("kernel_blob.bin").exists()
            || path.join("flutter_assets/kernel_blob.bin").exists()
            || path.join("build/flutter_assets/kernel_blob.bin").exists();
        let is_bundle =
            path.join("manifest.json").exists() || has_aot || (has_kernel && !is_project);

        if let Some(explicit_mode) = args.mode {
            match explicit_mode {
                Mode::Jit => {
                    if !is_project && !has_kernel {
                        errors.push(ValidationError::usage(
                            "Usage error",
                            "mode",
                            format!(
                                "{}: JIT mode requested but neither pubspec.yaml nor kernel_blob.bin found in directory",
                                path.display()
                            ),
                        ));
                    }
                    if !is_project && has_kernel {
                        is_standalone_bundle = true;
                    }
                }
                Mode::Aot => {
                    if !has_aot {
                        errors.push(ValidationError::usage(
                            "Usage error",
                            "mode",
                            format!(
                                "{}: AOT mode requested but app.so not found in directory",
                                path.display()
                            ),
                        ));
                    }
                }
            }
        } else {
            if is_project && has_aot {
                errors.push(ValidationError::usage(
                    "Usage error",
                    "mode",
                    format!(
                        "{}: directory contains both a Flutter project (pubspec.yaml) and an AOT bundle (app.so); --mode jit or --mode aot is required",
                        path.display()
                    ),
                ));
            } else if is_project {
                detected_mode = Some(Mode::Jit);
            } else if has_aot {
                detected_mode = Some(Mode::Aot);
            } else if is_bundle {
                detected_mode = Some(Mode::Jit);
                is_standalone_bundle = true;
            } else {
                errors.push(ValidationError::new(
                    "Validation failed",
                    "path",
                    format!(
                        "{}: directory is neither a Flutter project (missing pubspec.yaml) nor a valid bundle",
                        path.display()
                    ),
                ));
            }
        }
    }

    if args.watch && detected_mode == Some(Mode::Aot) {
        errors.push(ValidationError::usage(
            "Usage error",
            "watch",
            "--watch cannot be used in AOT mode (jit only)",
        ));
    }

    if !errors.is_empty() {
        return Err(errors);
    }

    if detected_mode == Some(Mode::Aot)
        && let Some(ref path) = canonical_path
    {
        if let Err(e) = crate::manifest::BundleManifest::read_and_validate(path) {
            errors.push(ValidationError::new(
                "Manifest validation failed",
                "manifest",
                e,
            ));
        }

        let has_app_so = path.join("app.so").exists() || path.join("lib/libapp.so").exists();
        if !has_app_so {
            errors.push(ValidationError::new(
                "Bundle validation failed",
                "bundle",
                format!("{}: missing app.so or lib/libapp.so", path.display()),
            ));
        }
        if !path.join("flutter_assets").exists() {
            errors.push(ValidationError::new(
                "Bundle validation failed",
                "bundle",
                format!("{}: missing flutter_assets directory", path.display()),
            ));
        }
    }

    if detected_mode == Some(Mode::Jit)
        && is_standalone_bundle
        && let Some(ref path) = canonical_path
    {
        if path.join("manifest.json").exists()
            && let Err(e) = crate::manifest::BundleManifest::read_and_validate(path)
        {
            errors.push(ValidationError::new(
                "Manifest validation failed",
                "manifest",
                e,
            ));
        }
        let has_assets = path.join("flutter_assets").exists()
            || path.join("kernel_blob.bin").exists()
            || path.join("build/flutter_assets").exists();
        if !has_assets {
            errors.push(ValidationError::new(
                "Bundle validation failed",
                "bundle",
                format!(
                    "{}: missing flutter_assets directory or kernel_blob.bin",
                    path.display()
                ),
            ));
        }
    }

    let mut sdk_info = None;
    let needs_sdk = detected_mode == Some(Mode::Jit) && !is_standalone_bundle;
    if let Some(ref sdk_path) = args.sdk {
        match crate::sdk::resolve_sdk_override(sdk_path) {
            Ok(info) => {
                sdk_info = Some(info);
            }
            Err(e) => {
                errors.push(ValidationError::new(
                    "Flutter SDK validation failed",
                    "sdk",
                    e,
                ));
            }
        }
    } else if needs_sdk {
        match resolve_and_verify_sdk() {
            Ok(info) => {
                sdk_info = Some(info);
            }
            Err(e) => {
                errors.push(ValidationError::new(
                    "Flutter SDK validation failed",
                    "sdk",
                    e,
                ));
            }
        }
    }

    if !errors.is_empty() {
        return Err(errors);
    }

    let canonical_path_ref = canonical_path.as_ref().unwrap();
    let is_aot = matches!(detected_mode, Some(Mode::Aot));
    let engine_kind = if is_aot {
        crate::sdk::EngineKind::Aot
    } else {
        crate::sdk::EngineKind::Jit
    };

    let manifest = crate::manifest::BundleManifest::read_and_validate(canonical_path_ref).ok();

    if let (Some(sdk), Some(manifest)) = (&sdk_info, &manifest)
        && sdk.engine_revision != manifest.engine
    {
        errors.push(ValidationError::new(
            "Engine revision mismatch",
            "sdk",
            format!(
                "Flutter SDK revision '{}' does not match bundle manifest revision '{}'",
                sdk.engine_revision, manifest.engine
            ),
        ));
    }

    let engine_dir = if let Some(ref engine_path) = args.engine {
        match crate::sdk::resolve_engine_override(engine_path, engine_kind) {
            Ok(custom) => {
                if let Some(ref sdk) = sdk_info
                    && custom.revision != sdk.engine_revision
                {
                    errors.push(ValidationError::new(
                        "Engine revision mismatch",
                        "engine",
                        format!(
                            "{}: custom engine revision '{}' does not match Flutter SDK revision '{}'",
                            custom.dir.display(),
                            custom.revision,
                            sdk.engine_revision
                        ),
                    ));
                }
                if let Some(ref manifest) = manifest
                    && custom.revision != manifest.engine
                {
                    errors.push(ValidationError::new(
                        "Engine revision mismatch",
                        "engine",
                        format!(
                            "{}: custom engine revision '{}' does not match bundle manifest revision '{}'",
                            custom.dir.display(),
                            custom.revision,
                            manifest.engine
                        ),
                    ));
                }
                custom.dir
            }
            Err(e) => {
                errors.push(ValidationError::new(
                    "Engine validation failed",
                    "engine",
                    e,
                ));
                return Err(errors);
            }
        }
    } else {
        let engine_revision = if is_aot {
            manifest
                .as_ref()
                .map(|m| m.engine.clone())
                .or_else(|| sdk_info.as_ref().map(|s| s.engine_revision.clone()))
        } else {
            sdk_info
                .as_ref()
                .map(|s| s.engine_revision.clone())
                .or_else(|| manifest.as_ref().map(|m| m.engine.clone()))
        };

        let engine_rev = match engine_revision
            .or_else(|| resolve_and_verify_sdk().ok().map(|sdk| sdk.engine_revision))
        {
            Some(r) => r,
            None => {
                errors.push(ValidationError::new(
                    "Engine resolution failed",
                    "engine",
                    "Cannot determine required Flutter engine revision",
                ));
                return Err(errors);
            }
        };

        let sdk_root_ref = sdk_info.as_ref().map(|s| s.sdk_root.as_path());
        match if is_aot {
            crate::sdk::ensure_release_engine_for_revision(&engine_rev, sdk_root_ref)
        } else {
            crate::sdk::ensure_engine_for_revision(&engine_rev, sdk_root_ref)
        } {
            Ok(dir) => dir,
            Err(e) => {
                errors.push(ValidationError::new("Engine fetch failed", "engine", e));
                return Err(errors);
            }
        }
    };

    if !errors.is_empty() {
        return Err(errors);
    }

    let load_result = if is_aot {
        crate::flutter_sys::load_release(&engine_dir.join(crate::sdk::RELEASE_ENGINE_LIB))
    } else {
        crate::flutter_sys::load(&engine_dir.join(crate::sdk::JIT_ENGINE_LIB))
    };
    if let Err(e) = load_result {
        errors.push(ValidationError::new("Engine load failed", "engine", e));
        return Err(errors);
    }

    if is_aot && !crate::env::is_aot_supported() {
        errors.push(ValidationError::new(
            "AOT mode is not supported by the currently loaded Flutter engine",
            "engine",
            "AOT mode requires an AOT-capable release engine binary; the loaded engine is in debug/JIT mode",
        ));
        return Err(errors);
    }

    Ok(ValidatedRunArgs {
        path: canonical_path.unwrap(),
        mode: detected_mode.unwrap(),
        watch: args.watch,
        renderer: args.renderer,
        sdk_info,
        engine_dir,
    })
}

#[derive(Debug, Clone)]
pub struct ValidatedBuildArgs {
    pub project_dir: PathBuf,
    pub output_dir: PathBuf,
    pub sdk_info: SdkInfo,
    pub engine_dir: PathBuf,
}

pub fn validate_build(args: &BuildArgs) -> Result<ValidatedBuildArgs, Vec<ValidationError>> {
    let mut errors = Vec::new();

    let raw_canonical_project = validate_input_dir(&args.project_dir, "project_dir");
    let canonical_project = match raw_canonical_project {
        Ok(ref p) => {
            let pubspec = p.join("pubspec.yaml");
            if !pubspec.exists() {
                errors.push(ValidationError::new(
                    "Validation failed",
                    "project_dir",
                    format!("{}: pubspec.yaml not found", p.display()),
                ));
                None
            } else {
                Some(p.clone())
            }
        }
        Err(ref e) => {
            errors.push(e.clone());
            None
        }
    };

    let proj_for_out_check = match &raw_canonical_project {
        Ok(p) => Some(p.as_path()),
        Err(_) => None,
    };

    let canonical_output =
        match validate_output_dir(&args.output_dir, "output_dir", proj_for_out_check) {
            Ok(p) => Some(p),
            Err(e) => {
                errors.push(e);
                None
            }
        };

    let mut sdk_info = None;
    if let Some(ref sdk_path) = args.sdk {
        match crate::sdk::resolve_sdk_override(sdk_path) {
            Ok(info) => {
                sdk_info = Some(info);
            }
            Err(e) => {
                errors.push(ValidationError::new(
                    "Flutter SDK validation failed",
                    "sdk",
                    e,
                ));
            }
        }
    } else {
        match resolve_and_verify_sdk() {
            Ok(info) => {
                sdk_info = Some(info);
            }
            Err(e) => {
                errors.push(ValidationError::new(
                    "Flutter SDK validation failed",
                    "sdk",
                    e,
                ));
            }
        }
    }

    if !errors.is_empty() {
        return Err(errors);
    }

    let sdk_info = sdk_info.unwrap();

    let engine_dir = if let Some(ref engine_path) = args.engine {
        match crate::sdk::resolve_engine_override(engine_path, crate::sdk::EngineKind::Aot) {
            Ok(custom) => {
                if custom.revision != sdk_info.engine_revision {
                    errors.push(ValidationError::new(
                        "Engine revision mismatch",
                        "engine",
                        format!(
                            "{}: custom engine revision '{}' does not match Flutter SDK revision '{}'",
                            custom.dir.display(),
                            custom.revision,
                            sdk_info.engine_revision
                        ),
                    ));
                }
                custom.dir
            }
            Err(e) => {
                errors.push(ValidationError::new(
                    "Engine validation failed",
                    "engine",
                    e,
                ));
                return Err(errors);
            }
        }
    } else {
        match crate::sdk::ensure_release_engine_for_revision(
            &sdk_info.engine_revision,
            Some(&sdk_info.sdk_root),
        ) {
            Ok(dir) => dir,
            Err(e) => {
                errors.push(ValidationError::new("Engine fetch failed", "engine", e));
                return Err(errors);
            }
        }
    };

    if !errors.is_empty() {
        return Err(errors);
    }

    Ok(ValidatedBuildArgs {
        project_dir: canonical_project.unwrap(),
        output_dir: canonical_output.unwrap(),
        sdk_info,
        engine_dir,
    })
}
