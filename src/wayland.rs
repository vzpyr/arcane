use std::collections::HashMap;
use std::io::{Read, Write};
use std::os::fd::BorrowedFd;
use std::os::raw::c_void;
use std::sync::Arc;

use smithay_client_toolkit::{
    background_effect::{BackgroundEffectHandler, BackgroundEffectState},
    compositor::{CompositorHandler, CompositorState, FrameCallbackData, Region},
    data_device_manager::{
        DataDeviceManagerState, WritePipe,
        data_device::{DataDevice, DataDeviceData, DataDeviceHandler},
        data_offer::{DataOfferHandler, DragOffer},
        data_source::{CopyPasteSource, DataSourceHandler},
    },
    delegate_registry,
    output::{OutputHandler, OutputState},
    registry::{ProvidesRegistryState, RegistryState},
    registry_handlers,
    seat::{
        Capability, SeatHandler, SeatState,
        keyboard::{KeyEvent, KeyboardHandler, Modifiers, RawModifiers},
        pointer::{PointerEvent, PointerEventKind, PointerHandler},
    },
    shell::{
        WaylandSurface,
        wlr_layer::{
            KeyboardInteractivity, Layer, LayerShell, LayerShellHandler, LayerSurface,
            LayerSurfaceConfigure,
        },
        xdg::{
            XdgPositioner, XdgShell, XdgSurface,
            popup::{Popup, PopupConfigure, PopupHandler},
            window::{DecorationMode, Window, WindowConfigure, WindowDecorations, WindowHandler},
        },
    },
    shm::{Shm, ShmHandler},
};
use wayland_client::{
    Connection, Proxy, QueueHandle,
    protocol::{
        wl_data_device::WlDataDevice,
        wl_data_device_manager::DndAction,
        wl_data_source::WlDataSource,
        wl_keyboard, wl_output, wl_pointer, wl_seat,
        wl_surface::{self, WlSurface},
    },
};

use crate::bridge::{StandardMethodCodec, Value};
use crate::clipboard::{
    DataControlOfferData, DataControlSourceData, create_pipe, read_pipe_string,
};
use crate::engine::{FlutterEngineWrapper, TaskRunnerState};
use crate::flutter_sys::*;
use crate::foreign_toplevel::{ForeignToplevelManager, ToplevelHandleData, ToplevelSnapshot};
use crate::gamma::{GammaControlData, GammaManager, OutputGammaState, write_gamma_memfd};
use crate::input::{InputState, TextInputState, byte_to_utf16_offset, utf16_to_byte_offset};
use crate::outputs::collect_outputs;
use crate::render::RenderBackend;
use crate::surfaces::{
    LayerSurfaceState, LockSurfaceState, ManagedSurface, PopupSurfaceState, SurfaceManager,
    WindowSurfaceState, WlEdges, validate_layer_config,
};
use smithay_client_toolkit::shm::raw::RawPool;
use wayland_protocols::ext::session_lock::v1::client::{
    ext_session_lock_manager_v1::ExtSessionLockManagerV1,
    ext_session_lock_surface_v1::{self, ExtSessionLockSurfaceV1},
    ext_session_lock_v1::{self, ExtSessionLockV1},
};
use wayland_protocols::wp::cursor_shape::v1::client::{
    wp_cursor_shape_device_v1::{Shape, WpCursorShapeDeviceV1},
    wp_cursor_shape_manager_v1::WpCursorShapeManagerV1,
};
use wayland_protocols::wp::fractional_scale::v1::client::{
    wp_fractional_scale_manager_v1::WpFractionalScaleManagerV1,
    wp_fractional_scale_v1::{self, WpFractionalScaleV1},
};
use wayland_protocols::wp::viewporter::client::{
    wp_viewport::WpViewport, wp_viewporter::WpViewporter,
};
use wayland_protocols::xdg::activation::v1::client::{
    xdg_activation_token_v1::{self, XdgActivationTokenV1},
    xdg_activation_v1::XdgActivationV1,
};
use wayland_protocols::xdg::shell::client::xdg_positioner;
use wayland_protocols_wlr::data_control::v1::client::{
    zwlr_data_control_device_v1::{self, ZwlrDataControlDeviceV1},
    zwlr_data_control_manager_v1::ZwlrDataControlManagerV1,
    zwlr_data_control_offer_v1::{self, ZwlrDataControlOfferV1},
    zwlr_data_control_source_v1::{self, ZwlrDataControlSourceV1},
};
use wayland_protocols_wlr::foreign_toplevel::v1::client::{
    zwlr_foreign_toplevel_handle_v1::{self, ZwlrForeignToplevelHandleV1},
    zwlr_foreign_toplevel_manager_v1::{self, ZwlrForeignToplevelManagerV1},
};
use wayland_protocols_wlr::gamma_control::v1::client::{
    zwlr_gamma_control_manager_v1::ZwlrGammaControlManagerV1,
    zwlr_gamma_control_v1::{self, ZwlrGammaControlV1},
};
use wayland_protocols_wlr::screencopy::v1::client::{
    zwlr_screencopy_frame_v1::{self, ZwlrScreencopyFrameV1},
    zwlr_screencopy_manager_v1::ZwlrScreencopyManagerV1,
};

#[derive(Debug, Clone)]
pub struct FractionalScaleData {
    pub view_id: i64,
}

#[derive(Debug, Clone)]
pub struct ActivationTokenData {
    pub response_handle: usize,
}

#[derive(Debug, Clone)]
pub struct LockSurfaceData {
    pub view_id: i64,
}

#[derive(Debug, Clone)]
pub struct ScreencopyFrameData {
    pub id: u32,
}

pub struct ScreencopyFrameState {
    pub frame: ZwlrScreencopyFrameV1,
    pub pool: Option<RawPool>,
    pub buffer: Option<wayland_client::protocol::wl_buffer::WlBuffer>,
    pub width: u32,
    pub height: u32,
    pub stride: u32,
    pub format: wayland_client::protocol::wl_shm::Format,
    pub response_handle: usize,
}

pub struct WaylandState {
    pub conn: Connection,
    pub qh: QueueHandle<WaylandState>,
    pub registry_state: RegistryState,
    pub seat_state: SeatState,
    pub output_state: OutputState,
    pub compositor_state: CompositorState,
    pub shm: Shm,
    pub layer_shell: Option<LayerShell>,
    pub xdg_shell: Option<XdgShell>,
    pub fractional_scale_manager: Option<WpFractionalScaleManagerV1>,
    pub viewporter: Option<WpViewporter>,
    pub cursor_shape_manager: Option<WpCursorShapeManagerV1>,
    pub cursor_shape_device: Option<WpCursorShapeDeviceV1>,
    pub current_cursor_shape: Option<Shape>,
    pub last_pointer_enter_serial: Option<u32>,
    pub xdg_activation: Option<XdgActivationV1>,
    pub session_lock_manager: Option<ExtSessionLockManagerV1>,
    pub active_lock: Option<ExtSessionLockV1>,
    pub screencopy_manager: Option<ZwlrScreencopyManagerV1>,
    pub active_screencopies: HashMap<u32, ScreencopyFrameState>,
    pub next_screencopy_id: u32,
    pub background_effect_state: BackgroundEffectState,
    pub data_device_manager_state: Option<DataDeviceManagerState>,
    pub data_device: Option<DataDevice>,
    pub current_copy_source: Option<CopyPasteSource>,
    pub data_control_manager: Option<ZwlrDataControlManagerV1>,
    pub data_control_device: Option<ZwlrDataControlDeviceV1>,
    pub current_data_control_offer: Option<ZwlrDataControlOfferV1>,
    pub current_data_control_source: Option<ZwlrDataControlSourceV1>,
    pub gamma_manager: GammaManager,
    pub foreign_toplevel_manager: ForeignToplevelManager,

    pub surfaces: SurfaceManager,
    pub render_backend: Box<dyn RenderBackend>,
    pub engine: Option<FlutterEngineWrapper>,
    pub task_runner: Arc<TaskRunnerState>,
    pub input_state: InputState,
    pub text_input: TextInputState,
    pub clipboard: String,
    pub current_modifiers: Modifiers,
    pub loop_handle: Option<calloop::LoopHandle<'static, WaylandState>>,

    pub vsync_batons: Vec<isize>,
    pub vsync_paused: bool,
    pub pending_frame_callback: bool,
    pub last_frame_callback_request: Option<std::time::Instant>,
    pub has_presented: bool,
    pub seat: Option<wl_seat::WlSeat>,
    pub pointer: Option<wl_pointer::WlPointer>,
    pub keyboard: Option<wl_keyboard::WlKeyboard>,
    pub last_pointer_button_serial: Option<u32>,
    pub last_keyboard_serial: Option<u32>,
    pub exit: bool,
}

impl WaylandState {
    #[allow(clippy::too_many_arguments)]
    pub fn new(
        conn: Connection,
        qh: QueueHandle<WaylandState>,
        registry_state: RegistryState,
        seat_state: SeatState,
        output_state: OutputState,
        compositor_state: CompositorState,
        shm: Shm,
        layer_shell: Option<LayerShell>,
        xdg_shell: Option<XdgShell>,
        fractional_scale_manager: Option<WpFractionalScaleManagerV1>,
        viewporter: Option<WpViewporter>,
        cursor_shape_manager: Option<WpCursorShapeManagerV1>,
        xdg_activation: Option<XdgActivationV1>,
        session_lock_manager: Option<ExtSessionLockManagerV1>,
        screencopy_manager: Option<ZwlrScreencopyManagerV1>,
        background_effect_state: BackgroundEffectState,
        data_device_manager_state: Option<DataDeviceManagerState>,
        data_control_manager: Option<ZwlrDataControlManagerV1>,
        gamma_control_manager: Option<ZwlrGammaControlManagerV1>,
        foreign_toplevel_manager: Option<ZwlrForeignToplevelManagerV1>,
        render_backend: Box<dyn RenderBackend>,
        task_runner: Arc<TaskRunnerState>,
    ) -> Self {
        Self {
            conn,
            qh,
            registry_state,
            seat_state,
            output_state,
            compositor_state,
            shm,
            layer_shell,
            xdg_shell,
            fractional_scale_manager,
            viewporter,
            cursor_shape_manager,
            cursor_shape_device: None,
            current_cursor_shape: None,
            last_pointer_enter_serial: None,
            xdg_activation,
            session_lock_manager,
            active_lock: None,
            screencopy_manager,
            active_screencopies: HashMap::new(),
            next_screencopy_id: 1,
            background_effect_state,
            data_device_manager_state,
            data_device: None,
            current_copy_source: None,
            data_control_manager,
            data_control_device: None,
            current_data_control_offer: None,
            current_data_control_source: None,
            gamma_manager: GammaManager::new(gamma_control_manager),
            foreign_toplevel_manager: ForeignToplevelManager::new(foreign_toplevel_manager),
            surfaces: SurfaceManager::new(),
            render_backend,
            engine: None,
            task_runner,
            input_state: InputState::new(),
            text_input: TextInputState::new(),
            clipboard: String::new(),
            current_modifiers: Modifiers::default(),
            loop_handle: None,
            vsync_batons: Vec::new(),
            vsync_paused: false,
            pending_frame_callback: false,
            last_frame_callback_request: None,
            has_presented: false,
            seat: None,
            pointer: None,
            keyboard: None,
            last_pointer_button_serial: None,
            last_keyboard_serial: None,
            exit: false,
        }
    }

    pub fn shutdown(&mut self) {
        if self.exit {
            return;
        }
        self.exit = true;
        crate::logging::info("Shutting down instance", Some("instance"), None);
        self.surfaces.clear();
        if let Some(engine) = self.engine.take() {
            drop(engine);
        }
        self.gamma_manager.controls.clear();
    }

    pub fn handle_scale_changed(&mut self, view_id: i64, new_scale: f64) {
        if let Some(surface) = self.surfaces.get_mut(view_id) {
            let (old_scale, width, height) = match surface {
                ManagedSurface::Layer(state) => {
                    let old = state.scale;
                    state.scale = new_scale;
                    (old, state.width, state.height)
                }
                ManagedSurface::Window(state) => {
                    let old = state.scale;
                    state.scale = new_scale;
                    (old, state.width, state.height)
                }
                ManagedSurface::Popup(state) => {
                    let old = state.scale;
                    state.scale = new_scale;
                    (old, state.width, state.height)
                }
                ManagedSurface::Lock(state) => {
                    let old = state.scale;
                    state.scale = new_scale;
                    (old, state.width, state.height)
                }
            };

            if (old_scale - new_scale).abs() > 0.0001 {
                crate::logging::debug(
                    "Surface scale changed",
                    Some("view"),
                    Some(&format!(
                        "view_id: {}, old: {}, new: {}",
                        view_id, old_scale, new_scale
                    )),
                );

                let phys_w = ((width as f64) * new_scale).round() as usize;
                let phys_h = ((height as f64) * new_scale).round() as usize;

                let _ = self
                    .render_backend
                    .resize_surface(view_id, width, height, new_scale);

                if let Some(engine) = &self.engine {
                    engine.send_window_metrics(view_id, phys_w, phys_h, new_scale);
                }
            }
        }
    }

    pub fn set_engine(&mut self, engine: FlutterEngineWrapper) {
        self.engine = Some(engine);
    }

    pub fn send_custom_message(&self, message: &str, payload: Option<&str>) -> Result<(), String> {
        if let Some(engine) = &self.engine {
            let map = vec![
                (
                    Value::String("message".to_string()),
                    Value::String(message.to_string()),
                ),
                (
                    Value::String("name".to_string()),
                    Value::String(message.to_string()),
                ),
                (
                    Value::String("payload".to_string()),
                    match payload {
                        Some(p) => Value::String(p.to_string()),
                        None => Value::Null,
                    },
                ),
            ];
            let encoded =
                StandardMethodCodec::encode_method_call("customMessage", &Value::Map(map));
            engine.send_platform_message("arcane", &encoded);
            Ok(())
        } else {
            Err("Flutter engine is not running".to_string())
        }
    }

    pub fn on_vsync_request(&mut self, baton: isize) {
        let Some(engine_handle) = self.engine.as_ref().map(|e| e.handle) else {
            return;
        };

        if self.vsync_paused {
            self.vsync_batons.push(baton);
            return;
        }

        if !self.has_presented || self.surfaces.is_empty() {
            let now = unsafe { FlutterEngineGetCurrentTime() };
            unsafe {
                FlutterEngineOnVsync(engine_handle, baton, now, now + 16_666_666);
            }
            return;
        }

        if self.pending_frame_callback
            && let Some(req_time) = self.last_frame_callback_request
            && req_time.elapsed() > std::time::Duration::from_millis(32)
        {
            self.flush_vsync();
        }

        if !self.pending_frame_callback {
            let now = unsafe { FlutterEngineGetCurrentTime() };
            unsafe {
                FlutterEngineOnVsync(engine_handle, baton, now, now + 16_666_666);
            }
        } else {
            self.vsync_batons.push(baton);
        }
    }

    pub fn flush_vsync(&mut self) {
        self.pending_frame_callback = false;
        self.last_frame_callback_request = None;
        let now = unsafe { FlutterEngineGetCurrentTime() };
        let target = now + 16_666_666;
        if let Some(engine) = &self.engine {
            for baton in self.vsync_batons.drain(..) {
                unsafe {
                    FlutterEngineOnVsync(engine.handle, baton, now, target);
                }
            }
        }
    }

    pub fn pause_vsync(&mut self) {
        self.vsync_paused = true;
    }

    pub fn resume_vsync(&mut self) {
        self.vsync_paused = false;
        self.flush_vsync();
    }

    pub fn create_backing_store(
        &mut self,
        config: &FlutterBackingStoreConfig,
        backing_store_out: &mut FlutterBackingStore,
    ) -> bool {
        let state_ptr = self as *mut WaylandState as *mut c_void;
        self.render_backend
            .create_backing_store(config, backing_store_out, state_ptr)
    }

    pub fn collect_backing_store(&mut self, renderer: &FlutterBackingStore) -> bool {
        self.render_backend.collect_backing_store(renderer)
    }

    pub fn present_view(&mut self, present_info: &FlutterPresentViewInfo) -> bool {
        let view_id = present_info.view_id;

        if view_id == 0 {
            return true;
        }

        if let Some(surface) = self.surfaces.get(view_id) {
            if self.active_lock.is_some() && !matches!(surface, ManagedSurface::Lock(_)) {
                return true;
            }

            let wl_surface = surface.wl_surface().clone();
            self.render_backend.present(view_id);
            self.has_presented = true;

            wl_surface.frame(&self.qh, FrameCallbackData(wl_surface.clone()));
            self.pending_frame_callback = true;
            self.last_frame_callback_request = Some(std::time::Instant::now());

            wl_surface.commit();
            let _ = self.conn.flush();
            crate::logging::trace(
                "Presented view",
                Some("view"),
                Some(&format!("view_id: {}", view_id)),
            );
            true
        } else {
            true
        }
    }

