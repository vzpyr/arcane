use std::collections::HashMap;
use std::os::raw::c_void;
use std::sync::Arc;

use smithay_client_toolkit::{
    compositor::{CompositorHandler, CompositorState, FrameCallbackData, Region},
    delegate_registry,
    output::{OutputHandler, OutputState},
    registry::{ProvidesRegistryState, RegistryState},
    registry_handlers,
    seat::{
        keyboard::{KeyEvent, KeyboardHandler, Modifiers, RawModifiers},
        pointer::{PointerEvent, PointerEventKind, PointerHandler},
        Capability, SeatHandler, SeatState,
    },
    shell::{
        wlr_layer::{
            KeyboardInteractivity, Layer, LayerShell, LayerShellHandler, LayerSurface,
            LayerSurfaceConfigure,
        },
        xdg::{
            popup::{Popup, PopupConfigure, PopupHandler},
            window::{DecorationMode, Window, WindowConfigure, WindowDecorations, WindowHandler},
            XdgPositioner, XdgShell, XdgSurface,
        },
        WaylandSurface,
    },
    shm::{Shm, ShmHandler},
};
use wayland_client::{
    protocol::{wl_keyboard, wl_output, wl_pointer, wl_seat, wl_surface},
    Connection, Proxy, QueueHandle,
};

