//! Reload logic for JIT and AOT shellhost instances.
//!
//! - JIT: Recompile bundle via `flutter build bundle` and trigger Dart VM service hot reload.
//! - AOT: Validate bundle manifest, stop engine, re-initialize engine with updated bundle, re-add views.

use std::path::Path;
use std::time::Duration;

use crate::constants::FLUTTER_BUILD_BUNDLE_ARGS;
use crate::engine::{get_vm_service_url, EngineConfig, FlutterEngineWrapper, VsyncCallback};
use crate::flutter_sys::{FlutterCompositor, FlutterPlatformMessageCallback, FlutterRendererConfig};
use crate::manifest::BundleManifest;
use crate::surfaces::ManagedSurface;
use crate::wayland::WaylandState;

/// Triggers hot-reload on the Dart VM service via JSON-RPC over loopback HTTP.
pub fn hot_reload_dart(vm_url: &str) -> Result<(), String> {
    let base = vm_url.trim_end_matches('/');

    let get_vm_body = serde_json::json!({
        "jsonrpc": "2.0",
        "id": "1",
        "method": "getVM"
    });

    let vm_resp_reader = ureq::post(base)
        .timeout(Duration::from_secs(5))
        .set("Content-Type", "application/json")
        .send_string(&get_vm_body.to_string())
        .map_err(|e| format!("Failed to call getVM on Dart VM service: {}", e))?
        .into_reader();

    let vm_resp: serde_json::Value = serde_json::from_reader(vm_resp_reader)
        .map_err(|e| format!("Failed to parse getVM response: {}", e))?;

    let isolate_id = vm_resp["result"]["isolates"]
        .as_array()
        .and_then(|arr| arr.first())
        .and_then(|iso| iso["id"].as_str())
        .ok_or_else(|| "No isolate found in VM service response".to_string())?;

    let reload_body = serde_json::json!({
        "jsonrpc": "2.0",
        "id": "2",
        "method": "reloadSources",
        "params": {
            "isolateId": isolate_id
        }
    });

    let reload_resp_reader = ureq::post(base)
        .timeout(Duration::from_secs(5))
        .set("Content-Type", "application/json")
        .send_string(&reload_body.to_string())
        .map_err(|e| format!("Failed to call reloadSources on Dart VM service: {}", e))?
        .into_reader();

    let reload_resp: serde_json::Value = serde_json::from_reader(reload_resp_reader)
        .map_err(|e| format!("Failed to parse reloadSources response: {}", e))?;

    if let Some(success) = reload_resp["result"]["success"].as_bool() {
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

/// Triggers JIT reload: recompiles the Flutter bundle and triggers VM service hot reload.
pub fn trigger_jit_reload(project_dir: &Path, flutter_bin: &Path) -> Result<(), String> {
    crate::logging::info("Reload started", Some("instance"), None);

    // 1. Recompile bundle: flutter build bundle
    let mut cmd = std::process::Command::new(flutter_bin);
    for arg in FLUTTER_BUILD_BUNDLE_ARGS {
        cmd.arg(arg);
    }
    cmd.current_dir(project_dir);

    crate::logging::run_subprocess(&mut cmd, "flutter build bundle", "flutter")
        .map_err(|e| {
            crate::logging::error("Compilation failed during reload", Some("reload"), Some(&e));
            format!("Compilation failed: {}", e)
        })?;

    // 2. Request VM service reload
    if let Some(url) = get_vm_service_url() {
        hot_reload_dart(&url).inspect_err(|e| {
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

/// Triggers AOT reload: validates bundle, restarts engine, and reloads all views.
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

    // 1. Validate bundle
    BundleManifest::read_and_validate(bundle_dir).inspect_err(|e| {
        crate::logging::error(
            "Bundle validation failed during reload",
            Some("reload"),
            Some(e),
        );
    })?;

    let has_app_so = bundle_dir.join("app.so").exists() || bundle_dir.join("lib/libapp.so").exists();
    if !has_app_so {
        let err = format!("{}: missing app.so", bundle_dir.display());
        crate::logging::error(
            "Bundle validation failed during reload",
            Some("reload"),
            Some(&err),
        );
        return Err(err);
    }

    // 2. Stop current engine
    if let Some(engine) = state.engine.take() {
        drop(engine);
    }

    // 3. Re-initialize engine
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

    // 4. Re-add views for all existing surfaces
    for (&view_id, surface) in state.surfaces.iter() {
        let (w, h, scale) = match surface {
            ManagedSurface::Layer(s) => (s.width, s.height, s.scale),
            ManagedSurface::Window(s) => (s.width, s.height, s.scale),
            ManagedSurface::Popup(s) => (s.width, s.height, s.scale),
        };
        if let Some(ref engine) = state.engine {
            let _ = engine.add_view(view_id, w as usize, h as usize, scale);
        }
    }

    state.notify_outputs_changed();
    crate::logging::info("Reload finished", Some("instance"), None);
    Ok(())
}
