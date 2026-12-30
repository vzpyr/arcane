use std::os::raw::c_void;
use std::os::unix::net::UnixStream;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::Duration;

use crate::constants::FLUTTER_BUILD_BUNDLE_ARGS;
use crate::engine::{EngineConfig, FlutterEngineWrapper, VsyncCallback, get_vm_service_url};
use crate::flutter_sys::{
    FlutterCompositor, FlutterPlatformMessageCallback, FlutterRendererConfig,
};
use crate::manifest::BundleManifest;
use crate::wayland::WaylandState;

static RELOAD_SLOT: AtomicBool = AtomicBool::new(false);

pub enum ReloadMessage {
    JitHotReloaded {
        outcome: ReloadOutcome,
        client_stream: Option<UnixStream>,
    },
    JitReady {
        project_dir: PathBuf,
        assets_dir: PathBuf,
        client_stream: Option<UnixStream>,
    },
    AotReady {
        bundle_dir: PathBuf,
        client_stream: Option<UnixStream>,
    },
    Failed {
        error: String,
        client_stream: Option<UnixStream>,
    },
}

pub enum JitCompileAndReload {
    HotReloaded(ReloadOutcome),
    RestartRequired(PathBuf),
}

pub fn compile_and_reload_jit(
    project_dir: &Path,
    flutter_bin: &Path,
) -> Result<JitCompileAndReload, String> {
    let assets_dir = compile_jit_bundle(project_dir, flutter_bin)?;
    if let Some(vm_url) = get_vm_service_url() {
        match execute_jit_reload(&assets_dir, &vm_url) {
            Ok(outcome) => {
                match outcome {
                    ReloadOutcome::HotReload => {
                        crate::logging::info("Hot reload completed", Some("reload"), None);
                    }
                    ReloadOutcome::EngineRestart => {
                        crate::logging::info("Engine restart completed", Some("reload"), None);
                    }
                }
                return Ok(JitCompileAndReload::HotReloaded(outcome));
            }
            Err(e) => {
                crate::logging::warn(
                    "VM service reload failed, falling back to in-place engine restart",
                    Some("reload"),
                    Some(&e),
                );
            }
        }
    } else {
        crate::logging::warn(
            "VM service URL not available, falling back to in-place engine restart",
            Some("reload"),
            None,
        );
    }
    Ok(JitCompileAndReload::RestartRequired(assets_dir))
}