    pub fn handle_platform_message(
        &mut self,
        channel: &str,
        data: &[u8],
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if channel == "flutter/textinput" {
            self.handle_text_input_message(data, response_handle);
            return;
        }

        if channel == "flutter/mousecursor" {
            self.handle_mouse_cursor_message(data, response_handle);
            return;
        }

        if channel == "flutter/platform" {
            self.handle_platform_channel_message(data, response_handle);
            return;
        }

        if channel != "arcane" {
            if let Some(engine) = &self.engine
                && !response_handle.is_null()
            {
                let empty_reply = b"";
                engine.send_platform_message_response(response_handle, empty_reply);
            }
            return;
        }

        let call = match StandardMethodCodec::decode_method_call(data) {
            Ok(c) => c,
            Err(e) => {
                crate::logging::error(
                    "Failed to decode method call",
                    Some("bridge"),
                    Some(&format!("channel: arcane, error: {}", e)),
                );
                return;
            }
        };

        match call.method.as_str() {
            "createLayerSurface" => self.handle_create_layer_surface(call.args, response_handle),
            "updateLayerSurface" => self.handle_update_layer_surface(call.args, response_handle),
            "createWindow" => self.handle_create_window(call.args, response_handle),
            "updateWindow" => self.handle_update_window(call.args, response_handle),
            "createPopup" => self.handle_create_popup(call.args, response_handle),
            "updatePopup" => self.handle_update_popup(call.args, response_handle),
            "destroySurface" => self.handle_destroy_surface(call.args, response_handle),
            "setInputRegions" => self.handle_set_input_regions(call.args, response_handle),
            "setBlurRegions" => self.handle_set_blur_regions(call.args, response_handle),
            "startWindowDrag" => self.handle_start_window_drag(call.args, response_handle),
            "setCursorShape" => self.handle_set_cursor_shape(call.args, response_handle),
            "requestActivationToken" => {
                self.handle_request_activation_token(call.args, response_handle)
            }
            "activateSurface" => self.handle_activate_surface(call.args, response_handle),
            "getOutputs" => self.handle_get_outputs(response_handle),
            "acquireSessionLock" => self.handle_acquire_session_lock(response_handle),
            "createLockSurface" => self.handle_create_lock_surface(call.args, response_handle),
            "unlockSession" => self.handle_unlock_session(response_handle),
            "captureOutput" => self.handle_capture_output(call.args, response_handle),
            "getGlobalClipboardText" => self.handle_get_global_clipboard_text(response_handle),
            "setGlobalClipboardText" => {
                self.handle_set_global_clipboard_text(call.args, response_handle)
            }
            "gammaGetSize" => self.handle_gamma_get_size(call.args, response_handle),
            "gammaSetRamps" => self.handle_gamma_set_ramps(call.args, response_handle),
            "gammaReset" => self.handle_gamma_reset(call.args, response_handle),
            "foreignToplevelGetList" => self.handle_foreign_toplevel_get_list(response_handle),
            "foreignToplevelActivate" => {
                self.handle_foreign_toplevel_activate(call.args, response_handle)
            }
            "foreignToplevelSetMaximized" => {
                self.handle_foreign_toplevel_set_maximized(call.args, response_handle)
            }
            "foreignToplevelSetMinimized" => {
                self.handle_foreign_toplevel_set_minimized(call.args, response_handle)
            }
            "foreignToplevelSetFullscreen" => {
                self.handle_foreign_toplevel_set_fullscreen(call.args, response_handle)
            }
            "foreignToplevelClose" => {
                self.handle_foreign_toplevel_close(call.args, response_handle)
            }
            "foreignToplevelSetRectangle" => {
                self.handle_foreign_toplevel_set_rectangle(call.args, response_handle)
            }
            "setScrollSpeedMultiplier" | "setScrollMultiplier" => {
                self.handle_set_scroll_speed_multiplier(call.args, response_handle)
            }
            other => {
                crate::logging::warn(
                    "Ignored unknown method on arcane channel",
                    Some("bridge"),
                    Some(other),
                );
                if let Some(engine) = &self.engine {
                    let err = StandardMethodCodec::encode_error_envelope(
                        "UNIMPLEMENTED",
                        &format!("Method '{}' is not implemented", other),
                        &Value::Null,
                    );
                    engine.send_platform_message_response(response_handle, &err);
                }
            }
        }
    }

