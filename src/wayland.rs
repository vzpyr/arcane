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
        WaylandSurface,
    },
    shm::{Shm, ShmHandler},
};
use wayland_client::{
    protocol::{wl_keyboard, wl_output, wl_pointer, wl_seat, wl_surface},
    Connection, QueueHandle,
};

use crate::bridge::{StandardMethodCodec, Value};
use crate::engine::{FlutterEngineWrapper, TaskRunnerState};
use crate::flutter_sys::*;
use crate::input::InputState;
use crate::outputs::collect_outputs;
use crate::render::RenderBackend;
use crate::surfaces::{validate_layer_config, LayerSurfaceState, ManagedSurface, SurfaceManager, WlEdges};

struct SurfaceUserData {
    state_ptr: *mut WaylandState,
    view_id: i64,
}

unsafe extern "C" fn make_surface_current(
    user_data: *mut c_void,
    state_changed: *mut bool,
) -> bool {
    let data = &*(user_data as *const SurfaceUserData);
    tracing::info!("make_surface_current called for view_id={}", data.view_id);
    let state = &mut *data.state_ptr;
    let ok = state.render_backend.make_current(data.view_id);
    if !state_changed.is_null() {
        *state_changed = false;
    }
    ok
}

unsafe extern "C" fn clear_surface_current(
    user_data: *mut c_void,
    state_changed: *mut bool,
) -> bool {
    let data = &*(user_data as *const SurfaceUserData);
    tracing::debug!("clear_surface_current called for view_id={}", data.view_id);
    if !state_changed.is_null() {
        *state_changed = false;
    }
    true
}

unsafe extern "C" fn destroy_surface_user_data(user_data: *mut c_void) {
    if !user_data.is_null() {
        let data = Box::from_raw(user_data as *mut SurfaceUserData);
        tracing::info!("destroy_surface_user_data called for view_id={}", data.view_id);
    }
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

    pub surfaces: SurfaceManager,
    pub render_backend: Box<dyn RenderBackend>,
    pub engine: Option<FlutterEngineWrapper>,
    pub task_runner: Arc<TaskRunnerState>,
    pub input_state: InputState,

    pub vsync_batons: Vec<isize>,
    pub pending_frame_callback: bool,
    pub has_presented: bool,
    pub pointer: Option<wl_pointer::WlPointer>,
    pub keyboard: Option<wl_keyboard::WlKeyboard>,
    pub exit: bool,
}

impl WaylandState {
    pub fn new(
        conn: Connection,
        qh: QueueHandle<WaylandState>,
        registry_state: RegistryState,
        seat_state: SeatState,
        output_state: OutputState,
        compositor_state: CompositorState,
        shm: Shm,
        layer_shell: Option<LayerShell>,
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
            surfaces: SurfaceManager::new(),
            render_backend,
            engine: None,
            task_runner,
            input_state: InputState::new(),
            vsync_batons: Vec::new(),
            pending_frame_callback: false,
            has_presented: false,
            pointer: None,
            keyboard: None,
            exit: false,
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
        let view_id = config.view_id;
        tracing::info!("create_backing_store view_id={}", view_id);
        let user_data = Box::into_raw(Box::new(SurfaceUserData {
            state_ptr: self as *mut WaylandState,
            view_id,
        }));

        backing_store_out.struct_size = std::mem::size_of::<FlutterBackingStore>();
        backing_store_out.user_data = user_data as *mut c_void;
        backing_store_out.type_ = FlutterBackingStoreType_kFlutterBackingStoreTypeOpenGL;
        backing_store_out.did_update = true;

        backing_store_out.__bindgen_anon_1.open_gl.type_ =
            FlutterOpenGLTargetType_kFlutterOpenGLTargetTypeSurface;
        backing_store_out.__bindgen_anon_1.open_gl.__bindgen_anon_1.surface =
            FlutterOpenGLSurface {
                struct_size: std::mem::size_of::<FlutterOpenGLSurface>(),
                user_data: user_data as *mut c_void,
                make_current_callback: Some(make_surface_current),
                clear_current_callback: Some(clear_surface_current),
                destruction_callback: Some(destroy_surface_user_data),
                format: 0x8058, // GL_RGBA8
            };

        true
    }

    pub fn collect_backing_store(&mut self, _renderer: &FlutterBackingStore) -> bool {
        true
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
            tracing::info!("Presented view_id={}", view_id);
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
        if channel != "shellhost" {
            return;
        }

        let call = match StandardMethodCodec::decode_method_call(data) {
            Ok(c) => c,
            Err(e) => {
                tracing::error!("Failed to decode method call on channel shellhost: {}", e);
                return;
            }
        };

        match call.method.as_str() {
            "createLayerSurface" => self.handle_create_layer_surface(call.args, response_handle),
            "updateLayerSurface" => self.handle_update_layer_surface(call.args, response_handle),
            "destroySurface" => self.handle_destroy_surface(call.args, response_handle),
            "setInputRegions" => self.handle_set_input_regions(call.args, response_handle),
            "startWindowDrag" => self.handle_start_window_drag(call.args, response_handle),
            other => {
                tracing::warn!("Unknown method on shellhost channel: {}", other);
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

        layer_surface.commit();
        let _ = self.conn.flush();

        let view_id = self.surfaces.next_view_id();
        let scale = target_output
            .and_then(|o| self.output_state.info(&o))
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
            }),
        );

