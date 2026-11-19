//! Validation layer for shellhost.
//!
//! Validates paths, environment variables, permissions, and Flutter SDK requirements
//! before any side effects occur. Reports all independent failures in a single batch.

use std::ffi::CString;
use std::os::unix::ffi::OsStrExt;
use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};

use crate::cli::{BuildArgs, Mode, RunArgs};
use crate::env::{get_wayland_display, get_xdg_runtime_dir};
use crate::sdk::{resolve_and_verify_sdk, SdkInfo};

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ValidationError {
    pub is_usage_error: bool,
    pub message: String,
    pub context: String,
    pub detail: String,
}

impl ValidationError {
    pub fn new(message: impl Into<String>, context: impl Into<String>, detail: impl Into<String>) -> Self {
        Self {
            is_usage_error: false,
            message: message.into(),
            context: context.into(),
            detail: detail.into(),
        }
    }

    pub fn usage(message: impl Into<String>, context: impl Into<String>, detail: impl Into<String>) -> Self {
        Self {
            is_usage_error: true,
            message: message.into(),
            context: context.into(),
            detail: detail.into(),
        }
    }
}

/// Validates that an input path exists, is a directory, is readable and traversable,
/// contains no NUL bytes, and returns its canonicalized PathBuf.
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

    // Check readable and traversable permissions via libc::access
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
            format!("{}: directory is not readable and traversable: {}", canonical.display(), err),
        ));
    }

    Ok(canonical)
}

/// Validates an output directory path for the build command.
/// The output directory must be missing, empty, or a previous shellhost bundle.
/// It must not equal or be an ancestor of the Flutter project directory.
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

        // Check writable and traversable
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
                format!("{}: output directory is not writable: {}", canonical.display(), err),
            ));
        }

        // Check rule: missing, empty, or previous shellhost bundle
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
        if entries.peek().is_some() {
            // Not empty. Must be a previous shellhost bundle with valid manifest.json
            if let Err(e) = crate::manifest::BundleManifest::read_and_validate(&canonical) {
                return Err(ValidationError::new(
                    "Path validation failed",
                    context,
                    format!("{}: output directory is non-empty and not a valid shellhost bundle ({})", canonical.display(), e),
                ));
            }
        }

        Ok(canonical)
    } else {
        // Does not exist. Find the deepest existing ancestor and check permissions.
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
                    format!("{}: failed to canonicalize parent: {}", existing_ancestor.display(), e),
                ));
            }
        };

        let cstr = match CString::new(canonical_ancestor.as_os_str().as_bytes()) {
            Ok(c) => c,
            Err(_) => {
                return Err(ValidationError::new(
                    "Path validation failed",
                    context,
                    format!("{}: parent path contains NUL byte", existing_ancestor.display()),
                ));
            }
        };
        let ret = unsafe { libc::access(cstr.as_ptr(), libc::W_OK | libc::X_OK) };
        if ret != 0 {
            let err = std::io::Error::last_os_error();
            return Err(ValidationError::new(
                "Path validation failed",
                context,
                format!("{}: parent directory is not writable: {}", canonical_ancestor.display(), err),
            ));
        }

        // Return canonicalized parent joined with remaining components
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

/// Validates the runtime environment for the `run` command:
/// - XDG_RUNTIME_DIR set, exists, is a directory, owned by current user
/// - WAYLAND_DISPLAY set and non-empty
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
                            format!("failed to read metadata of XDG_RUNTIME_DIR '{}': {}", val, e),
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
}