    pub fn handle_text_input_message(
        &mut self,
        data: &[u8],
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if let Ok(v) = serde_json::from_slice::<serde_json::Value>(data) {
            let method = v.get("method").and_then(|m| m.as_str()).unwrap_or("");
            let args = v.get("args");
            crate::logging::trace("Received text input method", Some("bridge"), Some(method));
            match method {
                "TextInput.setClient" => {
                    if let Some(arr) = args.and_then(|a| a.as_array())
                        && let Some(id) = arr.first().and_then(|i| i.as_i64())
                    {
                        self.text_input.client_id = Some(id);
                        if let Some(config) = arr.get(1)
                            && let Some(action) = config.get("inputAction").and_then(|a| a.as_str())
                        {
                            self.text_input.input_action = action.to_string();
                        }
                    }
                }
                "TextInput.setEditingState" => {
                    if let Some(map) = args {
                        if let Some(text) = map.get("text").and_then(|t| t.as_str()) {
                            self.text_input.text = text.to_string();
                        }
                        if let Some(base) = map.get("selectionBase").and_then(|b| b.as_u64()) {
                            self.text_input.selection_base = base as usize;
                        }
                        if let Some(extent) = map.get("selectionExtent").and_then(|e| e.as_u64()) {
                            self.text_input.selection_extent = extent as usize;
                        }
                    }
                }
                "TextInput.clearClient" => {
                    self.text_input.client_id = None;
                }
                "TextInput.show" | "TextInput.hide" => {}
                _ => {}
            }
        }
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let empty_reply = b"[null]";
            engine.send_platform_message_response(response_handle, empty_reply);
        }
    }

    pub fn send_text_input_update(&self) {
        let Some(client_id) = self.text_input.client_id else {
            return;
        };
        let Some(engine) = &self.engine else {
            return;
        };
        let payload = serde_json::json!({
            "method": "TextInputClient.updateEditingState",
            "args": [
                client_id,
                {
                    "text": self.text_input.text,
                    "selectionBase": self.text_input.selection_base,
                    "selectionExtent": self.text_input.selection_extent,
                    "selectionAffinity": "TextAffinity.downstream",
                    "selectionIsDirectional": false,
                    "composingBase": -1,
                    "composingExtent": -1
                }
            ]
        });
        if let Ok(msg) = serde_json::to_string(&payload) {
            engine.send_platform_message("flutter/textinput", msg.as_bytes());
        }
    }

    pub fn send_text_input_action(&self) {
        let Some(client_id) = self.text_input.client_id else {
            return;
        };
        let Some(engine) = &self.engine else {
            return;
        };
        let action = if self.text_input.input_action.is_empty() {
            "TextInputAction.done"
        } else {
            &self.text_input.input_action
        };
        let payload = serde_json::json!({
            "method": "TextInputClient.performAction",
            "args": [client_id, action]
        });
        if let Ok(msg) = serde_json::to_string(&payload) {
            engine.send_platform_message("flutter/textinput", msg.as_bytes());
        }
    }

    pub fn handle_platform_channel_message(
        &mut self,
        data: &[u8],
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if let Ok(v) = serde_json::from_slice::<serde_json::Value>(data) {
            let method = v.get("method").and_then(|m| m.as_str()).unwrap_or("");
            let args = v.get("args");
            crate::logging::trace(
                "Received platform channel method",
                Some("bridge"),
                Some(method),
            );
            let response_json = match method {
                "Clipboard.setData" => {
                    if let Some(text) = args.and_then(|a| a.get("text")).and_then(|t| t.as_str()) {
                        self.set_clipboard_text(text.to_string());
                    }
                    serde_json::json!([null])
                }
                "Clipboard.getData" => {
                    let text = self.get_clipboard_text();
                    serde_json::json!([{"text": text}])
                }
                "Clipboard.hasStrings" => {
                    serde_json::json!([{"value": self.has_clipboard_strings()}])
                }
                _ => serde_json::json!([null]),
            };

            if let Some(engine) = &self.engine
                && !response_handle.is_null()
            {
                let reply_str = serde_json::to_string(&response_json).unwrap();
                engine.send_platform_message_response(response_handle, reply_str.as_bytes());
            }
        } else if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            engine.send_platform_message_response(response_handle, b"[null]");
        }
    }

    pub fn handle_text_input_key(&mut self, keysym: u32, utf8: Option<&String>) {
        if self.text_input.client_id.is_none() {
            return;
        }

        match keysym {
            0xff08 => {
                if self.text_input.backspace() {
                    self.send_text_input_update();
                }
            }
            0xffff => {
                if self.text_input.delete() {
                    self.send_text_input_update();
                }
            }
            0xff0d | 0xff8d => {
                self.send_text_input_action();
            }
            0xff51 => {
                let total_utf16 = self.text_input.text.encode_utf16().count();
                let current_utf16 = self.text_input.selection_base.min(total_utf16);
                if current_utf16 > 0 {
                    let start_byte = utf16_to_byte_offset(&self.text_input.text, current_utf16);
                    let prev_byte = self.text_input.text[..start_byte]
                        .char_indices()
                        .last()
                        .map(|(idx, _)| idx)
                        .unwrap_or(0);
                    let new_utf16 = byte_to_utf16_offset(&self.text_input.text, prev_byte);
                    self.text_input.selection_base = new_utf16;
                    self.text_input.selection_extent = new_utf16;
                    self.send_text_input_update();
                }
            }
            0xff53 => {
                let total_utf16 = self.text_input.text.encode_utf16().count();
                let current_utf16 = self.text_input.selection_base.min(total_utf16);
                if current_utf16 < total_utf16 {
                    let start_byte = utf16_to_byte_offset(&self.text_input.text, current_utf16);
                    if let Some(ch) = self.text_input.text[start_byte..].chars().next() {
                        let new_utf16 = current_utf16 + ch.len_utf16();
                        self.text_input.selection_base = new_utf16;
                        self.text_input.selection_extent = new_utf16;
                        self.send_text_input_update();
                    }
                }
            }
            0xff50 => {
                self.text_input.selection_base = 0;
                self.text_input.selection_extent = 0;
                self.send_text_input_update();
            }
            0xff57 => {
                let total_utf16 = self.text_input.text.encode_utf16().count();
                self.text_input.selection_base = total_utf16;
                self.text_input.selection_extent = total_utf16;
                self.send_text_input_update();
            }
            _ => {
                if let Some(s) = utf8
                    && !s.is_empty()
                    && s.chars().all(|c| !c.is_control() || c == '\t')
                {
                    self.text_input.insert_text(s);
                    self.send_text_input_update();
                }
            }
        }
    }

    pub fn send_raw_key_event(
        &self,
        type_: &str,
        raw_code: u32,
        keysym: u32,
        utf8: Option<&String>,
    ) {
        let Some(engine) = &self.engine else {
            return;
        };
        let mut gtk_mods: i64 = 0;
        if self.current_modifiers.shift {
            gtk_mods |= 1 << 0;
        }
        if self.current_modifiers.caps_lock {
            gtk_mods |= 1 << 1;
        }
        if self.current_modifiers.ctrl {
            gtk_mods |= 1 << 2;
        }
        if self.current_modifiers.alt {
            gtk_mods |= 1 << 3;
        }
        if self.current_modifiers.logo {
            gtk_mods |= 1 << 26;
        }

        let logical = crate::input::xkb_to_logical_key(keysym);
        let unicode = utf8
            .and_then(|s| s.chars().next())
            .map(|c| c as u32)
            .unwrap_or(0);

        let msg = serde_json::json!({
            "type": type_,
            "keymap": "linux",
            "scanCode": raw_code,
            "keyCode": keysym,
            "modifiers": gtk_mods,
            "toolkit": "gtk",
            "unicodeScalarValues": unicode,
            "specifiedLogicalKey": logical,
        });

        if let Ok(json_str) = serde_json::to_string(&msg) {
            engine.send_platform_message("flutter/keyevent", json_str.as_bytes());
        }
    }

    pub fn on_key_repeat(&mut self, event: KeyEvent) {
        if let Some(engine) = &self.engine {
            let key_event = InputState::make_key_event(
                FlutterKeyEventType_kFlutterKeyEventTypeRepeat,
                event.raw_code,
                event.keysym.raw(),
                None,
            );
            engine.send_key_event(&key_event);
            self.send_raw_key_event("keydown", event.raw_code, event.keysym.raw(), None);
        }
        self.handle_text_input_key(event.keysym.raw(), event.utf8.as_ref());
    }

    pub fn apply_cursor_shape(&mut self, shape: Option<Shape>) {
        self.current_cursor_shape = shape;
        let serial = self
            .last_pointer_enter_serial
            .or(self.last_pointer_button_serial);
        if let Some(serial) = serial {
            if let Some(shape) = shape {
                if let Some(dev) = &self.cursor_shape_device {
                    dev.set_shape(serial, shape);
                }
            } else if let Some(pointer) = &self.pointer {
                pointer.set_cursor(serial, None, 0, 0);
            }
        }
    }

    pub fn handle_mouse_cursor_message(
        &mut self,
        data: &[u8],
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if let Ok(call) = StandardMethodCodec::decode_method_call(data)
            && call.method == "activateSystemCursor"
        {
            let kind = call
                .args
                .get_map_value("kind")
                .and_then(|v| v.as_str())
                .unwrap_or("basic");
            let shape = flutter_cursor_kind_to_shape(kind);
            self.apply_cursor_shape(shape);
        }
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let success = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &success);
        }
    }

    fn handle_set_cursor_shape(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let shape_name = args
            .get_map_value("shape")
            .and_then(|v| v.as_str())
            .unwrap_or("default");
        let shape = cursor_shape_name_to_shape(shape_name);
        self.apply_cursor_shape(shape);
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let success = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &success);
        }
    }

    fn handle_set_scroll_speed_multiplier(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let mult = if let Some(v) = args.as_f64() {
            v
        } else {
            args.get_map_value("multiplier")
                .and_then(|v| v.as_f64())
                .unwrap_or(2.5)
        };
        self.input_state.scroll_multiplier = mult.clamp(0.1, 20.0);
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let success = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &success);
        }
    }

    fn handle_request_activation_token(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let Some(activation) = &self.xdg_activation else {
            if let Some(engine) = &self.engine {
                let err = StandardMethodCodec::encode_error_envelope(
                    "UNSUPPORTED",
                    "xdg_activation_v1 is not supported by compositor",
                    &Value::Null,
                );
                engine.send_platform_message_response(response_handle, &err);
            }
            return;
        };

        let token_proxy = activation.get_activation_token(
            &self.qh,
            ActivationTokenData {
                response_handle: response_handle as usize,
            },
        );

        if let Some(app_id) = args.get_map_value("appId").and_then(|v| v.as_str()) {
            token_proxy.set_app_id(app_id.to_string());
        }

        let view_id = args
            .get_map_value("viewId")
            .and_then(|v| v.as_i64())
            .or(self.input_state.current_view_id);

        if let Some(vid) = view_id
            && let Some(surface) = self.surfaces.get(vid)
        {
            token_proxy.set_surface(surface.wl_surface());
        }

        let serial = self
            .last_pointer_button_serial
            .or(self.last_keyboard_serial)
            .or(self.last_pointer_enter_serial);

        if let (Some(s), Some(seat)) = (serial, &self.seat) {
            token_proxy.set_serial(s, seat);
        }

        token_proxy.commit();
        let _ = self.conn.flush();
    }

    fn handle_activate_surface(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let Some(activation) = &self.xdg_activation else {
            if let Some(engine) = &self.engine {
                let err = StandardMethodCodec::encode_error_envelope(
                    "UNSUPPORTED",
                    "xdg_activation_v1 is not supported by compositor",
                    &Value::Null,
                );
                engine.send_platform_message_response(response_handle, &err);
            }
            return;
        };

        let view_id = args
            .get_map_value("viewId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        let token = args
            .get_map_value("token")
            .and_then(|v| v.as_str())
            .unwrap_or("");

        let Some(surface) = self.surfaces.get(view_id) else {
            if let Some(engine) = &self.engine {
                let err = StandardMethodCodec::encode_error_envelope(
                    "NOT_FOUND",
                    &format!("Surface with viewId {} not found", view_id),
                    &Value::Null,
                );
                engine.send_platform_message_response(response_handle, &err);
            }
            return;
        };

        activation.activate(token.to_string(), surface.wl_surface());
        let _ = self.conn.flush();

        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let success = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &success);
        }
    }

    fn handle_acquire_session_lock(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let Some(manager) = &self.session_lock_manager else {
            if let Some(engine) = &self.engine {
                let err = StandardMethodCodec::encode_error_envelope(
                    "UNSUPPORTED",
                    "ext_session_lock_v1 is not supported by compositor",
                    &Value::Null,
                );
                engine.send_platform_message_response(response_handle, &err);
            }
            return;
        };

        if self.active_lock.is_some() {
            if let Some(engine) = &self.engine {
                let err = StandardMethodCodec::encode_error_envelope(
                    "ALREADY_LOCKED",
                    "A session lock is already active",
                    &Value::Null,
                );
                engine.send_platform_message_response(response_handle, &err);
            }
            return;
        }

        let lock = manager.lock(&self.qh, ());
        self.active_lock = Some(lock);
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let success = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &success);
        }
        self.flush_vsync();
        let _ = self.conn.flush();
    }

    fn handle_create_lock_surface(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let Some(lock) = &self.active_lock else {
            if let Some(engine) = &self.engine {
                let err = StandardMethodCodec::encode_error_envelope(
                    "INVALID_STATE",
                    "No active session lock",
                    &Value::Null,
                );
                engine.send_platform_message_response(response_handle, &err);
            }
            return;
        };

        let output_id = args
            .get_map_value("output")
            .and_then(|v| v.as_i64())
            .or_else(|| args.as_i64());

        let target_output = output_id
            .and_then(|id| {
                self.output_state
                    .outputs()
                    .find(|o| self.output_state.info(o).map(|i| i.id as i64) == Some(id))
            })
            .or_else(|| self.output_state.outputs().next());

        let Some(target_output) = target_output else {
            if let Some(engine) = &self.engine {
                let err = StandardMethodCodec::encode_error_envelope(
                    "NOT_FOUND",
                    "Target output not found for lock surface",
                    &Value::Null,
                );
                engine.send_platform_message_response(response_handle, &err);
            }
            return;
        };

        let view_id = self.surfaces.next_view_id();
        let wl_surface = self.compositor_state.create_surface(&self.qh);
        let lock_surface = lock.get_lock_surface(
            &wl_surface,
            &target_output,
            &self.qh,
            LockSurfaceData { view_id },
        );

        let scale = self
            .output_state
            .info(&target_output)
            .map(|i| i.scale_factor.max(1) as f64)
            .unwrap_or(1.0);

        let viewport = self
            .viewporter
            .as_ref()
            .map(|vp| vp.get_viewport(&wl_surface, &self.qh, ()));

        let fractional_scale = self.fractional_scale_manager.as_ref().map(|fsm| {
            fsm.get_fractional_scale(&wl_surface, &self.qh, FractionalScaleData { view_id })
        });

        self.surfaces.insert(
            view_id,
            ManagedSurface::Lock(LockSurfaceState {
                lock_surface,
                wl_surface,
                configured: false,
                width: 0,
                height: 0,
                scale,
                target_output,
                viewport,
                fractional_scale,
                pending_reply_handle: Some(response_handle as usize),
                blur_surface: None,
            }),
        );

        let _ = self.conn.flush();
    }

    fn handle_unlock_session(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if let Some(lock) = self.active_lock.take() {
            self.cleanup_lock_surfaces();
            lock.unlock_and_destroy();
            let _ = self.conn.flush();
        }

        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let success = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &success);
        }
    }

    pub fn cleanup_lock_surfaces(&mut self) {
        let lock_views: Vec<i64> = self
            .surfaces
            .iter()
            .filter_map(|(&id, surf)| match surf {
                ManagedSurface::Lock(_) => Some(id),
                _ => None,
            })
            .collect();

        for view_id in lock_views {
            if let Some(engine) = &self.engine {
                engine.remove_view(view_id);
            }
            self.render_backend.destroy_surface(view_id);
            self.surfaces.remove(view_id);
        }
        self.flush_vsync();
    }

    fn handle_lock_surface_configure(
        &mut self,
        proxy: &ExtSessionLockSurfaceV1,
        view_id: i64,
        serial: u32,
        width: u32,
        height: u32,
    ) {
        proxy.ack_configure(serial);

        let (is_initial, w, h, scale, pending_reply, wl_surf) = {
            let Some(ManagedSurface::Lock(state)) = self.surfaces.get_mut(view_id) else {
                return;
            };
            state.width = width;
            state.height = height;
            let is_init = !state.configured;
            state.configured = true;
            (
                is_init,
                state.width,
                state.height,
                state.scale,
                state.pending_reply_handle.take(),
                state.wl_surface.clone(),
            )
        };

        if let Some(ManagedSurface::Lock(state)) = self.surfaces.get(view_id) {
            if let Some(vp) = &state.viewport {
                if w > 0 && h > 0 {
                    vp.set_destination(w as i32, h as i32);
                }
            } else if self.fractional_scale_manager.is_none() {
                wl_surf.set_buffer_scale(scale.round() as i32);
            }
        }

        if is_initial {
            if let Err(e) = self
                .render_backend
                .create_surface(view_id, &wl_surf, w, h, scale)
            {
                crate::logging::error(
                    "Failed to create render surface for lock view",
                    Some("surface"),
                    Some(&format!("view_id: {}, error: {}", view_id, e)),
                );
                return;
            }

            if let Some(engine) = &self.engine {
                let phys_w = ((w as f64) * scale).round() as usize;
                let phys_h = ((h as f64) * scale).round() as usize;
                if let Err(e) = engine.add_view(view_id, phys_w, phys_h, scale) {
                    crate::logging::error(
                        "Failed to add lock view to engine",
                        Some("view"),
                        Some(&format!("view_id: {}, error: {}", view_id, e)),
                    );
                } else {
                    engine.send_window_metrics(view_id, phys_w, phys_h, scale);
                }
            }

            if let Some(handle) = pending_reply
                && let Some(engine) = &self.engine
            {
                let success = StandardMethodCodec::encode_success_envelope(&Value::Int(view_id));
                engine.send_platform_message_response(
                    handle as *const FlutterPlatformMessageResponseHandle,
                    &success,
                );
            }
        } else {
            let _ = self.render_backend.resize_surface(view_id, w, h, scale);
            if let Some(engine) = &self.engine {
                let phys_w = ((w as f64) * scale).round() as usize;
                let phys_h = ((h as f64) * scale).round() as usize;
                engine.send_window_metrics(view_id, phys_w, phys_h, scale);
            }
        }

        self.flush_vsync();
        let _ = self.conn.flush();
    }

    fn handle_capture_output(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let Some(manager) = &self.screencopy_manager else {
            if let Some(engine) = &self.engine {
                let err = StandardMethodCodec::encode_error_envelope(
                    "UNSUPPORTED",
                    "zwlr_screencopy_manager_v1 is not supported by compositor",
                    &Value::Null,
                );
                engine.send_platform_message_response(response_handle, &err);
            }
            return;
        };

        let output_id = args
            .get_map_value("output")
            .and_then(|v| v.as_i64())
            .or_else(|| args.as_i64());

        let target_output = output_id
            .and_then(|id| {
                self.output_state
                    .outputs()
                    .find(|o| self.output_state.info(o).map(|i| i.id as i64) == Some(id))
            })
            .or_else(|| self.output_state.outputs().next());

        let Some(target_output) = target_output else {
            if let Some(engine) = &self.engine {
                let err = StandardMethodCodec::encode_error_envelope(
                    "NOT_FOUND",
                    "Target output not found for capture",
                    &Value::Null,
                );
                engine.send_platform_message_response(response_handle, &err);
            }
            return;
        };

        let overlay_cursor = args
            .get_map_value("overlayCursor")
            .and_then(|v| v.as_bool())
            .unwrap_or(false);

        let id = self.next_screencopy_id;
        self.next_screencopy_id += 1;

        let frame = if let Some(region) = args.get_map_value("region") {
            let x = region
                .get_map_value("x")
                .and_then(|v| v.as_f64())
                .unwrap_or(0.0) as i32;
            let y = region
                .get_map_value("y")
                .and_then(|v| v.as_f64())
                .unwrap_or(0.0) as i32;
            let w = region
                .get_map_value("width")
                .and_then(|v| v.as_f64())
                .unwrap_or(0.0) as i32;
            let h = region
                .get_map_value("height")
                .and_then(|v| v.as_f64())
                .unwrap_or(0.0) as i32;
            manager.capture_output_region(
                overlay_cursor as i32,
                &target_output,
                x,
                y,
                w,
                h,
                &self.qh,
                ScreencopyFrameData { id },
            )
        } else {
            manager.capture_output(
                overlay_cursor as i32,
                &target_output,
                &self.qh,
                ScreencopyFrameData { id },
            )
        };

        self.active_screencopies.insert(
            id,
            ScreencopyFrameState {
                frame,
                pool: None,
                buffer: None,
                width: 0,
                height: 0,
                stride: 0,
                format: wayland_client::protocol::wl_shm::Format::Argb8888,
                response_handle: response_handle as usize,
            },
        );

        let _ = self.conn.flush();
    }

    pub fn notify_clipboard_changed(&self, mime_types: &[String]) {
        if let Some(engine) = &self.engine {
            let list = Value::List(
                mime_types
                    .iter()
                    .map(|s| Value::String(s.clone()))
                    .collect(),
            );
            let encoded = StandardMethodCodec::encode_method_call("clipboardChanged", &list);
            engine.send_platform_message("arcane", &encoded);
        }
    }

    pub fn set_clipboard_text(&mut self, text: String) {
        self.clipboard = text.clone();

        if let (Some(dcm), Some(dcd)) = (&self.data_control_manager, &self.data_control_device) {
            let source_data = DataControlSourceData {
                text: Arc::new(text.clone()),
            };
            let source = dcm.create_data_source(&self.qh, source_data);
            source.offer("text/plain;charset=utf-8".to_string());
            source.offer("text/plain".to_string());
            source.offer("UTF8_STRING".to_string());
            source.offer("STRING".to_string());
            dcd.set_selection(Some(&source));
            self.current_data_control_source = Some(source);
        }

        if let (Some(ddms), Some(dd)) = (&self.data_device_manager_state, &self.data_device) {
            let source = ddms.create_copy_paste_source(
                &self.qh,
                [
                    "text/plain;charset=utf-8",
                    "text/plain",
                    "UTF8_STRING",
                    "STRING",
                ],
            );
            let serial = self
                .last_pointer_button_serial
                .or(self.last_keyboard_serial)
                .or(self.last_pointer_enter_serial)
                .unwrap_or(0);
            source.set_selection(dd, serial);
            self.current_copy_source = Some(source);
        }

        let _ = self.conn.flush();
    }

    pub fn get_clipboard_text(&mut self) -> String {
        if let Some(offer) = &self.current_data_control_offer {
            let mimes = offer
                .data::<DataControlOfferData>()
                .map(|d| d.mime_types.lock().unwrap().clone())
                .unwrap_or_default();
            let target_mime = mimes.iter().find(|m| {
                m.starts_with("text/plain") || m.contains("UTF8") || m.starts_with("text/")
            });
            if let Some(mime) = target_mime
                && let Some((read_fd, write_fd)) = create_pipe()
            {
                offer.receive(mime.clone(), unsafe { BorrowedFd::borrow_raw(write_fd) });
                unsafe { libc::close(write_fd) };
                let _ = self.conn.flush();
                if let Some(s) = read_pipe_string(read_fd) {
                    self.clipboard = s;
                    return self.clipboard.clone();
                }
            }
        }

        if let Some(dd) = &self.data_device
            && let Some(offer) = dd.data().selection_offer()
            && let Ok(mut pipe) = offer.receive("text/plain;charset=utf-8".to_string())
        {
            let _ = self.conn.flush();
            let mut s = String::new();
            if pipe.read_to_string(&mut s).is_ok() {
                self.clipboard = s;
                return self.clipboard.clone();
            }
        }

        self.clipboard.clone()
    }

    pub fn has_clipboard_strings(&self) -> bool {
        if let Some(offer) = &self.current_data_control_offer {
            let mimes = offer
                .data::<DataControlOfferData>()
                .map(|d| d.mime_types.lock().unwrap().clone())
                .unwrap_or_default();
            if mimes.iter().any(|m| m.starts_with("text/")) {
                return true;
            }
        }
        !self.clipboard.is_empty()
    }

    fn handle_get_global_clipboard_text(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let text = self.get_clipboard_text();
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let reply = StandardMethodCodec::encode_success_envelope(&Value::String(text));
            engine.send_platform_message_response(response_handle, &reply);
        }
    }

    fn handle_set_global_clipboard_text(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if let Some(text) = args.get_map_value("text").and_then(|v| v.as_str()) {
            self.set_clipboard_text(text.to_string());
        }
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let reply = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &reply);
        }
    }

    fn output_proxy(&self, output_id: i64) -> Option<wl_output::WlOutput> {
        self.output_state
            .outputs()
            .find(|o| self.output_state.info(o).map(|i| i.id as i64) == Some(output_id))
    }

    fn queue_gamma_size_waiter(
        &mut self,
        output_id: i64,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if !response_handle.is_null() {
            self.gamma_manager
                .size_waiters
                .entry(output_id)
                .or_default()
                .push(response_handle as usize);
        }
    }

    fn queue_gamma_ramp_waiter(
        &mut self,
        output_id: i64,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if !response_handle.is_null() {
            self.gamma_manager
                .ramp_waiters
                .entry(output_id)
                .or_default()
                .push(response_handle as usize);
        }
    }

    fn respond_gamma_size(&mut self, output_id: i64, result: Result<u32, &str>) {
        let handles = self
            .gamma_manager
            .size_waiters
            .remove(&output_id)
            .unwrap_or_default();

        if handles.is_empty() {
            return;
        }

        let Some(engine) = &self.engine else {
            return;
        };

        let reply = match result {
            Ok(size) => StandardMethodCodec::encode_success_envelope(&Value::Int(size as i64)),
            Err(message) => {
                StandardMethodCodec::encode_error_envelope("GAMMA_ERROR", message, &Value::Null)
            }
        };

        for handle in handles {
            engine.send_platform_message_response(
                handle as *const FlutterPlatformMessageResponseHandle,
                &reply,
            );
        }
    }

    fn respond_gamma_ramps(&mut self, output_id: i64, error: Option<&str>) {
        let handles = self
            .gamma_manager
            .ramp_waiters
            .remove(&output_id)
            .unwrap_or_default();

        if handles.is_empty() {
            return;
        }

        let Some(engine) = &self.engine else {
            return;
        };

        let reply = match error {
            Some(message) => {
                StandardMethodCodec::encode_error_envelope("GAMMA_ERROR", message, &Value::Null)
            }
            None => StandardMethodCodec::encode_success_envelope(&Value::Null),
        };

        for handle in handles {
            engine.send_platform_message_response(
                handle as *const FlutterPlatformMessageResponseHandle,
                &reply,
            );
        }
    }

    fn ensure_gamma_control(&mut self, output_id: i64, output: &wl_output::WlOutput) -> bool {
        if self.gamma_manager.controls.contains_key(&output_id)
            || self.gamma_manager.pending.contains(&output_id)
        {
            return true;
        }

        let Some(manager) = self.gamma_manager.manager.clone() else {
            return false;
        };

        self.gamma_manager.pending.insert(output_id);
        manager.get_gamma_control(output, &self.qh, GammaControlData { output_id });
        let _ = self.conn.flush();
        true
    }

    fn handle_gamma_get_size(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let output_id = args
            .get_map_value("outputId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);

        self.queue_gamma_size_waiter(output_id, response_handle);

        if let Some(control_state) = self.gamma_manager.controls.get(&output_id) {
            let size = control_state.ramp_size;
            self.respond_gamma_size(output_id, Ok(size));
            return;
        }

        if !self.gamma_manager.supported() {
            self.respond_gamma_size(output_id, Err("Gamma control unavailable"));
            return;
        }

        let Some(output) = self.output_proxy(output_id) else {
            self.respond_gamma_size(output_id, Err("Unknown output"));
            return;
        };

        if !self.ensure_gamma_control(output_id, &output) {
            self.respond_gamma_size(output_id, Err("Gamma control unavailable"));
        }
    }

    fn handle_gamma_set_ramps(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let output_id = args
            .get_map_value("outputId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        let ramps = match args.get_map_value("ramps") {
            Some(Value::Uint8List(bytes)) => Some(bytes.clone()),
            Some(Value::List(list)) => Some(
                list.iter()
                    .map(|value| value.as_i64().unwrap_or(0) as u8)
                    .collect(),
            ),
            _ => None,
        };

        self.queue_gamma_ramp_waiter(output_id, response_handle);

        let Some(ramps) = ramps else {
            self.respond_gamma_ramps(output_id, Some("Invalid gamma ramp payload"));
            return;
        };

        if !self.gamma_manager.supported() {
            self.respond_gamma_ramps(output_id, Some("Gamma control unavailable"));
            return;
        }

        let Some(output) = self.output_proxy(output_id) else {
            self.respond_gamma_ramps(output_id, Some("Unknown output"));
            return;
        };

        if let Some(control_state) = self.gamma_manager.controls.get(&output_id) {
            if ramps.len() != control_state.ramp_size as usize * 6 {
                self.respond_gamma_ramps(output_id, Some("Gamma ramp size mismatch"));
                return;
            }

            let applied = apply_gamma_ramp(control_state, &ramps, &self.conn);
            self.respond_gamma_ramps(
                output_id,
                if applied {
                    None
                } else {
                    Some("Failed to apply gamma ramp")
                },
            );
            return;
        }

        self.gamma_manager.pending_ramps.insert(output_id, ramps);

        if !self.ensure_gamma_control(output_id, &output) {
            self.gamma_manager.pending_ramps.remove(&output_id);
            self.respond_gamma_ramps(output_id, Some("Gamma control unavailable"));
        }
    }

    fn handle_gamma_reset(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let output_id = args
            .get_map_value("outputId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);

        self.gamma_manager.pending_ramps.remove(&output_id);
        if let Some(control_state) = self.gamma_manager.controls.remove(&output_id) {
            drop(control_state);
            let _ = self.conn.flush();
        }

        self.queue_gamma_ramp_waiter(output_id, response_handle);
        self.respond_gamma_ramps(output_id, None);
        self.respond_gamma_size(output_id, Err("Gamma control reset"));
    }

    fn handle_get_outputs(&self, response_handle: *const FlutterPlatformMessageResponseHandle) {
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let outputs = collect_outputs(&self.output_state);
            let reply = StandardMethodCodec::encode_success_envelope(&outputs);
            engine.send_platform_message_response(response_handle, &reply);
        }
    }

    pub fn notify_foreign_toplevel_updated(&self, snapshot: &ToplevelSnapshot) {
        if let Some(engine) = &self.engine {
            let encoded = StandardMethodCodec::encode_method_call(
                "foreignToplevelUpdated",
                &snapshot.to_value(),
            );
            engine.send_platform_message("arcane", &encoded);
        }
    }

    pub fn notify_foreign_toplevel_closed(&self, handle_id: u64) {
        if let Some(engine) = &self.engine {
            let map = vec![(
                Value::String("handleId".into()),
                Value::Int(handle_id as i64),
            )];
            let encoded =
                StandardMethodCodec::encode_method_call("foreignToplevelClosed", &Value::Map(map));
            engine.send_platform_message("arcane", &encoded);
        }
    }

    fn handle_foreign_toplevel_get_list(
        &self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let list = Value::List(
            self.foreign_toplevel_manager
                .toplevels
                .values()
                .map(|s| s.snapshot.to_value())
                .collect(),
        );
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let reply = StandardMethodCodec::encode_success_envelope(&list);
            engine.send_platform_message_response(response_handle, &reply);
        }
    }

    fn handle_foreign_toplevel_activate(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let handle_id = args
            .get_map_value("handleId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        if let Some(state) = self.foreign_toplevel_manager.toplevels.get(&handle_id)
            && let Some(seat) = &self.seat
        {
            state.handle.activate(seat);
            let _ = self.conn.flush();
        }
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let reply = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &reply);
        }
    }

    fn handle_foreign_toplevel_set_maximized(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let handle_id = args
            .get_map_value("handleId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        let maximized = args
            .get_map_value("maximized")
            .and_then(|v| v.as_bool())
            .unwrap_or(false);
        if let Some(state) = self.foreign_toplevel_manager.toplevels.get(&handle_id) {
            if maximized {
                state.handle.set_maximized();
            } else {
                state.handle.unset_maximized();
            }
            let _ = self.conn.flush();
        }
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let reply = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &reply);
        }
    }

    fn handle_foreign_toplevel_set_minimized(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let handle_id = args
            .get_map_value("handleId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        let minimized = args
            .get_map_value("minimized")
            .and_then(|v| v.as_bool())
            .unwrap_or(false);
        if let Some(state) = self.foreign_toplevel_manager.toplevels.get(&handle_id) {
            if minimized {
                state.handle.set_minimized();
            } else {
                state.handle.unset_minimized();
            }
            let _ = self.conn.flush();
        }
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let reply = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &reply);
        }
    }

    fn handle_foreign_toplevel_set_fullscreen(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let handle_id = args
            .get_map_value("handleId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        let fullscreen = args
            .get_map_value("fullscreen")
            .and_then(|v| v.as_bool())
            .unwrap_or(false);
        let output_id = args.get_map_value("outputId").and_then(|v| v.as_i64());

        if let Some(state) = self.foreign_toplevel_manager.toplevels.get(&handle_id) {
            if fullscreen {
                let target_output = output_id.and_then(|oid| {
                    self.output_state
                        .outputs()
                        .find(|o| self.output_state.info(o).map(|i| i.id as i64) == Some(oid))
                });
                state.handle.set_fullscreen(target_output.as_ref());
            } else {
                state.handle.unset_fullscreen();
            }
            let _ = self.conn.flush();
        }
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let reply = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &reply);
        }
    }

    fn handle_foreign_toplevel_close(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let handle_id = args
            .get_map_value("handleId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        if let Some(state) = self.foreign_toplevel_manager.toplevels.get(&handle_id) {
            state.handle.close();
            let _ = self.conn.flush();
        }
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let reply = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &reply);
        }
    }

    fn handle_foreign_toplevel_set_rectangle(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let handle_id = args
            .get_map_value("handleId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        let view_id = args
            .get_map_value("viewId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        let x = args
            .get_map_value("x")
            .and_then(|v| v.as_f64())
            .unwrap_or(0.0);
        let y = args
            .get_map_value("y")
            .and_then(|v| v.as_f64())
            .unwrap_or(0.0);
        let w = args
            .get_map_value("width")
            .and_then(|v| v.as_f64())
            .unwrap_or(0.0);
        let h = args
            .get_map_value("height")
            .and_then(|v| v.as_f64())
            .unwrap_or(0.0);

        if let Some(surface) = self.surfaces.get(view_id) {
            let scale = surface.scale();
            let phys_x = (x * scale).round() as i32;
            let phys_y = (y * scale).round() as i32;
            let phys_w = (w * scale).round() as i32;
            let phys_h = (h * scale).round() as i32;

            if let Some(toplevel) = self.foreign_toplevel_manager.toplevels.get(&handle_id) {
                toplevel
                    .handle
                    .set_rectangle(surface.wl_surface(), phys_x, phys_y, phys_w, phys_h);
                let _ = self.conn.flush();
            }
        }

        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let reply = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &reply);
        }
    }

    fn handle_create_layer_surface(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let Some(layer_shell) = &self.layer_shell else {
            if let Some(engine) = &self.engine {
                let err = StandardMethodCodec::encode_error_envelope(
                    "UNSUPPORTED",
                    "zwlr_layer_shell_v1 is not supported by compositor",
                    &Value::Null,
                );
                engine.send_platform_message_response(response_handle, &err);
            }
            return;
        };

        let width = args
            .get_map_value("width")
            .and_then(|v| v.as_f64())
            .unwrap_or(0.0) as u32;
        let height = args
            .get_map_value("height")
            .and_then(|v| v.as_f64())
            .unwrap_or(0.0) as u32;
        let namespace = args
            .get_map_value("namespace")
            .and_then(|v| v.as_str())
            .unwrap_or("arcane-layer");
        let layer_idx = args
            .get_map_value("layer")
            .and_then(|v| v.as_i64())
            .unwrap_or(2);
        let exclusive_zone = args
            .get_map_value("exclusiveZone")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as i32;
        let keyboard_interactivity = args
            .get_map_value("keyboardInteractivity")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);

        let anchor_map = args.get_map_value("anchor");
        let anchor_edges = WlEdges {
            top: anchor_map
                .and_then(|m| m.get_map_value("top"))
                .and_then(|v| v.as_bool())
                .unwrap_or(false),
            bottom: anchor_map
                .and_then(|m| m.get_map_value("bottom"))
                .and_then(|v| v.as_bool())
                .unwrap_or(false),
            left: anchor_map
                .and_then(|m| m.get_map_value("left"))
                .and_then(|v| v.as_bool())
                .unwrap_or(false),
            right: anchor_map
                .and_then(|m| m.get_map_value("right"))
                .and_then(|v| v.as_bool())
                .unwrap_or(false),
        };

        if let Err(msg) = validate_layer_config(width, height, &anchor_edges) {
            if let Some(engine) = &self.engine {
                let err =
                    StandardMethodCodec::encode_error_envelope("INVALID_CONFIG", msg, &Value::Null);
                engine.send_platform_message_response(response_handle, &err);
            }
            return;
        }

        let layer = match layer_idx {
            0 => Layer::Background,
            1 => Layer::Bottom,
            2 => Layer::Top,
            3 => Layer::Overlay,
            _ => Layer::Top,
        };

        let kbd = match keyboard_interactivity {
            1 => KeyboardInteractivity::Exclusive,
            2 => KeyboardInteractivity::OnDemand,
            _ => KeyboardInteractivity::None,
        };

        let output_id = args.get_map_value("output").and_then(|v| v.as_i64());
        let target_output = output_id.and_then(|id| {
            self.output_state
                .outputs()
                .find(|o| self.output_state.info(o).map(|i| i.id as i64) == Some(id))
        });

        let wl_surface = self.compositor_state.create_surface(&self.qh);
        let layer_surface = layer_shell.create_layer_surface(
            &self.qh,
            wl_surface,
            layer,
            Some(namespace),
            target_output.as_ref(),
        );

        layer_surface.set_anchor(anchor_edges.to_sctk_anchor());
        layer_surface.set_size(width, height);
        layer_surface.set_exclusive_zone(exclusive_zone);
        layer_surface.set_keyboard_interactivity(kbd);

        if let Some(margin_map) = args.get_map_value("margin") {
            let top = margin_map
                .get_map_value("top")
                .and_then(|v| v.as_f64())
                .unwrap_or(0.0) as i32;
            let right = margin_map
                .get_map_value("right")
                .and_then(|v| v.as_f64())
                .unwrap_or(0.0) as i32;
            let bottom = margin_map
                .get_map_value("bottom")
                .and_then(|v| v.as_f64())
                .unwrap_or(0.0) as i32;
            let left = margin_map
                .get_map_value("left")
                .and_then(|v| v.as_f64())
                .unwrap_or(0.0) as i32;
            layer_surface.set_margin(top, right, bottom, left);
        }

        let view_id = self.surfaces.next_view_id();

        let viewport = self.viewporter.as_ref().map(|vp| {
            let v = vp.get_viewport(layer_surface.wl_surface(), &self.qh, ());
            if width > 0 && height > 0 {
                v.set_destination(width as i32, height as i32);
            }
            v
        });

        let fractional_scale = self.fractional_scale_manager.as_ref().map(|fsm| {
            fsm.get_fractional_scale(
                layer_surface.wl_surface(),
                &self.qh,
                FractionalScaleData { view_id },
            )
        });

        layer_surface.commit();
        let _ = self.conn.flush();

        let scale = target_output
            .as_ref()
            .and_then(|o| self.output_state.info(o))
            .map(|i| i.scale_factor.max(1) as f64)
            .unwrap_or(1.0);

        self.surfaces.insert(
            view_id,
            ManagedSurface::Layer(LayerSurfaceState {
                layer_surface,
                configured: false,
                width,
                height,
                scale,
                anchor: anchor_edges,
                pending_reply_handle: Some(response_handle as usize),
                target_output,
                viewport,
                fractional_scale,
                blur_surface: None,
            }),
        );

        crate::logging::debug(
            "Requested layer surface",
            Some("surface"),
            Some(&format!(
                "view_id: {}, namespace: {}, size: {}x{}, anchor: {:?}",
                view_id, namespace, width, height, anchor_edges
            )),
        );
    }

    fn handle_update_layer_surface(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let view_id = args
            .get_map_value("viewId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        let config = args.get_map_value("config");

        if let (Some(ManagedSurface::Layer(state)), Some(cfg)) =
            (self.surfaces.get_mut(view_id), config)
        {
            let mut new_width = state.width;
            let mut new_height = state.height;
            let mut new_anchor = state.anchor;

            if let Some(w) = cfg.get_map_value("width").and_then(|v| v.as_f64()) {
                new_width = w as u32;
            }
            if let Some(h) = cfg.get_map_value("height").and_then(|v| v.as_f64()) {
                new_height = h as u32;
            }
            if let Some(anchor_map) = cfg.get_map_value("anchor") {
                new_anchor = WlEdges {
                    top: anchor_map
                        .get_map_value("top")
                        .and_then(|v| v.as_bool())
                        .unwrap_or(state.anchor.top),
                    bottom: anchor_map
                        .get_map_value("bottom")
                        .and_then(|v| v.as_bool())
                        .unwrap_or(state.anchor.bottom),
                    left: anchor_map
                        .get_map_value("left")
                        .and_then(|v| v.as_bool())
                        .unwrap_or(state.anchor.left),
                    right: anchor_map
                        .get_map_value("right")
                        .and_then(|v| v.as_bool())
                        .unwrap_or(state.anchor.right),
                };
            }

            if let Err(msg) = validate_layer_config(new_width, new_height, &new_anchor) {
                if let Some(engine) = &self.engine {
                    let err = StandardMethodCodec::encode_error_envelope(
                        "INVALID_CONFIG",
                        msg,
                        &Value::Null,
                    );
                    engine.send_platform_message_response(response_handle, &err);
                }
                return;
            }

            state.width = new_width;
            state.height = new_height;
            state.anchor = new_anchor;
            state
                .layer_surface
                .set_anchor(state.anchor.to_sctk_anchor());
            state.layer_surface.set_size(state.width, state.height);

            if let Some(vp) = &state.viewport
                && state.width > 0
                && state.height > 0
            {
                vp.set_destination(state.width as i32, state.height as i32);
            }

            if let Some(zone) = cfg.get_map_value("exclusiveZone").and_then(|v| v.as_i64()) {
                state.layer_surface.set_exclusive_zone(zone as i32);
            }

            if let Some(margin_map) = cfg.get_map_value("margin") {
                let top = margin_map
                    .get_map_value("top")
                    .and_then(|v| v.as_f64())
                    .unwrap_or(0.0) as i32;
                let right = margin_map
                    .get_map_value("right")
                    .and_then(|v| v.as_f64())
                    .unwrap_or(0.0) as i32;
                let bottom = margin_map
                    .get_map_value("bottom")
                    .and_then(|v| v.as_f64())
                    .unwrap_or(0.0) as i32;
                let left = margin_map
                    .get_map_value("left")
                    .and_then(|v| v.as_f64())
                    .unwrap_or(0.0) as i32;
                state.layer_surface.set_margin(top, right, bottom, left);
            }

            state.layer_surface.commit();

            if let Some(engine) = &self.engine {
                let reply = StandardMethodCodec::encode_success_envelope(&Value::Null);
                engine.send_platform_message_response(response_handle, &reply);
            }
        }
    }

    fn handle_destroy_surface(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let view_id = args.as_i64().unwrap_or(0);
        if self.surfaces.remove(view_id).is_some() {
            if let Some(engine) = &self.engine {
                engine.remove_view(view_id);
            }
            self.render_backend.destroy_surface(view_id);
            self.flush_vsync();
            crate::logging::debug(
                "Destroyed surface",
                Some("surface"),
                Some(&format!("view_id: {}", view_id)),
            );
        }

        if let Some(engine) = &self.engine {
            let reply = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &reply);
        }
    }

    fn handle_set_input_regions(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let view_id = args
            .get_map_value("viewId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);

        if let Some(surface) = self.surfaces.get(view_id) {
            let wl_surf = surface.wl_surface();
            let regions_val = args.get_map_value("regions");

            if let Some(Value::List(list)) = regions_val {
                if let Ok(region) = Region::new(&self.compositor_state) {
                    let scale = surface.scale();

                    for r in list {
                        let x = r.get_map_value("x").and_then(|v| v.as_f64()).unwrap_or(0.0);
                        let y = r.get_map_value("y").and_then(|v| v.as_f64()).unwrap_or(0.0);
                        let w = r
                            .get_map_value("width")
                            .and_then(|v| v.as_f64())
                            .unwrap_or(0.0);
                        let h = r
                            .get_map_value("height")
                            .and_then(|v| v.as_f64())
                            .unwrap_or(0.0);

                        let phys_x = (x * scale).round() as i32;
                        let phys_y = (y * scale).round() as i32;
                        let phys_w = (w * scale).round() as i32;
                        let phys_h = (h * scale).round() as i32;

                        region.add(phys_x, phys_y, phys_w, phys_h);
                    }

                    wl_surf.set_input_region(Some(region.wl_region()));
                    wl_surf.commit();
                }
            } else {
                wl_surf.set_input_region(None);
                wl_surf.commit();
            }
        }

        if let Some(engine) = &self.engine {
            let reply = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &reply);
        }
    }

    fn handle_set_blur_regions(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let view_id = args
            .get_map_value("viewId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);

        if let Some(surface) = self.surfaces.get_mut(view_id) {
            let wl_surf = surface.wl_surface().clone();
            let scale = surface.scale();
            let regions_val = args.get_map_value("regions");

            let effect = if let Some(blur) = surface.blur_surface() {
                Some(blur.clone())
            } else {
                match self
                    .background_effect_state
                    .get_background_effect(&wl_surf, &self.qh)
                {
                    Ok(b) => {
                        surface.set_blur_surface(Some(b.clone()));
                        Some(b)
                    }
                    Err(e) => {
                        crate::logging::debug(
                            "Background effect not supported by compositor",
                            Some("blur"),
                            Some(&format!("{:?}", e)),
                        );
                        None
                    }
                }
            };

            if let Some(effect) = effect {
                if let Some(Value::List(list)) = regions_val {
                    if let Ok(region) = Region::new(&self.compositor_state) {
                        for r in list {
                            let x = r.get_map_value("x").and_then(|v| v.as_f64()).unwrap_or(0.0);
                            let y = r.get_map_value("y").and_then(|v| v.as_f64()).unwrap_or(0.0);
                            let w = r
                                .get_map_value("width")
                                .and_then(|v| v.as_f64())
                                .unwrap_or(0.0);
                            let h = r
                                .get_map_value("height")
                                .and_then(|v| v.as_f64())
                                .unwrap_or(0.0);

                            let phys_x = (x * scale).round() as i32;
                            let phys_y = (y * scale).round() as i32;
                            let phys_w = (w * scale).round() as i32;
                            let phys_h = (h * scale).round() as i32;

                            region.add(phys_x, phys_y, phys_w, phys_h);
                        }

                        effect.set_blur_region(Some(region.wl_region()));
                        wl_surf.commit();
                    }
                } else {
                    effect.set_blur_region(None);
                    wl_surf.commit();
                }
            }
        }

        if let Some(engine) = &self.engine {
            let reply = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &reply);
        }
    }

    fn handle_create_window(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let Some(xdg_shell) = &self.xdg_shell else {
            if let Some(engine) = &self.engine {
                let err = StandardMethodCodec::encode_error_envelope(
                    "UNSUPPORTED",
                    "xdg_shell is not supported by compositor",
                    &Value::Null,
                );
                engine.send_platform_message_response(response_handle, &err);
            }
            return;
        };

        let title = args
            .get_map_value("title")
            .and_then(|v| v.as_str())
            .unwrap_or("arcane-window");
        let app_id = args
            .get_map_value("appId")
            .and_then(|v| v.as_str())
            .unwrap_or("arcane-window");
        let width = args
            .get_map_value("width")
            .and_then(|v| v.as_f64())
            .unwrap_or(800.0) as u32;
        let height = args
            .get_map_value("height")
            .and_then(|v| v.as_f64())
            .unwrap_or(600.0) as u32;
        let min_w = args
            .get_map_value("minWidth")
            .and_then(|v| v.as_f64())
            .map(|v| v as u32);
        let min_h = args
            .get_map_value("minHeight")
            .and_then(|v| v.as_f64())
            .map(|v| v as u32);
        let max_w = args
            .get_map_value("maxWidth")
            .and_then(|v| v.as_f64())
            .map(|v| v as u32);
        let max_h = args
            .get_map_value("maxHeight")
            .and_then(|v| v.as_f64())
            .map(|v| v as u32);
        let decorated = args
            .get_map_value("decorated")
            .and_then(|v| v.as_bool())
            .unwrap_or(true);

        let decorations = if decorated {
            WindowDecorations::RequestServer
        } else {
            WindowDecorations::RequestClient
        };

        let wl_surface = self.compositor_state.create_surface(&self.qh);
        let window = xdg_shell.create_window(wl_surface, decorations, &self.qh);
        window.set_title(title);
        window.set_app_id(app_id);

        let min_size = match (min_w, min_h) {
            (Some(w), Some(h)) => {
                window.set_min_size(Some((w, h)));
                Some((w, h))
            }
            _ => None,
        };

        let max_size = match (max_w, max_h) {
            (Some(w), Some(h)) => {
                window.set_max_size(Some((w, h)));
                Some((w, h))
            }
            _ => None,
        };

        let view_id = self.surfaces.next_view_id();

        let viewport = self.viewporter.as_ref().map(|vp| {
            let v = vp.get_viewport(window.wl_surface(), &self.qh, ());
            if width > 0 && height > 0 {
                v.set_destination(width as i32, height as i32);
            }
            v
        });

        let fractional_scale = self.fractional_scale_manager.as_ref().map(|fsm| {
            fsm.get_fractional_scale(
                window.wl_surface(),
                &self.qh,
                FractionalScaleData { view_id },
            )
        });

        window.commit();
        let _ = self.conn.flush();

        let scale = 1.0;

        self.surfaces.insert(
            view_id,
            ManagedSurface::Window(WindowSurfaceState {
                window,
                configured: false,
                width,
                height,
                scale,
                pending_reply_handle: Some(response_handle as usize),
                viewport,
                fractional_scale,
                title: title.to_string(),
                app_id: app_id.to_string(),
                min_size,
                max_size,
                decorated,
                blur_surface: None,
            }),
        );

        crate::logging::debug(
            "Requested window surface",
            Some("surface"),
            Some(&format!(
                "view_id: {}, title: '{}', app_id: '{}', size: {}x{}, decorated: {}",
                view_id, title, app_id, width, height, decorated
            )),
        );
    }

    fn handle_update_window(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let view_id = args
            .get_map_value("viewId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        let config = args.get_map_value("config");

        if let (Some(ManagedSurface::Window(state)), Some(cfg)) =
            (self.surfaces.get_mut(view_id), config)
        {
            if let Some(title) = cfg.get_map_value("title").and_then(|v| v.as_str())
                && state.title != title
            {
                state.title = title.to_string();
                state.window.set_title(title);
            }

            if let Some(app_id) = cfg.get_map_value("appId").and_then(|v| v.as_str())
                && state.app_id != app_id
            {
                state.app_id = app_id.to_string();
                state.window.set_app_id(app_id);
            }

            let min_w = cfg
                .get_map_value("minWidth")
                .and_then(|v| v.as_f64())
                .map(|v| v as u32);
            let min_h = cfg
                .get_map_value("minHeight")
                .and_then(|v| v.as_f64())
                .map(|v| v as u32);
            let new_min = match (min_w, min_h) {
                (Some(w), Some(h)) => Some((w, h)),
                _ => None,
            };
            if state.min_size != new_min {
                state.min_size = new_min;
                state.window.set_min_size(new_min);
            }

            let max_w = cfg
                .get_map_value("maxWidth")
                .and_then(|v| v.as_f64())
                .map(|v| v as u32);
            let max_h = cfg
                .get_map_value("maxHeight")
                .and_then(|v| v.as_f64())
                .map(|v| v as u32);
            let new_max = match (max_w, max_h) {
                (Some(w), Some(h)) => Some((w, h)),
                _ => None,
            };
            if state.max_size != new_max {
                state.max_size = new_max;
                state.window.set_max_size(new_max);
            }

            if let Some(dec) = cfg.get_map_value("decorated").and_then(|v| v.as_bool())
                && state.decorated != dec
            {
                state.decorated = dec;
                let mode = if dec {
                    DecorationMode::Server
                } else {
                    DecorationMode::Client
                };
                state.window.request_decoration_mode(Some(mode));
            }

            state.window.commit();
            let _ = self.conn.flush();

            if let Some(engine) = &self.engine {
                let reply = StandardMethodCodec::encode_success_envelope(&Value::Null);
                engine.send_platform_message_response(response_handle, &reply);
            }
        }
    }

    fn handle_create_popup(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let Some(xdg_shell) = &self.xdg_shell else {
            if let Some(engine) = &self.engine {
                let err = StandardMethodCodec::encode_error_envelope(
                    "UNSUPPORTED",
                    "xdg_shell is not supported by compositor",
                    &Value::Null,
                );
                engine.send_platform_message_response(response_handle, &err);
            }
            return;
        };

        let parent_view_id = args
            .get_map_value("parentViewId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);

        let parent_surface = self.surfaces.get(parent_view_id);
        if parent_surface.is_none() {
            if let Some(engine) = &self.engine {
                let err = StandardMethodCodec::encode_error_envelope(
                    "INVALID_PARENT",
                    &format!("Parent view {} does not exist", parent_view_id),
                    &Value::Null,
                );
                engine.send_platform_message_response(response_handle, &err);
            }
            return;
        }

        let anchor_x = args
            .get_map_value("anchorX")
            .and_then(|v| v.as_f64())
            .unwrap_or(0.0);
        let anchor_y = args
            .get_map_value("anchorY")
            .and_then(|v| v.as_f64())
            .unwrap_or(0.0);
        let anchor_w = args
            .get_map_value("anchorWidth")
            .and_then(|v| v.as_f64())
            .unwrap_or(1.0)
            .max(1.0);
        let anchor_h = args
            .get_map_value("anchorHeight")
            .and_then(|v| v.as_f64())
            .unwrap_or(1.0)
            .max(1.0);

        let width = args
            .get_map_value("width")
            .and_then(|v| v.as_f64())
            .unwrap_or(200.0)
            .max(1.0);
        let height = args
            .get_map_value("height")
            .and_then(|v| v.as_f64())
            .unwrap_or(200.0)
            .max(1.0);

        let offset_x = args
            .get_map_value("offsetX")
            .and_then(|v| v.as_f64())
            .unwrap_or(0.0);
        let offset_y = args
            .get_map_value("offsetY")
            .and_then(|v| v.as_f64())
            .unwrap_or(0.0);

        let gravity_idx = args
            .get_map_value("gravity")
            .and_then(|v| v.as_i64())
            .unwrap_or(2);
        let anchor_idx = args
            .get_map_value("anchor")
            .and_then(|v| v.as_i64())
            .unwrap_or(6);
        let grab = args
            .get_map_value("grab")
            .and_then(|v| v.as_bool())
            .unwrap_or(true);

        let positioner = match XdgPositioner::new(xdg_shell) {
            Ok(p) => p,
            Err(e) => {
                if let Some(engine) = &self.engine {
                    let err = StandardMethodCodec::encode_error_envelope(
                        "POSITIONER_ERROR",
                        &format!("Failed to create positioner: {:?}", e),
                        &Value::Null,
                    );
                    engine.send_platform_message_response(response_handle, &err);
                }
                return;
            }
        };

        positioner.set_size(width as i32, height as i32);
        positioner.set_anchor_rect(
            anchor_x as i32,
            anchor_y as i32,
            anchor_w as i32,
            anchor_h as i32,
        );
        positioner.set_offset(offset_x as i32, offset_y as i32);

        let anchor = match anchor_idx {
            0 => xdg_positioner::Anchor::None,
            1 => xdg_positioner::Anchor::Top,
            2 => xdg_positioner::Anchor::Bottom,
            3 => xdg_positioner::Anchor::Left,
            4 => xdg_positioner::Anchor::Right,
            5 => xdg_positioner::Anchor::TopLeft,
            6 => xdg_positioner::Anchor::BottomLeft,
            7 => xdg_positioner::Anchor::TopRight,
            8 => xdg_positioner::Anchor::BottomRight,
            _ => xdg_positioner::Anchor::None,
        };
        positioner.set_anchor(anchor);

        let gravity = match gravity_idx {
            0 => xdg_positioner::Gravity::None,
            1 => xdg_positioner::Gravity::Top,
            2 => xdg_positioner::Gravity::Bottom,
            3 => xdg_positioner::Gravity::Left,
            4 => xdg_positioner::Gravity::Right,
            5 => xdg_positioner::Gravity::TopLeft,
            6 => xdg_positioner::Gravity::BottomLeft,
            7 => xdg_positioner::Gravity::TopRight,
            8 => xdg_positioner::Gravity::BottomRight,
            _ => xdg_positioner::Gravity::None,
        };
        positioner.set_gravity(gravity);

        positioner.set_constraint_adjustment(
            xdg_positioner::ConstraintAdjustment::SlideX
                | xdg_positioner::ConstraintAdjustment::SlideY
                | xdg_positioner::ConstraintAdjustment::FlipX
                | xdg_positioner::ConstraintAdjustment::FlipY,
        );

        if xdg_shell.xdg_wm_base().version() >= 3 {
            positioner.set_reactive();
        }

        let wl_surface = self.compositor_state.create_surface(&self.qh);

        let (popup, initial_scale) = match self.surfaces.get(parent_view_id) {
            Some(ManagedSurface::Layer(state)) => {
                let popup =
                    match Popup::from_surface(None, &positioner, &self.qh, wl_surface, xdg_shell) {
                        Ok(p) => p,
                        Err(e) => {
                            if let Some(engine) = &self.engine {
                                let err = StandardMethodCodec::encode_error_envelope(
                                    "POPUP_ERROR",
                                    &format!("Failed to create popup: {:?}", e),
                                    &Value::Null,
                                );
                                engine.send_platform_message_response(response_handle, &err);
                            }
                            return;
                        }
                    };
                state.layer_surface.get_popup(popup.xdg_popup());
                (popup, state.scale)
            }
            Some(ManagedSurface::Window(state)) => {
                let popup = match Popup::from_surface(
                    Some(state.window.xdg_surface()),
                    &positioner,
                    &self.qh,
                    wl_surface,
                    xdg_shell,
                ) {
                    Ok(p) => p,
                    Err(e) => {
                        if let Some(engine) = &self.engine {
                            let err = StandardMethodCodec::encode_error_envelope(
                                "POPUP_ERROR",
                                &format!("Failed to create popup: {:?}", e),
                                &Value::Null,
                            );
                            engine.send_platform_message_response(response_handle, &err);
                        }
                        return;
                    }
                };
                (popup, state.scale)
            }
            Some(ManagedSurface::Popup(state)) => {
                let popup = match Popup::from_surface(
                    Some(state.popup.xdg_surface()),
                    &positioner,
                    &self.qh,
                    wl_surface,
                    xdg_shell,
                ) {
                    Ok(p) => p,
                    Err(e) => {
                        if let Some(engine) = &self.engine {
                            let err = StandardMethodCodec::encode_error_envelope(
                                "POPUP_ERROR",
                                &format!("Failed to create popup: {:?}", e),
                                &Value::Null,
                            );
                            engine.send_platform_message_response(response_handle, &err);
                        }
                        return;
                    }
                };
                (popup, state.scale)
            }
            Some(ManagedSurface::Lock(_)) => {
                if let Some(engine) = &self.engine {
                    let err = StandardMethodCodec::encode_error_envelope(
                        "INVALID_PARENT",
                        "Cannot create XDG popup with a lock surface parent",
                        &Value::Null,
                    );
                    engine.send_platform_message_response(response_handle, &err);
                }
                return;
            }
            None => unreachable!(),
        };

        if grab {
            if let (Some(seat), Some(serial)) = (
                &self.seat,
                self.last_pointer_button_serial
                    .or(self.last_keyboard_serial),
            ) {
                popup.xdg_popup().grab(seat, serial);
            } else {
                crate::logging::warn(
                    "Popup requested grab but seat or input serial is not available",
                    Some("surface"),
                    None,
                );
            }
        }

        let view_id = self.surfaces.next_view_id();

        let viewport = self.viewporter.as_ref().map(|vp| {
            let v = vp.get_viewport(popup.wl_surface(), &self.qh, ());
            if width > 0.0 && height > 0.0 {
                v.set_destination(width as i32, height as i32);
            }
            v
        });

        let fractional_scale = self.fractional_scale_manager.as_ref().map(|fsm| {
            fsm.get_fractional_scale(
                popup.wl_surface(),
                &self.qh,
                FractionalScaleData { view_id },
            )
        });

        popup.wl_surface().commit();
        let _ = self.conn.flush();

        self.surfaces.insert(
            view_id,
            ManagedSurface::Popup(PopupSurfaceState {
                popup,
                parent_view_id,
                configured: false,
                width: width as u32,
                height: height as u32,
                scale: initial_scale,
                pending_reply_handle: Some(response_handle as usize),
                viewport,
                fractional_scale,
                grab,
                blur_surface: None,
            }),
        );

        crate::logging::debug(
            "Requested popup surface",
            Some("surface"),
            Some(&format!(
                "view_id: {}, parent_view_id: {}, size: {}x{}, grab: {}",
                view_id, parent_view_id, width, height, grab
            )),
        );
    }

    fn handle_update_popup(
        &mut self,
        _args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if let Some(engine) = &self.engine {
            let reply = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &reply);
        }
    }

    fn handle_start_window_drag(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let view_id = args
            .as_i64()
            .or_else(|| args.get_map_value("viewId").and_then(|v| v.as_i64()))
            .unwrap_or(0);

        if let Some(ManagedSurface::Window(state)) = self.surfaces.get(view_id) {
            if let (Some(seat), Some(serial)) = (&self.seat, self.last_pointer_button_serial) {
                crate::logging::debug(
                    "Starting interactive window drag",
                    Some("surface"),
                    Some(&format!("view_id: {}, serial: {}", view_id, serial)),
                );
                state.window.move_(seat, serial);
            } else {
                crate::logging::warn(
                    "Failed to start window drag",
                    Some("surface"),
                    Some("seat or pointer button serial is not available"),
                );
            }
        } else {
            crate::logging::warn(
                "Ignored window drag request on non-window surface",
                Some("surface"),
                Some(&format!("view_id: {}", view_id)),
            );
        }

        if let Some(engine) = &self.engine {
            let reply = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &reply);
        }
    }

    pub fn notify_outputs_changed(&self) {
        if let Some(engine) = &self.engine {
            let outputs = collect_outputs(&self.output_state);
            let encoded = StandardMethodCodec::encode_method_call("outputsChanged", &outputs);
            engine.send_platform_message("arcane", &encoded);
        }
    }
}