        tracing::info!(
            "Layer surface requested view_id={} namespace={} size={}x{} anchor={:?}",
            view_id,
            namespace,
            width,
            height,
            anchor_edges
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
            if let Some(w) = cfg.get_map_value("width").and_then(|v| v.as_f64()) {
                state.width = w as u32;
            }
            if let Some(h) = cfg.get_map_value("height").and_then(|v| v.as_f64()) {
                state.height = h as u32;
            }
            if let Some(anchor_map) = cfg.get_map_value("anchor") {
                state.anchor = WlEdges {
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
                state
                    .layer_surface
                    .set_anchor(state.anchor.to_sctk_anchor());
            }

            state.layer_surface.set_size(state.width, state.height);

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
        if let Some(_) = self.surfaces.remove(view_id) {
            if let Some(engine) = &self.engine {
                engine.remove_view(view_id);
            }
            self.render_backend.destroy_surface(view_id);
            tracing::info!("Destroyed surface view_id={}", view_id);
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

    fn handle_start_window_drag(
        &mut self,
        _args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        // Window dragging will be implemented for WindowSurface in Milestone 4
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
        if let Some((view_id, ManagedSurface::Layer(state))) =
            self.surfaces.find_by_wl_surface_mut(surface)
        {
            state.scale = new_factor.max(1) as f64;
            let (w, h, scale) = (state.width, state.height, state.scale);
            let _ = self.render_backend.resize_surface(view_id, w, h, scale);
            if let Some(engine) = &self.engine {
                let phys_w = ((w as f64) * scale).round() as usize;
                let phys_h = ((h as f64) * scale).round() as usize;
                engine.send_window_metrics(view_id, phys_w, phys_h, scale);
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
        tracing::debug!("Compositor frame callback fired time={}", _time);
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
        _output: wl_output::WlOutput,
    ) {
        self.notify_outputs_changed();
    }
}

impl SeatHandler for WaylandState {
    fn seat_state(&mut self) -> &mut SeatState {
        &mut self.seat_state
    }

    fn new_seat(&mut self, _conn: &Connection, _qh: &QueueHandle<Self>, _seat: wl_seat::WlSeat) {}

    fn new_capability(
        &mut self,
        _conn: &Connection,
        qh: &QueueHandle<Self>,
        seat: wl_seat::WlSeat,
        capability: Capability,
    ) {
        if capability == Capability::Pointer && self.pointer.is_none() {
            let pointer = self
                .seat_state
                .get_pointer(qh, &seat)
                .expect("Failed to create pointer");
            self.pointer = Some(pointer);
        }
        if capability == Capability::Keyboard && self.keyboard.is_none() {
            let keyboard = self
                .seat_state
                .get_keyboard(qh, &seat, None)
                .expect("Failed to create keyboard");
            self.keyboard = Some(keyboard);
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
            self.pointer = None;
        }
        if capability == Capability::Keyboard {
            self.keyboard = None;
        }
    }

    fn remove_seat(&mut self, _conn: &Connection, _qh: &QueueHandle<Self>, _seat: wl_seat::WlSeat) {}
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
                Enter { .. } => {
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
                Press { button, .. } => {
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
                Release { button, .. } => {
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
        _surface: &wl_surface::WlSurface,
        _serial: u32,
        _raw: &[u32],
        _keysyms: &[smithay_client_toolkit::seat::keyboard::Keysym],
    ) {
    }

    fn leave(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        _keyboard: &wl_keyboard::WlKeyboard,
        _surface: &wl_surface::WlSurface,
        _serial: u32,
    ) {
    }

    fn press_key(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        _keyboard: &wl_keyboard::WlKeyboard,
        _serial: u32,
        _event: KeyEvent,
    ) {
    }

    fn repeat_key(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        _keyboard: &wl_keyboard::WlKeyboard,
        _serial: u32,
        _event: KeyEvent,
    ) {
    }

    fn release_key(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        _keyboard: &wl_keyboard::WlKeyboard,
        _serial: u32,
        _event: KeyEvent,
    ) {
    }

    fn update_modifiers(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        _keyboard: &wl_keyboard::WlKeyboard,
        _serial: u32,
        _modifiers: Modifiers,
        _raw_modifiers: RawModifiers,
        _layout: u32,
    ) {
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

        tracing::info!(
            "Layer surface configure view_id={} new_size={:?} is_initial={}",
            view_id,
            configure.new_size,
            is_initial
        );

        let surface = self.surfaces.get(view_id).unwrap();
        let ManagedSurface::Layer(state) = surface;
        let (w, h, scale) = (state.width, state.height, state.scale);
        let wl_surf = state.layer_surface.wl_surface().clone();

        if is_initial {
            if let Err(e) = self.render_backend.create_surface(view_id, &wl_surf, w, h, scale) {
                tracing::error!("Failed to create render surface for view {}: {}", view_id, e);
                return;
            }

            if let Some(engine) = &self.engine {
                let phys_w = ((w as f64) * scale).round() as usize;
                let phys_h = ((h as f64) * scale).round() as usize;

                if let Err(e) = engine.add_view(view_id, phys_w, phys_h, scale) {
                    tracing::error!("FlutterEngineAddView error for view {}: {}", view_id, e);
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
            tracing::info!("Layer surface closed for view_id={}", view_id);
            if let Some(engine) = &self.engine {
                engine.remove_view(view_id);
            }
            self.render_backend.destroy_surface(view_id);
            self.surfaces.remove(view_id);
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
