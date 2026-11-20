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

pub fn is_aot_supported() -> bool {
    if crate::flutter_sys::is_loaded() {
        unsafe { crate::flutter_sys::FlutterEngineRunsAOTCompiledDartCode() }
    } else {
        false
    }
}