impl CompositorHandler for WaylandState {
    fn scale_factor_changed(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        surface: &wl_surface::WlSurface,
        new_factor: i32,
    ) {
        if self.fractional_scale_manager.is_none()
            && let Some((view_id, _)) = self.surfaces.find_by_wl_surface(surface)
        {
            self.handle_scale_changed(view_id, new_factor.max(1) as f64);
        }
    }

    fn transform_changed(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        _surface: &wl_surface::WlSurface,
        _new_transform: wayland_client::protocol::wl_output::Transform,
    ) {
    }

    fn frame(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        _surface: &wl_surface::WlSurface,
        _time: u32,
    ) {
        crate::logging::trace(
            "Compositor frame callback fired",
            Some("wayland"),
            Some(&format!("time: {}", _time)),
        );
        self.flush_vsync();
    }

    fn surface_enter(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        _surface: &wl_surface::WlSurface,
        _output: &wl_output::WlOutput,
    ) {
    }

    fn surface_leave(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        _surface: &wl_surface::WlSurface,
        _output: &wl_output::WlOutput,
    ) {
    }
}

impl OutputHandler for WaylandState {
    fn output_state(&mut self) -> &mut OutputState {
        &mut self.output_state
    }

    fn new_output(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        _output: wl_output::WlOutput,
    ) {
        self.notify_outputs_changed();
    }