use crate::bridge::{StandardMethodCodec, Value};
use crate::engine::{FlutterEngineWrapper, TaskRunnerState};
use wayland_protocols::ext::session_lock::v1::client::{
    ext_session_lock_manager_v1::ExtSessionLockManagerV1,
    ext_session_lock_surface_v1::{self, ExtSessionLockSurfaceV1},
    ext_session_lock_v1::{self, ExtSessionLockV1},
};
use wayland_protocols_wlr::screencopy::v1::client::{
    zwlr_screencopy_frame_v1::{self, ZwlrScreencopyFrameV1},
    zwlr_screencopy_manager_v1::ZwlrScreencopyManagerV1,
};
use smithay_client_toolkit::shm::raw::RawPool;
use wayland_protocols::wp::cursor_shape::v1::client::{
    wp_cursor_shape_device_v1::{Shape, WpCursorShapeDeviceV1},
    wp_cursor_shape_manager_v1::WpCursorShapeManagerV1,
};
use wayland_protocols::wp::fractional_scale::v1::client::{
    wp_fractional_scale_manager_v1::WpFractionalScaleManagerV1,
    wp_fractional_scale_v1::{self, WpFractionalScaleV1},
};
use wayland_protocols::wp::viewporter::client::{
    wp_viewport::WpViewport,
    wp_viewporter::WpViewporter,
};
use wayland_protocols::xdg::activation::v1::client::{
    xdg_activation_token_v1::{self, XdgActivationTokenV1},
    xdg_activation_v1::XdgActivationV1,
};
use wayland_protocols::xdg::shell::client::xdg_positioner;
use crate::flutter_sys::*;
use crate::input::{byte_to_utf16_offset, utf16_to_byte_offset, InputState, TextInputState};
use crate::outputs::collect_outputs;
use crate::render::RenderBackend;
use crate::surfaces::{
    validate_layer_config, LayerSurfaceState, LockSurfaceState, ManagedSurface, PopupSurfaceState,
    SurfaceManager, WindowSurfaceState, WlEdges,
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
    pub lock_session_reply_handle: Option<usize>,
    pub screencopy_manager: Option<ZwlrScreencopyManagerV1>,
    pub active_screencopies: HashMap<u32, ScreencopyFrameState>,
    pub next_screencopy_id: u32,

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
    pub pending_frame_callback: bool,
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
            lock_session_reply_handle: None,
            screencopy_manager,
            active_screencopies: HashMap::new(),
            next_screencopy_id: 1,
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
            pending_frame_callback: false,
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
                    Some(&format!("view_id: {}, old: {}, new: {}", view_id, old_scale, new_scale)),
                );

                let phys_w = ((width as f64) * new_scale).round() as usize;
                let phys_h = ((height as f64) * new_scale).round() as usize;

                let _ = self.render_backend.resize_surface(view_id, width, height, new_scale);

                if let Some(engine) = &self.engine {
                    engine.send_window_metrics(view_id, phys_w, phys_h, new_scale);
                }
            }
        }
    }

    pub fn set_engine(&mut self, engine: FlutterEngineWrapper) {
        self.engine = Some(engine);
    }

    pub fn on_vsync_request(&mut self, baton: isize) {
        let Some(engine) = &self.engine else {
            return;
        };

        if !self.has_presented || self.surfaces.is_empty() {
            let now = unsafe { FlutterEngineGetCurrentTime() };
            unsafe {
                FlutterEngineOnVsync(engine.handle, baton, now, now + 16_666_666);
            }
            return;
        }

        if !self.pending_frame_callback {
            // No frame is currently in-flight with the compositor; immediately fulfill
            // vsync so Flutter can draw the first animation/interaction frame without delay.
            let now = unsafe { FlutterEngineGetCurrentTime() };
            unsafe {
                FlutterEngineOnVsync(engine.handle, baton, now, now + 16_666_666);
            }
        } else {
            // A frame has already been committed and is awaiting the compositor's next vblank.
            // Queue this vsync request; it will be fulfilled as soon as `frame()` fires.
            self.vsync_batons.push(baton);
        }
    }

    pub fn flush_vsync(&mut self) {
        self.pending_frame_callback = false;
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

    pub fn create_backing_store(
        &mut self,
        config: &FlutterBackingStoreConfig,
        backing_store_out: &mut FlutterBackingStore,
    ) -> bool {
        let state_ptr = self as *mut WaylandState as *mut c_void;
        self.render_backend.create_backing_store(config, backing_store_out, state_ptr)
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
            let wl_surface = surface.wl_surface().clone();
            self.render_backend.present(view_id);
            self.has_presented = true;

            // Request frame callback for vsync BEFORE committing
            wl_surface.frame(&self.qh, FrameCallbackData(wl_surface.clone()));
            self.pending_frame_callback = true;

            // Commit the surface so the compositor receives the newly attached buffer AND the frame callback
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

        if channel != "shellhost" {
            if let Some(engine) = &self.engine {
                if !response_handle.is_null() {
                    let empty_reply = b"";
                    engine.send_platform_message_response(response_handle, empty_reply);
                }
            }
            return;
        }

        let call = match StandardMethodCodec::decode_method_call(data) {
            Ok(c) => c,
            Err(e) => {
                crate::logging::error(
                    "Failed to decode method call",
                    Some("bridge"),
                    Some(&format!("channel: shellhost, error: {}", e)),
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
            "startWindowDrag" => self.handle_start_window_drag(call.args, response_handle),
            "setCursorShape" => self.handle_set_cursor_shape(call.args, response_handle),
            "requestActivationToken" => {
                self.handle_request_activation_token(call.args, response_handle)
            }
            "activateSurface" => self.handle_activate_surface(call.args, response_handle),
            "acquireSessionLock" => self.handle_acquire_session_lock(response_handle),
            "createLockSurface" => self.handle_create_lock_surface(call.args, response_handle),
            "unlockSession" => self.handle_unlock_session(response_handle),
            "captureOutput" => self.handle_capture_output(call.args, response_handle),
            other => {
                crate::logging::warn(
                    "Ignored unknown method on shellhost channel",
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
            crate::logging::trace(
                "Received text input method",
                Some("bridge"),
                Some(method),
            );
            match method {
                "TextInput.setClient" => {
                    if let Some(arr) = args.and_then(|a| a.as_array()) {
                        if let Some(id) = arr.first().and_then(|i| i.as_i64()) {
                            self.text_input.client_id = Some(id);
                            if let Some(config) = arr.get(1) {
                                if let Some(action) = config.get("inputAction").and_then(|a| a.as_str()) {
                                    self.text_input.input_action = action.to_string();
                                }
                            }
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
        if let Some(engine) = &self.engine {
            if !response_handle.is_null() {
                // Flutter's JSONMethodCodec decodes envelope [result], so [null] is success returning null
                let empty_reply = b"[null]";
                engine.send_platform_message_response(response_handle, empty_reply);
            }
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
                        self.clipboard = text.to_string();
                    }
                    serde_json::json!([null])
                }
                "Clipboard.getData" => {
                    serde_json::json!([{"text": self.clipboard}])
                }
                "Clipboard.hasStrings" => {
                    serde_json::json!([{"value": !self.clipboard.is_empty()}])
                }
                _ => serde_json::json!([null]),
            };

            if let Some(engine) = &self.engine {
                if !response_handle.is_null() {
                    let reply_str = serde_json::to_string(&response_json).unwrap();
                    engine.send_platform_message_response(response_handle, reply_str.as_bytes());
                }
            }
        } else if let Some(engine) = &self.engine {
            if !response_handle.is_null() {
                engine.send_platform_message_response(response_handle, b"[null]");
            }
        }
    }

    pub fn handle_text_input_key(&mut self, keysym: u32, utf8: Option<&String>) {
        if self.text_input.client_id.is_none() {
            return;
        }

        match keysym {
            // Backspace
            0xff08 => {
                if self.text_input.backspace() {
                    self.send_text_input_update();
                }
            }
            // Delete
            0xffff => {
                if self.text_input.delete() {
                    self.send_text_input_update();
                }
            }
            // Return / Enter (standard and numpad)
            0xff0d | 0xff8d => {
                self.send_text_input_action();
            }
            // Left arrow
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
            // Right arrow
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
            // Home
            0xff50 => {
                self.text_input.selection_base = 0;
                self.text_input.selection_extent = 0;
                self.send_text_input_update();
            }
            // End
            0xff57 => {
                let total_utf16 = self.text_input.text.encode_utf16().count();
                self.text_input.selection_base = total_utf16;
                self.text_input.selection_extent = total_utf16;
                self.send_text_input_update();
            }
            _ => {
                if let Some(s) = utf8 {
                    if !s.is_empty() && s.chars().all(|c| !c.is_control() || c == '\t') {
                        self.text_input.insert_text(s);
                        self.send_text_input_update();
                    }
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
        let unicode = utf8.and_then(|s| s.chars().next()).map(|c| c as u32).unwrap_or(0);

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
            let c_char = event.utf8.as_ref().and_then(|s| std::ffi::CString::new(s.as_str()).ok());
            let char_ptr = c_char.as_ref().map(|c| c.as_ptr());
            let key_event = InputState::make_key_event(
                FlutterKeyEventType_kFlutterKeyEventTypeRepeat,
                event.raw_code,
                event.keysym.raw(),
                char_ptr,
            );
            engine.send_key_event(&key_event);
            self.send_raw_key_event("keydown", event.raw_code, event.keysym.raw(), event.utf8.as_ref());
        }
        self.handle_text_input_key(event.keysym.raw(), event.utf8.as_ref());
    }

    pub fn apply_cursor_shape(&mut self, shape: Option<Shape>) {
        self.current_cursor_shape = shape;
        let serial = self.last_pointer_enter_serial.or(self.last_pointer_button_serial);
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
        if let Ok(call) = StandardMethodCodec::decode_method_call(data) {
            if call.method == "activateSystemCursor" {
                let kind = call
                    .args
                    .get_map_value("kind")
                    .and_then(|v| v.as_str())
                    .unwrap_or("basic");
                let shape = flutter_cursor_kind_to_shape(kind);
                self.apply_cursor_shape(shape);
            }
        }
        if let Some(engine) = &self.engine {
            if !response_handle.is_null() {
                let success = StandardMethodCodec::encode_success_envelope(&Value::Null);
                engine.send_platform_message_response(response_handle, &success);
            }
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
        if let Some(engine) = &self.engine {
            if !response_handle.is_null() {
                let success = StandardMethodCodec::encode_success_envelope(&Value::Null);
                engine.send_platform_message_response(response_handle, &success);
            }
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

        if let Some(vid) = view_id {
            if let Some(surface) = self.surfaces.get(vid) {
                token_proxy.set_surface(surface.wl_surface());
            }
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

        if let Some(engine) = &self.engine {
            if !response_handle.is_null() {
                let success = StandardMethodCodec::encode_success_envelope(&Value::Null);
                engine.send_platform_message_response(response_handle, &success);
            }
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
        self.lock_session_reply_handle = Some(response_handle as usize);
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

        let target_output = output_id.and_then(|id| {
            self.output_state
                .outputs()
                .find(|o| self.output_state.info(o).map(|i| i.id as i64) == Some(id))
        });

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
        let lock_surface = lock.get_lock_surface(&wl_surface, &target_output, &self.qh, LockSurfaceData { view_id });

        let scale = self
            .output_state
            .info(&target_output)
            .map(|i| i.scale_factor.max(1) as f64)
            .unwrap_or(1.0);

        let viewport = self.viewporter.as_ref().map(|vp| {
            vp.get_viewport(&wl_surface, &self.qh, ())
        });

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

        if let Some(engine) = &self.engine {
            if !response_handle.is_null() {
                let success = StandardMethodCodec::encode_success_envelope(&Value::Null);
                engine.send_platform_message_response(response_handle, &success);
            }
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
            (is_init, state.width, state.height, state.scale, state.pending_reply_handle.take(), state.wl_surface.clone())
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
            if let Err(e) = self.render_backend.create_surface(view_id, &wl_surf, w, h, scale) {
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
                }
            }

            if let Some(handle) = pending_reply {
                if let Some(engine) = &self.engine {
                    let success = StandardMethodCodec::encode_success_envelope(&Value::Int(view_id));
                    engine.send_platform_message_response(handle as *const FlutterPlatformMessageResponseHandle, &success);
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

        wl_surf.commit();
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

        let target_output = output_id.and_then(|id| {
            self.output_state
                .outputs()
                .find(|o| self.output_state.info(o).map(|i| i.id as i64) == Some(id))
        });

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
            let x = region.get_map_value("x").and_then(|v| v.as_f64()).unwrap_or(0.0) as i32;
            let y = region.get_map_value("y").and_then(|v| v.as_f64()).unwrap_or(0.0) as i32;
            let w = region.get_map_value("width").and_then(|v| v.as_f64()).unwrap_or(0.0) as i32;
            let h = region.get_map_value("height").and_then(|v| v.as_f64()).unwrap_or(0.0) as i32;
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
            .unwrap_or("shellhost-layer");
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
                let err = StandardMethodCodec::encode_error_envelope(
                    "INVALID_CONFIG",
                    msg,
                    &Value::Null,
                );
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
            fsm.get_fractional_scale(layer_surface.wl_surface(), &self.qh, FractionalScaleData { view_id })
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

            if let Some(vp) = &state.viewport {
                if state.width > 0 && state.height > 0 {
                    vp.set_destination(state.width as i32, state.height as i32);
                }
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
                        let x = r
                            .get_map_value("x")
                            .and_then(|v| v.as_f64())
                            .unwrap_or(0.0);
                        let y = r
                            .get_map_value("y")
                            .and_then(|v| v.as_f64())
                            .unwrap_or(0.0);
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
                // Whole surface takes input
                wl_surf.set_input_region(None);
                wl_surf.commit();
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
            .unwrap_or("shellhost-window");
        let app_id = args
            .get_map_value("appId")
            .and_then(|v| v.as_str())
            .unwrap_or("shellhost-window");
        let width = args
            .get_map_value("width")
            .and_then(|v| v.as_f64())
            .unwrap_or(800.0) as u32;
        let height = args
            .get_map_value("height")
            .and_then(|v| v.as_f64())
            .unwrap_or(600.0) as u32;
        let min_w = args.get_map_value("minWidth").and_then(|v| v.as_f64()).map(|v| v as u32);
        let min_h = args.get_map_value("minHeight").and_then(|v| v.as_f64()).map(|v| v as u32);
        let max_w = args.get_map_value("maxWidth").and_then(|v| v.as_f64()).map(|v| v as u32);
        let max_h = args.get_map_value("maxHeight").and_then(|v| v.as_f64()).map(|v| v as u32);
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
            fsm.get_fractional_scale(window.wl_surface(), &self.qh, FractionalScaleData { view_id })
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
            if let Some(title) = cfg.get_map_value("title").and_then(|v| v.as_str()) {
                if state.title != title {
                    state.title = title.to_string();
                    state.window.set_title(title);
                }
            }

            if let Some(app_id) = cfg.get_map_value("appId").and_then(|v| v.as_str()) {
                if state.app_id != app_id {
                    state.app_id = app_id.to_string();
                    state.window.set_app_id(app_id);
                }
            }

            let min_w = cfg.get_map_value("minWidth").and_then(|v| v.as_f64()).map(|v| v as u32);
            let min_h = cfg.get_map_value("minHeight").and_then(|v| v.as_f64()).map(|v| v as u32);
            let new_min = match (min_w, min_h) {
                (Some(w), Some(h)) => Some((w, h)),
                _ => None,
            };
            if state.min_size != new_min {
                state.min_size = new_min;
                state.window.set_min_size(new_min);
            }

            let max_w = cfg.get_map_value("maxWidth").and_then(|v| v.as_f64()).map(|v| v as u32);
            let max_h = cfg.get_map_value("maxHeight").and_then(|v| v.as_f64()).map(|v| v as u32);
            let new_max = match (max_w, max_h) {
                (Some(w), Some(h)) => Some((w, h)),
                _ => None,
            };
            if state.max_size != new_max {
                state.max_size = new_max;
                state.window.set_max_size(new_max);
            }

            if let Some(dec) = cfg.get_map_value("decorated").and_then(|v| v.as_bool()) {
                if state.decorated != dec {
                    state.decorated = dec;
                    let mode = if dec {
                        DecorationMode::Server
                    } else {
                        DecorationMode::Client
                    };
                    state.window.request_decoration_mode(Some(mode));
                }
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

        let anchor_x = args.get_map_value("anchorX").and_then(|v| v.as_f64()).unwrap_or(0.0);
        let anchor_y = args.get_map_value("anchorY").and_then(|v| v.as_f64()).unwrap_or(0.0);
        let anchor_w = args.get_map_value("anchorWidth").and_then(|v| v.as_f64()).unwrap_or(1.0).max(1.0);
        let anchor_h = args.get_map_value("anchorHeight").and_then(|v| v.as_f64()).unwrap_or(1.0).max(1.0);

        let width = args.get_map_value("width").and_then(|v| v.as_f64()).unwrap_or(200.0).max(1.0);
        let height = args.get_map_value("height").and_then(|v| v.as_f64()).unwrap_or(200.0).max(1.0);

        let offset_x = args.get_map_value("offsetX").and_then(|v| v.as_f64()).unwrap_or(0.0);
        let offset_y = args.get_map_value("offsetY").and_then(|v| v.as_f64()).unwrap_or(0.0);

        let gravity_idx = args.get_map_value("gravity").and_then(|v| v.as_i64()).unwrap_or(2);
        let anchor_idx = args.get_map_value("anchor").and_then(|v| v.as_i64()).unwrap_or(6);
        let grab = args.get_map_value("grab").and_then(|v| v.as_bool()).unwrap_or(true);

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
        positioner.set_anchor_rect(anchor_x as i32, anchor_y as i32, anchor_w as i32, anchor_h as i32);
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
                let popup = match Popup::from_surface(
                    None,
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
                self.last_pointer_button_serial.or(self.last_keyboard_serial),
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
            fsm.get_fractional_scale(popup.wl_surface(), &self.qh, FractionalScaleData { view_id })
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
            engine.send_platform_message("shellhost", &encoded);
        }
    }
}

// SCTK Delegate implementations

impl CompositorHandler for WaylandState {
    fn scale_factor_changed(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        surface: &wl_surface::WlSurface,
        new_factor: i32,
    ) {
        if self.fractional_scale_manager.is_none() {
            if let Some((view_id, _)) = self.surfaces.find_by_wl_surface(surface) {
                self.handle_scale_changed(view_id, new_factor.max(1) as f64);
            }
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
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        output: wl_output::WlOutput,
    ) {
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

    fn new_seat(&mut self, _conn: &Connection, _qh: &QueueHandle<Self>, seat: wl_seat::WlSeat) {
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
                    self.input_state
                        .update_button(button, wayland_client::protocol::wl_pointer::ButtonState::Pressed);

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
                    self.input_state
                        .update_button(button, wayland_client::protocol::wl_pointer::ButtonState::Released);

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
                            -horizontal.absolute,
                            -vertical.absolute,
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
        if let Some((view_id, _)) = self.surfaces.find_by_wl_surface(surface) {
            if self.input_state.keyboard_focused_view_id == Some(view_id) {
                self.input_state.keyboard_focused_view_id = None;
                crate::logging::trace(
                    "Keyboard focus leave",
                    Some("input"),
                    Some(&format!("view_id: {}", view_id)),
                );
            }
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
            let c_char = event.utf8.as_ref().and_then(|s| std::ffi::CString::new(s.as_str()).ok());
            let char_ptr = c_char.as_ref().map(|c| c.as_ptr());
            let key_event = InputState::make_key_event(
                FlutterKeyEventType_kFlutterKeyEventTypeDown,
                event.raw_code,
                event.keysym.raw(),
                char_ptr,
            );
            engine.send_key_event(&key_event);
            self.send_raw_key_event("keydown", event.raw_code, event.keysym.raw(), event.utf8.as_ref());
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
            if let Err(e) = self.render_backend.create_surface(view_id, &wl_surf, w, h, scale) {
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

                if let Some(ManagedSurface::Layer(st)) = self.surfaces.get_mut(view_id) {
                    if let Some(reply_handle) = st.pending_reply_handle.take() {
                        let reply = StandardMethodCodec::encode_success_envelope(&Value::Int(view_id));
                        engine.send_platform_message_response(
                            reply_handle as *const FlutterPlatformMessageResponseHandle,
                            &reply,
                        );
                    }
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

    fn closed(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        layer: &LayerSurface,
    ) {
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
    fn request_close(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        window: &Window,
    ) {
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
                engine.send_platform_message("shellhost", &encoded);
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
            if let Err(e) = self.render_backend.create_surface(view_id, &wl_surf, w, h, scale) {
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

                if let Some(ManagedSurface::Window(st)) = self.surfaces.get_mut(view_id) {
                    if let Some(reply_handle) = st.pending_reply_handle.take() {
                        let reply = StandardMethodCodec::encode_success_envelope(&Value::Int(view_id));
                        engine.send_platform_message_response(
                            reply_handle as *const FlutterPlatformMessageResponseHandle,
                            &reply,
                        );
                    }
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
            if let Err(e) = self.render_backend.create_surface(view_id, &wl_surf, w, h, scale) {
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

                if let Some(ManagedSurface::Popup(st)) = self.surfaces.get_mut(view_id) {
                    if let Some(reply_handle) = st.pending_reply_handle.take() {
                        let reply = StandardMethodCodec::encode_success_envelope(&Value::Int(view_id));
                        engine.send_platform_message_response(
                            reply_handle as *const FlutterPlatformMessageResponseHandle,
                            &reply,
                        );
                    }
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

    fn done(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        popup: &Popup,
    ) {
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
                engine.send_platform_message("shellhost", &encoded);
            }
        }
    }
}

impl ShmHandler for WaylandState {
    fn shm_state(&mut self) -> &mut Shm {
        &mut self.shm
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
wayland_client::delegate_noop!(WaylandState: ignore wayland_client::protocol::wl_buffer::WlBuffer);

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
                let response_handle = data.response_handle as *const FlutterPlatformMessageResponseHandle;
                if !response_handle.is_null() {
                    let success = StandardMethodCodec::encode_success_envelope(&Value::String(token));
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
                crate::logging::info("Session lock active (locked event received)", Some("lock"), None);
                if let Some(handle) = state.lock_session_reply_handle.take() {
                    if let Some(engine) = &state.engine {
                        let success = StandardMethodCodec::encode_success_envelope(&Value::Null);
                        engine.send_platform_message_response(handle as *const FlutterPlatformMessageResponseHandle, &success);
                    }
                }
                if let Some(engine) = &state.engine {
                    let encoded = StandardMethodCodec::encode_method_call("sessionLocked", &Value::Null);
                    engine.send_platform_message("shellhost", &encoded);
                }
            }
            ext_session_lock_v1::Event::Finished => {
                crate::logging::warn("Session lock finished by compositor", Some("lock"), None);
                if let Some(handle) = state.lock_session_reply_handle.take() {
                    if let Some(engine) = &state.engine {
                        let err = StandardMethodCodec::encode_error_envelope(
                            "LOCK_FAILED",
                            "Session lock was denied or finished by compositor",
                            &Value::Null,
                        );
                        engine.send_platform_message_response(handle as *const FlutterPlatformMessageResponseHandle, &err);
                    }
                }
                state.cleanup_lock_surfaces();
                state.active_lock = None;
                if let Some(engine) = &state.engine {
                    let encoded = StandardMethodCodec::encode_method_call("sessionLockFinished", &Value::Null);
                    engine.send_platform_message("shellhost", &encoded);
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
        if let ext_session_lock_surface_v1::Event::Configure { serial, width, height } = event {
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
            zwlr_screencopy_frame_v1::Event::Buffer { format, width, height, stride } => {
                let fmt = match format {
                    wayland_client::WEnum::Value(f) => f,
                    _ => wayland_client::protocol::wl_shm::Format::Argb8888,
                };
                if let Some(entry) = state.active_screencopies.get_mut(&data.id) {
                    entry.format = fmt;
                    entry.width = width;
                    entry.height = height;
                    entry.stride = stride;

                    if proxy.version() < 3 {
                        if let Ok(mut pool) = RawPool::new((stride * height) as usize, &state.shm) {
                            let buf = pool.create_buffer(0, width as i32, height as i32, stride as i32, fmt, (), qh);
                            proxy.copy(&buf);
                            entry.buffer = Some(buf);
                            entry.pool = Some(pool);
                        }
                    }
                }
            }
            zwlr_screencopy_frame_v1::Event::BufferDone => {
                if let Some(entry) = state.active_screencopies.get_mut(&data.id) {
                    let (w, h, stride, format) = (entry.width, entry.height, entry.stride, entry.format);
                    if let Ok(mut pool) = RawPool::new((stride * h) as usize, &state.shm) {
                        let buf = pool.create_buffer(0, w as i32, h as i32, stride as i32, format, (), qh);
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
                        // Convert BGRA / BGRX in place to RGBA
                        for chunk in rgba.as_chunks_mut::<4>().0 {
                            let b = chunk[0];
                            let r = chunk[2];
                            chunk[0] = r;
                            chunk[2] = b;
                            chunk[3] = 255;
                        }
                    }

                    if let Some(engine) = &state.engine {
                        let response_handle = entry.response_handle as *const FlutterPlatformMessageResponseHandle;
                        if !response_handle.is_null() {
                            let map = vec![
                                (Value::String("width".into()), Value::Int(w as i64)),
                                (Value::String("height".into()), Value::Int(h as i64)),
                                (Value::String("pixels".into()), Value::Uint8List(rgba)),
                            ];
                            let success = StandardMethodCodec::encode_success_envelope(&Value::Map(map));
                            engine.send_platform_message_response(response_handle, &success);
                        }
                    }
                    entry.frame.destroy();
                }
            }
            zwlr_screencopy_frame_v1::Event::Failed => {
                if let Some(entry) = state.active_screencopies.remove(&data.id) {
                    if let Some(engine) = &state.engine {
                        let response_handle = entry.response_handle as *const FlutterPlatformMessageResponseHandle;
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
                Some(&format!("view_id: {}, scale: {:.3}", data.view_id, new_scale)),
            );
            state.handle_scale_changed(data.view_id, new_scale);
        }
    }
}
