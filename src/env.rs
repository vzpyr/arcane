use std::path::PathBuf;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct EnvVarDef {
    pub name: &'static str,
    pub description: &'static str,
}

pub static SANCTIONED_ENV_VARS: &[EnvVarDef] = &[
    EnvVarDef {
        name: "HOME",
        description: "user home directory",
    },
    EnvVarDef {
        name: "PATH",
        description: "directories to scan when resolving the 'flutter' executable",
    },
    EnvVarDef {
        name: "WAYLAND_DISPLAY",
        description: "name of the Wayland display socket to connect to",
    },
    EnvVarDef {
        name: "XDG_CACHE_HOME",
        description: "base directory for cache files",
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

pub fn get_home() -> Option<String> {
    get_var("HOME")
}

pub fn get_path() -> Option<String> {
    get_var("PATH")
}

pub fn get_wayland_display() -> Option<String> {
    get_var("WAYLAND_DISPLAY")
}

pub fn get_xdg_cache_home() -> Option<String> {
    get_var("XDG_CACHE_HOME")
}

pub fn get_xdg_runtime_dir() -> Option<String> {
    get_var("XDG_RUNTIME_DIR")
}

pub fn cache_dir() -> PathBuf {
    if let Some(xdg) = get_xdg_cache_home() {
        PathBuf::from(xdg).join("arcane")
    } else if let Some(home) = get_home() {
        PathBuf::from(home).join(".cache").join("arcane")
    } else {
        PathBuf::from("/tmp").join("arcane-cache")
    }
}

#[derive(serde::Deserialize)]
struct EngineConfig {
    engine_hash: String,
}

pub fn pinned_engine_revision() -> &'static str {
    static REVISION: std::sync::OnceLock<String> = std::sync::OnceLock::new();
    REVISION.get_or_init(|| {
        let json_str = include_str!("../engine.json");
        let config: EngineConfig = serde_json::from_str(json_str).expect("Invalid engine.json");
        config.engine_hash
    })
}

pub fn loaded_engine_revision() -> String {
    if let Ok(exe) = std::env::current_exe()
        && let Some(parent) = exe.parent()
        && let Ok(v) = std::fs::read_to_string(parent.join("engine.version"))
    {
        return v.trim().to_string();
    }
    pinned_engine_revision().to_string()
}

pub fn find_engine_dir() -> Result<PathBuf, String> {
    if let Ok(exe) = std::env::current_exe()
        && let Some(parent) = exe.parent()
        && parent.join("libflutter_engine.so").exists()
        && parent.join("icudtl.dat").exists()
    {
        return Ok(parent.to_path_buf());
    }
    Err("Flutter engine artifacts (libflutter_engine.so, icudtl.dat) missing".to_string())
}

pub fn verify_engine_artifacts() -> Result<PathBuf, String> {
    find_engine_dir()
}

pub fn is_aot_supported() -> bool {
    unsafe { flutter_sys::FlutterEngineRunsAOTCompiledDartCode() }
}

#[allow(non_upper_case_globals)]
#[allow(non_camel_case_types)]
#[allow(non_snake_case)]
#[allow(unused)]
pub mod flutter_sys {
    include!(concat!(env!("OUT_DIR"), "/flutter_embedder_bindings.rs"));
}