/// Validates arguments and environment for `shellhost run`.
pub fn validate_run(args: &RunArgs) -> Result<ValidatedRunArgs, Vec<ValidationError>> {
    let mut errors = Vec::new();

    // 1. Validate environment
    validate_run_environment(&mut errors);

    // 2. Validate input path
    let canonical_path = match validate_input_dir(&args.path, "path") {
        Ok(p) => Some(p),
        Err(e) => {
            errors.push(e);
            None
        }
    };

    // 3. Mode detection and consistency
    let mut detected_mode = args.mode;
    if let Some(ref path) = canonical_path {
        let is_project = path.join("pubspec.yaml").exists();
        let is_bundle = path.join("manifest.json").exists()
            || path.join("app.so").exists()
            || path.join("lib/libapp.so").exists();

        if let Some(explicit_mode) = args.mode {
            match explicit_mode {
                Mode::Jit => {
                    if !is_project {
                        errors.push(ValidationError::usage(
                            "Usage error",
                            "mode",
                            format!(
                                "{}: JIT mode requested but pubspec.yaml not found in directory",
                                path.display()
                            ),
                        ));
                    }
                }
                Mode::Aot => {
                    if !is_bundle {
                        errors.push(ValidationError::usage(
                            "Usage error",
                            "mode",
                            format!(
                                "{}: AOT mode requested but neither manifest.json nor app.so found",
                                path.display()
                            ),
                        ));
                    }
                }
            }
        } else {
            // Auto-detect mode: requires --mode if both signatures are present
            if is_project && is_bundle {
                errors.push(ValidationError::usage(
                    "Usage error",
                    "mode",
                    format!(
                        "{}: directory contains both a Flutter project (pubspec.yaml) and an AOT bundle (manifest.json/app.so); --mode jit or --mode aot is required",
                        path.display()
                    ),
                ));
            } else if is_project {
                detected_mode = Some(Mode::Jit);
            } else if is_bundle {
                detected_mode = Some(Mode::Aot);
            } else {
                errors.push(ValidationError::new(
                    "Validation failed",
                    "path",
                    format!(
                        "{}: directory is neither a Flutter project (missing pubspec.yaml) nor an AOT bundle (missing app.so/manifest.json)",
                        path.display()
                    ),
                ));
            }
        }
    }

    // 4. Watch flag check: watch is jit only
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

    // 5. AOT engine capability check: fails before engine startup if engine cannot run AOT snapshots
    if detected_mode == Some(Mode::Aot) && !crate::env::is_aot_supported() {
        errors.push(ValidationError::new(
            "AOT mode is not supported by the installed Flutter engine",
            "engine",
            format!(
                "expected release engine at {}",
                crate::env::get_release_engine_path().display()
            ),
        ));
        return Err(errors);
    }

    // 6. Bundle checks for AOT mode
    if detected_mode == Some(Mode::Aot) {
        if let Some(ref path) = canonical_path {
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
    }

    // 6. Flutter SDK check for JIT mode
    let mut sdk_info = None;
    if detected_mode == Some(Mode::Jit) {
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

    // 7. Engine artifacts verification
    if let Err(e) = crate::env::verify_engine_artifacts() {
        errors.push(ValidationError::new(
            "Engine verification failed",
            "engine",
            e,
        ));
    }

    if !errors.is_empty() {
        return Err(errors);
    }

    Ok(ValidatedRunArgs {
        path: canonical_path.unwrap(),
        mode: detected_mode.unwrap(),
        watch: args.watch,
        renderer: args.renderer,
        sdk_info,
    })
}

#[derive(Debug, Clone)]
pub struct ValidatedBuildArgs {
    pub project_dir: PathBuf,
    pub output_dir: PathBuf,
    pub sdk_info: SdkInfo,
}

/// Validates arguments for `shellhost build`.
pub fn validate_build(args: &BuildArgs) -> Result<ValidatedBuildArgs, Vec<ValidationError>> {
    let mut errors = Vec::new();

    // 1. Validate project directory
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

    // 2. Validate output directory
    let canonical_output = match validate_output_dir(
        &args.output_dir,
        "output_dir",
        proj_for_out_check,
    ) {
        Ok(p) => Some(p),
        Err(e) => {
            errors.push(e);
            None
        }
    };

    // 3. Flutter SDK check
    let mut sdk_info = None;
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

    // 4. Engine artifacts verification
    if let Err(e) = crate::env::verify_engine_artifacts() {
        errors.push(ValidationError::new(
            "Engine verification failed",
            "engine",
            e,
        ));
    }

    if !errors.is_empty() {
        return Err(errors);
    }

    Ok(ValidatedBuildArgs {
        project_dir: canonical_project.unwrap(),
        output_dir: canonical_output.unwrap(),
        sdk_info: sdk_info.unwrap(),
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;

    #[test]
    fn test_validate_input_dir() {
        let temp = std::env::temp_dir().join("test_shellhost_validate_input");
        fs::create_dir_all(&temp).unwrap();

        assert!(validate_input_dir(&temp, "test").is_ok());

        let non_existent = temp.join("does_not_exist");
        assert!(validate_input_dir(&non_existent, "test").is_err());

        let file = temp.join("file.txt");
        fs::write(&file, "hello").unwrap();
        assert!(validate_input_dir(&file, "test").is_err());

        let empty = PathBuf::from("");
        assert!(validate_input_dir(&empty, "test").is_err());

        fs::remove_dir_all(&temp).ok();
    }

    #[test]
    fn test_validate_output_dir_rules() {
        let temp = std::env::temp_dir().join("test_shellhost_validate_output");
        fs::create_dir_all(&temp).unwrap();

        // 1. Missing directory whose parent exists is OK
        let missing = temp.join("sub_missing");
        assert!(validate_output_dir(&missing, "test", None).is_ok());

        // 2. Empty directory is OK
        let empty = temp.join("empty_dir");
        fs::create_dir_all(&empty).unwrap();
        assert!(validate_output_dir(&empty, "test", None).is_ok());

        // 3. Non-empty directory without manifest is rejected
        let non_bundle = temp.join("non_bundle");
        fs::create_dir_all(&non_bundle).unwrap();
        fs::write(non_bundle.join("random.txt"), "hello").unwrap();
        assert!(validate_output_dir(&non_bundle, "test", None).is_err());

        // 4. Non-empty directory with valid manifest.json (format: 1, correct engine) is OK
        let bundle = temp.join("bundle");
        fs::create_dir_all(&bundle).unwrap();
        let manifest = crate::manifest::BundleManifest::for_pinned_engine();
        manifest.write_to_dir(&bundle).unwrap();
        assert!(validate_output_dir(&bundle, "test", None).is_ok());

        // 5. Non-empty directory with invalid manifest format is rejected
        let bad_bundle = temp.join("bad_bundle");
        fs::create_dir_all(&bad_bundle).unwrap();
        fs::write(bad_bundle.join("manifest.json"), r#"{"format": 2}"#).unwrap();
        assert!(validate_output_dir(&bad_bundle, "test", None).is_err());

        fs::remove_dir_all(&temp).ok();
    }

    #[test]
    fn test_mode_detection_both_requires_mode() {
        let temp = std::env::temp_dir().join("test_shellhost_both_signatures");
        fs::create_dir_all(&temp).unwrap();

        // Add pubspec.yaml
        fs::write(temp.join("pubspec.yaml"), "name: both\n").unwrap();
        // Add AOT manifest.json and app.so
        let manifest = crate::manifest::BundleManifest::for_pinned_engine();
        manifest.write_to_dir(&temp).unwrap();
        fs::write(temp.join("app.so"), "dummy").unwrap();
        fs::create_dir_all(temp.join("flutter_assets")).unwrap();

        let run_args = RunArgs {
            help: None,
            path: temp.clone(),
            mode: None, // No mode specified
            watch: false,
            renderer: crate::render::RendererType::Auto,
            verbose: false,
            debug: false,
        };

        let res = validate_run(&run_args);
        assert!(res.is_err());
        let errors = res.err().unwrap();
        assert!(errors.iter().any(|e| e.context == "mode" && e.detail.contains("--mode jit or --mode aot is required")));

        // Specifying explicit mode resolves it
        let run_args_jit = RunArgs {
            mode: Some(Mode::Jit),
            ..run_args.clone()
        };
        // Should succeed on mode detection (might fail on Flutter SDK if not in environment, but mode validation passes)
        let res_jit = validate_run(&run_args_jit);
        if let Err(ref errs) = res_jit {
            assert!(!errs.iter().any(|e| e.context == "mode"));
        }

        let run_args_aot = RunArgs {
            mode: Some(Mode::Aot),
            ..run_args
        };
        let res_aot = validate_run(&run_args_aot);
        if let Err(ref errs) = res_aot {
            assert!(!errs.iter().any(|e| e.context == "mode"));
        }

        fs::remove_dir_all(&temp).ok();
    }

    #[test]
    fn test_usage_error_flags_and_mode_mismatch() {
        let temp = std::env::temp_dir().join("test_shellhost_usage_errors");
        let proj_dir = temp.join("proj_only");
        let bundle_dir = temp.join("bundle_only");
        fs::create_dir_all(&proj_dir).unwrap();
        fs::create_dir_all(&bundle_dir).unwrap();

        fs::write(proj_dir.join("pubspec.yaml"), "name: p\n").unwrap();

        let manifest = crate::manifest::BundleManifest::for_pinned_engine();
        manifest.write_to_dir(&bundle_dir).unwrap();
        fs::write(bundle_dir.join("app.so"), "dummy").unwrap();

        // 1. --watch with AOT bundle -> is_usage_error = true
        let run_watch_aot = RunArgs {
            help: None,
            path: bundle_dir.clone(),
            mode: None,
            watch: true,
            renderer: crate::render::RendererType::Auto,
            verbose: false,
            debug: false,
        };
        let errs = validate_run(&run_watch_aot).err().unwrap();
        assert!(errs.iter().any(|e| e.is_usage_error && e.context == "watch"));

        // 2. --mode aot on project only -> is_usage_error = true
        let run_mismatch_aot = RunArgs {
            help: None,
            path: proj_dir.clone(),
            mode: Some(Mode::Aot),
            watch: false,
            renderer: crate::render::RendererType::Auto,
            verbose: false,
            debug: false,
        };
        let errs = validate_run(&run_mismatch_aot).err().unwrap();
        assert!(errs.iter().any(|e| e.is_usage_error && e.context == "mode"));

        // 3. --mode jit on bundle only -> is_usage_error = true
        let run_mismatch_jit = RunArgs {
            help: None,
            path: bundle_dir.clone(),
            mode: Some(Mode::Jit),
            watch: false,
            renderer: crate::render::RendererType::Auto,
            verbose: false,
            debug: false,
        };
        let errs = validate_run(&run_mismatch_jit).err().unwrap();
        assert!(errs.iter().any(|e| e.is_usage_error && e.context == "mode"));

        // 4. Missing path -> is_usage_error = false
        let run_missing = RunArgs {
            help: None,
            path: temp.join("nonexistent"),
            mode: None,
            watch: false,
            renderer: crate::render::RendererType::Auto,
            verbose: false,
            debug: false,
        };
        let errs = validate_run(&run_missing).err().unwrap();
        assert!(!errs.iter().any(|e| e.is_usage_error));

        fs::remove_dir_all(&temp).ok();
    }

    #[test]
    fn test_build_output_dir_equals_project_refused() {
        let temp = std::env::temp_dir().join("test_shellhost_build_out_equals");
        fs::create_dir_all(&temp).unwrap();
        fs::write(temp.join("pubspec.yaml"), "name: test_proj\n").unwrap();
        // Even if it contains a valid manifest:
        let manifest = crate::manifest::BundleManifest::for_pinned_engine();
        manifest.write_to_dir(&temp).unwrap();

        let build_args = BuildArgs {
            help: None,
            project_dir: temp.clone(),
            output_dir: temp.clone(),
            verbose: false,
            debug: false,
        };

        let res = validate_build(&build_args);
        assert!(res.is_err());
        let errs = res.err().unwrap();
        assert!(
            errs.iter().any(|e| e.context == "output_dir"
                && e.detail.contains("cannot be the project directory")),
            "expected output_dir error, got {:?}",
            errs
        );

        fs::remove_dir_all(&temp).ok();
    }

    #[test]
    fn test_build_output_dir_ancestor_of_project_refused() {
        let temp = std::env::temp_dir().join("test_shellhost_build_out_ancestor");
        let sub_proj = temp.join("sub_proj");
        fs::create_dir_all(&sub_proj).unwrap();
        fs::write(sub_proj.join("pubspec.yaml"), "name: sub_proj\n").unwrap();
        // Even if ancestor contains a valid manifest:
        let manifest = crate::manifest::BundleManifest::for_pinned_engine();
        manifest.write_to_dir(&temp).unwrap();

        let build_args = BuildArgs {
            help: None,
            project_dir: sub_proj,
            output_dir: temp.clone(),
            verbose: false,
            debug: false,
        };

        let res = validate_build(&build_args);
        assert!(res.is_err());
        let errs = res.err().unwrap();
        assert!(
            errs.iter().any(|e| e.context == "output_dir"
                && e.detail.contains("cannot be an ancestor of the project directory")),
            "expected ancestor error, got {:?}",
            errs
        );

        fs::remove_dir_all(&temp).ok();
    }

    #[test]
    fn test_build_output_dir_inside_project_allowed() {
        let temp = std::env::temp_dir().join("test_shellhost_build_out_inside");
        fs::create_dir_all(&temp).unwrap();
        fs::write(temp.join("pubspec.yaml"), "name: test_inside\n").unwrap();
        let inside_out = temp.join("dist");

        let build_args = BuildArgs {
            help: None,
            project_dir: temp.clone(),
            output_dir: inside_out,
            verbose: false,
            debug: false,
        };

        let res = validate_build(&build_args);
        // SDK and engine verification might pass or fail depending on env,
        // but output_dir validation itself MUST NOT fail.
        if let Err(errs) = res {
            assert!(
                !errs.iter().any(|e| e.context == "output_dir"),
                "unexpected output_dir error: {:?}",
                errs
            );
        }

        fs::remove_dir_all(&temp).ok();
    }

    #[test]
    fn test_run_aot_mode_fails_with_clear_error_when_release_engine_missing() {
        let temp = std::env::temp_dir().join("test_shellhost_aot_engine_check");
        fs::create_dir_all(&temp).unwrap();

        let manifest = crate::manifest::BundleManifest::for_pinned_engine();
        manifest.write_to_dir(&temp).unwrap();
        fs::write(temp.join("app.so"), "dummy").unwrap();

        let run_args = RunArgs {
            help: None,
            path: temp.clone(),
            mode: Some(Mode::Aot),
            watch: false,
            renderer: crate::render::RendererType::Auto,
            verbose: false,
            debug: false,
        };

        let res = validate_run(&run_args);
        assert!(res.is_err());
        let errs = res.err().unwrap();
        assert_eq!(errs.len(), 1, "must fail with a single error");
        let err = &errs[0];
        assert_eq!(err.context, "engine");
        assert_eq!(err.message, "AOT mode is not supported by the installed Flutter engine");
        assert!(err.detail.contains("expected release engine at"));
        assert!(!err.is_usage_error);

        fs::remove_dir_all(&temp).ok();
    }
}
