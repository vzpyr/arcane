use std::path::Path;
use std::time::Duration;

use crate::constants::FLUTTER_BUILD_BUNDLE_ARGS;
use crate::engine::{get_vm_service_url, EngineConfig, FlutterEngineWrapper, VsyncCallback};
use crate::flutter_sys::{
    FlutterCompositor, FlutterPlatformMessageCallback, FlutterRendererConfig,
};
use crate::manifest::BundleManifest;
use crate::surfaces::ManagedSurface;
use crate::wayland::WaylandState;

fn url_encode_component(s: &str) -> String {
    let mut out = String::new();
    for b in s.bytes() {
        match b {
            b'a'..=b'z' | b'A'..=b'Z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' | b'/' | b':' => {
                out.push(b as char);
            }
            _ => {
                use std::fmt::Write;
                let _ = write!(out, "%{:02X}", b);
            }
        }
    }
    out
}

pub fn hot_reload_dart(vm_url: &str, project_dir: &Path) -> Result<(), String> {
    let base = if vm_url.ends_with('/') {
        vm_url.to_string()
    } else {
        format!("{}/", vm_url)
    };

    let get_vm_url = format!("{}getVM", base);
    let vm_resp_reader = ureq::get(&get_vm_url)
        .timeout(Duration::from_secs(5))
        .call()
        .map_err(|e| format!("Failed to call getVM on Dart VM service: {}", e))?
        .into_reader();

    let vm_resp: serde_json::Value = serde_json::from_reader(vm_resp_reader)
        .map_err(|e| format!("Failed to parse getVM response: {}", e))?;

    let isolate_id = vm_resp["result"]["isolates"]
        .as_array()
        .and_then(|arr| arr.first())
        .and_then(|iso| iso["id"].as_str())
        .ok_or_else(|| "No isolate found in VM service response".to_string())?;

    let kernel_blob = project_dir.join("build/flutter_assets/kernel_blob.bin");
    let mut reload_url = format!(
        "{}reloadSources?isolateId={}",
        base,
        url_encode_component(isolate_id)
    );
    if kernel_blob.exists() {
        let abs_kernel = kernel_blob.canonicalize().unwrap_or(kernel_blob);
        let kernel_uri = format!("file://{}", abs_kernel.display());
        reload_url.push_str("&rootLibUri=");
        reload_url.push_str(&url_encode_component(&kernel_uri));
    }

    let reload_resp_reader = ureq::get(&reload_url)
        .timeout(Duration::from_secs(5))
        .call()
        .map_err(|e| format!("Failed to call reloadSources on Dart VM service: {}", e))?
        .into_reader();

    let reload_resp: serde_json::Value = serde_json::from_reader(reload_resp_reader)
        .map_err(|e| format!("Failed to parse reloadSources response: {}", e))?;

    if let Some(success) = reload_resp["result"]["success"].as_bool() {
        if let Some(notices) = reload_resp["result"]["notices"].as_array() {
            for notice in notices {
                if let Some(msg) = notice["message"].as_str() {
                    crate::logging::warn("VM reload notice", Some("reload"), Some(msg));
                }
            }
        }

        if success {
            Ok(())
        } else {
            let details = reload_resp["result"]["notices"]
                .as_array()
                .map(|arr| {
                    arr.iter()
                        .filter_map(|v| v["message"].as_str())
                        .collect::<Vec<_>>()
                        .join("\n")
                })
                .unwrap_or_else(|| "unknown reload failure".to_string());
            Err(format!("Hot reload failed: {}", details))
        }
    } else if let Some(err) = reload_resp.get("error") {
        Err(format!("VM service error: {}", err))
    } else {
        Err("Unexpected response from reloadSources".to_string())
    }
}