pub fn spawn_jit_reload_worker(
    project_dir: PathBuf,
    flutter_bin: PathBuf,
    tx: calloop::channel::Sender<ReloadMessage>,
    client_stream: Option<UnixStream>,
) {
    std::thread::spawn(move || {
        let reload_res = compile_and_reload_jit(&project_dir, &flutter_bin);
        match reload_res {
            Ok(JitCompileAndReload::HotReloaded(outcome)) => {
                let _ = tx.send(ReloadMessage::JitHotReloaded {
                    outcome,
                    client_stream,
                });
            }
            Ok(JitCompileAndReload::RestartRequired(assets_dir)) => {
                let _ = tx.send(ReloadMessage::JitReady {
                    project_dir,
                    assets_dir,
                    client_stream,
                });
            }
            Err(e) => {
                let _ = tx.send(ReloadMessage::Failed {
                    error: e,
                    client_stream,
                });
            }
        }
    });
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ReloadOutcome {
    HotReload,
    EngineRestart,
}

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

fn call_vm_rpc(
    base_url: &str,
    method: &str,
    params: serde_json::Value,
) -> Result<serde_json::Value, String> {
    let base = if base_url.ends_with('/') {
        base_url.to_string()
    } else {
        format!("{}/", base_url)
    };

    let post_body = serde_json::json!({
        "jsonrpc": "2.0",
        "id": 1,
        "method": method,
        "params": params,
    });

    if let Ok(body_str) = serde_json::to_string(&post_body)
        && let Ok(resp) = ureq::post(&base)
            .timeout(Duration::from_secs(5))
            .set("Content-Type", "application/json")
            .send_string(&body_str)
        && let Ok(json_resp) = serde_json::from_reader::<_, serde_json::Value>(resp.into_reader())
    {
        if let Some(err) = json_resp.get("error") {
            return Err(format!("VM service RPC error: {}", err));
        }
        if let Some(result) = json_resp.get("result") {
            return Ok(result.clone());
        }
        return Ok(json_resp);
    }

    let mut get_url = format!("{}{}", base, method);
    if let Some(map) = params.as_object()
        && !map.is_empty()
    {
        let mut query_parts = Vec::new();
        for (k, v) in map {
            let v_str = match v {
                serde_json::Value::String(s) => s.clone(),
                other => other.to_string(),
            };
            query_parts.push(format!("{}={}", k, url_encode_component(&v_str)));
        }
        get_url.push('?');
        get_url.push_str(&query_parts.join("&"));
    }

    let resp_reader = ureq::get(&get_url)
        .timeout(Duration::from_secs(5))
        .call()
        .map_err(|e| format!("Failed to call {} on VM service: {}", method, e))?
        .into_reader();

    let json_resp: serde_json::Value = serde_json::from_reader(resp_reader)
        .map_err(|e| format!("Failed to parse {} response: {}", method, e))?;

    if let Some(err) = json_resp.get("error") {
        return Err(format!("VM service RPC error: {}", err));
    }
    if let Some(result) = json_resp.get("result") {
        return Ok(result.clone());
    }
    Ok(json_resp)
}

pub fn compile_jit_bundle(project_dir: &Path, flutter_bin: &Path) -> Result<PathBuf, String> {
    crate::logging::info("Compilation started", Some("reload"), None);

    let slot = RELOAD_SLOT.fetch_xor(true, Ordering::SeqCst);
    let slot_name = if slot {
        "build/reload_assets_a"
    } else {
        "build/reload_assets_b"
    };
    let target_assets_dir = project_dir.join(slot_name);
    let _ = std::fs::create_dir_all(&target_assets_dir);

    let mut cmd = std::process::Command::new(flutter_bin);
    for arg in FLUTTER_BUILD_BUNDLE_ARGS {
        cmd.arg(arg);
    }
    cmd.arg(format!("--asset-dir={}", target_assets_dir.display()));
    cmd.current_dir(project_dir);

    if let Err(e) = crate::logging::run_subprocess(&mut cmd, "flutter build bundle", "flutter") {
        crate::logging::error("Compilation failed during reload", Some("reload"), Some(&e));
        return Err(format!("Compilation failed: {}", e));
    }

    crate::logging::info("Compilation finished", Some("reload"), None);
    Ok(target_assets_dir)
}

fn hot_reload_dart(vm_url: &str, isolate_id: &str, kernel_uri: &str) -> Result<(), String> {
    let reload_params = serde_json::json!({
        "isolateId": isolate_id,
        "rootLibUri": kernel_uri,
    });

    let reload_resp = call_vm_rpc(vm_url, "reloadSources", reload_params)?;

    if let Some(notices) = reload_resp.get("notices").and_then(|v| v.as_array()) {
        for notice in notices {
            if let Some(msg) = notice.get("message").and_then(|v| v.as_str()) {
                crate::logging::warn("VM reload notice", Some("reload"), Some(msg));
            }
        }
    }

    let success = reload_resp
        .get("success")
        .and_then(|v| v.as_bool())
        .unwrap_or(false);

    if !success {
        let details = reload_resp
            .get("notices")
            .and_then(|v| v.as_array())
            .map(|arr| {
                arr.iter()
                    .filter_map(|v| v.get("message").and_then(|m| m.as_str()))
                    .collect::<Vec<_>>()
                    .join("\n")
            })
            .unwrap_or_else(|| "rejected by Dart VM".to_string());
        return Err(format!("Hot reload rejected: {}", details));
    }

    let reassemble_params = serde_json::json!({
        "isolateId": isolate_id,
    });
    call_vm_rpc(vm_url, "ext.flutter.reassemble", reassemble_params)
        .map_err(|e| format!("Hot reload applied but reassemble failed: {}", e))?;

    Ok(())
}

pub fn execute_jit_reload(assets_dir: &Path, vm_url: &str) -> Result<ReloadOutcome, String> {
    let views_resp = call_vm_rpc(vm_url, "_flutter.listViews", serde_json::json!({}))?;
    let isolate_id = views_resp
        .get("views")
        .and_then(|v| v.as_array())
        .and_then(|arr| arr.first())
        .and_then(|view| view.get("isolate"))
        .and_then(|iso| iso.get("id"))
        .and_then(|id| id.as_str())
        .ok_or_else(|| "No running Flutter isolate found in VM service".to_string())?
        .to_string();

    let kernel_blob = assets_dir.join("kernel_blob.bin");
    if !kernel_blob.exists() {
        return Err(format!("{}: missing kernel_blob.bin", assets_dir.display()));
    }
    let abs_kernel = kernel_blob.canonicalize().unwrap_or(kernel_blob.clone());
    let kernel_uri = format!("file://{}", abs_kernel.display());

    hot_reload_dart(vm_url, &isolate_id, &kernel_uri)?;
    Ok(ReloadOutcome::HotReload)
}

#[allow(clippy::too_many_arguments)]
pub fn recreate_engine(
    state: &mut WaylandState,
    engine_config: &EngineConfig,
    renderer_config: &FlutterRendererConfig,
    compositor: &FlutterCompositor,
    platform_message_callback: FlutterPlatformMessageCallback,
    vsync_callback: VsyncCallback,
    state_ptr: *mut c_void,
) -> Result<(), String> {
    let shutdown_acknowledged = state.shutdown_acknowledged.clone();
    shutdown_acknowledged.store(false, std::sync::atomic::Ordering::Release);
    if let Some(engine) = &state.engine {
        let encoded = crate::bridge::StandardMethodCodec::encode_method_call(
            "shutdown",
            &crate::bridge::Value::Null,
        );
        engine.send_platform_message("arcane", &encoded);
    }
    if let Some(engine_handle) = state.engine.as_ref().map(|e| e.handle) {
        let deadline = std::time::Instant::now() + Duration::from_secs(5);
        while !shutdown_acknowledged.load(std::sync::atomic::Ordering::Acquire)
            && std::time::Instant::now() < deadline
        {
            let _ = state.task_runner.run_ready_tasks(engine_handle);
            std::thread::sleep(Duration::from_millis(1));
        }
        if !shutdown_acknowledged.load(std::sync::atomic::Ordering::Acquire) {
            crate::logging::warn(
                "Timed out waiting for Dart shutdown acknowledgment during reload",
                Some("reload"),
                None,
            );
        }
    }
    if let Some(engine) = state.engine.take() {
        drop(engine);
    }

    let view_ids: Vec<i64> = state.surfaces.iter().map(|(&id, _)| id).collect();
    for view_id in view_ids {
        state.surfaces.remove(view_id);
        state.render_backend.destroy_surface(view_id);
        state.cleanup_keyboard_shortcuts_inhibitors(view_id);
    }
    state.solid_layers.clear();
    let _ = state.conn.flush();

    state.task_runner.clear_tasks();
    state.vsync_batons.clear();
    state.pending_frame_surfaces.clear();
    state.last_frame_callback_request = None;
    state.last_vsync_instant = None;
    state.vsync_deadline = None;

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
            "Failed to re-initialize engine during restart",
            Some("reload"),
            Some(e),
        );
    })?;

    state.set_engine(new_engine);
    state.notify_outputs_changed();
    Ok(())
}