    fn update_output(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        _output: wl_output::WlOutput,
    ) {
        self.notify_outputs_changed();
    }

    fn output_destroyed(
        &mut self,
        conn: &Connection,
        _qh: &QueueHandle<Self>,
        output: wl_output::WlOutput,
    ) {
        if let Some(info) = self.output_state.info(&output) {
            let output_id = info.id as i64;
            self.gamma_manager.pending_ramps.remove(&output_id);
            self.gamma_manager.pending.remove(&output_id);
            if let Some(control_state) = self.gamma_manager.controls.remove(&output_id) {
                drop(control_state);
                let _ = conn.flush();
            }
            self.respond_gamma_size(output_id, Err("Output disconnected"));
            self.respond_gamma_ramps(output_id, Some("Output disconnected"));
        }

        let destroyed_views: Vec<i64> = self
            .surfaces
            .iter()
            .filter_map(|(&id, surface)| match surface {
                ManagedSurface::Layer(state) => {
                    if state.target_output.as_ref() == Some(&output) {
                        Some(id)
                    } else {
                        None
                    }
                }
                _ => None,
            })
            .collect();

        for view_id in destroyed_views {
            crate::logging::warn(
                "Removing surface because output was removed",
                Some("surface"),
                Some(&format!("view_id: {}", view_id)),
            );
            if self.surfaces.remove(view_id).is_some() {
                if let Some(engine) = &self.engine {
                    engine.remove_view(view_id);
                }
                self.render_backend.destroy_surface(view_id);
                self.flush_vsync();
            }
        }

        self.notify_outputs_changed();
    }
}

