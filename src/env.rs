use std::path::{Path, PathBuf};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct EnvVarDef {
    pub name: &'static str,
    pub description: &'static str,
}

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

pub fn get_var(name: &str) -> Option<String> {
    if !SANCTIONED_ENV_VARS.iter().any(|v| v.name == name) {
        panic!(
            "Internal error: attempted to read unsanctioned environment variable: {}",
            name
        );
    }
    std::env::var(name).ok()
}

pub fn get_path() -> Option<String> {
    get_var("PATH")
}

pub fn get_wayland_display() -> Option<String> {
    get_var("WAYLAND_DISPLAY")
}

pub fn get_xdg_runtime_dir() -> Option<String> {
    get_var("XDG_RUNTIME_DIR")
}

pub const PINNED_ENGINE_REVISION: &str = env!("SHELLHOST_PINNED_ENGINE_REVISION");

pub const CARGO_PKG_VERSION: &str = env!("CARGO_PKG_VERSION");

pub const COMPILED_ENGINE_DIR: &str = concat!(env!("CARGO_MANIFEST_DIR"), "/.engine");

pub fn get_release_engine_dir() -> PathBuf {
    Path::new(COMPILED_ENGINE_DIR).join("release")
}

pub fn get_release_engine_path() -> PathBuf {
    get_release_engine_dir().join("libflutter_engine.so")
}

pub fn is_aot_supported() -> bool {
    get_release_engine_path().exists()
}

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