pub fn trigger_jit_reload(project_dir: &Path, flutter_bin: &Path) -> Result<(), String> {
    crate::logging::info("Reload started", Some("instance"), None);

    let assets_dir = project_dir.join("build/flutter_assets");
    let kernel_blob = assets_dir.join("kernel_blob.bin");
    let kernel_backup = assets_dir.join("kernel_blob.bin.bak");

    if kernel_blob.exists() {
        let _ = std::fs::copy(&kernel_blob, &kernel_backup);
    }

    let mut cmd = std::process::Command::new(flutter_bin);
    for arg in FLUTTER_BUILD_BUNDLE_ARGS {
        cmd.arg(arg);
    }
    cmd.current_dir(project_dir);

    if let Err(e) = crate::logging::run_subprocess(&mut cmd, "flutter build bundle", "flutter") {
        crate::logging::error("Compilation failed during reload", Some("reload"), Some(&e));
        if kernel_backup.exists() {
            let _ = std::fs::copy(&kernel_backup, &kernel_blob);
            let _ = std::fs::remove_file(&kernel_backup);
            crate::logging::info(
                "Preserved last working bundle after compilation failure",
                Some("reload"),
                None,
            );
        }
        return Err(format!("Compilation failed: {}", e));
    }

    if kernel_backup.exists() {
        let _ = std::fs::remove_file(&kernel_backup);
    }

    if let Some(url) = get_vm_service_url() {
        hot_reload_dart(&url, project_dir).inspect_err(|e| {
            crate::logging::error("VM service hot reload failed", Some("reload"), Some(e));
        })?;
    } else {
        crate::logging::warn(
            "VM service URL not known; bundle recompiled",
            Some("reload"),
            None,
        );
    }

    crate::logging::info("Reload finished", Some("instance"), None);
    Ok(())
}

#[allow(clippy::too_many_arguments)]
pub fn trigger_aot_reload(
    bundle_dir: &Path,
    state: &mut WaylandState,
    engine_config: &EngineConfig,
    renderer_config: &FlutterRendererConfig,
    compositor: &FlutterCompositor,
    platform_message_callback: FlutterPlatformMessageCallback,
    vsync_callback: VsyncCallback,
    state_ptr: *mut std::os::raw::c_void,
) -> Result<(), String> {
    crate::logging::info("Reload started", Some("instance"), None);

    if !crate::env::is_aot_supported() {
        let err = format!(
            "expected release engine at {}",
            crate::env::get_release_engine_path().display()
        );
        crate::logging::error(
            "AOT mode is not supported by the installed Flutter engine",
            Some("engine"),
            Some(&err),
        );
        return Err(format!(
            "AOT mode is not supported by the installed Flutter engine: {}",
            err
        ));
    }

    BundleManifest::read_and_validate(bundle_dir).inspect_err(|e| {
        crate::logging::error(
            "Bundle validation failed during reload",
            Some("reload"),
            Some(e),
        );
    })?;

    let has_app_so =
        bundle_dir.join("app.so").exists() || bundle_dir.join("lib/libapp.so").exists();
    if !has_app_so {
        let err = format!("{}: missing app.so", bundle_dir.display());
        crate::logging::error(
            "Bundle validation failed during reload",
            Some("reload"),
            Some(&err),
        );
        return Err(err);
    }

    if let Some(engine) = state.engine.take() {
        drop(engine);
    }

    let new_engine = FlutterEngineWrapper::new(
        engine_config.clone(),
        state.task_runner.clone(),
        renderer_config,
        compositor,
        platform_message_callback,
        vsync_callback,
        state_ptr,
    )
    .inspect_err(|e| {
        crate::logging::error(
            "Failed to re-initialize engine during reload",
            Some("reload"),
            Some(e),
        );
    })?;

    state.set_engine(new_engine);

    for (&view_id, surface) in state.surfaces.iter() {
        let (w, h, scale) = match surface {
            ManagedSurface::Layer(s) => (s.width, s.height, s.scale),
            ManagedSurface::Window(s) => (s.width, s.height, s.scale),
            ManagedSurface::Popup(s) => (s.width, s.height, s.scale),
            ManagedSurface::Lock(s) => (s.width, s.height, s.scale),
        };
        if let Some(ref engine) = state.engine {
            let _ = engine.add_view(view_id, w as usize, h as usize, scale);
        }
    }

    state.notify_outputs_changed();
    crate::logging::info("Reload finished", Some("instance"), None);
    Ok(())
}