impl SeatHandler for WaylandState {
    fn seat_state(&mut self) -> &mut SeatState {
        &mut self.seat_state
    }

    fn new_seat(&mut self, _conn: &Connection, qh: &QueueHandle<Self>, seat: wl_seat::WlSeat) {
        if self.data_device.is_none()
            && let Some(ddms) = &self.data_device_manager_state
        {
            self.data_device = Some(ddms.get_data_device(qh, &seat));
        }
        if self.data_control_device.is_none()
            && let Some(dcm) = &self.data_control_manager
        {
            self.data_control_device = Some(dcm.get_data_device(&seat, qh, ()));
        }
        self.seat = Some(seat);
    }

    fn new_capability(
        &mut self,
        _conn: &Connection,
        qh: &QueueHandle<Self>,
        seat: wl_seat::WlSeat,
        capability: Capability,
    ) {
        self.seat = Some(seat.clone());
        if capability == Capability::Pointer && self.pointer.is_none() {
            let pointer = self
                .seat_state
                .get_pointer(qh, &seat)
                .expect("Failed to create pointer");
            if let Some(csm) = &self.cursor_shape_manager {
                self.cursor_shape_device = Some(csm.get_pointer(&pointer, qh, ()));
            }
            self.pointer = Some(pointer);
        }
        if capability == Capability::Keyboard && self.keyboard.is_none() {
            let keyboard = if let Some(loop_handle) = self.loop_handle.clone() {
                match self.seat_state.get_keyboard_with_repeat(
                    qh,
                    &seat,
                    None,
                    loop_handle,
                    Box::new(|state, _kbd, event| {
                        state.on_key_repeat(event);
                    }),
                ) {
                    Ok(k) => Some(k),
                    Err(e) => {
                        crate::logging::warn(
                            "Failed to create keyboard with repeat, falling back to standard keyboard",
                            Some("wayland"),
                            Some(&format!("{:?}", e)),
                        );
                        self.seat_state.get_keyboard(qh, &seat, None).ok()
                    }
                }
            } else {
                self.seat_state.get_keyboard(qh, &seat, None).ok()
            };
            self.keyboard = keyboard;
        }
    }

    fn remove_capability(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        _seat: wl_seat::WlSeat,
        capability: Capability,
    ) {
        if capability == Capability::Pointer {
            if let Some(dev) = self.cursor_shape_device.take() {
                dev.destroy();
            }
            self.pointer = None;
        }
        if capability == Capability::Keyboard {
            self.keyboard = None;
        }
    }

    fn remove_seat(&mut self, _conn: &Connection, _qh: &QueueHandle<Self>, seat: wl_seat::WlSeat) {
        if self.seat.as_ref() == Some(&seat) {
            self.seat = None;
        }
    }
}

impl PointerHandler for WaylandState {
    fn pointer_frame(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        _pointer: &wl_pointer::WlPointer,
        events: &[PointerEvent],
    ) {
        use PointerEventKind::*;

        for event in events {
            let Some((view_id, surface)) = self.surfaces.find_by_wl_surface(&event.surface) else {
                continue;
            };

            let scale = surface.scale();
            let phys_x = event.position.0 * scale;
            let phys_y = event.position.1 * scale;

            match event.kind {
                Enter { serial } => {
                    self.last_pointer_enter_serial = Some(serial);
                    if let Some(dev) = &self.cursor_shape_device {
                        let shape = self.current_cursor_shape.unwrap_or(Shape::Default);
                        dev.set_shape(serial, shape);
                    }
                    self.input_state.current_view_id = Some(view_id);
                    self.input_state.pointer_x = phys_x;
                    self.input_state.pointer_y = phys_y;

                    if let Some(engine) = &self.engine {
                        let add_event = self.input_state.make_pointer_event(
                            FlutterPointerPhase_kAdd,
                            view_id,
                            phys_x,
                            phys_y,
                            self.input_state.buttons,
                            FlutterPointerSignalKind_kFlutterPointerSignalKindNone,
                            0.0,
                            0.0,
                        );
                        engine.send_pointer_event(&add_event);

                        let hover_event = self.input_state.make_pointer_event(
                            FlutterPointerPhase_kHover,
                            view_id,
                            phys_x,
                            phys_y,
                            self.input_state.buttons,
                            FlutterPointerSignalKind_kFlutterPointerSignalKindNone,
                            0.0,
                            0.0,
                        );
                        engine.send_pointer_event(&hover_event);
                    }
                }
                Leave { .. } => {
                    let has_grab_popup = self.surfaces.iter().any(|(_, surf)| {
                        if let ManagedSurface::Popup(p) = surf {
                            p.parent_view_id == view_id && p.grab
                        } else {
                            false
                        }
                    });

                    if !has_grab_popup {
                        if let Some(engine) = &self.engine {
                            let remove_event = self.input_state.make_pointer_event(
                                FlutterPointerPhase_kRemove,
                                view_id,
                                self.input_state.pointer_x,
                                self.input_state.pointer_y,
                                self.input_state.buttons,
                                FlutterPointerSignalKind_kFlutterPointerSignalKindNone,
                                0.0,
                                0.0,
                            );
                            engine.send_pointer_event(&remove_event);
                        }
                        if self.input_state.current_view_id == Some(view_id) {
                            self.input_state.current_view_id = None;
                        }
                    } else {
                        crate::logging::trace(
                            "Suppressing spurious pointer Leave on parent view",
                            Some("input"),
                            Some(&format!("view_id: {}", view_id)),
                        );
                    }
                }
                Motion { .. } => {
                    self.input_state.pointer_x = phys_x;
                    self.input_state.pointer_y = phys_y;

                    if let Some(engine) = &self.engine {
                        if self.input_state.current_view_id != Some(view_id) {
                            self.input_state.current_view_id = Some(view_id);
                            let add_event = self.input_state.make_pointer_event(
                                FlutterPointerPhase_kAdd,
                                view_id,
                                phys_x,
                                phys_y,
                                self.input_state.buttons,
                                FlutterPointerSignalKind_kFlutterPointerSignalKindNone,
                                0.0,
                                0.0,
                            );
                            engine.send_pointer_event(&add_event);
                        }

                        let phase = if self.input_state.buttons != 0 {
                            FlutterPointerPhase_kMove
                        } else {
                            FlutterPointerPhase_kHover
                        };

                        let motion_event = self.input_state.make_pointer_event(
                            phase,
                            view_id,
                            phys_x,
                            phys_y,
                            self.input_state.buttons,
                            FlutterPointerSignalKind_kFlutterPointerSignalKindNone,
                            0.0,
                            0.0,
                        );
                        engine.send_pointer_event(&motion_event);
                    }
                }
                Press { button, serial, .. } => {
                    self.last_pointer_button_serial = Some(serial);
                    self.input_state.pointer_x = phys_x;
                    self.input_state.pointer_y = phys_y;
                    self.input_state.update_button(
                        button,
                        wayland_client::protocol::wl_pointer::ButtonState::Pressed,
                    );

                    if let Some(engine) = &self.engine {
                        let down_event = self.input_state.make_pointer_event(
                            FlutterPointerPhase_kDown,
                            view_id,
                            phys_x,
                            phys_y,
                            self.input_state.buttons,
                            FlutterPointerSignalKind_kFlutterPointerSignalKindNone,
                            0.0,
                            0.0,
                        );
                        engine.send_pointer_event(&down_event);
                    }
                }
                Release { button, serial, .. } => {
                    self.last_pointer_button_serial = Some(serial);
                    self.input_state.pointer_x = phys_x;
                    self.input_state.pointer_y = phys_y;
                    self.input_state.update_button(
                        button,
                        wayland_client::protocol::wl_pointer::ButtonState::Released,
                    );

                    if let Some(engine) = &self.engine {
                        let up_event = self.input_state.make_pointer_event(
                            FlutterPointerPhase_kUp,
                            view_id,
                            phys_x,
                            phys_y,
                            self.input_state.buttons,
                            FlutterPointerSignalKind_kFlutterPointerSignalKindNone,
                            0.0,
                            0.0,
                        );
                        engine.send_pointer_event(&up_event);
                    }
                }
                Axis {
                    horizontal,
                    vertical,
                    ..
                } => {
                    if let Some(engine) = &self.engine {
                        let scroll_event = self.input_state.make_pointer_event(
                            FlutterPointerPhase_kHover,
                            view_id,
                            self.input_state.pointer_x,
                            self.input_state.pointer_y,
                            self.input_state.buttons,
                            FlutterPointerSignalKind_kFlutterPointerSignalKindScroll,
                            horizontal.absolute * self.input_state.scroll_multiplier,
                            vertical.absolute * self.input_state.scroll_multiplier,
                        );
                        engine.send_pointer_event(&scroll_event);
                    }
                }
            }
        }
    }
}

impl KeyboardHandler for WaylandState {
    fn enter(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        _keyboard: &wl_keyboard::WlKeyboard,
        surface: &wl_surface::WlSurface,
        _serial: u32,
        _raw: &[u32],
        _keysyms: &[smithay_client_toolkit::seat::keyboard::Keysym],
    ) {
        if let Some((view_id, _)) = self.surfaces.find_by_wl_surface(surface) {
            self.input_state.keyboard_focused_view_id = Some(view_id);
            crate::logging::trace(
                "Keyboard focus enter",
                Some("input"),
                Some(&format!("view_id: {}", view_id)),
            );
        }
    }

    fn leave(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        _keyboard: &wl_keyboard::WlKeyboard,
        surface: &wl_surface::WlSurface,
        _serial: u32,
    ) {
        if let Some((view_id, _)) = self.surfaces.find_by_wl_surface(surface)
            && self.input_state.keyboard_focused_view_id == Some(view_id)
        {
            self.input_state.keyboard_focused_view_id = None;
            crate::logging::trace(
                "Keyboard focus leave",
                Some("input"),
                Some(&format!("view_id: {}", view_id)),
            );
        }
    }

    fn press_key(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        _keyboard: &wl_keyboard::WlKeyboard,
        serial: u32,
        event: KeyEvent,
    ) {
        self.last_keyboard_serial = Some(serial);
        crate::logging::trace(
            "Press key event",
            Some("input"),
            Some(&format!(
                "raw_code: {}, keysym: {:#x}, utf8: {:?}",
                event.raw_code,
                event.keysym.raw(),
                event.utf8
            )),
        );
        if let Some(engine) = &self.engine {
            let key_event = InputState::make_key_event(
                FlutterKeyEventType_kFlutterKeyEventTypeDown,
                event.raw_code,
                event.keysym.raw(),
                None,
            );
            engine.send_key_event(&key_event);
            self.send_raw_key_event("keydown", event.raw_code, event.keysym.raw(), None);
        }
        self.handle_text_input_key(event.keysym.raw(), event.utf8.as_ref());
    }

    fn repeat_key(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        _keyboard: &wl_keyboard::WlKeyboard,
        _serial: u32,
        event: KeyEvent,
    ) {
        self.on_key_repeat(event);
    }

    fn release_key(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        _keyboard: &wl_keyboard::WlKeyboard,
        _serial: u32,
        event: KeyEvent,
    ) {
        if let Some(engine) = &self.engine {
            let key_event = InputState::make_key_event(
                FlutterKeyEventType_kFlutterKeyEventTypeUp,
                event.raw_code,
                event.keysym.raw(),
                None,
            );
            engine.send_key_event(&key_event);
            self.send_raw_key_event("keyup", event.raw_code, event.keysym.raw(), None);
        }
    }

    fn update_modifiers(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        _keyboard: &wl_keyboard::WlKeyboard,
        _serial: u32,
        modifiers: Modifiers,
        _raw_modifiers: RawModifiers,
        _layout: u32,
    ) {
        self.current_modifiers = modifiers;
    }
}