#[allow(clippy::too_many_arguments)]
pub fn apply_jit_reload(
    _project_dir: &Path,
    assets_dir: &Path,
    state: &mut WaylandState,
    engine_config: &EngineConfig,
    renderer_config: &FlutterRendererConfig,
    compositor: &FlutterCompositor,
    platform_message_callback: FlutterPlatformMessageCallback,
    vsync_callback: VsyncCallback,
    state_ptr: *mut c_void,
) -> Result<ReloadOutcome, String> {
    if state.active_lock.is_some() {
        return Err("Cannot reload while the session is locked".to_string());
    }

    let mut updated_config = engine_config.clone();
    if let Some(assets_str) = assets_dir.to_str() {
        updated_config.assets_path = assets_str.to_string();
    }

    recreate_engine(
        state,
        &updated_config,
        renderer_config,
        compositor,
        platform_message_callback,
        vsync_callback,
        state_ptr,
    )?;

    crate::logging::info("In-place engine restart completed", Some("reload"), None);
    Ok(ReloadOutcome::EngineRestart)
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
    state_ptr: *mut c_void,
) -> Result<(), String> {
    crate::logging::info("AOT reload started", Some("instance"), None);

    if state.active_lock.is_some() {
        return Err("Cannot reload while the session is locked".to_string());
    }

    if !crate::env::is_aot_supported() {
        let err = "AOT mode requires an AOT-capable release engine binary; the loaded engine is in debug/JIT mode";
        crate::logging::error(
            "AOT mode is not supported by the loaded Flutter engine",
            Some("engine"),
            Some(err),
        );
        return Err(format!(
            "AOT mode is not supported by the loaded Flutter engine: {}",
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

    let assets_dir = if bundle_dir.join("flutter_assets").exists() {
        bundle_dir.join("flutter_assets")
    } else {
        bundle_dir.to_path_buf()
    };
    let aot_lib_path = if bundle_dir.join("app.so").exists() {
        bundle_dir.join("app.so")
    } else {
        bundle_dir.join("lib/libapp.so")
    };
    let icu_data_path = if bundle_dir.join("icudtl.dat").exists() {
        bundle_dir.join("icudtl.dat")
    } else {
        PathBuf::from(&engine_config.icu_data_path)
    };

    let mut reload_config = engine_config.clone();
    reload_config.assets_path = assets_dir.to_string_lossy().into_owned();
    reload_config.aot_lib_path = Some(aot_lib_path.to_string_lossy().into_owned());
    reload_config.icu_data_path = icu_data_path.to_string_lossy().into_owned();

    recreate_engine(
        state,
        &reload_config,
        renderer_config,
        compositor,
        platform_message_callback,
        vsync_callback,
        state_ptr,
    )?;

    crate::logging::info("AOT reload finished", Some("instance"), None);
    Ok(())
}
