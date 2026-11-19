//! Centralized environment access module for shellhost.
//!
//! Governing rule: All environment variable reads in the entire process
//! must go through this module and be backed by the static SANCTIONED_ENV_VARS table.

use std::path::{Path, PathBuf};

/// Definition of a sanctioned environment variable.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct EnvVarDef {
    pub name: &'static str,
    pub description: &'static str,
}

/// Static table of all environment variables shellhost is permitted to read.
/// This table is also the single source of truth for generating the ENVIRONMENT section of the help page.
pub static SANCTIONED_ENV_VARS: &[EnvVarDef] = &[
    EnvVarDef {
        name: "PATH",
        description: "directories to scan when resolving the 'flutter' executable",
    },
    EnvVarDef {
        name: "WAYLAND_DISPLAY",
        description: "name of the Wayland display socket to connect to",
    },
    EnvVarDef {
        name: "XDG_RUNTIME_DIR",
        description: "base directory for runtime files, locks, and IPC sockets",
    },
];

/// Retrieve the value of a sanctioned environment variable.
/// Panics if an unsanctioned environment variable name is queried.
pub fn get_var(name: &str) -> Option<String> {
    if !SANCTIONED_ENV_VARS.iter().any(|v| v.name == name) {
        panic!("Internal error: attempted to read unsanctioned environment variable: {}", name);
    }
    std::env::var(name).ok()
}

/// Retrieve the `PATH` environment variable.
pub fn get_path() -> Option<String> {
    get_var("PATH")
}

/// Retrieve the `WAYLAND_DISPLAY` environment variable.
pub fn get_wayland_display() -> Option<String> {
    get_var("WAYLAND_DISPLAY")
}

/// Retrieve the `XDG_RUNTIME_DIR` environment variable.
pub fn get_xdg_runtime_dir() -> Option<String> {
    get_var("XDG_RUNTIME_DIR")
}

/// Pinned engine revision hash baked in at compile time from engine.json via build.rs.
pub const PINNED_ENGINE_REVISION: &str = env!("SHELLHOST_PINNED_ENGINE_REVISION");

/// Package version baked in at compile time from Cargo.toml.
pub const CARGO_PKG_VERSION: &str = env!("CARGO_PKG_VERSION");

/// Path to the engine directory populated by build.rs, baked in at compile time.
/// This deterministic path does not depend on the runtime current working directory.
pub const COMPILED_ENGINE_DIR: &str = concat!(env!("CARGO_MANIFEST_DIR"), "/.engine");

/// Path to the expected release/AOT engine directory.
pub fn get_release_engine_dir() -> PathBuf {
    Path::new(COMPILED_ENGINE_DIR).join("release")
}

/// Path to the expected release/AOT engine library binary.
pub fn get_release_engine_path() -> PathBuf {
    get_release_engine_dir().join("libflutter_engine.so")
}

/// Returns true if a release/AOT-capable engine binary is installed.
pub fn is_aot_supported() -> bool {
    get_release_engine_path().exists()
}

/// Verifies that the required engine artifacts exist at the compiled engine location.
pub fn verify_engine_artifacts() -> Result<PathBuf, String> {
    let engine_path = Path::new(COMPILED_ENGINE_DIR);
    if !engine_path.exists() {
        return Err(format!(
            "Engine artifacts directory does not exist at expected location: {}",
            engine_path.display()
        ));
    }

    let lib_path = engine_path.join("libflutter_engine.so");
    if !lib_path.exists() {
        return Err(format!(
            "Engine library (libflutter_engine.so) missing at expected location: {}",
            lib_path.display()
        ));
    }

    let icu_path = engine_path.join("icudtl.dat");
    if !icu_path.exists() {
        return Err(format!(
            "Engine ICU data (icudtl.dat) missing at expected location: {}",
            icu_path.display()
        ));
    }

    Ok(engine_path.to_path_buf())
}

#[allow(non_upper_case_globals)]
#[allow(non_camel_case_types)]
#[allow(non_snake_case)]
#[allow(unused)]
pub mod flutter_sys {
    include!(concat!(env!("OUT_DIR"), "/flutter_embedder_bindings.rs"));
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_sanctioned_env_vars_table() {
        assert_eq!(SANCTIONED_ENV_VARS.len(), 3);
        let names: Vec<&str> = SANCTIONED_ENV_VARS.iter().map(|v| v.name).collect();
        assert!(names.contains(&"PATH"));
        assert!(names.contains(&"WAYLAND_DISPLAY"));
        assert!(names.contains(&"XDG_RUNTIME_DIR"));
    }

    #[test]
    fn test_get_sanctioned_var() {
        assert!(get_path().is_some());
    }

    #[test]
    #[should_panic(expected = "Internal error: attempted to read unsanctioned environment variable")]
    fn test_unsanctioned_var_panics() {
        get_var("FORBIDDEN_VAR");
    }

    #[test]
    fn test_verify_engine_artifacts() {
        let res = verify_engine_artifacts();
        assert!(res.is_ok(), "Engine artifacts should exist: {:?}", res.err());
    }
}