impl LayerShellHandler for WaylandState {
    fn configure(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        layer: &LayerSurface,
        configure: LayerSurfaceConfigure,
        _serial: u32,
    ) {
        let (view_id, is_initial) = {
            let Some((id, ManagedSurface::Layer(state))) =
                self.surfaces.find_by_wl_surface_mut(layer.wl_surface())
            else {
                return;
            };

            let conf_w = if configure.new_size.0 > 0 {
                configure.new_size.0
            } else {
                state.width
            };
            let conf_h = if configure.new_size.1 > 0 {
                configure.new_size.1
            } else {
                state.height
            };

            state.width = conf_w;
            state.height = conf_h;

            let is_init = !state.configured;
            state.configured = true;
            (id, is_init)
        };

        crate::logging::trace(
            "Layer surface configure",
            Some("wayland"),
            Some(&format!(
                "view_id: {}, new_size: {:?}, is_initial: {}",
                view_id, configure.new_size, is_initial
            )),
        );

        let Some(ManagedSurface::Layer(state)) = self.surfaces.get(view_id) else {
            return;
        };
        let (w, h, scale) = (state.width, state.height, state.scale);
        let wl_surf = state.layer_surface.wl_surface().clone();

        if let Some(vp) = &state.viewport {
            if w > 0 && h > 0 {
                vp.set_destination(w as i32, h as i32);
            }
        } else if self.fractional_scale_manager.is_none() {
            wl_surf.set_buffer_scale(scale.round() as i32);
        }

        if is_initial {
            if let Err(e) = self
                .render_backend
                .create_surface(view_id, &wl_surf, w, h, scale)
            {
                crate::logging::error(
                    "Failed to create render surface for layer view",
                    Some("surface"),
                    Some(&format!("view_id: {}, error: {}", view_id, e)),
                );
                return;
            }

            if let Some(engine) = &self.engine {
                let phys_w = ((w as f64) * scale).round() as usize;
                let phys_h = ((h as f64) * scale).round() as usize;

                if let Err(e) = engine.add_view(view_id, phys_w, phys_h, scale) {
                    crate::logging::error(
                        "Failed to add layer view to engine",
                        Some("view"),
                        Some(&format!("view_id: {}, error: {}", view_id, e)),
                    );
                } else {
                    engine.send_window_metrics(view_id, phys_w, phys_h, scale);
                }

                if let Some(ManagedSurface::Layer(st)) = self.surfaces.get_mut(view_id)
                    && let Some(reply_handle) = st.pending_reply_handle.take()
                {
                    let reply = StandardMethodCodec::encode_success_envelope(&Value::Int(view_id));
                    engine.send_platform_message_response(
                        reply_handle as *const FlutterPlatformMessageResponseHandle,
                        &reply,
                    );
                }
            }
        } else {
            let _ = self.render_backend.resize_surface(view_id, w, h, scale);
            if let Some(engine) = &self.engine {
                let phys_w = ((w as f64) * scale).round() as usize;
                let phys_h = ((h as f64) * scale).round() as usize;
                engine.send_window_metrics(view_id, phys_w, phys_h, scale);
            }
        }
    }

    fn closed(&mut self, _conn: &Connection, _qh: &QueueHandle<Self>, layer: &LayerSurface) {
        if let Some((view_id, _)) = self.surfaces.find_by_wl_surface(layer.wl_surface()) {
            crate::logging::debug(
                "Layer surface closed",
                Some("surface"),
                Some(&format!("view_id: {}", view_id)),
            );
            if let Some(engine) = &self.engine {
                engine.remove_view(view_id);
            }
            self.render_backend.destroy_surface(view_id);
            self.surfaces.remove(view_id);
            self.flush_vsync();
        }
    }
}

impl WindowHandler for WaylandState {
    fn request_close(&mut self, _conn: &Connection, _qh: &QueueHandle<Self>, window: &Window) {
        if let Some((view_id, _)) = self.surfaces.find_by_wl_surface(window.wl_surface()) {
            crate::logging::debug(
                "Window close requested",
                Some("surface"),
                Some(&format!("view_id: {}", view_id)),
            );
            if let Some(engine) = &self.engine {
                let encoded = StandardMethodCodec::encode_method_call(
                    "windowCloseRequested",
                    &Value::Int(view_id),
                );
                engine.send_platform_message("arcane", &encoded);
            }
        }
    }

    fn configure(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        window: &Window,
        configure: WindowConfigure,
        _serial: u32,
    ) {
        let (view_id, is_initial) = {
            let Some((id, ManagedSurface::Window(state))) =
                self.surfaces.find_by_wl_surface_mut(window.wl_surface())
            else {
                return;
            };

            let conf_w = match configure.new_size.0 {
                Some(w) => w.get(),
                None => state.width,
            };
            let conf_h = match configure.new_size.1 {
                Some(h) => h.get(),
                None => state.height,
            };

            state.width = conf_w;
            state.height = conf_h;

            let is_init = !state.configured;
            state.configured = true;
            (id, is_init)
        };

        crate::logging::trace(
            "Window surface configure",
            Some("wayland"),
            Some(&format!(
                "view_id: {}, new_size: {:?}, is_initial: {}",
                view_id, configure.new_size, is_initial
            )),
        );

        let Some(ManagedSurface::Window(state)) = self.surfaces.get(view_id) else {
            return;
        };
        let (w, h, scale) = (state.width, state.height, state.scale);
        let wl_surf = state.window.wl_surface().clone();

        if let Some(vp) = &state.viewport {
            if w > 0 && h > 0 {
                vp.set_destination(w as i32, h as i32);
            }
        } else if self.fractional_scale_manager.is_none() {
            wl_surf.set_buffer_scale(scale.round() as i32);
        }

        if is_initial {
            if let Err(e) = self
                .render_backend
                .create_surface(view_id, &wl_surf, w, h, scale)
            {
                crate::logging::error(
                    "Failed to create render surface for window view",
                    Some("surface"),
                    Some(&format!("view_id: {}, error: {}", view_id, e)),
                );
                return;
            }

            if let Some(engine) = &self.engine {
                let phys_w = ((w as f64) * scale).round() as usize;
                let phys_h = ((h as f64) * scale).round() as usize;

                if let Err(e) = engine.add_view(view_id, phys_w, phys_h, scale) {
                    crate::logging::error(
                        "Failed to add window view to engine",
                        Some("view"),
                        Some(&format!("view_id: {}, error: {}", view_id, e)),
                    );
                } else {
                    engine.send_window_metrics(view_id, phys_w, phys_h, scale);
                }

                if let Some(ManagedSurface::Window(st)) = self.surfaces.get_mut(view_id)
                    && let Some(reply_handle) = st.pending_reply_handle.take()
                {
                    let reply = StandardMethodCodec::encode_success_envelope(&Value::Int(view_id));
                    engine.send_platform_message_response(
                        reply_handle as *const FlutterPlatformMessageResponseHandle,
                        &reply,
                    );
                }
            }
        } else {
            let _ = self.render_backend.resize_surface(view_id, w, h, scale);
            if let Some(engine) = &self.engine {
                let phys_w = ((w as f64) * scale).round() as usize;
                let phys_h = ((h as f64) * scale).round() as usize;
                engine.send_window_metrics(view_id, phys_w, phys_h, scale);
            }
        }
    }
}

impl PopupHandler for WaylandState {
    fn configure(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        popup: &Popup,
        config: PopupConfigure,
    ) {
        let (view_id, is_initial) = {
            let Some((id, ManagedSurface::Popup(state))) =
                self.surfaces.find_by_wl_surface_mut(popup.wl_surface())
            else {
                return;
            };

            let conf_w = if config.width > 0 {
                config.width as u32
            } else {
                state.width
            };
            let conf_h = if config.height > 0 {
                config.height as u32
            } else {
                state.height
            };

            state.width = conf_w;
            state.height = conf_h;

            let is_init = !state.configured;
            state.configured = true;
            (id, is_init)
        };

        crate::logging::trace(
            "Popup surface configure",
            Some("wayland"),
            Some(&format!(
                "view_id: {}, size: ({}x{}), position: {:?}, is_initial: {}",
                view_id, config.width, config.height, config.position, is_initial
            )),
        );

        let Some(ManagedSurface::Popup(state)) = self.surfaces.get(view_id) else {
            return;
        };
        let (w, h, scale) = (state.width, state.height, state.scale);
        let wl_surf = state.popup.wl_surface().clone();

        if let Some(vp) = &state.viewport {
            if w > 0 && h > 0 {
                vp.set_destination(w as i32, h as i32);
            }
        } else if self.fractional_scale_manager.is_none() {
            wl_surf.set_buffer_scale(scale.round() as i32);
        }

        if is_initial {
            if let Err(e) = self
                .render_backend
                .create_surface(view_id, &wl_surf, w, h, scale)
            {
                crate::logging::error(
                    "Failed to create render surface for popup view",
                    Some("surface"),
                    Some(&format!("view_id: {}, error: {}", view_id, e)),
                );
                return;
            }

            if let Some(engine) = &self.engine {
                let phys_w = ((w as f64) * scale).round() as usize;
                let phys_h = ((h as f64) * scale).round() as usize;

                if let Err(e) = engine.add_view(view_id, phys_w, phys_h, scale) {
                    crate::logging::error(
                        "Failed to add popup view to engine",
                        Some("view"),
                        Some(&format!("view_id: {}, error: {}", view_id, e)),
                    );
                } else {
                    engine.send_window_metrics(view_id, phys_w, phys_h, scale);
                }

                if let Some(ManagedSurface::Popup(st)) = self.surfaces.get_mut(view_id)
                    && let Some(reply_handle) = st.pending_reply_handle.take()
                {
                    let reply = StandardMethodCodec::encode_success_envelope(&Value::Int(view_id));
                    engine.send_platform_message_response(
                        reply_handle as *const FlutterPlatformMessageResponseHandle,
                        &reply,
                    );
                }
            }
        } else {
            let _ = self.render_backend.resize_surface(view_id, w, h, scale);
            if let Some(engine) = &self.engine {
                let phys_w = ((w as f64) * scale).round() as usize;
                let phys_h = ((h as f64) * scale).round() as usize;
                engine.send_window_metrics(view_id, phys_w, phys_h, scale);
            }
        }
    }

    fn done(&mut self, _conn: &Connection, _qh: &QueueHandle<Self>, popup: &Popup) {
        if let Some((view_id, _)) = self.surfaces.find_by_wl_surface(popup.wl_surface()) {
            crate::logging::debug(
                "Popup dismissed",
                Some("surface"),
                Some(&format!("view_id: {}", view_id)),
            );
            if let Some(engine) = &self.engine {
                let encoded = StandardMethodCodec::encode_method_call(
                    "windowCloseRequested",
                    &Value::Int(view_id),
                );
                engine.send_platform_message("arcane", &encoded);
            }
        }
    }
}

impl ShmHandler for WaylandState {
    fn shm_state(&mut self) -> &mut Shm {
        &mut self.shm
    }
}

impl BackgroundEffectHandler for WaylandState {
    fn background_effect_state(&mut self) -> &mut BackgroundEffectState {
        &mut self.background_effect_state
    }

    fn update_capabilities(&mut self) {
        crate::logging::debug("Background effect capabilities updated", Some("blur"), None);
    }
}

impl DataDeviceHandler for WaylandState {
    fn enter(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        _data_device: &WlDataDevice,
        _x: f64,
        _y: f64,
        _wl_surface: &WlSurface,
    ) {
    }

    fn leave(&mut self, _conn: &Connection, _qh: &QueueHandle<Self>, _data_device: &WlDataDevice) {}

    fn motion(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        _data_device: &WlDataDevice,
        _x: f64,
        _y: f64,
    ) {
    }

    fn selection(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        data_device: &WlDataDevice,
    ) {
        if self.data_control_manager.is_none()
            && let Some(offer) = data_device
                .data::<DataDeviceData>()
                .unwrap()
                .selection_offer()
        {
            let mimes: Vec<String> = offer.with_mime_types(|m| m.to_vec());
            self.notify_clipboard_changed(&mimes);
        }
    }

    fn drop_performed(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        _data_device: &WlDataDevice,
    ) {
    }
}

impl DataOfferHandler for WaylandState {
    fn source_actions(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        _offer: &mut DragOffer,
        _actions: DndAction,
    ) {
    }

    fn selected_action(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        _offer: &mut DragOffer,
        _actions: DndAction,
    ) {
    }
}

impl DataSourceHandler for WaylandState {
    fn accept_mime(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        _source: &WlDataSource,
        _mime: Option<String>,
    ) {
    }

    fn send_request(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        _source: &WlDataSource,
        mime: String,
        mut fd: WritePipe,
    ) {
        if mime.starts_with("text/") || mime == "UTF8_STRING" || mime == "STRING" {
            let _ = fd.write_all(self.clipboard.as_bytes());
        }
    }

    fn cancelled(&mut self, _conn: &Connection, _qh: &QueueHandle<Self>, _source: &WlDataSource) {
        self.current_copy_source = None;
    }

    fn dnd_dropped(&mut self, _conn: &Connection, _qh: &QueueHandle<Self>, _source: &WlDataSource) {
    }

    fn dnd_finished(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        _source: &WlDataSource,
    ) {
    }

    fn action(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        _source: &WlDataSource,
        _action: DndAction,
    ) {
    }
}

delegate_registry!(WaylandState);

impl ProvidesRegistryState for WaylandState {
    fn registry(&mut self) -> &mut RegistryState {
        &mut self.registry_state
    }
    registry_handlers![OutputState, SeatState];
}

smithay_client_toolkit::delegate_dispatch2!(WaylandState);

wayland_client::delegate_noop!(WaylandState: ignore WpFractionalScaleManagerV1);
wayland_client::delegate_noop!(WaylandState: ignore WpViewporter);
wayland_client::delegate_noop!(WaylandState: ignore WpViewport);
wayland_client::delegate_noop!(WaylandState: ignore WpCursorShapeManagerV1);
wayland_client::delegate_noop!(WaylandState: ignore WpCursorShapeDeviceV1);
wayland_client::delegate_noop!(WaylandState: ignore XdgActivationV1);
wayland_client::delegate_noop!(WaylandState: ignore ExtSessionLockManagerV1);
wayland_client::delegate_noop!(WaylandState: ignore ZwlrScreencopyManagerV1);
wayland_client::delegate_noop!(WaylandState: ignore ZwlrDataControlManagerV1);
wayland_client::delegate_noop!(WaylandState: ignore ZwlrGammaControlManagerV1);
wayland_client::delegate_noop!(WaylandState: ignore wayland_client::protocol::wl_buffer::WlBuffer);

impl wayland_client::Dispatch<ZwlrDataControlDeviceV1, ()> for WaylandState {
    wayland_client::event_created_child!(WaylandState, ZwlrDataControlDeviceV1, [
        0 => (ZwlrDataControlOfferV1, DataControlOfferData::default())
    ]);

    fn event(
        state: &mut Self,
        _proxy: &ZwlrDataControlDeviceV1,
        event: zwlr_data_control_device_v1::Event,
        _data: &(),
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        match event {
            zwlr_data_control_device_v1::Event::DataOffer { .. } => {}
            zwlr_data_control_device_v1::Event::Selection { id } => {
                if let Some(prev) = state.current_data_control_offer.take() {
                    prev.destroy();
                }
                if let Some(offer) = id {
                    let mimes = offer
                        .data::<DataControlOfferData>()
                        .map(|d| d.mime_types.lock().unwrap().clone())
                        .unwrap_or_default();
                    state.current_data_control_offer = Some(offer);
                    state.notify_clipboard_changed(&mimes);
                } else {
                    state.notify_clipboard_changed(&[]);
                }
            }
            zwlr_data_control_device_v1::Event::PrimarySelection { id: _ } => {}
            zwlr_data_control_device_v1::Event::Finished => {
                state.data_control_device = None;
            }
            _ => {}
        }
    }
}

impl wayland_client::Dispatch<ZwlrDataControlOfferV1, DataControlOfferData> for WaylandState {
    fn event(
        _state: &mut Self,
        _proxy: &ZwlrDataControlOfferV1,
        event: zwlr_data_control_offer_v1::Event,
        data: &DataControlOfferData,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        if let zwlr_data_control_offer_v1::Event::Offer { mime_type } = event {
            data.mime_types.lock().unwrap().push(mime_type);
        }
    }
}

impl wayland_client::Dispatch<ZwlrDataControlSourceV1, DataControlSourceData> for WaylandState {
    fn event(
        _state: &mut Self,
        _proxy: &ZwlrDataControlSourceV1,
        event: zwlr_data_control_source_v1::Event,
        data: &DataControlSourceData,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        match event {
            zwlr_data_control_source_v1::Event::Send { mime_type, fd } => {
                let mut file = std::fs::File::from(fd);
                if mime_type.starts_with("text/")
                    || mime_type == "UTF8_STRING"
                    || mime_type == "STRING"
                {
                    let _ = file.write_all(data.text.as_bytes());
                }
            }
            zwlr_data_control_source_v1::Event::Cancelled => {}
            _ => {}
        }
    }
}

fn apply_gamma_ramp(control_state: &OutputGammaState, ramps: &[u8], conn: &Connection) -> bool {
    if control_state.ramp_size == 0 {
        return false;
    }

    match write_gamma_memfd(ramps) {
        Ok(fd) => {
            control_state
                .control
                .set_gamma(unsafe { BorrowedFd::borrow_raw(fd) });
            let _ = conn.flush();
            unsafe { libc::close(fd) };
            true
        }
        Err(error) => {
            crate::logging::warn(
                "Failed to create gamma ramp",
                Some("gamma"),
                Some(&error.to_string()),
            );
            false
        }
    }
}

impl wayland_client::Dispatch<ZwlrGammaControlV1, GammaControlData> for WaylandState {
    fn event(
        state: &mut Self,
        proxy: &ZwlrGammaControlV1,
        event: zwlr_gamma_control_v1::Event,
        data: &GammaControlData,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        match event {
            zwlr_gamma_control_v1::Event::GammaSize { size } => {
                crate::logging::debug(
                    "Gamma size received",
                    Some("gamma"),
                    Some(&format!("output_id: {}, size: {}", data.output_id, size)),
                );
                state.gamma_manager.pending.remove(&data.output_id);

                let Some(output) = state.output_proxy(data.output_id) else {
                    proxy.destroy();
                    state.respond_gamma_size(data.output_id, Err("Unknown output"));
                    state.respond_gamma_ramps(data.output_id, Some("Unknown output"));
                    return;
                };

                let has_size_waiters = state
                    .gamma_manager
                    .size_waiters
                    .contains_key(&data.output_id);
                let pending_ramps = state.gamma_manager.pending_ramps.remove(&data.output_id);

                if !has_size_waiters && pending_ramps.is_none() {
                    drop(OutputGammaState {
                        control: proxy.clone(),
                        ramp_size: size,
                        output,
                    });
                    let _ = state.conn.flush();
                    return;
                }

                state.gamma_manager.controls.insert(
                    data.output_id,
                    OutputGammaState {
                        control: proxy.clone(),
                        ramp_size: size,
                        output,
                    },
                );

                state.respond_gamma_size(data.output_id, Ok(size));

                if let Some(ramps) = pending_ramps {
                    if ramps.len() != size as usize * 6 {
                        state.respond_gamma_ramps(data.output_id, Some("Gamma ramp size mismatch"));
                        return;
                    }

                    let applied = {
                        let control_state =
                            state.gamma_manager.controls.get(&data.output_id).unwrap();
                        apply_gamma_ramp(control_state, &ramps, &state.conn)
                    };

                    state.respond_gamma_ramps(
                        data.output_id,
                        if applied {
                            None
                        } else {
                            Some("Failed to apply gamma ramp")
                        },
                    );
                }
            }
            zwlr_gamma_control_v1::Event::Failed => {
                crate::logging::warn(
                    "Gamma control unavailable or revoked",
                    Some("gamma"),
                    Some(&format!("output_id: {}", data.output_id)),
                );
                state.gamma_manager.pending.remove(&data.output_id);
                state.gamma_manager.pending_ramps.remove(&data.output_id);
                state.gamma_manager.controls.remove(&data.output_id);
                let _ = state.conn.flush();
                proxy.destroy();
                state.respond_gamma_size(
                    data.output_id,
                    Err("Compositor rejected gamma control for this output"),
                );
                state.respond_gamma_ramps(
                    data.output_id,
                    Some("Compositor rejected gamma control for this output"),
                );
            }
            _ => {}
        }
    }
}

impl wayland_client::Dispatch<ZwlrForeignToplevelManagerV1, ()> for WaylandState {
    wayland_client::event_created_child!(WaylandState, ZwlrForeignToplevelManagerV1, [
        0 => (ZwlrForeignToplevelHandleV1, ToplevelHandleData::default())
    ]);

    fn event(
        _state: &mut Self,
        _proxy: &ZwlrForeignToplevelManagerV1,
        event: zwlr_foreign_toplevel_manager_v1::Event,
        _data: &(),
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        match event {
            zwlr_foreign_toplevel_manager_v1::Event::Toplevel { .. } => {}
            zwlr_foreign_toplevel_manager_v1::Event::Finished => {}
            _ => {}
        }
    }
}

impl wayland_client::Dispatch<ZwlrForeignToplevelHandleV1, ToplevelHandleData> for WaylandState {
    fn event(
        state: &mut Self,
        proxy: &ZwlrForeignToplevelHandleV1,
        event: zwlr_foreign_toplevel_handle_v1::Event,
        data: &ToplevelHandleData,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        match event {
            zwlr_foreign_toplevel_handle_v1::Event::Title { title } => {
                data.pending.lock().unwrap().title = title;
            }
            zwlr_foreign_toplevel_handle_v1::Event::AppId { app_id } => {
                data.pending.lock().unwrap().app_id = app_id;
            }
            zwlr_foreign_toplevel_handle_v1::Event::OutputEnter { output } => {
                if let Some(info) = state.output_state.info(&output) {
                    let mut p = data.pending.lock().unwrap();
                    if !p.outputs.contains(&info.id) {
                        p.outputs.push(info.id);
                    }
                }
            }
            zwlr_foreign_toplevel_handle_v1::Event::OutputLeave { output } => {
                if let Some(info) = state.output_state.info(&output) {
                    data.pending
                        .lock()
                        .unwrap()
                        .outputs
                        .retain(|&id| id != info.id);
                }
            }
            zwlr_foreign_toplevel_handle_v1::Event::State { state: raw_bytes } => {
                let mut maximized = false;
                let mut minimized = false;
                let mut activated = false;
                let mut fullscreen = false;
                for &chunk in raw_bytes.as_chunks::<4>().0 {
                    let val = u32::from_ne_bytes(chunk);
                    match val {
                        0 => maximized = true,
                        1 => minimized = true,
                        2 => activated = true,
                        3 => fullscreen = true,
                        _ => {}
                    }
                }
                let mut p = data.pending.lock().unwrap();
                p.maximized = maximized;
                p.minimized = minimized;
                p.activated = activated;
                p.fullscreen = fullscreen;
            }
            zwlr_foreign_toplevel_handle_v1::Event::Parent { parent } => {
                let parent_id = parent
                    .as_ref()
                    .and_then(|p| p.data::<ToplevelHandleData>().map(|d| d.id));
                data.pending.lock().unwrap().parent_handle_id = parent_id;
            }
            zwlr_foreign_toplevel_handle_v1::Event::Done => {
                let snapshot = data.pending.lock().unwrap().clone();
                state
                    .foreign_toplevel_manager
                    .insert_or_update(proxy.clone(), snapshot.clone());
                state.notify_foreign_toplevel_updated(&snapshot);
            }
            zwlr_foreign_toplevel_handle_v1::Event::Closed => {
                let id = data.id;
                state.foreign_toplevel_manager.remove(id);
                state.notify_foreign_toplevel_closed(id);
                proxy.destroy();
            }
            _ => {}
        }
    }
}

impl wayland_client::Dispatch<XdgActivationTokenV1, ActivationTokenData> for WaylandState {
    fn event(
        state: &mut Self,
        proxy: &XdgActivationTokenV1,
        event: xdg_activation_token_v1::Event,
        data: &ActivationTokenData,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        if let xdg_activation_token_v1::Event::Done { token } = event {
            crate::logging::debug(
                "Received XDG activation token",
                Some("wayland"),
                Some(&token),
            );
            if let Some(engine) = &state.engine {
                let response_handle =
                    data.response_handle as *const FlutterPlatformMessageResponseHandle;
                if !response_handle.is_null() {
                    let success =
                        StandardMethodCodec::encode_success_envelope(&Value::String(token));
                    engine.send_platform_message_response(response_handle, &success);
                }
            }
            proxy.destroy();
        }
    }
}

impl wayland_client::Dispatch<ExtSessionLockV1, ()> for WaylandState {
    fn event(
        state: &mut Self,
        _proxy: &ExtSessionLockV1,
        event: ext_session_lock_v1::Event,
        _data: &(),
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        match event {
            ext_session_lock_v1::Event::Locked => {
                crate::logging::info(
                    "Session lock active (locked event received)",
                    Some("lock"),
                    None,
                );
                if let Some(engine) = &state.engine {
                    let encoded =
                        StandardMethodCodec::encode_method_call("sessionLocked", &Value::Null);
                    engine.send_platform_message("arcane", &encoded);
                }
                state.flush_vsync();
            }
            ext_session_lock_v1::Event::Finished => {
                crate::logging::warn("Session lock finished by compositor", Some("lock"), None);
                state.cleanup_lock_surfaces();
                state.active_lock = None;
                if let Some(engine) = &state.engine {
                    let encoded = StandardMethodCodec::encode_method_call(
                        "sessionLockFinished",
                        &Value::Null,
                    );
                    engine.send_platform_message("arcane", &encoded);
                }
            }
            _ => {}
        }
    }
}

impl wayland_client::Dispatch<ExtSessionLockSurfaceV1, LockSurfaceData> for WaylandState {
    fn event(
        state: &mut Self,
        proxy: &ExtSessionLockSurfaceV1,
        event: ext_session_lock_surface_v1::Event,
        data: &LockSurfaceData,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        if let ext_session_lock_surface_v1::Event::Configure {
            serial,
            width,
            height,
        } = event
        {
            state.handle_lock_surface_configure(proxy, data.view_id, serial, width, height);
        }
    }
}

impl wayland_client::Dispatch<ZwlrScreencopyFrameV1, ScreencopyFrameData> for WaylandState {
    fn event(
        state: &mut Self,
        proxy: &ZwlrScreencopyFrameV1,
        event: zwlr_screencopy_frame_v1::Event,
        data: &ScreencopyFrameData,
        _conn: &Connection,
        qh: &QueueHandle<Self>,
    ) {
        match event {
            zwlr_screencopy_frame_v1::Event::Buffer {
                format,
                width,
                height,
                stride,
            } => {
                let fmt = match format {
                    wayland_client::WEnum::Value(f) => f,
                    _ => wayland_client::protocol::wl_shm::Format::Argb8888,
                };
                if let Some(entry) = state.active_screencopies.get_mut(&data.id) {
                    entry.format = fmt;
                    entry.width = width;
                    entry.height = height;
                    entry.stride = stride;

                    if proxy.version() < 3
                        && let Ok(mut pool) = RawPool::new((stride * height) as usize, &state.shm)
                    {
                        let buf = pool.create_buffer(
                            0,
                            width as i32,
                            height as i32,
                            stride as i32,
                            fmt,
                            (),
                            qh,
                        );
                        proxy.copy(&buf);
                        entry.buffer = Some(buf);
                        entry.pool = Some(pool);
                    }
                }
            }
            zwlr_screencopy_frame_v1::Event::BufferDone => {
                if let Some(entry) = state.active_screencopies.get_mut(&data.id) {
                    let (w, h, stride, format) =
                        (entry.width, entry.height, entry.stride, entry.format);
                    if let Ok(mut pool) = RawPool::new((stride * h) as usize, &state.shm) {
                        let buf = pool.create_buffer(
                            0,
                            w as i32,
                            h as i32,
                            stride as i32,
                            format,
                            (),
                            qh,
                        );
                        proxy.copy(&buf);
                        entry.buffer = Some(buf);
                        entry.pool = Some(pool);
                    }
                }
            }
            zwlr_screencopy_frame_v1::Event::Ready { .. } => {
                if let Some(mut entry) = state.active_screencopies.remove(&data.id) {
                    let (w, h, stride) = (entry.width, entry.height, entry.stride);
                    let mut rgba = vec![0u8; (w * h * 4) as usize];
                    if let Some(ref mut pool) = entry.pool {
                        let mmap = pool.mmap();
                        let row_bytes = (w * 4) as usize;
                        let stride_bytes = stride as usize;
                        for y in 0..h as usize {
                            let src_start = y * stride_bytes;
                            let src_end = src_start + row_bytes;
                            let dst_start = y * row_bytes;
                            let dst_end = dst_start + row_bytes;
                            if src_end <= mmap.len() && dst_end <= rgba.len() {
                                rgba[dst_start..dst_end].copy_from_slice(&mmap[src_start..src_end]);
                            }
                        }
                        for chunk in rgba.as_chunks_mut::<4>().0 {
                            let b = chunk[0];
                            let r = chunk[2];
                            chunk[0] = r;
                            chunk[2] = b;
                            chunk[3] = 255;
                        }
                    }

                    if let Some(engine) = &state.engine {
                        let response_handle =
                            entry.response_handle as *const FlutterPlatformMessageResponseHandle;
                        if !response_handle.is_null() {
                            let map = vec![
                                (Value::String("width".into()), Value::Int(w as i64)),
                                (Value::String("height".into()), Value::Int(h as i64)),
                                (Value::String("pixels".into()), Value::Uint8List(rgba)),
                            ];
                            let success =
                                StandardMethodCodec::encode_success_envelope(&Value::Map(map));
                            engine.send_platform_message_response(response_handle, &success);
                        }
                    }
                    entry.frame.destroy();
                }
            }
            zwlr_screencopy_frame_v1::Event::Failed => {
                if let Some(entry) = state.active_screencopies.remove(&data.id) {
                    if let Some(engine) = &state.engine {
                        let response_handle =
                            entry.response_handle as *const FlutterPlatformMessageResponseHandle;
                        if !response_handle.is_null() {
                            let err = StandardMethodCodec::encode_error_envelope(
                                "CAPTURE_FAILED",
                                "Compositor failed to capture screen frame",
                                &Value::Null,
                            );
                            engine.send_platform_message_response(response_handle, &err);
                        }
                    }
                    entry.frame.destroy();
                }
            }
            _ => {}
        }
    }
}

fn flutter_cursor_kind_to_shape(kind: &str) -> Option<Shape> {
    match kind {
        "none" => None,
        "basic" => Some(Shape::Default),
        "click" => Some(Shape::Pointer),
        "text" => Some(Shape::Text),
        "verticalText" => Some(Shape::VerticalText),
        "cell" => Some(Shape::Cell),
        "contextMenu" => Some(Shape::ContextMenu),
        "alias" => Some(Shape::Alias),
        "copy" => Some(Shape::Copy),
        "progress" => Some(Shape::Progress),
        "wait" => Some(Shape::Wait),
        "help" => Some(Shape::Help),
        "move" => Some(Shape::Move),
        "forbidden" => Some(Shape::NotAllowed),
        "noDrop" => Some(Shape::NoDrop),
        "grab" => Some(Shape::Grab),
        "grabbing" => Some(Shape::Grabbing),
        "allScroll" => Some(Shape::AllScroll),
        "precise" => Some(Shape::Crosshair),
        "resizeColumn" => Some(Shape::ColResize),
        "resizeRow" => Some(Shape::RowResize),
        "resizeDown" => Some(Shape::SResize),
        "resizeDownLeft" => Some(Shape::SwResize),
        "resizeDownRight" => Some(Shape::SeResize),
        "resizeLeft" => Some(Shape::WResize),
        "resizeLeftRight" => Some(Shape::EwResize),
        "resizeRight" => Some(Shape::EResize),
        "resizeUp" => Some(Shape::NResize),
        "resizeUpDown" => Some(Shape::NsResize),
        "resizeUpLeft" => Some(Shape::NwResize),
        "resizeUpRight" => Some(Shape::NeResize),
        "resizeUpLeftDownRight" => Some(Shape::NwseResize),
        "resizeUpRightDownLeft" => Some(Shape::NeswResize),
        "zoomIn" => Some(Shape::ZoomIn),
        "zoomOut" => Some(Shape::ZoomOut),
        _ => Some(Shape::Default),
    }
}

fn cursor_shape_name_to_shape(name: &str) -> Option<Shape> {
    match name {
        "default" => Some(Shape::Default),
        "contextMenu" => Some(Shape::ContextMenu),
        "help" => Some(Shape::Help),
        "pointer" => Some(Shape::Pointer),
        "progress" => Some(Shape::Progress),
        "wait" => Some(Shape::Wait),
        "cell" => Some(Shape::Cell),
        "crosshair" => Some(Shape::Crosshair),
        "text" => Some(Shape::Text),
        "verticalText" => Some(Shape::VerticalText),
        "alias" => Some(Shape::Alias),
        "copy" => Some(Shape::Copy),
        "move" => Some(Shape::Move),
        "noDrop" => Some(Shape::NoDrop),
        "notAllowed" => Some(Shape::NotAllowed),
        "grab" => Some(Shape::Grab),
        "grabbing" => Some(Shape::Grabbing),
        "allScroll" => Some(Shape::AllScroll),
        "colResize" => Some(Shape::ColResize),
        "rowResize" => Some(Shape::RowResize),
        "nResize" => Some(Shape::NResize),
        "eResize" => Some(Shape::EResize),
        "sResize" => Some(Shape::SResize),
        "wResize" => Some(Shape::WResize),
        "neResize" => Some(Shape::NeResize),
        "nwResize" => Some(Shape::NwResize),
        "seResize" => Some(Shape::SeResize),
        "swResize" => Some(Shape::SwResize),
        "ewResize" => Some(Shape::EwResize),
        "nsResize" => Some(Shape::NsResize),
        "neswResize" => Some(Shape::NeswResize),
        "nwseResize" => Some(Shape::NwseResize),
        "zoomIn" => Some(Shape::ZoomIn),
        "zoomOut" => Some(Shape::ZoomOut),
        "none" => None,
        _ => Some(Shape::Default),
    }
}

impl wayland_client::Dispatch<WpFractionalScaleV1, FractionalScaleData> for WaylandState {
    fn event(
        state: &mut Self,
        _proxy: &WpFractionalScaleV1,
        event: wp_fractional_scale_v1::Event,
        data: &FractionalScaleData,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        if let wp_fractional_scale_v1::Event::PreferredScale { scale } = event {
            let new_scale = (scale as f64) / 120.0;
            crate::logging::trace(
                "Fractional scale preferred scale event",
                Some("wayland"),
                Some(&format!(
                    "view_id: {}, scale: {:.3}",
                    data.view_id, new_scale
                )),
            );
            state.handle_scale_changed(data.view_id, new_scale);
        }
    }
}
