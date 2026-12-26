use std::collections::{HashMap, HashSet};
use std::os::fd::BorrowedFd;
use std::os::raw::c_void;
use std::sync::{Arc, Mutex};

use smithay_client_toolkit::{
    background_effect::{BackgroundEffectHandler, BackgroundEffectState},
    compositor::{CompositorHandler, CompositorState, FrameCallbackData, Region},
    data_device_manager::DataDeviceManagerState,
    delegate_registry,
    output::{OutputHandler, OutputState},
    registry::{ProvidesRegistryState, RegistryState},
    registry_handlers,
    seat::{
        Capability, SeatHandler, SeatState,
        keyboard::{KeyEvent, KeyboardHandler, Modifiers, RawModifiers, RepeatInfo},
        pointer::{PointerEvent, PointerEventKind, PointerHandler},
    },
    shell::{
        WaylandSurface,
        wlr_layer::{
            KeyboardInteractivity, Layer, LayerShell, LayerShellHandler, LayerSurface,
            LayerSurfaceConfigure,
        },
        xdg::{
            XdgPositioner, XdgShell, XdgSurface as SctkXdgSurface,
            popup::{Popup, PopupConfigure, PopupHandler},
            window::{DecorationMode, Window, WindowConfigure, WindowDecorations, WindowHandler},
        },
    },
    shm::{Shm, ShmHandler},
};
use wayland_client::{
    Connection, Proxy, QueueHandle,
    backend::ObjectId,
    protocol::{
        wl_data_device::{self, WlDataDevice},
        wl_data_device_manager::{DndAction, WlDataDeviceManager},
        wl_data_offer::{self, WlDataOffer},
        wl_data_source::{self, WlDataSource},
        wl_keyboard, wl_output, wl_pointer, wl_seat,
        wl_surface::{self},
    },
};

use crate::bridge::{StandardMethodCodec, Value};
use crate::clipboard::{
    DataControlOfferData, DataControlOfferState, DataControlSourceData, DataControlSourceState,
    DataDeviceData, DataOfferData, DataOfferState, DataSourceData, DataSourceState, MimeData,
    create_pipe, pick_text_mime, read_pipe_bytes, text_mime_types, write_mime_data,
};
use crate::engine::{FlutterEngineWrapper, TaskRunnerState};
use crate::ext_data_control::ExtDataControlState;
use crate::ext_foreign_toplevel::ExtForeignToplevelListState;
use crate::ext_workspace::ExtWorkspaceState;
use crate::flutter_sys::*;
use crate::foreign_toplevel::{ForeignToplevelManager, ToplevelHandleData, ToplevelSnapshot};
use crate::gamma::{GammaControlData, GammaManager, OutputGammaState, write_gamma_memfd};
use crate::idle::IdleState;
use crate::image_capture::ImageCaptureState;
use crate::input::{InputState, TextInputState};
use crate::keyboard_shortcuts_inhibit::KeyboardShortcutsInhibitState;
use crate::output_management::OutputManagementState;
use crate::output_power_management::OutputPowerManagementState;
use crate::outputs::{
    collect_outputs, output_info_value, output_value, transform_name, transform_value,
};
use crate::pointer_warp::PointerWarpState;
use crate::primary_selection::PrimarySelectionState;
use crate::render::{DamageRect, RenderBackend, physical_size};
use crate::surfaces::{
    LayerSurfaceState, LockSurfaceState, ManagedSurface, PopupSurfaceState, SolidLayerSurfaceState,
    SurfaceManager, WindowSurfaceState, WlEdges, validate_layer_config,
};
use crate::text_input_v3::TextInputV3State;
use smithay_client_toolkit::shm::raw::RawPool;
use wayland_protocols::ext::background_effect::v1::client::ext_background_effect_surface_v1::ExtBackgroundEffectSurfaceV1;
use wayland_protocols::ext::data_control::v1::client::ext_data_control_manager_v1::ExtDataControlManagerV1;
use wayland_protocols::ext::foreign_toplevel_list::v1::client::ext_foreign_toplevel_list_v1::ExtForeignToplevelListV1;
use wayland_protocols::ext::idle_notify::v1::client::ext_idle_notifier_v1::ExtIdleNotifierV1;
use wayland_protocols::ext::image_capture_source::v1::client::{
    ext_foreign_toplevel_image_capture_source_manager_v1::ExtForeignToplevelImageCaptureSourceManagerV1,
    ext_output_image_capture_source_manager_v1::ExtOutputImageCaptureSourceManagerV1,
};
use wayland_protocols::ext::image_copy_capture::v1::client::ext_image_copy_capture_manager_v1::ExtImageCopyCaptureManagerV1;
use wayland_protocols::ext::session_lock::v1::client::{
    ext_session_lock_manager_v1::ExtSessionLockManagerV1,
    ext_session_lock_surface_v1::{self, ExtSessionLockSurfaceV1},
    ext_session_lock_v1::{self, ExtSessionLockV1},
};
use wayland_protocols::ext::workspace::v1::client::ext_workspace_manager_v1::ExtWorkspaceManagerV1;
use wayland_protocols::wp::cursor_shape::v1::client::{
    wp_cursor_shape_device_v1::{Shape, WpCursorShapeDeviceV1},
    wp_cursor_shape_manager_v1::WpCursorShapeManagerV1,
};
use wayland_protocols::wp::fractional_scale::v1::client::{
    wp_fractional_scale_manager_v1::WpFractionalScaleManagerV1,
    wp_fractional_scale_v1::{self, WpFractionalScaleV1},
};
use wayland_protocols::wp::idle_inhibit::zv1::client::zwp_idle_inhibit_manager_v1::ZwpIdleInhibitManagerV1;
use wayland_protocols::wp::keyboard_shortcuts_inhibit::zv1::client::zwp_keyboard_shortcuts_inhibit_manager_v1::ZwpKeyboardShortcutsInhibitManagerV1;
use wayland_protocols::wp::pointer_warp::v1::client::wp_pointer_warp_v1::WpPointerWarpV1;
use wayland_protocols::wp::primary_selection::zv1::client::zwp_primary_selection_device_manager_v1::ZwpPrimarySelectionDeviceManagerV1;
use wayland_protocols::wp::single_pixel_buffer::v1::client::wp_single_pixel_buffer_manager_v1::WpSinglePixelBufferManagerV1;
use wayland_protocols::wp::text_input::zv3::client::zwp_text_input_manager_v3::ZwpTextInputManagerV3;
use wayland_protocols::wp::viewporter::client::{
    wp_viewport::WpViewport, wp_viewporter::WpViewporter,
};
use wayland_protocols::xdg::activation::v1::client::{
    xdg_activation_token_v1::{self, XdgActivationTokenV1},
    xdg_activation_v1::XdgActivationV1,
};
use wayland_protocols::xdg::shell::client::xdg_positioner;
use wayland_protocols::xdg::shell::client::xdg_toplevel::ResizeEdge;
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
use wayland_protocols_wlr::output_management::v1::client::zwlr_output_manager_v1::ZwlrOutputManagerV1;
use wayland_protocols_wlr::output_power_management::v1::client::zwlr_output_power_manager_v1::ZwlrOutputPowerManagerV1;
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
    pub token_id: Option<u64>,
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

pub struct SurfaceBackgroundEffect {
    pub effect: ExtBackgroundEffectSurfaceV1,
    pub view_id: i64,
}

pub struct ScreencopyFrameState {
    pub frame: ZwlrScreencopyFrameV1,
    pub pool: Option<RawPool>,
    pub buffer: Option<wayland_client::protocol::wl_buffer::WlBuffer>,
    pub width: u32,
    pub height: u32,
    pub stride: u32,
    pub format: wayland_client::protocol::wl_shm::Format,
    pub format_value: u32,
    pub response_handle: usize,
    pub auto_copy: bool,
    pub auto_destroy: bool,
    pub copy_started: bool,
    pub flags: u32,
    pub damage: Vec<(u32, u32, u32, u32)>,
    pub linux_dmabuf: Option<(u32, u32, u32)>,
    pub buffer_done: bool,
    pub output_id: i64,
    pub cache_for_lock: bool,
}

pub struct LockBackdrop {
    pub pool: RawPool,
    pub buffer: wayland_client::protocol::wl_buffer::WlBuffer,
    pub width: u32,
    pub height: u32,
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
    pub single_pixel_buffer_manager: Option<WpSinglePixelBufferManagerV1>,
    pub cursor_shape_manager: Option<WpCursorShapeManagerV1>,
    pub cursor_shape_device: Option<WpCursorShapeDeviceV1>,
    pub cursor_shape_devices: HashMap<u64, WpCursorShapeDeviceV1>,
    pub next_cursor_shape_device_id: u64,
    pub current_cursor_shape: Option<Shape>,
    pub last_pointer_enter_serial: Option<u32>,
    pub xdg_activation: Option<XdgActivationV1>,
    pub activation_tokens: HashMap<u64, XdgActivationTokenV1>,
    pub next_activation_token_id: u64,
    pub session_lock_manager: Option<ExtSessionLockManagerV1>,
    pub active_lock: Option<ExtSessionLockV1>,
    pub active_lock_id: Option<u64>,
    pub lock_locked: bool,
    pub next_lock_id: u64,
    pub screencopy_manager: Option<ZwlrScreencopyManagerV1>,
    pub active_screencopies: HashMap<u32, ScreencopyFrameState>,
    pub lock_backdrops: HashMap<i64, LockBackdrop>,
    pub next_screencopy_id: u32,
    pub background_effect_state: BackgroundEffectState,
    pub background_effects: HashMap<u64, SurfaceBackgroundEffect>,
    pub next_background_effect_id: u64,
    pub data_device_manager_state: Option<DataDeviceManagerState>,
    pub data_device_manager: Option<WlDataDeviceManager>,
    pub data_device: Option<WlDataDevice>,
    pub data_sources: HashMap<u64, DataSourceState>,
    pub data_offers: HashMap<u64, DataOfferState>,
    pub next_data_object_id: u64,
    pub current_selection_offer_id: Option<u64>,
    pub data_control_manager: Option<ZwlrDataControlManagerV1>,
    pub data_control_device: Option<ZwlrDataControlDeviceV1>,
    pub data_control_offers: HashMap<u64, DataControlOfferState>,
    pub data_control_sources: HashMap<u64, DataControlSourceState>,
    pub next_data_control_object_id: u64,
    pub current_data_control_offer: Option<ZwlrDataControlOfferV1>,
    pub current_data_control_offer_id: Option<u64>,
    pub primary_data_control_offer: Option<ZwlrDataControlOfferV1>,
    pub primary_data_control_offer_id: Option<u64>,
    pub current_data_control_source: Option<ZwlrDataControlSourceV1>,
    pub gamma_manager: GammaManager,
    pub foreign_toplevel_manager: ForeignToplevelManager,
    pub idle: IdleState,
    pub keyboard_shortcuts_inhibit: KeyboardShortcutsInhibitState,
    pub ext_foreign_toplevel: ExtForeignToplevelListState,
    pub image_capture: ImageCaptureState,
    pub text_input_v3: TextInputV3State,
    pub ext_workspace: ExtWorkspaceState,
    pub output_management: OutputManagementState,
    pub output_power: OutputPowerManagementState,
    pub primary_selection: PrimarySelectionState,
    pub ext_data_control: ExtDataControlState,
    pub pointer_warp: PointerWarpState,

    pub surfaces: SurfaceManager,
    pub solid_layers: HashMap<i64, SolidLayerSurfaceState>,
    pub render_backend: Box<dyn RenderBackend>,
    pub engine: Option<FlutterEngineWrapper>,
    pub task_runner: Arc<TaskRunnerState>,
    pub input_state: InputState,
    pub text_input: TextInputState,
    pub clipboard: String,
    pub current_modifiers: Modifiers,
    pub current_raw_modifiers: RawModifiers,
    pub current_keyboard_layout: u32,
    pub keyboard_repeat_rate: u32,
    pub keyboard_repeat_delay: u32,
    pub loop_handle: Option<calloop::LoopHandle<'static, WaylandState>>,

    pub vsync_batons: Vec<isize>,
    pub vsync_paused: bool,
    pub pending_frame_surfaces: HashSet<ObjectId>,
    pub last_frame_callback_request: Option<std::time::Instant>,
    pub last_vsync_instant: Option<std::time::Instant>,
    pub vsync_deadline: Option<std::time::Instant>,
    pub has_presented: bool,
    pub seat: Option<wl_seat::WlSeat>,
    pub pointer: Option<wl_pointer::WlPointer>,
    pub keyboard: Option<wl_keyboard::WlKeyboard>,
    pub last_pointer_button_serial: Option<u32>,
    pub last_keyboard_serial: Option<u32>,
    pub shutdown_acknowledged: std::sync::Arc<std::sync::atomic::AtomicBool>,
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
        single_pixel_buffer_manager: Option<WpSinglePixelBufferManagerV1>,
        cursor_shape_manager: Option<WpCursorShapeManagerV1>,
        xdg_activation: Option<XdgActivationV1>,
        session_lock_manager: Option<ExtSessionLockManagerV1>,
        screencopy_manager: Option<ZwlrScreencopyManagerV1>,
        background_effect_state: BackgroundEffectState,
        data_device_manager_state: Option<DataDeviceManagerState>,
        data_control_manager: Option<ZwlrDataControlManagerV1>,
        gamma_control_manager: Option<ZwlrGammaControlManagerV1>,
        foreign_toplevel_manager: Option<ZwlrForeignToplevelManagerV1>,
        idle_notifier: Option<ExtIdleNotifierV1>,
        idle_inhibit_manager: Option<ZwpIdleInhibitManagerV1>,
        keyboard_shortcuts_inhibit_manager: Option<ZwpKeyboardShortcutsInhibitManagerV1>,
        ext_foreign_toplevel_list: Option<ExtForeignToplevelListV1>,
        image_capture_manager: Option<ExtImageCopyCaptureManagerV1>,
        output_source_manager: Option<ExtOutputImageCaptureSourceManagerV1>,
        toplevel_source_manager: Option<ExtForeignToplevelImageCaptureSourceManagerV1>,
        text_input_manager: Option<ZwpTextInputManagerV3>,
        ext_workspace_manager: Option<ExtWorkspaceManagerV1>,
        output_manager: Option<ZwlrOutputManagerV1>,
        output_power_manager: Option<ZwlrOutputPowerManagerV1>,
        primary_selection_manager: Option<ZwpPrimarySelectionDeviceManagerV1>,
        ext_data_control_manager: Option<ExtDataControlManagerV1>,
        pointer_warp: Option<WpPointerWarpV1>,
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
            single_pixel_buffer_manager,
            cursor_shape_manager,
            cursor_shape_device: None,
            cursor_shape_devices: HashMap::new(),
            next_cursor_shape_device_id: 1,
            current_cursor_shape: None,
            last_pointer_enter_serial: None,
            xdg_activation,
            activation_tokens: HashMap::new(),
            next_activation_token_id: 1,
            session_lock_manager,
            active_lock: None,
            active_lock_id: None,
            lock_locked: false,
            next_lock_id: 1,
            screencopy_manager,
            active_screencopies: HashMap::new(),
            lock_backdrops: HashMap::new(),
            next_screencopy_id: 1,
            background_effect_state,
            background_effects: HashMap::new(),
            next_background_effect_id: 1,
            data_device_manager: data_device_manager_state
                .as_ref()
                .map(|state| state.data_device_manager().clone()),
            data_device_manager_state,
            data_device: None,
            data_sources: HashMap::new(),
            data_offers: HashMap::new(),
            next_data_object_id: 1,
            current_selection_offer_id: None,
            data_control_manager,
            data_control_device: None,
            data_control_offers: HashMap::new(),
            data_control_sources: HashMap::new(),
            next_data_control_object_id: 1,
            current_data_control_offer: None,
            current_data_control_offer_id: None,
            primary_data_control_offer: None,
            primary_data_control_offer_id: None,
            current_data_control_source: None,
            gamma_manager: GammaManager::new(gamma_control_manager),
            foreign_toplevel_manager: ForeignToplevelManager::new(foreign_toplevel_manager),
            idle: IdleState::new(idle_notifier, idle_inhibit_manager),
            keyboard_shortcuts_inhibit: KeyboardShortcutsInhibitState::new(
                keyboard_shortcuts_inhibit_manager,
            ),
            ext_foreign_toplevel: ExtForeignToplevelListState::new(ext_foreign_toplevel_list),
            image_capture: ImageCaptureState::new(
                image_capture_manager,
                output_source_manager,
                toplevel_source_manager,
            ),
            text_input_v3: TextInputV3State::new(text_input_manager),
            ext_workspace: ExtWorkspaceState::new(ext_workspace_manager),
            output_management: OutputManagementState::new(output_manager),
            output_power: OutputPowerManagementState::new(output_power_manager),
            primary_selection: PrimarySelectionState::new(primary_selection_manager),
            ext_data_control: ExtDataControlState::new(ext_data_control_manager),
            pointer_warp: PointerWarpState::new(pointer_warp),
            surfaces: SurfaceManager::new(),
            solid_layers: HashMap::new(),
            render_backend,
            engine: None,
            task_runner,
            input_state: InputState::new(),
            text_input: TextInputState::new(),
            clipboard: String::new(),
            current_modifiers: Modifiers::default(),
            current_raw_modifiers: RawModifiers::default(),
            current_keyboard_layout: 0,
            keyboard_repeat_rate: 0,
            keyboard_repeat_delay: 0,
            loop_handle: None,
            vsync_batons: Vec::new(),
            vsync_paused: false,
            pending_frame_surfaces: HashSet::new(),
            last_frame_callback_request: None,
            last_vsync_instant: None,
            vsync_deadline: None,
            has_presented: false,
            seat: None,
            pointer: None,
            keyboard: None,
            last_pointer_button_serial: None,
            last_keyboard_serial: None,
            shutdown_acknowledged: std::sync::Arc::new(std::sync::atomic::AtomicBool::new(false)),
            exit: false,
        }
    }

    pub fn request_exit(&mut self) {
        if self.exit {
            return;
        }
        self.exit = true;
        crate::logging::info("Shutting down instance", Some("instance"), None);
    }

    pub fn release_host_resources(&mut self) {
        self.request_exit();
        self.destroy_all_keyboard_shortcuts_inhibitors();
        self.surfaces.clear();
        self.solid_layers.clear();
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

                let (phys_w, phys_h) = physical_size(width, height, new_scale);

                let _ = self
                    .render_backend
                    .resize_surface(view_id, width, height, new_scale);

                if let Some(engine) = &self.engine {
                    engine.send_window_metrics(
                        view_id,
                        phys_w as usize,
                        phys_h as usize,
                        new_scale,
                    );
                }

                self.emit(
                    "surfaceScaleChanged",
                    Value::Map(vec![
                        (Value::String("viewId".into()), Value::Int(view_id)),
                        (Value::String("scale".into()), Value::Float(new_scale)),
                    ]),
                );
            }
        }
    }

    pub fn set_engine(&mut self, engine: FlutterEngineWrapper) {
        self.engine = Some(engine);
        self.flush_vsync();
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

    pub fn emit_seat_info(&self, seat: &wl_seat::WlSeat) {
        let Some(info) = self.seat_state.info(seat) else {
            return;
        };
        let mut capabilities = 0i64;
        if info.has_pointer {
            capabilities |= 1;
        }
        if info.has_keyboard {
            capabilities |= 2;
        }
        if info.has_touch {
            capabilities |= 4;
        }
        self.emit(
            "seat.info",
            Value::Map(vec![
                (
                    Value::String("name".into()),
                    info.name.clone().map(Value::String).unwrap_or(Value::Null),
                ),
                (
                    Value::String("capabilities".into()),
                    Value::Int(capabilities),
                ),
                (
                    Value::String("pointer".into()),
                    Value::Bool(info.has_pointer),
                ),
                (
                    Value::String("keyboard".into()),
                    Value::Bool(info.has_keyboard),
                ),
                (Value::String("touch".into()), Value::Bool(info.has_touch)),
            ]),
        );
    }

    pub fn emit(&self, name: &str, payload: Value) {
        if let Some(engine) = &self.engine {
            let encoded = StandardMethodCodec::encode_method_call(name, &payload);
            engine.send_platform_message("arcane", &encoded);
        }
    }

    pub(crate) fn respond(
        &self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
        value: Value,
    ) {
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let reply = StandardMethodCodec::encode_success_envelope(&value);
            engine.send_platform_message_response(response_handle, &reply);
        }
    }

    pub(crate) fn respond_error(
        &self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
        code: &str,
        message: &str,
    ) {
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let reply = StandardMethodCodec::encode_error_envelope(code, message, &Value::Null);
            engine.send_platform_message_response(response_handle, &reply);
        }
    }

    pub(crate) fn respond_ok(&self, response_handle: *const FlutterPlatformMessageResponseHandle) {
        self.respond(response_handle, Value::Null);
    }

    fn current_refresh_milli_hz(&self) -> u32 {
        let mut max_milli_hz = 0u32;
        for output in self.output_state.outputs() {
            if let Some(info) = self.output_state.info(&output) {
                for mode in &info.modes {
                    if mode.current && mode.refresh_rate > 0 {
                        max_milli_hz = max_milli_hz.max(mode.refresh_rate as u32);
                    }
                }
            }
        }
        if max_milli_hz > 0 {
            max_milli_hz
        } else {
            60_000
        }
    }

    fn vsync_interval_nanos(&self) -> u64 {
        let milli_hz = self.current_refresh_milli_hz().max(1) as u64;
        1_000_000_000_000u64 / milli_hz
    }

    pub fn on_vsync_request(&mut self, baton: isize) {
        let Some(engine_handle) = self.engine.as_ref().map(|e| e.handle) else {
            self.vsync_batons.push(baton);
            return;
        };

        if self.vsync_paused {
            self.vsync_batons.push(baton);
            return;
        }

        let interval = self.vsync_interval_nanos();
        let interval_dur = std::time::Duration::from_nanos(interval);

        if !self.has_presented || self.surfaces.is_empty() {
            let now = unsafe { FlutterEngineGetCurrentTime() };
            self.last_vsync_instant = Some(std::time::Instant::now());
            unsafe {
                FlutterEngineOnVsync(engine_handle, baton, now, now + interval);
            }
            return;
        }

        let stale_limit = std::time::Duration::from_nanos((interval * 2).max(16_000_000));
        if !self.pending_frame_surfaces.is_empty()
            && let Some(req_time) = self.last_frame_callback_request
            && req_time.elapsed() > stale_limit
        {
            self.flush_vsync();
        }

        if self.pending_frame_surfaces.is_empty() {
            let instant_now = std::time::Instant::now();
            if let Some(last) = self.last_vsync_instant {
                let next_at = last + interval_dur;
                if instant_now < next_at {
                    self.vsync_deadline = Some(match self.vsync_deadline {
                        Some(existing) => existing.min(next_at),
                        None => next_at,
                    });
                    self.vsync_batons.push(baton);
                    return;
                }
            }
            self.last_vsync_instant = Some(instant_now);
            let now = unsafe { FlutterEngineGetCurrentTime() };
            unsafe {
                FlutterEngineOnVsync(engine_handle, baton, now, now + interval);
            }
        } else {
            self.vsync_deadline = Some(std::time::Instant::now() + stale_limit);
            self.vsync_batons.push(baton);
        }
    }

    pub fn vsync_timeout(&self) -> Option<std::time::Duration> {
        self.vsync_deadline
            .map(|deadline| deadline.saturating_duration_since(std::time::Instant::now()))
    }

    pub fn check_vsync_deadline(&mut self) {
        if let Some(deadline) = self.vsync_deadline
            && std::time::Instant::now() >= deadline
        {
            if self.vsync_batons.is_empty() {
                self.vsync_deadline = None;
            } else {
                self.flush_vsync();
            }
        }
    }

    pub fn flush_vsync(&mut self) {
        self.pending_frame_surfaces.clear();
        self.last_frame_callback_request = None;
        self.vsync_deadline = None;
        if self.vsync_batons.is_empty() {
            return;
        }
        self.last_vsync_instant = Some(std::time::Instant::now());
        let now = unsafe { FlutterEngineGetCurrentTime() };
        let target = now + self.vsync_interval_nanos();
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

        let Some(surface) = self.surfaces.get(view_id) else {
            return true;
        };
        let is_locked_non_lock =
            self.active_lock.is_some() && !matches!(surface, ManagedSurface::Lock(_));

        let wl_surface = surface.wl_surface().clone();
        let (w, h) = surface.dimensions();
        let (phys_w, phys_h) = physical_size(w, h, surface.scale());
        let damage = extract_present_damage(present_info, phys_w as i32, phys_h as i32);

        if !is_locked_non_lock {
            wl_surface.frame(&self.qh, FrameCallbackData(wl_surface.clone()));
            self.pending_frame_surfaces.insert(wl_surface.id());
            self.last_frame_callback_request = Some(std::time::Instant::now());
        }

        let presented = self.render_backend.present(view_id, &damage);
        if presented && !is_locked_non_lock {
            self.has_presented = true;
        }

        if !is_locked_non_lock && !self.render_backend.commits_on_present() {
            wl_surface.commit();
        }
        let _ = self.conn.flush();
        crate::logging::trace(
            "Presented view",
            Some("view"),
            Some(&format!("view_id: {}", view_id)),
        );
        true
    }

    fn configure_surface_size(
        &self,
        view_id: i64,
        wl_surf: &wl_surface::WlSurface,
        w: u32,
        h: u32,
        scale: f64,
    ) {
        if let Some(surface) = self.surfaces.get(view_id) {
            if let Some(vp) = surface.viewport() {
                if w > 0 && h > 0 {
                    vp.set_destination(w as i32, h as i32);
                }
            } else if self.fractional_scale_manager.is_none() {
                wl_surf.set_buffer_scale(scale.round() as i32);
            }
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn sync_configured_surface(
        &mut self,
        view_id: i64,
        wl_surf: &wl_surface::WlSurface,
        w: u32,
        h: u32,
        scale: f64,
        is_initial: bool,
        kind: &str,
    ) {
        self.configure_surface_size(view_id, wl_surf, w, h, scale);

        let (phys_w, phys_h) = physical_size(w, h, scale);
        if is_initial {
            if let Err(e) = self
                .render_backend
                .create_surface(view_id, wl_surf, w, h, scale)
            {
                crate::logging::error(
                    &format!("Failed to create render surface for {} view", kind),
                    Some("surface"),
                    Some(&format!("view_id: {}, error: {}", view_id, e)),
                );
                if let Some(surface) = self.surfaces.get_mut(view_id)
                    && let Some(reply_handle) = surface.take_pending_reply_handle()
                    && let Some(engine) = &self.engine
                {
                    let err = StandardMethodCodec::encode_error_envelope(
                        "RENDER_FAILED",
                        &format!("Could not create {} render surface", kind),
                        &Value::Null,
                    );
                    engine.send_platform_message_response(
                        reply_handle as *const FlutterPlatformMessageResponseHandle,
                        &err,
                    );
                }
                return;
            }

            if let Some(engine) = &self.engine {
                let added = engine.add_view(view_id, phys_w as usize, phys_h as usize, scale);
                if let Err(e) = &added {
                    crate::logging::error(
                        &format!("Failed to add {} view to engine", kind),
                        Some("view"),
                        Some(&format!("view_id: {}, error: {}", view_id, e)),
                    );
                } else {
                    engine.send_window_metrics(view_id, phys_w as usize, phys_h as usize, scale);
                }

                if let Some(surface) = self.surfaces.get_mut(view_id)
                    && let Some(reply_handle) = surface.take_pending_reply_handle()
                {
                    let payload = if added.is_ok() {
                        StandardMethodCodec::encode_success_envelope(&Value::Int(view_id))
                    } else {
                        StandardMethodCodec::encode_error_envelope(
                            "VIEW_FAILED",
                            &format!("Could not attach {} view to engine", kind),
                            &Value::Null,
                        )
                    };
                    engine.send_platform_message_response(
                        reply_handle as *const FlutterPlatformMessageResponseHandle,
                        &payload,
                    );
                }
            }
        } else {
            let _ = self.render_backend.resize_surface(view_id, w, h, scale);
            if let Some(engine) = &self.engine {
                engine.send_window_metrics(view_id, phys_w as usize, phys_h as usize, scale);
            }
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
            "createSolidLayerSurface" => {
                self.handle_create_solid_layer_surface(call.args, response_handle)
            }
            "updateSolidLayerSurface" => {
                self.handle_update_solid_layer_surface(call.args, response_handle)
            }
            "notifyLowMemoryWarning" => {
                if let Some(engine) = &self.engine {
                    engine.notify_low_memory_warning();
                }
                crate::memory::trim_allocator();
                self.respond_ok(response_handle);
            }
            "createWindow" => self.handle_create_window(call.args, response_handle),
            "updateWindow" => self.handle_update_window(call.args, response_handle),
            "windowSetParent" => self.handle_window_set_parent(call.args, response_handle),
            "windowShowWindowMenu" => {
                self.handle_window_show_window_menu(call.args, response_handle)
            }
            "windowMove" => self.handle_window_move(call.args, response_handle),
            "windowResize" => self.handle_window_resize(call.args, response_handle),
            "windowSetMaximized" => self.handle_window_set_maximized(call.args, response_handle),
            "windowUnsetMaximized" => {
                self.handle_window_unset_maximized(call.args, response_handle)
            }
            "windowSetMinimized" => self.handle_window_set_minimized(call.args, response_handle),
            "windowSetFullscreen" => self.handle_window_set_fullscreen(call.args, response_handle),
            "windowUnsetFullscreen" => {
                self.handle_window_unset_fullscreen(call.args, response_handle)
            }
            "windowSetGeometry" => self.handle_window_set_geometry(call.args, response_handle),
            "windowRequestDecorationMode" => {
                self.handle_window_request_decoration_mode(call.args, response_handle)
            }
            "layerSetLayer" => self.handle_layer_set_layer(call.args, response_handle),
            "layerSetExclusiveZone" => {
                self.handle_layer_set_exclusive_zone(call.args, response_handle)
            }
            "layerSetAnchor" => self.handle_layer_set_anchor(call.args, response_handle),
            "layerSetMargin" => self.handle_layer_set_margin(call.args, response_handle),
            "layerSetKeyboardInteractivity" => {
                self.handle_layer_set_keyboard_interactivity(call.args, response_handle)
            }
            "layerSetSize" => self.handle_layer_set_size(call.args, response_handle),
            "createPopup" => self.handle_create_popup(call.args, response_handle),
            "updatePopup" => self.handle_update_popup(call.args, response_handle),
            "popupGrab" => self.handle_popup_grab(call.args, response_handle),
            "popupReposition" => self.handle_popup_reposition(call.args, response_handle),
            "destroySurface" => self.handle_destroy_surface(call.args, response_handle),
            "shutdownAcknowledged" => {
                self.shutdown_acknowledged
                    .store(true, std::sync::atomic::Ordering::Release);
                self.respond_ok(response_handle);
            }
            "setInputRegions" => self.handle_set_input_regions(call.args, response_handle),
            "setBlurRegions" => self.handle_set_blur_regions(call.args, response_handle),
            "backgroundEffectGet" => self.handle_background_effect_get(call.args, response_handle),
            "backgroundEffectSetBlurRegion" => {
                self.handle_background_effect_set_blur_region(call.args, response_handle)
            }
            "backgroundEffectDestroy" => {
                self.handle_background_effect_destroy(call.args, response_handle)
            }
            "startWindowDrag" => self.handle_start_window_drag(call.args, response_handle),
            "setCursorShape" => self.handle_set_cursor_shape(call.args, response_handle),
            "cursorShapeGetPointerDevice" => {
                self.handle_cursor_shape_get_pointer_device(response_handle)
            }
            "cursorShapeDeviceSetShape" => {
                self.handle_cursor_shape_device_set_shape(call.args, response_handle)
            }
            "cursorShapeDeviceDestroy" => {
                self.handle_cursor_shape_device_destroy(call.args, response_handle)
            }
            "requestActivationToken" => {
                self.handle_request_activation_token(call.args, response_handle)
            }
            "createActivationToken" => self.handle_create_activation_token(response_handle),
            "activationTokenSetSerial" => {
                self.handle_activation_token_set_serial(call.args, response_handle)
            }
            "activationTokenSetAppId" => {
                self.handle_activation_token_set_app_id(call.args, response_handle)
            }
            "activationTokenSetSurface" => {
                self.handle_activation_token_set_surface(call.args, response_handle)
            }
            "activationTokenCommit" => {
                self.handle_activation_token_commit(call.args, response_handle)
            }
            "activationTokenDestroy" => {
                self.handle_activation_token_destroy(call.args, response_handle)
            }
            "activateSurface" => self.handle_activate_surface(call.args, response_handle),
            "getOutputs" => self.handle_get_outputs(response_handle),
            "getOutput" => self.handle_get_output(call.args, response_handle),
            "acquireSessionLock" => self.handle_acquire_session_lock(response_handle),
            "destroySessionLock" => self.handle_destroy_session_lock(response_handle),
            "createLockSurface" => self.handle_create_lock_surface(call.args, response_handle),
            "unlockSession" => self.handle_unlock_session(response_handle),
            "captureOutput" => self.handle_capture_output(call.args, response_handle),
            "screencopyCaptureOutput" => self.handle_capture_output(call.args, response_handle),
            "screencopyCaptureOutputRegion" => {
                self.handle_capture_output(call.args, response_handle)
            }
            "screencopyCopy" => self.handle_screencopy_copy(call.args, response_handle),
            "screencopyDestroy" => self.handle_screencopy_destroy(call.args, response_handle),
            "getGlobalClipboardText" => self.handle_get_global_clipboard_text(response_handle),
            "getClipboardData" => self.handle_get_clipboard_data(call.args, response_handle),
            "getClipboardMimeTypes" => self.handle_get_clipboard_mime_types(response_handle),
            "getPrimaryClipboardData" => {
                self.handle_get_primary_clipboard_data(call.args, response_handle)
            }
            "getPrimaryClipboardMimeTypes" => {
                self.handle_get_primary_clipboard_mime_types(response_handle)
            }
            "setGlobalClipboardText" => {
                self.handle_set_global_clipboard_text(call.args, response_handle)
            }
            "setClipboardData" => self.handle_set_clipboard_data(call.args, response_handle),
            "setClipboardMimeData" => {
                self.handle_set_clipboard_mime_data(call.args, response_handle)
            }
            "dataSourceCreate" => self.handle_data_source_create(response_handle),
            "dataSourceOffer" => self.handle_data_source_offer(call.args, response_handle),
            "dataSourceSetData" => self.handle_data_source_set_data(call.args, response_handle),
            "dataSourceSetActions" => {
                self.handle_data_source_set_actions(call.args, response_handle)
            }
            "dataSourceDestroy" => self.handle_data_source_destroy(call.args, response_handle),
            "dataDeviceGet" => self.handle_data_device_get(response_handle),
            "dataDeviceStartDrag" => self.handle_data_device_start_drag(call.args, response_handle),
            "dataDeviceSetSelection" => {
                self.handle_data_device_set_selection(call.args, response_handle)
            }
            "dataDeviceRelease" => self.handle_data_device_release(call.args, response_handle),
            "dataOfferAccept" => self.handle_data_offer_accept(call.args, response_handle),
            "dataOfferReceive" => self.handle_data_offer_receive(call.args, response_handle),
            "dataOfferDestroy" => self.handle_data_offer_destroy(call.args, response_handle),
            "dataOfferFinish" => self.handle_data_offer_finish(call.args, response_handle),
            "dataOfferSetActions" => self.handle_data_offer_set_actions(call.args, response_handle),
            "dataControlCreateSource" => self.handle_data_control_create_source(response_handle),
            "dataControlSourceOffer" => {
                self.handle_data_control_source_offer(call.args, response_handle)
            }
            "dataControlSourceSetData" => {
                self.handle_data_control_source_set_data(call.args, response_handle)
            }
            "dataControlSourceDestroy" => {
                self.handle_data_control_source_destroy(call.args, response_handle)
            }
            "dataControlSetSelection" => {
                self.handle_data_control_set_selection(call.args, response_handle)
            }
            "dataControlSetPrimarySelection" => {
                self.handle_data_control_set_primary_selection(call.args, response_handle)
            }
            "dataControlDestroy" => self.handle_data_control_destroy(response_handle),
            "dataControlOfferReceive" => {
                self.handle_data_control_offer_receive(call.args, response_handle)
            }
            "dataControlOfferDestroy" => {
                self.handle_data_control_offer_destroy(call.args, response_handle)
            }
            "gammaGetSize" => self.handle_gamma_get_size(call.args, response_handle),
            "gammaSetRamps" => self.handle_gamma_set_ramps(call.args, response_handle),
            "gammaReset" => self.handle_gamma_reset(call.args, response_handle),
            "gammaDestroy" => self.handle_gamma_destroy(call.args, response_handle),
            "foreignToplevelGetList" => self.handle_foreign_toplevel_get_list(response_handle),
            "foreignToplevelActivate" => {
                self.handle_foreign_toplevel_activate(call.args, response_handle)
            }
            "foreignToplevelSetMaximized" => {
                self.handle_foreign_toplevel_set_maximized(call.args, response_handle)
            }
            "foreignToplevelUnsetMaximized" => {
                self.handle_foreign_toplevel_unset_maximized(call.args, response_handle)
            }
            "foreignToplevelSetMinimized" => {
                self.handle_foreign_toplevel_set_minimized(call.args, response_handle)
            }
            "foreignToplevelUnsetMinimized" => {
                self.handle_foreign_toplevel_unset_minimized(call.args, response_handle)
            }
            "foreignToplevelSetFullscreen" => {
                self.handle_foreign_toplevel_set_fullscreen(call.args, response_handle)
            }
            "foreignToplevelUnsetFullscreen" => {
                self.handle_foreign_toplevel_unset_fullscreen(call.args, response_handle)
            }
            "foreignToplevelClose" => {
                self.handle_foreign_toplevel_close(call.args, response_handle)
            }
            "foreignToplevelSetRectangle" => {
                self.handle_foreign_toplevel_set_rectangle(call.args, response_handle)
            }
            "foreignToplevelDestroy" => {
                self.handle_foreign_toplevel_destroy(call.args, response_handle)
            }
            "foreignToplevelStop" => self.handle_foreign_toplevel_stop(response_handle),
            "idleGetInfo" => self.handle_idle_get_info(response_handle),
            "idleDestroyNotifier" => self.handle_idle_destroy_notifier(response_handle),
            "idleDestroyInhibitManager" => {
                self.handle_idle_destroy_inhibit_manager(response_handle)
            }
            "idleCreateNotification" => {
                self.handle_idle_create_notification(call.args, response_handle)
            }
            "idleDestroyNotification" => {
                self.handle_idle_destroy_notification(call.args, response_handle)
            }
            "idleCreateInhibitor" => self.handle_idle_create_inhibitor(call.args, response_handle),
            "idleDestroyInhibitor" => {
                self.handle_idle_destroy_inhibitor(call.args, response_handle)
            }
            "extForeignToplevelGetList" => {
                self.handle_ext_foreign_toplevel_get_list(response_handle)
            }
            "extForeignToplevelStop" => self.handle_ext_foreign_toplevel_stop(response_handle),
            "extForeignToplevelDestroyHandle" => {
                self.handle_ext_foreign_toplevel_destroy_handle(call.args, response_handle)
            }
            "extForeignToplevelDestroyList" => {
                self.handle_ext_foreign_toplevel_destroy_list(response_handle)
            }
            "imageCaptureGetInfo" => self.handle_image_capture_get_info(response_handle),
            "imageCaptureCreateOutputSource" => {
                self.handle_image_capture_create_output_source(call.args, response_handle)
            }
            "imageCaptureCreateToplevelSource" => {
                self.handle_image_capture_create_toplevel_source(call.args, response_handle)
            }
            "imageCaptureDestroySource" => {
                self.handle_image_capture_destroy_source(call.args, response_handle)
            }
            "imageCaptureCreateSession" => {
                self.handle_image_capture_create_session(call.args, response_handle)
            }
            "imageCaptureCreatePointerCursorSession" => {
                self.handle_image_capture_create_pointer_cursor_session(call.args, response_handle)
            }
            "imageCaptureCursorSessionGetSession" => {
                self.handle_image_capture_cursor_session_get_session(call.args, response_handle)
            }
            "imageCaptureDestroyCursorSession" => {
                self.handle_image_capture_destroy_cursor_session(call.args, response_handle)
            }
            "imageCaptureDestroyManager" => {
                self.handle_image_capture_destroy_manager(response_handle)
            }
            "imageCaptureDestroyOutputSourceManager" => {
                self.handle_image_capture_destroy_output_source_manager(response_handle)
            }
            "imageCaptureDestroyToplevelSourceManager" => {
                self.handle_image_capture_destroy_toplevel_source_manager(response_handle)
            }
            "imageCaptureDestroySession" => {
                self.handle_image_capture_destroy_session(call.args, response_handle)
            }
            "imageCaptureSessionGetInfo" => {
                self.handle_image_capture_session_get_info(call.args, response_handle)
            }
            "imageCaptureFrameCreate" => {
                self.handle_image_capture_frame_create(call.args, response_handle)
            }
            "imageCaptureFrameAttachBuffer" => {
                self.handle_image_capture_frame_attach_buffer(call.args, response_handle)
            }
            "imageCaptureFrameDamageBuffer" => {
                self.handle_image_capture_frame_damage_buffer(call.args, response_handle)
            }
            "imageCaptureFrameCapture" => {
                self.handle_image_capture_frame_capture(call.args, response_handle)
            }
            "imageCaptureFrameDestroy" => {
                self.handle_image_capture_frame_destroy(call.args, response_handle)
            }
            "textInputV3GetState" => self.handle_text_input_v3_get_state(response_handle),
            "textInputV3Create" => self.handle_text_input_v3_create(response_handle),
            "textInputV3DestroyManager" => {
                self.handle_text_input_v3_destroy_manager(response_handle)
            }
            "textInputV3Enable" => self.handle_text_input_v3_enable(response_handle),
            "textInputV3Disable" => self.handle_text_input_v3_disable(response_handle),
            "textInputV3SetSurroundingText" => {
                self.handle_text_input_v3_set_surrounding_text(call.args, response_handle)
            }
            "textInputV3SetTextChangeCause" => {
                self.handle_text_input_v3_set_text_change_cause(call.args, response_handle)
            }
            "textInputV3SetContentType" => {
                self.handle_text_input_v3_set_content_type(call.args, response_handle)
            }
            "textInputV3SetCursorRectangle" => {
                self.handle_text_input_v3_set_cursor_rectangle(call.args, response_handle)
            }
            "textInputV3Commit" => self.handle_text_input_v3_commit(response_handle),
            "textInputV3SetAvailableActions" => {
                self.handle_text_input_v3_set_available_actions(call.args, response_handle)
            }
            "textInputV3ShowInputPanel" => {
                self.handle_text_input_v3_show_input_panel(response_handle)
            }
            "textInputV3HideInputPanel" => {
                self.handle_text_input_v3_hide_input_panel(response_handle)
            }
            "textInputV3Destroy" => self.handle_text_input_v3_destroy(response_handle),
            "extWorkspaceGetInfo" => self.handle_ext_workspace_get_info(response_handle),
            "extWorkspaceCommit" => self.handle_ext_workspace_commit(response_handle),
            "extWorkspaceStop" => self.handle_ext_workspace_stop(response_handle),
            "extWorkspaceDestroyGroup" => {
                self.handle_ext_workspace_destroy_group(call.args, response_handle)
            }
            "extWorkspaceCreateWorkspace" => {
                self.handle_ext_workspace_create_workspace(call.args, response_handle)
            }
            "extWorkspaceDestroyWorkspace" => {
                self.handle_ext_workspace_destroy_workspace(call.args, response_handle)
            }
            "extWorkspaceActivate" => {
                self.handle_ext_workspace_activate(call.args, response_handle)
            }
            "extWorkspaceDeactivate" => {
                self.handle_ext_workspace_deactivate(call.args, response_handle)
            }
            "extWorkspaceAssign" => self.handle_ext_workspace_assign(call.args, response_handle),
            "extWorkspaceRemove" => self.handle_ext_workspace_remove(call.args, response_handle),
            "outputManagementGetInfo" => self.handle_output_management_get_info(response_handle),
            "outputManagementStop" => self.handle_output_management_stop(response_handle),
            "outputManagementDestroyHead" => {
                self.handle_output_management_destroy_head(call.args, response_handle)
            }
            "outputManagementDestroyMode" => {
                self.handle_output_management_destroy_mode(call.args, response_handle)
            }
            "outputManagementCreateConfiguration" => {
                self.handle_output_management_create_configuration(call.args, response_handle)
            }
            "outputManagementEnableHead" => {
                self.handle_output_management_enable_head(call.args, response_handle)
            }
            "outputManagementDisableHead" => {
                self.handle_output_management_disable_head(call.args, response_handle)
            }
            "outputManagementConfigurationApply" => {
                self.handle_output_management_configuration_apply(call.args, response_handle)
            }
            "outputManagementConfigurationTest" => {
                self.handle_output_management_configuration_test(call.args, response_handle)
            }
            "outputManagementConfigurationDestroy" => {
                self.handle_output_management_configuration_destroy(call.args, response_handle)
            }
            "outputManagementConfigurationHeadSetMode" => self
                .handle_output_management_configuration_head_set_mode(call.args, response_handle),
            "outputManagementConfigurationHeadSetCustomMode" => self
                .handle_output_management_configuration_head_set_custom_mode(
                    call.args,
                    response_handle,
                ),
            "outputManagementConfigurationHeadSetPosition" => self
                .handle_output_management_configuration_head_set_position(
                    call.args,
                    response_handle,
                ),
            "outputManagementConfigurationHeadSetTransform" => self
                .handle_output_management_configuration_head_set_transform(
                    call.args,
                    response_handle,
                ),
            "outputManagementConfigurationHeadSetScale" => self
                .handle_output_management_configuration_head_set_scale(call.args, response_handle),
            "outputManagementConfigurationHeadSetAdaptiveSync" => self
                .handle_output_management_configuration_head_set_adaptive_sync(
                    call.args,
                    response_handle,
                ),
            "outputPowerGetInfo" => self.handle_output_power_get_info(response_handle),
            "outputPowerGetOutputPower" => {
                self.handle_output_power_get_output_power(call.args, response_handle)
            }
            "outputPowerSetMode" => self.handle_output_power_set_mode(call.args, response_handle),
            "outputPowerDestroy" => self.handle_output_power_destroy(call.args, response_handle),
            "outputPowerDestroyManager" => {
                self.handle_output_power_destroy_manager(response_handle)
            }
            "primarySelectionGetInfo" => self.handle_primary_selection_get_info(response_handle),
            "primarySelectionGetDevice" => {
                self.handle_primary_selection_get_device(response_handle)
            }
            "primarySelectionDestroyDevice" => {
                self.handle_primary_selection_destroy_device(response_handle)
            }
            "primarySelectionDestroyManager" => {
                self.handle_primary_selection_destroy_manager(response_handle)
            }
            "primarySelectionCreateSource" => {
                self.handle_primary_selection_create_source(response_handle)
            }
            "primarySelectionSourceOffer" => {
                self.handle_primary_selection_source_offer(call.args, response_handle)
            }
            "primarySelectionSourceSetData" => {
                self.handle_primary_selection_source_set_data(call.args, response_handle)
            }
            "primarySelectionSourceDestroy" => {
                self.handle_primary_selection_source_destroy(call.args, response_handle)
            }
            "primarySelectionSetSelection" => {
                self.handle_primary_selection_set_selection(call.args, response_handle)
            }
            "primarySelectionOfferReceive" => {
                self.handle_primary_selection_offer_receive(call.args, response_handle)
            }
            "primarySelectionOfferDestroy" => {
                self.handle_primary_selection_offer_destroy(call.args, response_handle)
            }
            "extDataControlGetInfo" => self.handle_ext_data_control_get_info(response_handle),
            "extDataControlGetDevice" => self.handle_ext_data_control_get_device(response_handle),
            "extDataControlDestroyDevice" => {
                self.handle_ext_data_control_destroy_device(response_handle)
            }
            "extDataControlDestroyManager" => {
                self.handle_ext_data_control_destroy_manager(response_handle)
            }
            "extDataControlCreateSource" => {
                self.handle_ext_data_control_create_source(response_handle)
            }
            "extDataControlSourceOffer" => {
                self.handle_ext_data_control_source_offer(call.args, response_handle)
            }
            "extDataControlSourceSetData" => {
                self.handle_ext_data_control_source_set_data(call.args, response_handle)
            }
            "extDataControlSourceDestroy" => {
                self.handle_ext_data_control_source_destroy(call.args, response_handle)
            }
            "extDataControlSetSelection" => {
                self.handle_ext_data_control_set_selection(call.args, response_handle)
            }
            "extDataControlSetPrimarySelection" => {
                self.handle_ext_data_control_set_primary_selection(call.args, response_handle)
            }
            "extDataControlOfferReceive" => {
                self.handle_ext_data_control_offer_receive(call.args, response_handle)
            }
            "extDataControlOfferDestroy" => {
                self.handle_ext_data_control_offer_destroy(call.args, response_handle)
            }
            "pointerWarpGetInfo" => self.handle_pointer_warp_get_info(response_handle),
            "pointerWarpWarp" => self.handle_pointer_warp_warp(call.args, response_handle),
            "pointerWarpDestroy" => self.handle_pointer_warp_destroy(response_handle),
            "keyboardShortcutsInhibitGetInfo" => {
                self.handle_keyboard_shortcuts_inhibit_get_info(response_handle)
            }
            "keyboardShortcutsInhibitInhibitShortcuts" => {
                self.handle_keyboard_shortcuts_inhibit_inhibit_shortcuts(call.args, response_handle)
            }
            "keyboardShortcutsInhibitDestroyInhibitor" => {
                self.handle_keyboard_shortcuts_inhibit_destroy_inhibitor(call.args, response_handle)
            }
            "keyboardShortcutsInhibitDestroyManager" => {
                self.handle_keyboard_shortcuts_inhibit_destroy_manager(response_handle)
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
                        if let Some(config) = arr.get(1) {
                            if let Some(action) = config.get("inputAction").and_then(|a| a.as_str())
                            {
                                self.text_input.input_action = action.to_string();
                            }
                            let (hint, purpose) =
                                crate::text_input_v3::content_type_from_flutter_config(config);
                            self.text_input_v3_set_content_type(hint, purpose);
                        }
                    }
                }
                "TextInput.setEditingState" => {
                    if let Some(map) = args {
                        let incoming = map
                            .get("text")
                            .and_then(|t| t.as_str())
                            .unwrap_or("")
                            .to_string();
                        let is_echo = self.text_input.preedit.is_some()
                            && self.text_input.last_sent_display.as_deref()
                                == Some(incoming.as_str());
                        if !is_echo {
                            self.text_input.preedit = None;
                            self.text_input.text = incoming;
                            if let Some(base) = map.get("selectionBase").and_then(|b| b.as_u64()) {
                                self.text_input.selection_base = base as usize;
                            }
                            if let Some(extent) =
                                map.get("selectionExtent").and_then(|e| e.as_u64())
                            {
                                self.text_input.selection_extent = extent as usize;
                            }
                            self.text_input_v3_sync_after_edit();
                        }
                    }
                }
                "TextInput.clearClient" => {
                    self.text_input.client_id = None;
                    self.text_input.preedit = None;
                    self.text_input_v3.wants_enabled = false;
                    self.text_input_v3_disable();
                }
                "TextInput.show" => {
                    self.text_input_v3.wants_enabled = true;
                    self.text_input_v3_enable();
                }
                "TextInput.hide" => {
                    self.text_input_v3.wants_enabled = false;
                    self.text_input_v3_disable();
                }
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

    pub fn send_text_input_update(&mut self) {
        let Some(client_id) = self.text_input.client_id else {
            return;
        };
        let Some(engine) = &self.engine else {
            return;
        };
        let (text, selection_base, selection_extent, composing_base, composing_extent) =
            self.text_input.display_state();
        self.text_input.last_sent_display = Some(text.clone());
        let payload = serde_json::json!({
            "method": "TextInputClient.updateEditingState",
            "args": [
                client_id,
                {
                    "text": text,
                    "selectionBase": selection_base,
                    "selectionExtent": selection_extent,
                    "selectionAffinity": "TextAffinity.downstream",
                    "selectionIsDirectional": false,
                    "composingBase": composing_base,
                    "composingExtent": composing_extent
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
        if self.text_input_v3.should_suppress_local_insert() {
            return;
        }
        if matches!(
            keysym,
            0xff08 | 0xff09 | 0xfe20 | 0xffff | 0xff0d | 0xff8d | 0xff51 | 0xff53 | 0xff50 | 0xff57
        ) {
            self.text_input_v3.pending_local_inserts.clear();
        }
        if self.current_modifiers.ctrl || self.current_modifiers.alt || self.current_modifiers.logo
        {
            return;
        }

        match keysym {
            0xff0d | 0xff8d => {
                self.send_text_input_action();
            }
            0xff08 | 0xff09 | 0xfe20 | 0xffff | 0xff51 | 0xff53 | 0xff50 | 0xff57 => {}
            _ => {
                if let Some(s) = utf8
                    && !s.is_empty()
                    && s.chars().all(|c| !c.is_control())
                {
                    self.text_input_v3.mark_local_insert(s);
                    self.text_input.insert_text(s);
                    self.send_text_input_update();
                    self.text_input_v3_sync_after_edit();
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

    fn handle_cursor_shape_get_pointer_device(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let Some(csm) = &self.cursor_shape_manager else {
            if let Some(engine) = &self.engine {
                let err = StandardMethodCodec::encode_error_envelope(
                    "UNSUPPORTED",
                    "wp_cursor_shape_manager_v1 is not supported by compositor",
                    &Value::Null,
                );
                engine.send_platform_message_response(response_handle, &err);
            }
            return;
        };
        let Some(pointer) = &self.pointer else {
            if let Some(engine) = &self.engine {
                let err = StandardMethodCodec::encode_error_envelope(
                    "NO_POINTER",
                    "No pointer is available on the seat",
                    &Value::Null,
                );
                engine.send_platform_message_response(response_handle, &err);
            }
            return;
        };
        let device = csm.get_pointer(pointer, &self.qh, ());
        let device_id = self.next_cursor_shape_device_id;
        self.next_cursor_shape_device_id += 1;
        self.cursor_shape_devices.insert(device_id, device);
        let _ = self.conn.flush();
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let success =
                StandardMethodCodec::encode_success_envelope(&Value::Int(device_id as i64));
            engine.send_platform_message_response(response_handle, &success);
        }
    }

    fn handle_cursor_shape_device_set_shape(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let device_id = args
            .get_map_value("deviceId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        let shape_name = args
            .get_map_value("shape")
            .and_then(|v| v.as_str())
            .unwrap_or("default");
        let serial = args
            .get_map_value("serial")
            .and_then(|v| v.as_i64())
            .map(|v| v as u32)
            .or_else(|| {
                self.last_pointer_enter_serial
                    .or(self.last_pointer_button_serial)
            });
        let shape = cursor_shape_name_to_shape(shape_name);
        if let Some(device) = self.cursor_shape_devices.get(&device_id)
            && let Some(serial) = serial
            && let Some(shape) = shape
        {
            device.set_shape(serial, shape);
            let _ = self.conn.flush();
        }
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let success = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &success);
        }
    }

    fn handle_cursor_shape_device_destroy(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let device_id = args
            .get_map_value("deviceId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        if let Some(device) = self.cursor_shape_devices.remove(&device_id) {
            device.destroy();
            let _ = self.conn.flush();
        }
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
                token_id: None,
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

    fn handle_create_activation_token(
        &mut self,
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
        let token_id = self.next_activation_token_id;
        self.next_activation_token_id += 1;
        let token = activation.get_activation_token(
            &self.qh,
            ActivationTokenData {
                token_id: Some(token_id),
                response_handle: 0,
            },
        );
        self.activation_tokens.insert(token_id, token);
        let _ = self.conn.flush();
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let success =
                StandardMethodCodec::encode_success_envelope(&Value::Int(token_id as i64));
            engine.send_platform_message_response(response_handle, &success);
        }
    }

    fn handle_activation_token_set_serial(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let token_id = args
            .get_map_value("tokenId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        let serial = args
            .get_map_value("serial")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u32;
        if let Some(token) = self.activation_tokens.get(&token_id)
            && let Some(seat) = &self.seat
        {
            token.set_serial(serial, seat);
            let _ = self.conn.flush();
        }
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let success = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &success);
        }
    }

    fn handle_activation_token_set_app_id(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let token_id = args
            .get_map_value("tokenId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        let app_id = args
            .get_map_value("appId")
            .and_then(|v| v.as_str())
            .unwrap_or("");
        if let Some(token) = self.activation_tokens.get(&token_id) {
            token.set_app_id(app_id.to_string());
            let _ = self.conn.flush();
        }
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let success = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &success);
        }
    }

    fn handle_activation_token_set_surface(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let token_id = args
            .get_map_value("tokenId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        let view_id = args
            .get_map_value("viewId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        if let Some(token) = self.activation_tokens.get(&token_id)
            && let Some(surface) = self.surfaces.get(view_id)
        {
            token.set_surface(surface.wl_surface());
            let _ = self.conn.flush();
        }
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let success = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &success);
        }
    }

    fn handle_activation_token_commit(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let token_id = args
            .get_map_value("tokenId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        if let Some(token) = self.activation_tokens.get(&token_id) {
            token.commit();
            let _ = self.conn.flush();
        }
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let success = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &success);
        }
    }

    fn handle_activation_token_destroy(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let token_id = args
            .get_map_value("tokenId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        if let Some(token) = self.activation_tokens.remove(&token_id) {
            token.destroy();
            let _ = self.conn.flush();
        }
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let success = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &success);
        }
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
        let Some(manager) = self.session_lock_manager.clone() else {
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
            if self.lock_locked {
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
            if let Some(lock) = self.active_lock.take() {
                self.cleanup_lock_surfaces();
                lock.unlock_and_destroy();
                self.active_lock_id = None;
                self.lock_locked = false;
                let _ = self.conn.flush();
                crate::logging::info("Destroyed stale session lock", Some("lock"), None);
            }
        }

        crate::logging::info("Acquiring session lock", Some("lock"), None);
        let lock = manager.lock(&self.qh, ());
        let lock_id = self.next_lock_id;
        self.next_lock_id += 1;
        let outputs: Vec<wl_output::WlOutput> = self.output_state.outputs().collect();
        for output in outputs {
            self.insert_lock_surface(&lock, output, None);
        }
        self.active_lock = Some(lock);
        self.active_lock_id = Some(lock_id);
        self.lock_locked = false;
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let success = StandardMethodCodec::encode_success_envelope(&Value::Int(lock_id as i64));
            engine.send_platform_message_response(response_handle, &success);
        }
        self.flush_vsync();
        let _ = self.conn.flush();
        crate::logging::info(
            "Session lock requested",
            Some("lock"),
            Some(&format!("lock_id: {}", lock_id)),
        );
    }

    fn insert_lock_surface(
        &mut self,
        lock: &ExtSessionLockV1,
        target_output: wl_output::WlOutput,
        pending_reply_handle: Option<usize>,
    ) -> i64 {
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
                view_created: false,
                width: 0,
                height: 0,
                scale,
                target_output,
                viewport,
                fractional_scale,
                pending_reply_handle,
                blur_surface: None,
                backdrop_pool: None,
                backdrop_buffer: None,
            }),
        );
        view_id
    }

    fn handle_destroy_session_lock(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if let Some(lock) = self.active_lock.take() {
            self.cleanup_lock_surfaces();
            self.lock_backdrops.clear();
            lock.unlock_and_destroy();
            self.active_lock_id = None;
            self.lock_locked = false;
            let _ = self.conn.flush();
            crate::logging::info("Destroyed session lock", Some("lock"), None);
        }
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let success = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &success);
        }
    }

    fn handle_create_lock_surface(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let Some(lock) = self.active_lock.clone() else {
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

        let existing = self
            .surfaces
            .iter()
            .find_map(|(&id, surface)| match surface {
                ManagedSurface::Lock(state) if state.target_output == target_output => Some((
                    id,
                    state.configured,
                    state.view_created,
                    state.width,
                    state.height,
                    state.scale,
                    state.wl_surface.clone(),
                )),
                _ => None,
            });
        if let Some((view_id, configured, view_created, width, height, scale, wl_surface)) =
            existing
        {
            if configured && !view_created {
                if let Some(ManagedSurface::Lock(state)) = self.surfaces.get_mut(view_id) {
                    state.pending_reply_handle = Some(response_handle as usize);
                }
                self.sync_configured_surface(
                    view_id,
                    &wl_surface,
                    width,
                    height,
                    scale,
                    true,
                    "lock",
                );
                if let Some(ManagedSurface::Lock(state)) = self.surfaces.get_mut(view_id) {
                    state.view_created = true;
                }
                self.flush_vsync();
                let _ = self.conn.flush();
                return;
            }
            if configured {
                if let Some(engine) = &self.engine
                    && !response_handle.is_null()
                {
                    let success =
                        StandardMethodCodec::encode_success_envelope(&Value::Int(view_id));
                    engine.send_platform_message_response(response_handle, &success);
                }
            } else if let Some(ManagedSurface::Lock(state)) = self.surfaces.get_mut(view_id) {
                state.pending_reply_handle = Some(response_handle as usize);
            }
            let _ = self.conn.flush();
            return;
        }

        self.insert_lock_surface(&lock, target_output, Some(response_handle as usize));
        let _ = self.conn.flush();
    }

    fn handle_unlock_session(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if let Some(lock) = self.active_lock.take() {
            let lock_id = self.active_lock_id.take().unwrap_or(0);
            self.cleanup_lock_surfaces();
            self.lock_backdrops.clear();
            lock.unlock_and_destroy();
            self.lock_locked = false;
            self.emit(
                "sessionLock.unlocked",
                Value::Map(vec![(
                    Value::String("lockId".into()),
                    Value::Int(lock_id as i64),
                )]),
            );
            if let Some(engine) = &self.engine {
                let encoded =
                    StandardMethodCodec::encode_method_call("sessionLockFinished", &Value::Null);
                engine.send_platform_message("arcane", &encoded);
            }
            let _ = self.conn.flush();
            crate::logging::info(
                "Unlocked session lock",
                Some("lock"),
                Some(&format!("lock_id: {}", lock_id)),
            );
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
            self.cleanup_keyboard_shortcuts_inhibitors(view_id);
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
        self.emit(
            "sessionLock.surfaceConfigure",
            Value::Map(vec![
                (Value::String("viewId".into()), Value::Int(view_id)),
                (Value::String("serial".into()), Value::Int(serial as i64)),
                (Value::String("width".into()), Value::Int(width as i64)),
                (Value::String("height".into()), Value::Int(height as i64)),
            ]),
        );

        let (is_initial, w, h, scale, wl_surf, pending) = {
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
                state.wl_surface.clone(),
                state.pending_reply_handle.is_some(),
            )
        };

        if is_initial && !pending {
            self.configure_surface_size(view_id, &wl_surf, w, h, scale);
            self.attach_lock_backdrop(view_id, &wl_surf, w, h, scale);
            self.flush_vsync();
            let _ = self.conn.flush();
            return;
        }

        self.sync_configured_surface(view_id, &wl_surf, w, h, scale, is_initial, "lock");
        if is_initial {
            if let Some(ManagedSurface::Lock(state)) = self.surfaces.get_mut(view_id) {
                state.view_created = true;
            }
            self.attach_lock_backdrop(view_id, &wl_surf, w, h, scale);
        }

        self.flush_vsync();
        let _ = self.conn.flush();
    }

    fn attach_lock_backdrop(
        &mut self,
        view_id: i64,
        wl_surf: &wl_surface::WlSurface,
        width: u32,
        height: u32,
        scale: f64,
    ) {
        let output_id = match self.surfaces.get(view_id) {
            Some(ManagedSurface::Lock(state)) => self
                .output_state
                .info(&state.target_output)
                .map(|info| info.id as i64)
                .unwrap_or(0),
            _ => return,
        };
        let Some(backdrop) = self.lock_backdrops.remove(&output_id) else {
            crate::logging::info(
                "No lock backdrop available",
                Some("lock"),
                Some(&format!("output_id: {}", output_id)),
            );
            return;
        };
        let LockBackdrop {
            pool,
            buffer,
            width: backdrop_width,
            height: backdrop_height,
        } = backdrop;
        let (phys_w, phys_h) = physical_size(width, height, scale);
        let has_viewport = match self.surfaces.get(view_id) {
            Some(ManagedSurface::Lock(state)) => state.viewport.is_some(),
            _ => false,
        };
        if !has_viewport && (backdrop_width != phys_w || backdrop_height != phys_h) {
            crate::logging::info(
                "Lock backdrop size mismatch",
                Some("lock"),
                Some(&format!(
                    "backdrop: {}x{}, surface: {}x{}",
                    backdrop_width, backdrop_height, phys_w, phys_h
                )),
            );
            buffer.destroy();
            return;
        }
        wl_surf.attach(Some(&buffer), 0, 0);
        wl_surf.damage_buffer(0, 0, backdrop_width as i32, backdrop_height as i32);
        wl_surf.commit();
        crate::logging::info(
            "Attached lock backdrop",
            Some("lock"),
            Some(&format!(
                "view_id: {}, size: {}x{}",
                view_id, backdrop_width, backdrop_height
            )),
        );
        if let Some(ManagedSurface::Lock(state)) = self.surfaces.get_mut(view_id) {
            state.backdrop_pool = Some(pool);
            state.backdrop_buffer = Some(buffer);
        }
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
        let cache_for_lock = args
            .get_map_value("cacheForLock")
            .and_then(|v| v.as_bool())
            .unwrap_or(false);
        let target_output_id = self
            .output_state
            .info(&target_output)
            .map(|info| info.id as i64)
            .unwrap_or(0);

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

        let auto_copy = args
            .get_map_value("autoCopy")
            .and_then(|v| v.as_bool())
            .unwrap_or(true);
        let auto_destroy = args
            .get_map_value("autoDestroy")
            .and_then(|v| v.as_bool())
            .unwrap_or(true);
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
                format_value: 0,
                response_handle: response_handle as usize,
                auto_copy,
                auto_destroy,
                copy_started: false,
                flags: 0,
                damage: Vec::new(),
                linux_dmabuf: None,
                buffer_done: false,
                output_id: target_output_id,
                cache_for_lock,
            },
        );

        let _ = self.conn.flush();
    }

    fn handle_screencopy_copy(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let frame_id = args
            .get_map_value("frameId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u32;
        let with_damage = args
            .get_map_value("withDamage")
            .and_then(|v| v.as_bool())
            .unwrap_or(false);
        self.screencopy_copy_frame(frame_id, with_damage);
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let success = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &success);
        }
    }

    fn handle_screencopy_destroy(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let frame_id = args
            .get_map_value("frameId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u32;
        if let Some(entry) = self.active_screencopies.remove(&frame_id) {
            entry.frame.destroy();
            let _ = self.conn.flush();
        }
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let success = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &success);
        }
    }

    fn screencopy_copy_frame(&mut self, frame_id: u32, with_damage: bool) {
        let qh = self.qh.clone();
        let Some(entry) = self.active_screencopies.get_mut(&frame_id) else {
            return;
        };
        if entry.copy_started || entry.width == 0 || entry.height == 0 {
            return;
        }
        if entry.buffer.is_none() {
            let Some(mut pool) =
                RawPool::new((entry.stride * entry.height) as usize, &self.shm).ok()
            else {
                return;
            };
            let buffer = pool.create_buffer(
                0,
                entry.width as i32,
                entry.height as i32,
                entry.stride as i32,
                entry.format,
                (),
                &qh,
            );
            entry.pool = Some(pool);
            entry.buffer = Some(buffer);
        }
        if let Some(buffer) = &entry.buffer {
            if with_damage {
                entry.frame.copy_with_damage(buffer);
            } else {
                entry.frame.copy(buffer);
            }
            entry.copy_started = true;
            let _ = self.conn.flush();
        }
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
        let mut mime_data = HashMap::new();
        for mime in text_mime_types() {
            mime_data.insert(mime.to_string(), text.as_bytes().to_vec());
        }
        self.set_clipboard_mime_data(mime_data);
    }

    pub fn set_clipboard_data(&mut self, mime: String, bytes: Vec<u8>) {
        let mut mime_data = HashMap::new();
        mime_data.insert(mime, bytes);
        self.set_clipboard_mime_data(mime_data);
    }

    pub fn set_clipboard_mime_data(&mut self, mime_data: HashMap<String, Vec<u8>>) {
        let mime_data = Arc::new(Mutex::new(mime_data));

        if let (Some(manager), Some(device)) =
            (&self.data_control_manager, &self.data_control_device)
        {
            let id = self.next_data_control_object_id;
            self.next_data_control_object_id += 1;
            let source = manager.create_data_source(
                &self.qh,
                DataControlSourceData {
                    id,
                    mime_data: mime_data.clone(),
                },
            );
            for mime in mime_data.lock().unwrap().keys() {
                source.offer(mime.clone());
            }
            device.set_selection(Some(&source));
            self.data_control_sources.insert(
                id,
                DataControlSourceState {
                    source: source.clone(),
                    mime_data: mime_data.clone(),
                },
            );
            self.current_data_control_source = Some(source);
        } else if let (Some(manager), Some(device)) = (
            &self.ext_data_control.manager,
            &self.ext_data_control.device,
        ) {
            let id = self.ext_data_control.next_object_id;
            self.ext_data_control.next_object_id += 1;
            let source = manager.create_data_source(
                &self.qh,
                crate::ext_data_control::ExtDataControlSourceData {
                    id,
                    mime_data: mime_data.clone(),
                },
            );
            for mime in mime_data.lock().unwrap().keys() {
                source.offer(mime.clone());
            }
            device.set_selection(Some(&source));
            self.ext_data_control.sources.insert(
                id,
                crate::ext_data_control::ExtDataControlSourceState {
                    source,
                    mime_data: mime_data.clone(),
                },
            );
        } else if let (Some(manager), Some(device)) = (&self.data_device_manager, &self.data_device)
        {
            let id = self.next_data_object_id;
            self.next_data_object_id += 1;
            let source = manager.create_data_source(
                &self.qh,
                DataSourceData {
                    id,
                    mime_data: mime_data.clone(),
                },
            );
            for mime in mime_data.lock().unwrap().keys() {
                source.offer(mime.clone());
            }
            let serial = self
                .last_pointer_button_serial
                .or(self.last_keyboard_serial)
                .or(self.last_pointer_enter_serial)
                .unwrap_or(0);
            device.set_selection(Some(&source), serial);
            self.data_sources
                .insert(id, DataSourceState { source, mime_data });
        }

        let _ = self.conn.flush();
    }

    pub fn get_clipboard_data(&mut self, mime: &str) -> Option<Vec<u8>> {
        if let Some(offer) = &self.current_data_control_offer
            && let Some((read_fd, write_fd)) = create_pipe()
        {
            offer.receive(mime.to_string(), unsafe {
                BorrowedFd::borrow_raw(write_fd)
            });
            unsafe { libc::close(write_fd) };
            let _ = self.conn.flush();
            return read_pipe_bytes(read_fd);
        }

        if let Some(offer) = &self.ext_data_control.current_offer
            && let Some((read_fd, write_fd)) = create_pipe()
        {
            offer.receive(mime.to_string(), unsafe {
                BorrowedFd::borrow_raw(write_fd)
            });
            unsafe { libc::close(write_fd) };
            let _ = self.conn.flush();
            return read_pipe_bytes(read_fd);
        }

        if let Some(offer_id) = self.current_selection_offer_id
            && let Some(state) = self.data_offers.get(&offer_id)
            && let Some((read_fd, write_fd)) = create_pipe()
        {
            state.offer.receive(mime.to_string(), unsafe {
                BorrowedFd::borrow_raw(write_fd)
            });
            unsafe { libc::close(write_fd) };
            let _ = self.conn.flush();
            return read_pipe_bytes(read_fd);
        }

        None
    }

    pub fn clipboard_mime_types(&self) -> Vec<String> {
        if let Some(offer) = &self.current_data_control_offer {
            return offer
                .data::<DataControlOfferData>()
                .map(|data| data.mime_types.lock().unwrap().clone())
                .unwrap_or_default();
        }
        if let Some(offer) = &self.ext_data_control.current_offer {
            return offer
                .data::<crate::ext_data_control::ExtDataControlOfferData>()
                .map(|data| data.mime_types.lock().unwrap().clone())
                .unwrap_or_default();
        }
        if let Some(offer_id) = self.current_selection_offer_id
            && let Some(state) = self.data_offers.get(&offer_id)
        {
            return state.mime_types.lock().unwrap().clone();
        }
        Vec::new()
    }

    pub fn primary_clipboard_mime_types(&self) -> Vec<String> {
        if let Some(offer) = &self.primary_selection.current_offer {
            return offer
                .data::<crate::primary_selection::PrimaryOfferData>()
                .map(|data| data.mime_types.lock().unwrap().clone())
                .unwrap_or_default();
        }
        if let Some(offer) = &self.primary_data_control_offer {
            return offer
                .data::<DataControlOfferData>()
                .map(|data| data.mime_types.lock().unwrap().clone())
                .unwrap_or_default();
        }
        if let Some(offer) = &self.ext_data_control.primary_offer {
            return offer
                .data::<crate::ext_data_control::ExtDataControlOfferData>()
                .map(|data| data.mime_types.lock().unwrap().clone())
                .unwrap_or_default();
        }
        Vec::new()
    }

    pub fn get_primary_clipboard_data(&mut self, mime: &str) -> Option<Vec<u8>> {
        if let Some(offer) = &self.primary_selection.current_offer
            && let Some((read_fd, write_fd)) = create_pipe()
        {
            offer.receive(mime.to_string(), unsafe {
                BorrowedFd::borrow_raw(write_fd)
            });
            unsafe { libc::close(write_fd) };
            let _ = self.conn.flush();
            return read_pipe_bytes(read_fd);
        }
        if let Some(offer) = &self.primary_data_control_offer
            && let Some((read_fd, write_fd)) = create_pipe()
        {
            offer.receive(mime.to_string(), unsafe {
                BorrowedFd::borrow_raw(write_fd)
            });
            unsafe { libc::close(write_fd) };
            let _ = self.conn.flush();
            return read_pipe_bytes(read_fd);
        }
        if let Some(offer) = &self.ext_data_control.primary_offer
            && let Some((read_fd, write_fd)) = create_pipe()
        {
            offer.receive(mime.to_string(), unsafe {
                BorrowedFd::borrow_raw(write_fd)
            });
            unsafe { libc::close(write_fd) };
            let _ = self.conn.flush();
            return read_pipe_bytes(read_fd);
        }
        None
    }

    pub fn get_clipboard_text(&mut self) -> String {
        let mimes = self.clipboard_mime_types();
        if let Some(mime) = pick_text_mime(&mimes)
            && let Some(bytes) = self.get_clipboard_data(mime)
            && let Ok(text) = String::from_utf8(bytes)
        {
            self.clipboard = text;
        }
        self.clipboard.clone()
    }

    pub fn has_clipboard_strings(&self) -> bool {
        let mimes = self.clipboard_mime_types();
        if !mimes.is_empty() {
            return mimes.iter().any(|mime| mime.starts_with("text/"));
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

    fn handle_get_clipboard_data(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let mime = args
            .get_map_value("mimeType")
            .and_then(|v| v.as_str())
            .unwrap_or("text/plain;charset=utf-8");
        let result = self
            .get_clipboard_data(mime)
            .map(Value::Uint8List)
            .unwrap_or(Value::Null);
        self.respond(response_handle, result);
    }

    fn handle_get_clipboard_mime_types(
        &self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let mimes = self.clipboard_mime_types();
        self.respond(
            response_handle,
            Value::List(mimes.into_iter().map(Value::String).collect()),
        );
    }

    fn handle_get_primary_clipboard_data(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let mime = args
            .get_map_value("mimeType")
            .and_then(|v| v.as_str())
            .unwrap_or("text/plain;charset=utf-8");
        let result = self
            .get_primary_clipboard_data(mime)
            .map(Value::Uint8List)
            .unwrap_or(Value::Null);
        self.respond(response_handle, result);
    }

    fn handle_get_primary_clipboard_mime_types(
        &self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let mimes = self.primary_clipboard_mime_types();
        self.respond(
            response_handle,
            Value::List(mimes.into_iter().map(Value::String).collect()),
        );
    }

    fn handle_set_clipboard_data(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let mime = args
            .get_map_value("mimeType")
            .and_then(|v| v.as_str())
            .unwrap_or("text/plain;charset=utf-8")
            .to_string();
        if let Some(Value::Uint8List(bytes)) = args.get_map_value("bytes") {
            self.set_clipboard_data(mime, bytes.clone());
        }
        self.respond_ok(response_handle);
    }

    fn handle_set_clipboard_mime_data(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let mut mime_data = HashMap::new();
        if let Some(Value::Map(entries)) = args.get_map_value("mimeData") {
            for (key, value) in entries {
                if let (Value::String(mime), Value::Uint8List(bytes)) = (key, value) {
                    mime_data.insert(mime.clone(), bytes.clone());
                }
            }
        }
        if !mime_data.is_empty() {
            self.set_clipboard_mime_data(mime_data);
        }
        self.respond_ok(response_handle);
    }

    fn handle_data_source_create(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let Some(manager) = self.data_device_manager.clone() else {
            self.respond_error(
                response_handle,
                "UNSUPPORTED",
                "wl_data_device_manager is not supported",
            );
            return;
        };
        let id = self.next_data_object_id;
        self.next_data_object_id += 1;
        let mime_data: MimeData = Arc::new(Mutex::new(HashMap::new()));
        let source = manager.create_data_source(
            &self.qh,
            DataSourceData {
                id,
                mime_data: mime_data.clone(),
            },
        );
        self.data_sources
            .insert(id, DataSourceState { source, mime_data });
        self.respond(response_handle, Value::Int(id as i64));
    }

    fn handle_data_source_offer(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let source_id = args
            .get_map_value("sourceId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        let mime = args
            .get_map_value("mimeType")
            .and_then(|v| v.as_str())
            .unwrap_or("");
        if let Some(state) = self.data_sources.get(&source_id) {
            state.source.offer(mime.to_string());
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    fn handle_data_source_set_data(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let source_id = args
            .get_map_value("sourceId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        let mime = args
            .get_map_value("mimeType")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string();
        if let Some(Value::Uint8List(bytes)) = args.get_map_value("bytes")
            && let Some(state) = self.data_sources.get(&source_id)
        {
            state.mime_data.lock().unwrap().insert(mime, bytes.clone());
        }
        self.respond_ok(response_handle);
    }

    fn handle_data_source_set_actions(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let source_id = args
            .get_map_value("sourceId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        let actions = args
            .get_map_value("actions")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u32;
        if let Some(state) = self.data_sources.get(&source_id) {
            state
                .source
                .set_actions(DndAction::from_bits_truncate(actions));
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    fn handle_data_source_destroy(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let source_id = args
            .get_map_value("sourceId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        if let Some(state) = self.data_sources.remove(&source_id) {
            state.source.destroy();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    fn handle_data_device_get(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if let Some(device) = &self.data_device {
            let id = device
                .data::<DataDeviceData>()
                .map(|data| data.id)
                .unwrap_or(0);
            self.respond(response_handle, Value::Int(id as i64));
            return;
        }
        let Some(manager) = self.data_device_manager.clone() else {
            self.respond_error(
                response_handle,
                "UNSUPPORTED",
                "wl_data_device_manager is not supported",
            );
            return;
        };
        let Some(seat) = self.seat.clone() else {
            self.respond_error(response_handle, "NO_SEAT", "No seat is available");
            return;
        };
        let id = self.next_data_object_id;
        self.next_data_object_id += 1;
        let device = manager.get_data_device(&seat, &self.qh, DataDeviceData { id });
        self.data_device = Some(device);
        let _ = self.conn.flush();
        self.respond(response_handle, Value::Int(id as i64));
    }

    fn handle_data_device_start_drag(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let source_id = args
            .get_map_value("sourceId")
            .and_then(|v| v.as_i64())
            .map(|v| v as u64);
        let view_id = args
            .get_map_value("viewId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        let icon_view_id = args.get_map_value("iconViewId").and_then(|v| v.as_i64());
        let serial = args
            .get_map_value("serial")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u32;
        let Some(device) = &self.data_device else {
            self.respond_error(response_handle, "NO_DEVICE", "No data device is available");
            return;
        };
        let Some(origin) = self.surfaces.get(view_id) else {
            self.respond_error(response_handle, "NOT_FOUND", "Origin surface not found");
            return;
        };
        let origin_surface = origin.wl_surface().clone();
        let icon_surface = icon_view_id
            .and_then(|id| self.surfaces.get(id))
            .map(|surface| surface.wl_surface().clone());
        let source = source_id
            .and_then(|id| self.data_sources.get(&id))
            .map(|state| state.source.clone());
        device.start_drag(
            source.as_ref(),
            &origin_surface,
            icon_surface.as_ref(),
            serial,
        );
        let _ = self.conn.flush();
        self.respond_ok(response_handle);
    }

    fn handle_data_device_set_selection(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let source_id = args
            .get_map_value("sourceId")
            .and_then(|v| v.as_i64())
            .map(|v| v as u64);
        let serial = args
            .get_map_value("serial")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u32;
        let source = source_id
            .and_then(|id| self.data_sources.get(&id))
            .map(|state| state.source.clone());
        if let Some(device) = &self.data_device {
            device.set_selection(source.as_ref(), serial);
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    fn handle_data_device_release(
        &mut self,
        _args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if let Some(device) = self.data_device.take() {
            device.release();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    fn handle_data_offer_accept(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let offer_id = args
            .get_map_value("offerId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        let serial = args
            .get_map_value("serial")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u32;
        let mime = args
            .get_map_value("mimeType")
            .and_then(|v| v.as_str())
            .map(|value| value.to_string());
        if let Some(state) = self.data_offers.get(&offer_id) {
            state.offer.accept(serial, mime);
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    fn handle_data_offer_receive(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let offer_id = args
            .get_map_value("offerId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        let mime = args
            .get_map_value("mimeType")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string();
        let Some(state) = self.data_offers.get(&offer_id) else {
            self.respond_error(response_handle, "NOT_FOUND", "Data offer not found");
            return;
        };
        let Some((read_fd, write_fd)) = create_pipe() else {
            self.respond_error(response_handle, "PIPE_FAILED", "Failed to create pipe");
            return;
        };
        state
            .offer
            .receive(mime, unsafe { BorrowedFd::borrow_raw(write_fd) });
        unsafe { libc::close(write_fd) };
        let _ = self.conn.flush();
        let result = read_pipe_bytes(read_fd)
            .map(Value::Uint8List)
            .unwrap_or(Value::Null);
        self.respond(response_handle, result);
    }

    fn handle_data_offer_destroy(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let offer_id = args
            .get_map_value("offerId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        if let Some(state) = self.data_offers.remove(&offer_id) {
            state.offer.destroy();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    fn handle_data_offer_finish(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let offer_id = args
            .get_map_value("offerId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        if let Some(state) = self.data_offers.get(&offer_id) {
            state.offer.finish();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    fn handle_data_offer_set_actions(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let offer_id = args
            .get_map_value("offerId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        let actions = args
            .get_map_value("actions")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u32;
        let preferred = args
            .get_map_value("preferredAction")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u32;
        if let Some(state) = self.data_offers.get(&offer_id) {
            state.offer.set_actions(
                DndAction::from_bits_truncate(actions),
                DndAction::from_bits_truncate(preferred),
            );
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    fn handle_data_control_create_source(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let Some(manager) = self.data_control_manager.clone() else {
            self.respond_error(
                response_handle,
                "UNSUPPORTED",
                "zwlr_data_control_manager_v1 is not supported",
            );
            return;
        };
        let id = self.next_data_control_object_id;
        self.next_data_control_object_id += 1;
        let mime_data: MimeData = Arc::new(Mutex::new(HashMap::new()));
        let source = manager.create_data_source(
            &self.qh,
            DataControlSourceData {
                id,
                mime_data: mime_data.clone(),
            },
        );
        self.data_control_sources
            .insert(id, DataControlSourceState { source, mime_data });
        self.respond(response_handle, Value::Int(id as i64));
    }

    fn handle_data_control_source_offer(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let source_id = args
            .get_map_value("sourceId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        let mime = args
            .get_map_value("mimeType")
            .and_then(|v| v.as_str())
            .unwrap_or("");
        if let Some(state) = self.data_control_sources.get(&source_id) {
            state.source.offer(mime.to_string());
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    fn handle_data_control_source_set_data(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let source_id = args
            .get_map_value("sourceId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        let mime = args
            .get_map_value("mimeType")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string();
        if let Some(Value::Uint8List(bytes)) = args.get_map_value("bytes")
            && let Some(state) = self.data_control_sources.get(&source_id)
        {
            state.mime_data.lock().unwrap().insert(mime, bytes.clone());
        }
        self.respond_ok(response_handle);
    }

    fn handle_data_control_source_destroy(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let source_id = args
            .get_map_value("sourceId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        if let Some(state) = self.data_control_sources.remove(&source_id) {
            state.source.destroy();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    fn handle_data_control_set_selection(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let source_id = args
            .get_map_value("sourceId")
            .and_then(|v| v.as_i64())
            .map(|v| v as u64);
        let source = source_id
            .and_then(|id| self.data_control_sources.get(&id))
            .map(|state| state.source.clone());
        if let Some(device) = &self.data_control_device {
            device.set_selection(source.as_ref());
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    fn handle_data_control_set_primary_selection(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let source_id = args
            .get_map_value("sourceId")
            .and_then(|v| v.as_i64())
            .map(|v| v as u64);
        let source = source_id
            .and_then(|id| self.data_control_sources.get(&id))
            .map(|state| state.source.clone());
        if let Some(device) = &self.data_control_device {
            device.set_primary_selection(source.as_ref());
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    fn handle_data_control_destroy(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if let Some(device) = self.data_control_device.take() {
            device.destroy();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    fn handle_data_control_offer_receive(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let offer_id = args
            .get_map_value("offerId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        let mime = args
            .get_map_value("mimeType")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string();
        let Some(state) = self.data_control_offers.get(&offer_id) else {
            self.respond_error(response_handle, "NOT_FOUND", "Data control offer not found");
            return;
        };
        let Some((read_fd, write_fd)) = create_pipe() else {
            self.respond_error(response_handle, "PIPE_FAILED", "Failed to create pipe");
            return;
        };
        state
            .offer
            .receive(mime, unsafe { BorrowedFd::borrow_raw(write_fd) });
        unsafe { libc::close(write_fd) };
        let _ = self.conn.flush();
        let result = read_pipe_bytes(read_fd)
            .map(Value::Uint8List)
            .unwrap_or(Value::Null);
        self.respond(response_handle, result);
    }

    fn handle_data_control_offer_destroy(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let offer_id = args
            .get_map_value("offerId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        if let Some(state) = self.data_control_offers.remove(&offer_id) {
            state.offer.destroy();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub(crate) fn output_proxy(&self, output_id: i64) -> Option<wl_output::WlOutput> {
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

    fn handle_gamma_destroy(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let output_id = args
            .get_map_value("outputId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        self.gamma_manager.pending_ramps.remove(&output_id);
        self.gamma_manager.pending.remove(&output_id);
        if let Some(control_state) = self.gamma_manager.controls.remove(&output_id) {
            control_state.control.destroy();
            let _ = self.conn.flush();
        }
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let success = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &success);
        }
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

    fn handle_get_output(
        &self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let output_id = args
            .get_map_value("outputId")
            .and_then(|v| v.as_i64())
            .or_else(|| args.as_i64());
        let result = output_id
            .and_then(|id| output_value(&self.output_state, id))
            .unwrap_or(Value::Null);
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let reply = StandardMethodCodec::encode_success_envelope(&result);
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

    fn handle_foreign_toplevel_unset_maximized(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let handle_id = args
            .get_map_value("handleId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        self.foreign_toplevel_manager.unset_maximized(handle_id);
        let _ = self.conn.flush();
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let reply = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &reply);
        }
    }

    fn handle_foreign_toplevel_unset_minimized(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let handle_id = args
            .get_map_value("handleId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        self.foreign_toplevel_manager.unset_minimized(handle_id);
        let _ = self.conn.flush();
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let reply = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &reply);
        }
    }

    fn handle_foreign_toplevel_unset_fullscreen(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let handle_id = args
            .get_map_value("handleId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        self.foreign_toplevel_manager.unset_fullscreen(handle_id);
        let _ = self.conn.flush();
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

    fn handle_foreign_toplevel_destroy(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let handle_id = args
            .get_map_value("handleId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        self.foreign_toplevel_manager.destroy(handle_id);
        let _ = self.conn.flush();
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let reply = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &reply);
        }
    }

    fn handle_foreign_toplevel_stop(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        self.foreign_toplevel_manager.stop();
        let _ = self.conn.flush();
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

    fn parse_solid_color(argb: u32) -> [u8; 4] {
        [
            ((argb >> 16) & 0xFF) as u8,
            ((argb >> 8) & 0xFF) as u8,
            (argb & 0xFF) as u8,
            ((argb >> 24) & 0xFF) as u8,
        ]
    }

    fn create_solid_buffer(
        &self,
        rgba: [u8; 4],
    ) -> (
        Option<wayland_client::protocol::wl_buffer::WlBuffer>,
        Option<RawPool>,
    ) {
        let [r, g, b, a] = rgba;
        if let Some(mgr) = &self.single_pixel_buffer_manager {
            let pre =
                |c: u8| -> u32 { ((c as u64) * (a as u64) * 0xFFFF_FFFF / (255 * 255)) as u32 };
            let alpha = ((a as u64) * 0xFFFF_FFFF / 255) as u32;
            let buf = mgr.create_u32_rgba_buffer(pre(r), pre(g), pre(b), alpha, &self.qh, ());
            return (Some(buf), None);
        }
        let Ok(mut pool) = RawPool::new(4, &self.shm) else {
            return (None, None);
        };
        let pre8 = |c: u8| -> u8 { ((c as u16 * a as u16 + 127) / 255) as u8 };
        let data = pool.mmap();
        data[0] = pre8(b);
        data[1] = pre8(g);
        data[2] = pre8(r);
        data[3] = a;
        let buffer = pool.create_buffer(
            0,
            1,
            1,
            4,
            wayland_client::protocol::wl_shm::Format::Argb8888,
            (),
            &self.qh,
        );
        (Some(buffer), Some(pool))
    }

    fn commit_solid_layer_buffer(state: &SolidLayerSurfaceState) {
        if !state.configured || state.width == 0 || state.height == 0 {
            return;
        }
        let wl_surface = state.layer_surface.wl_surface();
        if let Some(vp) = &state.viewport {
            vp.set_destination(state.width as i32, state.height as i32);
        }
        if let Some(buf) = &state.buffer {
            wl_surface.attach(Some(buf), 0, 0);
            wl_surface.damage_buffer(0, 0, state.width as i32, state.height as i32);
        }
        wl_surface.commit();
    }

    fn handle_create_solid_layer_surface(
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
            .unwrap_or("arcane-solid-layer");
        let layer_idx = args
            .get_map_value("layer")
            .and_then(|v| v.as_i64())
            .unwrap_or(2);
        let exclusive_zone = args
            .get_map_value("exclusiveZone")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as i32;
        let color_argb = args
            .get_map_value("color")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u32;
        let color = Self::parse_solid_color(color_argb);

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

        let output_id = args.get_map_value("output").and_then(|v| v.as_i64());
        let target_output = output_id.and_then(|id| {
            self.output_state
                .outputs()
                .find(|o| self.output_state.info(o).map(|i| i.id as i64) == Some(id))
        });

        let wl_surface = self.compositor_state.create_surface(&self.qh);
        if let Ok(empty_region) = Region::new(&self.compositor_state) {
            wl_surface.set_input_region(Some(empty_region.wl_region()));
        }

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
        layer_surface.set_keyboard_interactivity(KeyboardInteractivity::None);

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

        let viewport = self.viewporter.as_ref().map(|vp| {
            let v = vp.get_viewport(layer_surface.wl_surface(), &self.qh, ());
            if width > 0 && height > 0 {
                v.set_destination(width as i32, height as i32);
            }
            v
        });

        let (buffer, shm_pool) = self.create_solid_buffer(color);
        layer_surface.commit();
        let _ = self.conn.flush();

        let view_id = self.surfaces.next_view_id();
        self.solid_layers.insert(
            view_id,
            SolidLayerSurfaceState {
                layer_surface,
                configured: false,
                width,
                height,
                anchor: anchor_edges,
                color,
                viewport,
                buffer,
                shm_pool,
            },
        );

        if let Some(engine) = &self.engine {
            let reply = StandardMethodCodec::encode_success_envelope(&Value::Int(view_id));
            engine.send_platform_message_response(response_handle, &reply);
        }
    }

    fn handle_update_solid_layer_surface(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let view_id = args
            .get_map_value("viewId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        let config = args.get_map_value("config");

        if let Some(cfg) = config {
            let new_buffer = cfg
                .get_map_value("color")
                .and_then(|v| v.as_i64())
                .map(|c| Self::parse_solid_color(c as u32))
                .and_then(|next_color| {
                    let existing = self.solid_layers.get(&view_id)?;
                    if existing.color == next_color {
                        None
                    } else {
                        Some((next_color, self.create_solid_buffer(next_color)))
                    }
                });

            if let Some(state) = self.solid_layers.get_mut(&view_id) {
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

                if let Some((next_color, (buf, pool))) = new_buffer {
                    if let Some(old_buf) = state.buffer.take() {
                        old_buf.destroy();
                    }
                    state.color = next_color;
                    state.buffer = buf;
                    state.shm_pool = pool;
                }

                Self::commit_solid_layer_buffer(state);
                let _ = self.conn.flush();
            }
        }

        if let Some(engine) = &self.engine {
            let reply = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &reply);
        }
    }

    fn handle_destroy_surface(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let view_id = args.as_i64().unwrap_or(0);
        if self.solid_layers.remove(&view_id).is_some() {
            let _ = self.conn.flush();
        } else if self.surfaces.remove(view_id).is_some() {
            if let Some(engine) = &self.engine {
                engine.remove_view(view_id);
            }
            self.render_backend.destroy_surface(view_id);
            self.cleanup_keyboard_shortcuts_inhibitors(view_id);
            self.flush_vsync();
            if let Some(engine) = &self.engine {
                engine.notify_low_memory_warning();
            }
            crate::memory::trim_allocator();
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

                        if x.is_finite()
                            && y.is_finite()
                            && w.is_finite()
                            && h.is_finite()
                            && w > 0.0
                            && h > 0.0
                        {
                            let rx = x.floor() as i32;
                            let ry = y.floor() as i32;
                            let rw = ((x + w).ceil() as i32 - rx).max(0);
                            let rh = ((y + h).ceil() as i32 - ry).max(0);
                            if rw > 0 && rh > 0 {
                                region.add(rx, ry, rw, rh);
                            }
                        }
                    }

                    wl_surf.set_input_region(Some(region.wl_region()));
                }
            } else {
                wl_surf.set_input_region(None);
            }
            wl_surf.commit();
            let _ = self.conn.flush();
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
                    }
                } else {
                    effect.set_blur_region(None);
                }
            }
        }

        if let Some(engine) = &self.engine {
            let reply = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &reply);
        }
    }

    fn handle_background_effect_get(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let view_id = args
            .get_map_value("viewId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        let Some(surface) = self.surfaces.get(view_id) else {
            if let Some(engine) = &self.engine {
                let err = StandardMethodCodec::encode_error_envelope(
                    "NOT_FOUND",
                    "Surface not found",
                    &Value::Null,
                );
                engine.send_platform_message_response(response_handle, &err);
            }
            return;
        };
        let wl_surface = surface.wl_surface().clone();
        let effect = match self
            .background_effect_state
            .get_background_effect(&wl_surface, &self.qh)
        {
            Ok(effect) => effect,
            Err(error) => {
                if let Some(engine) = &self.engine {
                    let err = StandardMethodCodec::encode_error_envelope(
                        "UNSUPPORTED",
                        &format!("Background effect unavailable: {error:?}"),
                        &Value::Null,
                    );
                    engine.send_platform_message_response(response_handle, &err);
                }
                return;
            }
        };
        let effect_id = self.next_background_effect_id;
        self.next_background_effect_id += 1;
        self.background_effects
            .insert(effect_id, SurfaceBackgroundEffect { effect, view_id });
        let _ = self.conn.flush();
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let success =
                StandardMethodCodec::encode_success_envelope(&Value::Int(effect_id as i64));
            engine.send_platform_message_response(response_handle, &success);
        }
    }

    fn handle_background_effect_set_blur_region(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let effect_id = args
            .get_map_value("effectId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        let Some(entry) = self.background_effects.get(&effect_id) else {
            if let Some(engine) = &self.engine {
                let err = StandardMethodCodec::encode_error_envelope(
                    "NOT_FOUND",
                    "Background effect not found",
                    &Value::Null,
                );
                engine.send_platform_message_response(response_handle, &err);
            }
            return;
        };
        let effect = entry.effect.clone();
        let view_id = entry.view_id;
        let scale = self
            .surfaces
            .get(view_id)
            .map(|surface| surface.scale())
            .unwrap_or(1.0);
        match args.get_map_value("regions") {
            Some(Value::List(list)) => {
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
                        region.add(
                            (x * scale).round() as i32,
                            (y * scale).round() as i32,
                            (w * scale).round() as i32,
                            (h * scale).round() as i32,
                        );
                    }
                    effect.set_blur_region(Some(region.wl_region()));
                }
            }
            _ => {
                effect.set_blur_region(None);
            }
        }
        let _ = self.conn.flush();
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let success = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &success);
        }
    }

    fn handle_background_effect_destroy(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let effect_id = args
            .get_map_value("effectId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        if let Some(entry) = self.background_effects.remove(&effect_id) {
            entry.effect.destroy();
            let _ = self.conn.flush();
        }
        if let Some(engine) = &self.engine
            && !response_handle.is_null()
        {
            let success = StandardMethodCodec::encode_success_envelope(&Value::Null);
            engine.send_platform_message_response(response_handle, &success);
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

    fn handle_window_set_parent(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let view_id = args
            .get_map_value("viewId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        let parent_view_id = args.get_map_value("parentViewId").and_then(|v| v.as_i64());
        let parent = parent_view_id.and_then(|id| match self.surfaces.get(id) {
            Some(ManagedSurface::Window(state)) => Some(state.window.clone()),
            _ => None,
        });
        if let Some(ManagedSurface::Window(state)) = self.surfaces.get(view_id) {
            state.window.set_parent(parent.as_ref());
            state.window.commit();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    fn handle_window_show_window_menu(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let view_id = args
            .get_map_value("viewId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        let serial = args
            .get_map_value("serial")
            .and_then(|v| v.as_i64())
            .filter(|&s| s > 0)
            .map(|s| s as u32)
            .or(self.last_pointer_button_serial);
        let x = args
            .get_map_value("x")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as i32;
        let y = args
            .get_map_value("y")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as i32;
        if let (Some(seat), Some(serial), Some(ManagedSurface::Window(state))) =
            (self.seat.as_ref(), serial, self.surfaces.get(view_id))
        {
            state.window.show_window_menu(seat, serial, (x, y));
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    fn handle_window_move(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let view_id = args
            .get_map_value("viewId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        let serial = args
            .get_map_value("serial")
            .and_then(|v| v.as_i64())
            .filter(|&s| s > 0)
            .map(|s| s as u32)
            .or(self.last_pointer_button_serial);
        if let (Some(seat), Some(serial), Some(ManagedSurface::Window(state))) =
            (self.seat.as_ref(), serial, self.surfaces.get(view_id))
        {
            state.window.move_(seat, serial);
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    fn handle_window_resize(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let view_id = args
            .get_map_value("viewId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        let serial = args
            .get_map_value("serial")
            .and_then(|v| v.as_i64())
            .filter(|&s| s > 0)
            .map(|s| s as u32)
            .or(self.last_pointer_button_serial);
        let edge = match args
            .get_map_value("edge")
            .and_then(|v| v.as_i64())
            .unwrap_or(0)
        {
            1 => ResizeEdge::Top,
            2 => ResizeEdge::Bottom,
            3 => ResizeEdge::Left,
            4 => ResizeEdge::TopLeft,
            5 => ResizeEdge::BottomLeft,
            6 => ResizeEdge::Right,
            7 => ResizeEdge::TopRight,
            8 => ResizeEdge::BottomRight,
            _ => ResizeEdge::None,
        };
        if let (Some(seat), Some(serial), Some(ManagedSurface::Window(state))) =
            (self.seat.as_ref(), serial, self.surfaces.get(view_id))
        {
            state.window.resize(seat, serial, edge);
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    fn handle_window_set_maximized(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let view_id = args
            .get_map_value("viewId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        if let Some(ManagedSurface::Window(state)) = self.surfaces.get(view_id) {
            state.window.set_maximized();
            state.window.commit();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    fn handle_window_unset_maximized(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let view_id = args
            .get_map_value("viewId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        if let Some(ManagedSurface::Window(state)) = self.surfaces.get(view_id) {
            state.window.unset_maximized();
            state.window.commit();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    fn handle_window_set_minimized(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let view_id = args
            .get_map_value("viewId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        if let Some(ManagedSurface::Window(state)) = self.surfaces.get(view_id) {
            state.window.set_minimized();
            state.window.commit();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    fn handle_window_set_fullscreen(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let view_id = args
            .get_map_value("viewId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        let output_id = args.get_map_value("outputId").and_then(|v| v.as_i64());
        let output = output_id.and_then(|id| self.output_proxy(id));
        if let Some(ManagedSurface::Window(state)) = self.surfaces.get(view_id) {
            state.window.set_fullscreen(output.as_ref());
            state.window.commit();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    fn handle_window_unset_fullscreen(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let view_id = args
            .get_map_value("viewId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        if let Some(ManagedSurface::Window(state)) = self.surfaces.get(view_id) {
            state.window.unset_fullscreen();
            state.window.commit();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    fn handle_window_set_geometry(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let view_id = args
            .get_map_value("viewId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        let x = args
            .get_map_value("x")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as i32;
        let y = args
            .get_map_value("y")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as i32;
        let width = args
            .get_map_value("width")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as i32;
        let height = args
            .get_map_value("height")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as i32;
        if let Some(ManagedSurface::Window(state)) = self.surfaces.get(view_id) {
            state
                .window
                .xdg_surface()
                .set_window_geometry(x, y, width, height);
            state.window.commit();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    fn handle_window_request_decoration_mode(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let view_id = args
            .get_map_value("viewId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        let mode = match args
            .get_map_value("mode")
            .and_then(|v| v.as_str())
            .unwrap_or("none")
        {
            "client" => Some(DecorationMode::Client),
            "server" => Some(DecorationMode::Server),
            _ => None,
        };
        if let Some(ManagedSurface::Window(state)) = self.surfaces.get(view_id) {
            state.window.request_decoration_mode(mode);
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    fn handle_layer_set_layer(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let view_id = args
            .get_map_value("viewId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        let layer = match args
            .get_map_value("layer")
            .and_then(|v| v.as_i64())
            .unwrap_or(2)
        {
            0 => Layer::Background,
            1 => Layer::Bottom,
            3 => Layer::Overlay,
            _ => Layer::Top,
        };
        if let Some(ManagedSurface::Layer(state)) = self.surfaces.get(view_id) {
            state.layer_surface.set_layer(layer);
            state.layer_surface.commit();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    fn handle_layer_set_exclusive_zone(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let view_id = args
            .get_map_value("viewId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        let zone = args
            .get_map_value("exclusiveZone")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as i32;
        if let Some(ManagedSurface::Layer(state)) = self.surfaces.get(view_id) {
            state.layer_surface.set_exclusive_zone(zone);
            state.layer_surface.commit();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    fn handle_layer_set_anchor(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let view_id = args
            .get_map_value("viewId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        if let Some(ManagedSurface::Layer(state)) = self.surfaces.get_mut(view_id) {
            if let Some(anchor) = args.get_map_value("anchor") {
                state.anchor = WlEdges {
                    top: anchor
                        .get_map_value("top")
                        .and_then(|v| v.as_bool())
                        .unwrap_or(false),
                    bottom: anchor
                        .get_map_value("bottom")
                        .and_then(|v| v.as_bool())
                        .unwrap_or(false),
                    left: anchor
                        .get_map_value("left")
                        .and_then(|v| v.as_bool())
                        .unwrap_or(false),
                    right: anchor
                        .get_map_value("right")
                        .and_then(|v| v.as_bool())
                        .unwrap_or(false),
                };
            }
            state
                .layer_surface
                .set_anchor(state.anchor.to_sctk_anchor());
            state.layer_surface.commit();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    fn handle_layer_set_margin(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let view_id = args
            .get_map_value("viewId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        let top = args
            .get_map_value("top")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as i32;
        let right = args
            .get_map_value("right")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as i32;
        let bottom = args
            .get_map_value("bottom")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as i32;
        let left = args
            .get_map_value("left")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as i32;
        if let Some(ManagedSurface::Layer(state)) = self.surfaces.get(view_id) {
            state.layer_surface.set_margin(top, right, bottom, left);
            state.layer_surface.commit();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    fn handle_layer_set_keyboard_interactivity(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let view_id = args
            .get_map_value("viewId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        let interactivity = match args
            .get_map_value("keyboardInteractivity")
            .and_then(|v| v.as_i64())
            .unwrap_or(0)
        {
            1 => KeyboardInteractivity::Exclusive,
            2 => KeyboardInteractivity::OnDemand,
            _ => KeyboardInteractivity::None,
        };
        if let Some(ManagedSurface::Layer(state)) = self.surfaces.get(view_id) {
            state
                .layer_surface
                .set_keyboard_interactivity(interactivity);
            state.layer_surface.commit();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    fn handle_layer_set_size(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let view_id = args
            .get_map_value("viewId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        let width = args
            .get_map_value("width")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u32;
        let height = args
            .get_map_value("height")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u32;
        if let Some(ManagedSurface::Layer(state)) = self.surfaces.get_mut(view_id) {
            state.width = width;
            state.height = height;
            state.layer_surface.set_size(width, height);
            if let Some(viewport) = &state.viewport
                && width > 0
                && height > 0
            {
                viewport.set_destination(width as i32, height as i32);
            }
            state.layer_surface.commit();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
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

    fn handle_popup_grab(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let view_id = args
            .get_map_value("viewId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        let serial = args
            .get_map_value("serial")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u32;
        if let (Some(seat), Some(ManagedSurface::Popup(state))) =
            (self.seat.as_ref(), self.surfaces.get(view_id))
        {
            state.popup.xdg_popup().grab(seat, serial);
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    fn handle_popup_reposition(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let view_id = args
            .get_map_value("viewId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        let token = args
            .get_map_value("token")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u32;
        let Some(xdg_shell) = &self.xdg_shell else {
            self.respond_error(response_handle, "UNSUPPORTED", "xdg_shell is not supported");
            return;
        };
        let positioner = match XdgPositioner::new(xdg_shell) {
            Ok(positioner) => positioner,
            Err(error) => {
                self.respond_error(
                    response_handle,
                    "POSITIONER_ERROR",
                    &format!("Failed to create positioner: {error:?}"),
                );
                return;
            }
        };

        let width = args
            .get_map_value("width")
            .and_then(|v| v.as_i64())
            .unwrap_or(1)
            .max(1) as i32;
        let height = args
            .get_map_value("height")
            .and_then(|v| v.as_i64())
            .unwrap_or(1)
            .max(1) as i32;
        positioner.set_size(width, height);

        let anchor_x = args
            .get_map_value("anchorX")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as i32;
        let anchor_y = args
            .get_map_value("anchorY")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as i32;
        let anchor_width = args
            .get_map_value("anchorWidth")
            .and_then(|v| v.as_i64())
            .unwrap_or(1)
            .max(1) as i32;
        let anchor_height = args
            .get_map_value("anchorHeight")
            .and_then(|v| v.as_i64())
            .unwrap_or(1)
            .max(1) as i32;
        positioner.set_anchor_rect(anchor_x, anchor_y, anchor_width, anchor_height);

        let anchor = match args
            .get_map_value("anchor")
            .and_then(|v| v.as_i64())
            .unwrap_or(6)
        {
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

        let gravity = match args
            .get_map_value("gravity")
            .and_then(|v| v.as_i64())
            .unwrap_or(2)
        {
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

        let offset_x = args
            .get_map_value("offsetX")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as i32;
        let offset_y = args
            .get_map_value("offsetY")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as i32;
        positioner.set_offset(offset_x, offset_y);

        let constraint_adjustment = args
            .get_map_value("constraintAdjustment")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u32;
        positioner.set_constraint_adjustment(
            xdg_positioner::ConstraintAdjustment::from_bits_truncate(constraint_adjustment),
        );

        if args
            .get_map_value("reactive")
            .and_then(|v| v.as_bool())
            .unwrap_or(false)
        {
            positioner.set_reactive();
        }

        if let (Some(parent_width), Some(parent_height)) = (
            args.get_map_value("parentWidth")
                .and_then(|v| v.as_i64())
                .map(|v| v as i32),
            args.get_map_value("parentHeight")
                .and_then(|v| v.as_i64())
                .map(|v| v as i32),
        ) {
            positioner.set_parent_size(parent_width, parent_height);
        }

        if let Some(parent_configure) = args
            .get_map_value("parentConfigure")
            .and_then(|v| v.as_i64())
            .map(|v| v as u32)
        {
            positioner.set_parent_configure(parent_configure);
        }

        if let Some(ManagedSurface::Popup(state)) = self.surfaces.get(view_id) {
            state.popup.reposition(&positioner, token);
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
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
                let _ = self.conn.flush();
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
            let displays: Vec<FlutterEngineDisplay> = self
                .output_state
                .outputs()
                .filter_map(|output| self.output_state.info(&output))
                .map(|info| {
                    let current_mode = info.modes.iter().find(|m| m.current);
                    let refresh_rate = current_mode
                        .filter(|m| m.refresh_rate > 0)
                        .map(|m| (m.refresh_rate as f64) / 1000.0)
                        .unwrap_or(60.0);
                    let (width, height) = current_mode
                        .map(|m| {
                            (
                                m.dimensions.0.max(0) as usize,
                                m.dimensions.1.max(0) as usize,
                            )
                        })
                        .unwrap_or((0, 0));
                    FlutterEngineDisplay {
                        struct_size: std::mem::size_of::<FlutterEngineDisplay>(),
                        display_id: info.id as u64,
                        single_display: false,
                        refresh_rate,
                        width,
                        height,
                        device_pixel_ratio: info.scale_factor.max(1) as f64,
                    }
                })
                .collect();
            engine.notify_displays(&displays);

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
        surface: &wl_surface::WlSurface,
        new_transform: wayland_client::protocol::wl_output::Transform,
    ) {
        if let Some((view_id, _)) = self.surfaces.find_by_wl_surface(surface) {
            self.emit(
                "surface.transform",
                Value::Map(vec![
                    (Value::String("viewId".into()), Value::Int(view_id)),
                    (
                        Value::String("transform".into()),
                        Value::Int(transform_value(new_transform)),
                    ),
                    (
                        Value::String("transformName".into()),
                        Value::String(transform_name(new_transform).to_string()),
                    ),
                ]),
            );
        }
    }

    fn frame(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        surface: &wl_surface::WlSurface,
        _time: u32,
    ) {
        crate::logging::trace(
            "Compositor frame callback fired",
            Some("wayland"),
            Some(&format!("time: {}", _time)),
        );
        self.pending_frame_surfaces.remove(&surface.id());
        self.flush_vsync();
    }

    fn surface_enter(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        surface: &wl_surface::WlSurface,
        output: &wl_output::WlOutput,
    ) {
        if let Some((view_id, _)) = self.surfaces.find_by_wl_surface(surface)
            && let Some(info) = self.output_state.info(output)
        {
            self.emit(
                "surface.enter",
                Value::Map(vec![
                    (Value::String("viewId".into()), Value::Int(view_id)),
                    (Value::String("outputId".into()), Value::Int(info.id as i64)),
                ]),
            );
        }
    }

    fn surface_leave(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        surface: &wl_surface::WlSurface,
        output: &wl_output::WlOutput,
    ) {
        if let Some((view_id, _)) = self.surfaces.find_by_wl_surface(surface)
            && let Some(info) = self.output_state.info(output)
        {
            self.emit(
                "surface.leave",
                Value::Map(vec![
                    (Value::String("viewId".into()), Value::Int(view_id)),
                    (Value::String("outputId".into()), Value::Int(info.id as i64)),
                ]),
            );
        }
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
        output: wl_output::WlOutput,
    ) {
        if let Some(info) = self.output_state.info(&output) {
            self.emit("outputAdded", output_info_value(&info));
        }
        self.notify_outputs_changed();
    }

    fn update_output(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        output: wl_output::WlOutput,
    ) {
        if let Some(info) = self.output_state.info(&output) {
            self.emit("outputUpdated", output_info_value(&info));
        }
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
            self.emit(
                "outputRemoved",
                Value::Map(vec![(Value::String("id".into()), Value::Int(output_id))]),
            );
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
                ManagedSurface::Lock(state) => {
                    if state.target_output == output {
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
                self.cleanup_keyboard_shortcuts_inhibitors(view_id);
                self.flush_vsync();
            }
        }

        self.notify_outputs_changed();
    }
}

impl WaylandState {
    fn ensure_seat_devices(&mut self, qh: &QueueHandle<Self>, seat: &wl_seat::WlSeat) {
        self.seat = Some(seat.clone());
        if self.data_device.is_none()
            && let Some(manager) = &self.data_device_manager
        {
            let id = self.next_data_object_id;
            self.next_data_object_id += 1;
            self.data_device = Some(manager.get_data_device(seat, qh, DataDeviceData { id }));
        }
        if self.data_control_device.is_none()
            && let Some(dcm) = &self.data_control_manager
        {
            self.data_control_device = Some(dcm.get_data_device(seat, qh, ()));
        }
        self.ensure_primary_selection_device(qh);
        self.ensure_ext_data_control_device(qh);
    }
}

impl SeatHandler for WaylandState {
    fn seat_state(&mut self) -> &mut SeatState {
        &mut self.seat_state
    }

    fn new_seat(&mut self, _conn: &Connection, qh: &QueueHandle<Self>, seat: wl_seat::WlSeat) {
        self.ensure_seat_devices(qh, &seat);
        self.create_text_input_v3(qh, &seat);
        self.emit_seat_info(&seat);
    }

    fn new_capability(
        &mut self,
        _conn: &Connection,
        qh: &QueueHandle<Self>,
        seat: wl_seat::WlSeat,
        capability: Capability,
    ) {
        self.ensure_seat_devices(qh, &seat);
        if capability == Capability::Pointer && self.pointer.is_none() {
            let pointer = self
                .seat_state
                .get_pointer(qh, &seat)
                .expect("Failed to create pointer");
            if let Some(csm) = &self.cursor_shape_manager {
                let device = csm.get_pointer(&pointer, qh, ());
                let device_id = self.next_cursor_shape_device_id;
                self.next_cursor_shape_device_id += 1;
                self.cursor_shape_devices.insert(device_id, device.clone());
                self.cursor_shape_device = Some(device);
            }
            self.pointer = Some(pointer);
        }
        if capability == Capability::Keyboard
            && let Some(stale) = self.keyboard.take()
        {
            stale.release();
        }
        if capability == Capability::Keyboard {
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
        self.emit_seat_info(&seat);
    }

    fn remove_capability(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        seat: wl_seat::WlSeat,
        capability: Capability,
    ) {
        if capability == Capability::Pointer {
            if let Some(dev) = self.cursor_shape_device.take() {
                dev.destroy();
            }
            self.cursor_shape_devices.clear();
            self.pointer = None;
        }
        if capability == Capability::Keyboard
            && let Some(keyboard) = self.keyboard.take()
        {
            keyboard.release();
        }
        self.emit_seat_info(&seat);
    }

    fn remove_seat(&mut self, _conn: &Connection, _qh: &QueueHandle<Self>, seat: wl_seat::WlSeat) {
        if self.seat.as_ref() == Some(&seat) {
            self.seat = None;
            if let Some(keyboard) = self.keyboard.take() {
                keyboard.release();
            }
            if let Some(pointer) = self.pointer.take() {
                pointer.release();
            }
            if let Some(text_input) = self.text_input_v3.text_input.take() {
                text_input.destroy();
            }
            self.text_input_v3.enabled = false;
            self.text_input_v3.wants_enabled = false;
            self.text_input_v3.entered_surface = None;
            self.text_input_v3.entered_view_id = None;
            self.text_input_v3.preedit = None;
            self.text_input.preedit = None;
        }
        self.emit("seat.removed", Value::Null);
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
        serial: u32,
        raw: &[u32],
        keysyms: &[smithay_client_toolkit::seat::keyboard::Keysym],
    ) {
        if let Some((view_id, _)) = self.surfaces.find_by_wl_surface(surface) {
            self.input_state.keyboard_focused_view_id = Some(view_id);
            crate::logging::trace(
                "Keyboard focus enter",
                Some("input"),
                Some(&format!("view_id: {}", view_id)),
            );
            self.emit(
                "keyboard.enter",
                Value::Map(vec![
                    (Value::String("viewId".into()), Value::Int(view_id)),
                    (Value::String("serial".into()), Value::Int(serial as i64)),
                    (
                        Value::String("rawKeys".into()),
                        Value::List(raw.iter().map(|&k| Value::Int(k as i64)).collect()),
                    ),
                    (
                        Value::String("keysyms".into()),
                        Value::List(keysyms.iter().map(|k| Value::Int(k.raw() as i64)).collect()),
                    ),
                ]),
            );
            self.emit(
                "keyboardFocusChanged",
                Value::Map(vec![
                    (Value::String("viewId".into()), Value::Int(view_id)),
                    (Value::String("serial".into()), Value::Int(serial as i64)),
                ]),
            );
        }
    }

    fn leave(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        _keyboard: &wl_keyboard::WlKeyboard,
        surface: &wl_surface::WlSurface,
        serial: u32,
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
            self.emit(
                "keyboard.leave",
                Value::Map(vec![
                    (Value::String("viewId".into()), Value::Int(view_id)),
                    (Value::String("serial".into()), Value::Int(serial as i64)),
                ]),
            );
            self.emit(
                "keyboardFocusChanged",
                Value::Map(vec![
                    (Value::String("viewId".into()), Value::Null),
                    (Value::String("serial".into()), Value::Int(serial as i64)),
                ]),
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
        self.emit(
            "keyboard.key",
            Value::Map(vec![
                (Value::String("serial".into()), Value::Int(serial as i64)),
                (Value::String("time".into()), Value::Int(event.time as i64)),
                (
                    Value::String("key".into()),
                    Value::Int(event.raw_code as i64),
                ),
                (
                    Value::String("keysym".into()),
                    Value::Int(event.keysym.raw() as i64),
                ),
                (
                    Value::String("state".into()),
                    Value::String("pressed".into()),
                ),
                (
                    Value::String("utf8".into()),
                    event
                        .utf8
                        .as_ref()
                        .map(|s| Value::String(s.clone()))
                        .unwrap_or(Value::Null),
                ),
            ]),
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
        serial: u32,
        event: KeyEvent,
    ) {
        self.emit(
            "keyboard.key",
            Value::Map(vec![
                (Value::String("serial".into()), Value::Int(serial as i64)),
                (Value::String("time".into()), Value::Int(event.time as i64)),
                (
                    Value::String("key".into()),
                    Value::Int(event.raw_code as i64),
                ),
                (
                    Value::String("keysym".into()),
                    Value::Int(event.keysym.raw() as i64),
                ),
                (
                    Value::String("state".into()),
                    Value::String("repeated".into()),
                ),
                (
                    Value::String("utf8".into()),
                    event
                        .utf8
                        .as_ref()
                        .map(|s| Value::String(s.clone()))
                        .unwrap_or(Value::Null),
                ),
            ]),
        );
        self.on_key_repeat(event);
    }

    fn release_key(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        _keyboard: &wl_keyboard::WlKeyboard,
        serial: u32,
        event: KeyEvent,
    ) {
        self.emit(
            "keyboard.key",
            Value::Map(vec![
                (Value::String("serial".into()), Value::Int(serial as i64)),
                (Value::String("time".into()), Value::Int(event.time as i64)),
                (
                    Value::String("key".into()),
                    Value::Int(event.raw_code as i64),
                ),
                (
                    Value::String("keysym".into()),
                    Value::Int(event.keysym.raw() as i64),
                ),
                (
                    Value::String("state".into()),
                    Value::String("released".into()),
                ),
                (Value::String("utf8".into()), Value::Null),
            ]),
        );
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
        serial: u32,
        modifiers: Modifiers,
        raw_modifiers: RawModifiers,
        layout: u32,
    ) {
        self.current_modifiers = modifiers;
        self.current_raw_modifiers = raw_modifiers;
        self.current_keyboard_layout = layout;
        self.emit(
            "keyboard.modifiers",
            Value::Map(vec![
                (Value::String("serial".into()), Value::Int(serial as i64)),
                (
                    Value::String("depressed".into()),
                    Value::Int(raw_modifiers.depressed as i64),
                ),
                (
                    Value::String("latched".into()),
                    Value::Int(raw_modifiers.latched as i64),
                ),
                (
                    Value::String("locked".into()),
                    Value::Int(raw_modifiers.locked as i64),
                ),
                (Value::String("group".into()), Value::Int(layout as i64)),
                (Value::String("ctrl".into()), Value::Bool(modifiers.ctrl)),
                (Value::String("alt".into()), Value::Bool(modifiers.alt)),
                (Value::String("shift".into()), Value::Bool(modifiers.shift)),
                (
                    Value::String("capsLock".into()),
                    Value::Bool(modifiers.caps_lock),
                ),
                (Value::String("logo".into()), Value::Bool(modifiers.logo)),
                (
                    Value::String("numLock".into()),
                    Value::Bool(modifiers.num_lock),
                ),
            ]),
        );
    }

    fn update_repeat_info(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        _keyboard: &wl_keyboard::WlKeyboard,
        info: RepeatInfo,
    ) {
        let (rate, delay) = match info {
            RepeatInfo::Repeat { rate, delay } => (rate.get(), delay),
            RepeatInfo::Disable => (0, 0),
        };
        self.keyboard_repeat_rate = rate;
        self.keyboard_repeat_delay = delay;
        self.emit(
            "keyboard.repeatInfo",
            Value::Map(vec![
                (Value::String("rate".into()), Value::Int(rate as i64)),
                (Value::String("delay".into()), Value::Int(delay as i64)),
            ]),
        );
    }

    fn update_keymap(
        &mut self,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
        _keyboard: &wl_keyboard::WlKeyboard,
        keymap: smithay_client_toolkit::seat::keyboard::Keymap<'_>,
    ) {
        let text = keymap.as_string();
        self.emit(
            "keyboard.keymap",
            Value::Map(vec![
                (
                    Value::String("format".into()),
                    Value::String("xkb-v1".into()),
                ),
                (Value::String("size".into()), Value::Int(text.len() as i64)),
                (Value::String("keymap".into()), Value::String(text)),
            ]),
        );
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
            if let Some(solid) = self
                .solid_layers
                .values_mut()
                .find(|s| s.layer_surface.wl_surface() == layer.wl_surface())
            {
                if configure.new_size.0 > 0 {
                    solid.width = configure.new_size.0;
                }
                if configure.new_size.1 > 0 {
                    solid.height = configure.new_size.1;
                }
                solid.configured = true;
                Self::commit_solid_layer_buffer(solid);
                let _ = self.conn.flush();
                return;
            }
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

        self.emit(
            "layer.configure",
            Value::Map(vec![
                (Value::String("viewId".into()), Value::Int(view_id)),
                (Value::String("serial".into()), Value::Int(_serial as i64)),
                (
                    Value::String("newWidth".into()),
                    Value::Int(configure.new_size.0 as i64),
                ),
                (
                    Value::String("newHeight".into()),
                    Value::Int(configure.new_size.1 as i64),
                ),
                (
                    Value::String("width".into()),
                    Value::Int(
                        self.surfaces
                            .get(view_id)
                            .map(|surface| match surface {
                                ManagedSurface::Layer(state) => state.width as i64,
                                _ => 0,
                            })
                            .unwrap_or(0),
                    ),
                ),
                (
                    Value::String("height".into()),
                    Value::Int(
                        self.surfaces
                            .get(view_id)
                            .map(|surface| match surface {
                                ManagedSurface::Layer(state) => state.height as i64,
                                _ => 0,
                            })
                            .unwrap_or(0),
                    ),
                ),
            ]),
        );

        let Some(ManagedSurface::Layer(state)) = self.surfaces.get(view_id) else {
            return;
        };
        let (w, h, scale) = (state.width, state.height, state.scale);
        let wl_surf = state.layer_surface.wl_surface().clone();
        self.sync_configured_surface(view_id, &wl_surf, w, h, scale, is_initial, "layer");
    }

    fn closed(&mut self, _conn: &Connection, _qh: &QueueHandle<Self>, layer: &LayerSurface) {
        if let Some(solid_id) = self
            .solid_layers
            .iter()
            .find(|(_, s)| s.layer_surface.wl_surface() == layer.wl_surface())
            .map(|(&id, _)| id)
        {
            self.solid_layers.remove(&solid_id);
            return;
        }
        if let Some((view_id, _)) = self.surfaces.find_by_wl_surface(layer.wl_surface()) {
            self.emit(
                "layer.closed",
                Value::Map(vec![(Value::String("viewId".into()), Value::Int(view_id))]),
            );
            crate::logging::debug(
                "Layer surface closed",
                Some("surface"),
                Some(&format!("view_id: {}", view_id)),
            );
            if let Some(engine) = &self.engine {
                engine.remove_view(view_id);
            }
            self.render_backend.destroy_surface(view_id);
            self.cleanup_keyboard_shortcuts_inhibitors(view_id);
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

        self.emit(
            "window.configure",
            Value::Map(vec![
                (Value::String("viewId".into()), Value::Int(view_id)),
                (Value::String("serial".into()), Value::Int(_serial as i64)),
                (
                    Value::String("newWidth".into()),
                    configure
                        .new_size
                        .0
                        .map(|value| Value::Int(value.get() as i64))
                        .unwrap_or(Value::Null),
                ),
                (
                    Value::String("newHeight".into()),
                    configure
                        .new_size
                        .1
                        .map(|value| Value::Int(value.get() as i64))
                        .unwrap_or(Value::Null),
                ),
                (
                    Value::String("suggestedBounds".into()),
                    configure
                        .suggested_bounds
                        .map(|(width, height)| {
                            Value::Map(vec![
                                (Value::String("width".into()), Value::Int(width as i64)),
                                (Value::String("height".into()), Value::Int(height as i64)),
                            ])
                        })
                        .unwrap_or(Value::Null),
                ),
                (
                    Value::String("decorationMode".into()),
                    Value::String(
                        match configure.decoration_mode {
                            smithay_client_toolkit::shell::xdg::window::DecorationMode::Client => {
                                "client"
                            }
                            smithay_client_toolkit::shell::xdg::window::DecorationMode::Server => {
                                "server"
                            }
                        }
                        .to_string(),
                    ),
                ),
                (
                    Value::String("stateBits".into()),
                    Value::Int(configure.state.bits() as i64),
                ),
                (
                    Value::String("capabilitiesBits".into()),
                    Value::Int(configure.capabilities.bits() as i64),
                ),
                (
                    Value::String("maximized".into()),
                    Value::Bool(configure.is_maximized()),
                ),
                (
                    Value::String("fullscreen".into()),
                    Value::Bool(configure.is_fullscreen()),
                ),
                (
                    Value::String("resizing".into()),
                    Value::Bool(configure.is_resizing()),
                ),
                (
                    Value::String("tiled".into()),
                    Value::Bool(configure.is_tiled()),
                ),
                (
                    Value::String("activated".into()),
                    Value::Bool(configure.is_activated()),
                ),
                (
                    Value::String("tiledLeft".into()),
                    Value::Bool(configure.is_tiled_left()),
                ),
                (
                    Value::String("tiledRight".into()),
                    Value::Bool(configure.is_tiled_right()),
                ),
                (
                    Value::String("tiledTop".into()),
                    Value::Bool(configure.is_tiled_top()),
                ),
                (
                    Value::String("tiledBottom".into()),
                    Value::Bool(configure.is_tiled_bottom()),
                ),
            ]),
        );

        let Some(ManagedSurface::Window(state)) = self.surfaces.get(view_id) else {
            return;
        };
        let (w, h, scale) = (state.width, state.height, state.scale);
        let wl_surf = state.window.wl_surface().clone();
        self.sync_configured_surface(view_id, &wl_surf, w, h, scale, is_initial, "window");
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

        self.emit(
            "popup.configure",
            Value::Map(vec![
                (Value::String("viewId".into()), Value::Int(view_id)),
                (
                    Value::String("serial".into()),
                    Value::Int(config.serial as i64),
                ),
                (
                    Value::String("x".into()),
                    Value::Int(config.position.0 as i64),
                ),
                (
                    Value::String("y".into()),
                    Value::Int(config.position.1 as i64),
                ),
                (
                    Value::String("width".into()),
                    Value::Int(config.width as i64),
                ),
                (
                    Value::String("height".into()),
                    Value::Int(config.height as i64),
                ),
                (
                    Value::String("kind".into()),
                    Value::String(match config.kind {
                        smithay_client_toolkit::shell::xdg::popup::ConfigureKind::Initial => {
                            "initial".to_string()
                        }
                        smithay_client_toolkit::shell::xdg::popup::ConfigureKind::Reactive => {
                            "reactive".to_string()
                        }
                        smithay_client_toolkit::shell::xdg::popup::ConfigureKind::Reposition {
                            token,
                        } => format!("reposition:{token}"),
                        _ => "unknown".to_string(),
                    }),
                ),
            ]),
        );

        let Some(ManagedSurface::Popup(state)) = self.surfaces.get(view_id) else {
            return;
        };
        let (w, h, scale) = (state.width, state.height, state.scale);
        let wl_surf = state.popup.wl_surface().clone();
        self.sync_configured_surface(view_id, &wl_surf, w, h, scale, is_initial, "popup");
    }

    fn done(&mut self, _conn: &Connection, _qh: &QueueHandle<Self>, popup: &Popup) {
        if let Some((view_id, _)) = self.surfaces.find_by_wl_surface(popup.wl_surface()) {
            self.emit(
                "popup.done",
                Value::Map(vec![(Value::String("viewId".into()), Value::Int(view_id))]),
            );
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
        let capabilities = self.background_effect_state.capabilities();
        let flags = capabilities.map(|value| value.bits()).unwrap_or(0);
        self.emit(
            "backgroundEffect.capabilities",
            Value::Map(vec![
                (Value::String("flags".into()), Value::Int(flags as i64)),
                (Value::String("blur".into()), Value::Bool(flags & 1 != 0)),
            ]),
        );
    }
}

impl wayland_client::Dispatch<WlDataDevice, DataDeviceData> for WaylandState {
    wayland_client::event_created_child!(WaylandState, WlDataDevice, [
        0 => (WlDataOffer, DataOfferData::default())
    ]);

    fn event(
        state: &mut Self,
        _proxy: &WlDataDevice,
        event: wl_data_device::Event,
        data: &DataDeviceData,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        match event {
            wl_data_device::Event::DataOffer { id } => {
                let offer_id = state.next_data_object_id;
                state.next_data_object_id += 1;
                let mime_types = if let Some(offer_data) = id.data::<DataOfferData>() {
                    *offer_data.id.lock().unwrap() = offer_id;
                    offer_data.mime_types.clone()
                } else {
                    Arc::new(Mutex::new(Vec::new()))
                };
                state.data_offers.insert(
                    offer_id,
                    DataOfferState {
                        offer: id.clone(),
                        mime_types,
                    },
                );
                state.emit(
                    "dataOffer",
                    Value::Map(vec![
                        (Value::String("offerId".into()), Value::Int(offer_id as i64)),
                        (Value::String("deviceId".into()), Value::Int(data.id as i64)),
                    ]),
                );
            }
            wl_data_device::Event::Enter {
                serial,
                surface,
                x,
                y,
                id,
            } => {
                let view_id = state
                    .surfaces
                    .find_by_wl_surface(&surface)
                    .map(|(view_id, _)| view_id);
                let offer_id = id.and_then(|offer| {
                    offer
                        .data::<DataOfferData>()
                        .map(|offer_data| *offer_data.id.lock().unwrap())
                });
                state.emit(
                    "dataDevice.enter",
                    Value::Map(vec![
                        (Value::String("deviceId".into()), Value::Int(data.id as i64)),
                        (Value::String("serial".into()), Value::Int(serial as i64)),
                        (
                            Value::String("viewId".into()),
                            view_id.map(Value::Int).unwrap_or(Value::Null),
                        ),
                        (Value::String("x".into()), Value::Float(x)),
                        (Value::String("y".into()), Value::Float(y)),
                        (
                            Value::String("offerId".into()),
                            offer_id
                                .map(|id| Value::Int(id as i64))
                                .unwrap_or(Value::Null),
                        ),
                    ]),
                );
            }
            wl_data_device::Event::Leave => {
                state.emit(
                    "dataDevice.leave",
                    Value::Map(vec![(
                        Value::String("deviceId".into()),
                        Value::Int(data.id as i64),
                    )]),
                );
            }
            wl_data_device::Event::Motion { time, x, y } => {
                state.emit(
                    "dataDevice.motion",
                    Value::Map(vec![
                        (Value::String("deviceId".into()), Value::Int(data.id as i64)),
                        (Value::String("time".into()), Value::Int(time as i64)),
                        (Value::String("x".into()), Value::Float(x)),
                        (Value::String("y".into()), Value::Float(y)),
                    ]),
                );
            }
            wl_data_device::Event::Drop => {
                state.emit(
                    "dataDevice.drop",
                    Value::Map(vec![(
                        Value::String("deviceId".into()),
                        Value::Int(data.id as i64),
                    )]),
                );
            }
            wl_data_device::Event::Selection { id } => {
                let offer_id = id.and_then(|offer| {
                    offer
                        .data::<DataOfferData>()
                        .map(|offer_data| *offer_data.id.lock().unwrap())
                });
                state.current_selection_offer_id = offer_id;
                if state.data_control_manager.is_none() {
                    let mimes = offer_id
                        .and_then(|id| state.data_offers.get(&id))
                        .map(|offer| offer.mime_types.lock().unwrap().clone())
                        .unwrap_or_default();
                    state.notify_clipboard_changed(&mimes);
                }
                state.emit(
                    "dataDevice.selection",
                    Value::Map(vec![
                        (Value::String("deviceId".into()), Value::Int(data.id as i64)),
                        (
                            Value::String("offerId".into()),
                            offer_id
                                .map(|id| Value::Int(id as i64))
                                .unwrap_or(Value::Null),
                        ),
                    ]),
                );
            }
            _ => {}
        }
    }
}

impl wayland_client::Dispatch<WlDataOffer, DataOfferData> for WaylandState {
    fn event(
        state: &mut Self,
        _proxy: &WlDataOffer,
        event: wl_data_offer::Event,
        data: &DataOfferData,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        let offer_id = *data.id.lock().unwrap();
        match event {
            wl_data_offer::Event::Offer { mime_type } => {
                data.mime_types.lock().unwrap().push(mime_type.clone());
                state.emit(
                    "dataOffer.offer",
                    Value::Map(vec![
                        (Value::String("offerId".into()), Value::Int(offer_id as i64)),
                        (Value::String("mimeType".into()), Value::String(mime_type)),
                    ]),
                );
            }
            wl_data_offer::Event::SourceActions { source_actions } => {
                state.emit(
                    "dataOffer.sourceActions",
                    Value::Map(vec![
                        (Value::String("offerId".into()), Value::Int(offer_id as i64)),
                        (
                            Value::String("actions".into()),
                            Value::Int(dnd_action_bits(source_actions) as i64),
                        ),
                    ]),
                );
            }
            wl_data_offer::Event::Action { dnd_action } => {
                state.emit(
                    "dataOffer.action",
                    Value::Map(vec![
                        (Value::String("offerId".into()), Value::Int(offer_id as i64)),
                        (
                            Value::String("action".into()),
                            Value::Int(dnd_action_bits(dnd_action) as i64),
                        ),
                    ]),
                );
            }
            _ => {}
        }
    }
}

impl wayland_client::Dispatch<WlDataSource, DataSourceData> for WaylandState {
    fn event(
        state: &mut Self,
        source: &WlDataSource,
        event: wl_data_source::Event,
        data: &DataSourceData,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        match event {
            wl_data_source::Event::Target { mime_type } => {
                state.emit(
                    "dataSource.target",
                    Value::Map(vec![
                        (Value::String("sourceId".into()), Value::Int(data.id as i64)),
                        (
                            Value::String("mimeType".into()),
                            mime_type.map(Value::String).unwrap_or(Value::Null),
                        ),
                    ]),
                );
            }
            wl_data_source::Event::Send { mime_type, fd } => {
                write_mime_data(&data.mime_data, &mime_type, fd);
                state.emit(
                    "dataSource.send",
                    Value::Map(vec![
                        (Value::String("sourceId".into()), Value::Int(data.id as i64)),
                        (Value::String("mimeType".into()), Value::String(mime_type)),
                    ]),
                );
            }
            wl_data_source::Event::Cancelled => {
                state.emit(
                    "dataSource.cancelled",
                    Value::Map(vec![(
                        Value::String("sourceId".into()),
                        Value::Int(data.id as i64),
                    )]),
                );
                state.data_sources.remove(&data.id);
            }
            wl_data_source::Event::DndDropPerformed => {
                state.emit(
                    "dataSource.dndDropPerformed",
                    Value::Map(vec![(
                        Value::String("sourceId".into()),
                        Value::Int(data.id as i64),
                    )]),
                );
            }
            wl_data_source::Event::DndFinished => {
                state.emit(
                    "dataSource.dndFinished",
                    Value::Map(vec![(
                        Value::String("sourceId".into()),
                        Value::Int(data.id as i64),
                    )]),
                );
            }
            wl_data_source::Event::Action { dnd_action } => {
                state.emit(
                    "dataSource.action",
                    Value::Map(vec![
                        (Value::String("sourceId".into()), Value::Int(data.id as i64)),
                        (
                            Value::String("action".into()),
                            Value::Int(dnd_action_bits(dnd_action) as i64),
                        ),
                    ]),
                );
            }
            _ => {}
        }
        let _ = source.version();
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
wayland_client::delegate_noop!(WaylandState: ignore WpSinglePixelBufferManagerV1);
wayland_client::delegate_noop!(WaylandState: ignore WpCursorShapeManagerV1);
wayland_client::delegate_noop!(WaylandState: ignore WpCursorShapeDeviceV1);
wayland_client::delegate_noop!(WaylandState: ignore XdgActivationV1);
wayland_client::delegate_noop!(WaylandState: ignore ExtSessionLockManagerV1);
wayland_client::delegate_noop!(WaylandState: ignore ZwlrScreencopyManagerV1);
wayland_client::delegate_noop!(WaylandState: ignore ZwlrDataControlManagerV1);
wayland_client::delegate_noop!(WaylandState: ignore ExtDataControlManagerV1);
wayland_client::delegate_noop!(WaylandState: ignore ZwpPrimarySelectionDeviceManagerV1);
wayland_client::delegate_noop!(WaylandState: ignore ZwlrGammaControlManagerV1);
wayland_client::delegate_noop!(WaylandState: ignore ZwlrOutputPowerManagerV1);
wayland_client::delegate_noop!(WaylandState: ignore ExtIdleNotifierV1);
wayland_client::delegate_noop!(WaylandState: ignore ZwpIdleInhibitManagerV1);
wayland_client::delegate_noop!(WaylandState: ignore ZwpKeyboardShortcutsInhibitManagerV1);
wayland_client::delegate_noop!(WaylandState: ignore ExtImageCopyCaptureManagerV1);
wayland_client::delegate_noop!(WaylandState: ignore ExtOutputImageCaptureSourceManagerV1);
wayland_client::delegate_noop!(WaylandState: ignore ExtForeignToplevelImageCaptureSourceManagerV1);
wayland_client::delegate_noop!(WaylandState: ignore ZwpTextInputManagerV3);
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
            zwlr_data_control_device_v1::Event::DataOffer { id } => {
                let offer_id = state.next_data_control_object_id;
                state.next_data_control_object_id += 1;
                let mime_types = if let Some(offer_data) = id.data::<DataControlOfferData>() {
                    *offer_data.id.lock().unwrap() = offer_id;
                    offer_data.mime_types.clone()
                } else {
                    Arc::new(Mutex::new(Vec::new()))
                };
                state.data_control_offers.insert(
                    offer_id,
                    DataControlOfferState {
                        offer: id.clone(),
                        mime_types,
                    },
                );
                state.emit(
                    "dataControlOffer",
                    Value::Map(vec![(
                        Value::String("offerId".into()),
                        Value::Int(offer_id as i64),
                    )]),
                );
            }
            zwlr_data_control_device_v1::Event::Selection { id } => {
                if let Some(prev) = state.current_data_control_offer.take() {
                    prev.destroy();
                }
                if let Some(prev_id) = state.current_data_control_offer_id.take() {
                    state.data_control_offers.remove(&prev_id);
                }
                let offer_id = id.as_ref().and_then(|offer| {
                    offer
                        .data::<DataControlOfferData>()
                        .map(|offer_data| *offer_data.id.lock().unwrap())
                });
                if let Some(offer) = id {
                    state.current_data_control_offer = Some(offer);
                }
                state.current_data_control_offer_id = offer_id;
                let mimes = offer_id
                    .and_then(|id| state.data_control_offers.get(&id))
                    .map(|state| state.mime_types.lock().unwrap().clone())
                    .unwrap_or_default();
                state.notify_clipboard_changed(&mimes);
                state.emit(
                    "dataControl.selection",
                    Value::Map(vec![(
                        Value::String("offerId".into()),
                        offer_id
                            .map(|id| Value::Int(id as i64))
                            .unwrap_or(Value::Null),
                    )]),
                );
            }
            zwlr_data_control_device_v1::Event::PrimarySelection { id } => {
                if let Some(prev) = state.primary_data_control_offer.take() {
                    prev.destroy();
                }
                if let Some(prev_id) = state.primary_data_control_offer_id.take() {
                    state.data_control_offers.remove(&prev_id);
                }
                let offer_id = id.as_ref().and_then(|offer| {
                    offer
                        .data::<DataControlOfferData>()
                        .map(|offer_data| *offer_data.id.lock().unwrap())
                });
                if let Some(offer) = id {
                    state.primary_data_control_offer = Some(offer);
                }
                state.primary_data_control_offer_id = offer_id;
                state.emit(
                    "dataControl.primarySelection",
                    Value::Map(vec![(
                        Value::String("offerId".into()),
                        offer_id
                            .map(|id| Value::Int(id as i64))
                            .unwrap_or(Value::Null),
                    )]),
                );
            }
            zwlr_data_control_device_v1::Event::Finished => {
                if let Some(offer) = state.current_data_control_offer.take() {
                    offer.destroy();
                }
                if let Some(offer) = state.primary_data_control_offer.take() {
                    offer.destroy();
                }
                state.current_data_control_offer_id = None;
                state.primary_data_control_offer_id = None;
                state.data_control_device = None;
                state.emit("dataControl.finished", Value::Null);
            }
            _ => {}
        }
    }
}

impl wayland_client::Dispatch<ZwlrDataControlOfferV1, DataControlOfferData> for WaylandState {
    fn event(
        state: &mut Self,
        _proxy: &ZwlrDataControlOfferV1,
        event: zwlr_data_control_offer_v1::Event,
        data: &DataControlOfferData,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        if let zwlr_data_control_offer_v1::Event::Offer { mime_type } = event {
            data.mime_types.lock().unwrap().push(mime_type.clone());
            state.emit(
                "dataControlOffer.offer",
                Value::Map(vec![
                    (
                        Value::String("offerId".into()),
                        Value::Int(*data.id.lock().unwrap() as i64),
                    ),
                    (Value::String("mimeType".into()), Value::String(mime_type)),
                ]),
            );
        }
    }
}

impl wayland_client::Dispatch<ZwlrDataControlSourceV1, DataControlSourceData> for WaylandState {
    fn event(
        state: &mut Self,
        _proxy: &ZwlrDataControlSourceV1,
        event: zwlr_data_control_source_v1::Event,
        data: &DataControlSourceData,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        match event {
            zwlr_data_control_source_v1::Event::Send { mime_type, fd } => {
                write_mime_data(&data.mime_data, &mime_type, fd);
                state.emit(
                    "dataControlSource.send",
                    Value::Map(vec![
                        (Value::String("sourceId".into()), Value::Int(data.id as i64)),
                        (Value::String("mimeType".into()), Value::String(mime_type)),
                    ]),
                );
            }
            zwlr_data_control_source_v1::Event::Cancelled => {
                state.emit(
                    "dataControlSource.cancelled",
                    Value::Map(vec![(
                        Value::String("sourceId".into()),
                        Value::Int(data.id as i64),
                    )]),
                );
                state.data_control_sources.remove(&data.id);
            }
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
                state.emit(
                    "gamma.failed",
                    Value::Map(vec![(
                        Value::String("outputId".into()),
                        Value::Int(data.output_id),
                    )]),
                );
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
        state: &mut Self,
        _proxy: &ZwlrForeignToplevelManagerV1,
        event: zwlr_foreign_toplevel_manager_v1::Event,
        _data: &(),
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        match event {
            zwlr_foreign_toplevel_manager_v1::Event::Toplevel { toplevel } => {
                if let Some(data) = toplevel.data::<ToplevelHandleData>() {
                    state.emit(
                        "foreignToplevel.added",
                        Value::Map(vec![(
                            Value::String("handleId".into()),
                            Value::Int(data.id as i64),
                        )]),
                    );
                }
            }
            zwlr_foreign_toplevel_manager_v1::Event::Finished => {
                state.emit("foreignToplevel.finished", Value::Null);
            }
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
                data.pending.lock().unwrap().title = title.clone();
                state.emit(
                    "foreignToplevel.title",
                    Value::Map(vec![
                        (Value::String("handleId".into()), Value::Int(data.id as i64)),
                        (Value::String("title".into()), Value::String(title)),
                    ]),
                );
            }
            zwlr_foreign_toplevel_handle_v1::Event::AppId { app_id } => {
                data.pending.lock().unwrap().app_id = app_id.clone();
                state.emit(
                    "foreignToplevel.appId",
                    Value::Map(vec![
                        (Value::String("handleId".into()), Value::Int(data.id as i64)),
                        (Value::String("appId".into()), Value::String(app_id)),
                    ]),
                );
            }
            zwlr_foreign_toplevel_handle_v1::Event::OutputEnter { output } => {
                if let Some(info) = state.output_state.info(&output) {
                    let mut p = data.pending.lock().unwrap();
                    if !p.outputs.contains(&info.id) {
                        p.outputs.push(info.id);
                    }
                    drop(p);
                    state.emit(
                        "foreignToplevel.outputEnter",
                        Value::Map(vec![
                            (Value::String("handleId".into()), Value::Int(data.id as i64)),
                            (Value::String("outputId".into()), Value::Int(info.id as i64)),
                        ]),
                    );
                }
            }
            zwlr_foreign_toplevel_handle_v1::Event::OutputLeave { output } => {
                if let Some(info) = state.output_state.info(&output) {
                    data.pending
                        .lock()
                        .unwrap()
                        .outputs
                        .retain(|&id| id != info.id);
                    state.emit(
                        "foreignToplevel.outputLeave",
                        Value::Map(vec![
                            (Value::String("handleId".into()), Value::Int(data.id as i64)),
                            (Value::String("outputId".into()), Value::Int(info.id as i64)),
                        ]),
                    );
                }
            }
            zwlr_foreign_toplevel_handle_v1::Event::State { state: raw_bytes } => {
                let mut maximized = false;
                let mut minimized = false;
                let mut activated = false;
                let mut fullscreen = false;
                let mut raw_states = Vec::new();
                for &chunk in raw_bytes.as_chunks::<4>().0 {
                    let val = u32::from_ne_bytes(chunk);
                    raw_states.push(val);
                    match val {
                        0 => maximized = true,
                        1 => minimized = true,
                        2 => activated = true,
                        3 => fullscreen = true,
                        _ => {}
                    }
                }
                let mut p = data.pending.lock().unwrap();
                p.state = raw_states.clone();
                p.maximized = maximized;
                p.minimized = minimized;
                p.activated = activated;
                p.fullscreen = fullscreen;
                drop(p);
                state.emit(
                    "foreignToplevel.state",
                    Value::Map(vec![
                        (Value::String("handleId".into()), Value::Int(data.id as i64)),
                        (
                            Value::String("state".into()),
                            Value::List(raw_states.iter().map(|&s| Value::Int(s as i64)).collect()),
                        ),
                    ]),
                );
            }
            zwlr_foreign_toplevel_handle_v1::Event::Parent { parent } => {
                let parent_id = parent
                    .as_ref()
                    .and_then(|p| p.data::<ToplevelHandleData>().map(|d| d.id));
                data.pending.lock().unwrap().parent_handle_id = parent_id;
                state.emit(
                    "foreignToplevel.parent",
                    Value::Map(vec![
                        (Value::String("handleId".into()), Value::Int(data.id as i64)),
                        (
                            Value::String("parentHandleId".into()),
                            parent_id
                                .map(|id| Value::Int(id as i64))
                                .unwrap_or(Value::Null),
                        ),
                    ]),
                );
            }
            zwlr_foreign_toplevel_handle_v1::Event::Done => {
                let snapshot = data.pending.lock().unwrap().clone();
                state
                    .foreign_toplevel_manager
                    .insert_or_update(proxy.clone(), snapshot.clone());
                state.notify_foreign_toplevel_updated(&snapshot);
                state.emit("foreignToplevel.done", snapshot.to_value());
            }
            zwlr_foreign_toplevel_handle_v1::Event::Closed => {
                let id = data.id;
                state.foreign_toplevel_manager.remove(id);
                state.notify_foreign_toplevel_closed(id);
                state.emit(
                    "foreignToplevel.closed",
                    Value::Map(vec![(
                        Value::String("handleId".into()),
                        Value::Int(id as i64),
                    )]),
                );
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
            if let Some(token_id) = data.token_id {
                state.activation_tokens.remove(&token_id);
                state.emit(
                    "activationToken.done",
                    Value::Map(vec![
                        (Value::String("tokenId".into()), Value::Int(token_id as i64)),
                        (Value::String("token".into()), Value::String(token.clone())),
                    ]),
                );
            }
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
                let lock_id = state.active_lock_id.unwrap_or(0);
                state.lock_locked = true;
                state.emit(
                    "sessionLock.locked",
                    Value::Map(vec![(
                        Value::String("lockId".into()),
                        Value::Int(lock_id as i64),
                    )]),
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
                let lock_id = state.active_lock_id.unwrap_or(0);
                state.cleanup_lock_surfaces();
                state.lock_backdrops.clear();
                state.active_lock = None;
                state.active_lock_id = None;
                state.lock_locked = false;
                state.emit(
                    "sessionLock.finished",
                    Value::Map(vec![(
                        Value::String("lockId".into()),
                        Value::Int(lock_id as i64),
                    )]),
                );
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
                let (fmt, fmt_value) = match format {
                    wayland_client::WEnum::Value(f) => (f, f as u32),
                    wayland_client::WEnum::Unknown(value) => {
                        (wayland_client::protocol::wl_shm::Format::Argb8888, value)
                    }
                };
                if let Some(entry) = state.active_screencopies.get_mut(&data.id) {
                    entry.format = fmt;
                    entry.format_value = fmt_value;
                    entry.width = width;
                    entry.height = height;
                    entry.stride = stride;
                }
                state.emit(
                    "screencopy.buffer",
                    Value::Map(vec![
                        (Value::String("frameId".into()), Value::Int(data.id as i64)),
                        (Value::String("format".into()), Value::Int(fmt_value as i64)),
                        (
                            Value::String("formatName".into()),
                            Value::String(shm_format_name(fmt).to_string()),
                        ),
                        (Value::String("width".into()), Value::Int(width as i64)),
                        (Value::String("height".into()), Value::Int(height as i64)),
                        (Value::String("stride".into()), Value::Int(stride as i64)),
                    ]),
                );
                if proxy.version() < 3
                    && let Some(entry) = state.active_screencopies.get_mut(&data.id)
                    && let Ok(mut pool) = RawPool::new((stride * height) as usize, &state.shm)
                {
                    let buffer = pool.create_buffer(
                        0,
                        width as i32,
                        height as i32,
                        stride as i32,
                        fmt,
                        (),
                        qh,
                    );
                    entry.buffer = Some(buffer);
                    entry.pool = Some(pool);
                }
                let auto_copy = state
                    .active_screencopies
                    .get(&data.id)
                    .map(|entry| entry.auto_copy)
                    .unwrap_or(false);
                if proxy.version() < 3 && auto_copy {
                    state.screencopy_copy_frame(data.id, false);
                }
            }
            zwlr_screencopy_frame_v1::Event::Flags { flags } => {
                let raw_flags = match flags {
                    wayland_client::WEnum::Value(value) => value.bits(),
                    wayland_client::WEnum::Unknown(value) => value,
                };
                if let Some(entry) = state.active_screencopies.get_mut(&data.id) {
                    entry.flags = raw_flags;
                }
                state.emit(
                    "screencopy.flags",
                    Value::Map(vec![
                        (Value::String("frameId".into()), Value::Int(data.id as i64)),
                        (Value::String("flags".into()), Value::Int(raw_flags as i64)),
                        (
                            Value::String("yInvert".into()),
                            Value::Bool(raw_flags & 1 != 0),
                        ),
                    ]),
                );
            }
            zwlr_screencopy_frame_v1::Event::Damage {
                x,
                y,
                width,
                height,
            } => {
                if let Some(entry) = state.active_screencopies.get_mut(&data.id) {
                    entry.damage.push((x, y, width, height));
                }
                state.emit(
                    "screencopy.damage",
                    Value::Map(vec![
                        (Value::String("frameId".into()), Value::Int(data.id as i64)),
                        (Value::String("x".into()), Value::Int(x as i64)),
                        (Value::String("y".into()), Value::Int(y as i64)),
                        (Value::String("width".into()), Value::Int(width as i64)),
                        (Value::String("height".into()), Value::Int(height as i64)),
                    ]),
                );
            }
            zwlr_screencopy_frame_v1::Event::LinuxDmabuf {
                format,
                width,
                height,
            } => {
                if let Some(entry) = state.active_screencopies.get_mut(&data.id) {
                    entry.linux_dmabuf = Some((format, width, height));
                }
                state.emit(
                    "screencopy.linuxDmabuf",
                    Value::Map(vec![
                        (Value::String("frameId".into()), Value::Int(data.id as i64)),
                        (Value::String("format".into()), Value::Int(format as i64)),
                        (Value::String("width".into()), Value::Int(width as i64)),
                        (Value::String("height".into()), Value::Int(height as i64)),
                    ]),
                );
            }
            zwlr_screencopy_frame_v1::Event::BufferDone => {
                if let Some(entry) = state.active_screencopies.get_mut(&data.id) {
                    entry.buffer_done = true;
                }
                state.emit(
                    "screencopy.bufferDone",
                    Value::Map(vec![(
                        Value::String("frameId".into()),
                        Value::Int(data.id as i64),
                    )]),
                );
                let auto_copy = state
                    .active_screencopies
                    .get(&data.id)
                    .map(|entry| entry.auto_copy)
                    .unwrap_or(false);
                if auto_copy {
                    state.screencopy_copy_frame(data.id, false);
                }
            }
            zwlr_screencopy_frame_v1::Event::Ready {
                tv_sec_hi,
                tv_sec_lo,
                tv_nsec,
            } => {
                let Some(mut entry) = state.active_screencopies.remove(&data.id) else {
                    return;
                };
                let (w, h, stride, flags) = (entry.width, entry.height, entry.stride, entry.flags);
                let mut rgba = vec![0u8; (w * h * 4) as usize];
                if let Some(ref mut pool) = entry.pool {
                    let mmap = pool.mmap();
                    let row_bytes = (w * 4) as usize;
                    let stride_bytes = stride as usize;
                    for y in 0..h as usize {
                        let dst_y = if flags & 1 != 0 {
                            (h as usize - 1).saturating_sub(y)
                        } else {
                            y
                        };
                        let src_start = y * stride_bytes;
                        let src_end = src_start + row_bytes;
                        let dst_start = dst_y * row_bytes;
                        let dst_end = dst_start + row_bytes;
                        if src_end <= mmap.len() && dst_end <= rgba.len() {
                            rgba[dst_start..dst_end].copy_from_slice(&mmap[src_start..src_end]);
                        }
                    }
                    for chunk in rgba.as_chunks_mut::<4>().0 {
                        match entry.format {
                            wayland_client::protocol::wl_shm::Format::Abgr8888
                            | wayland_client::protocol::wl_shm::Format::Xbgr8888 => {
                                let r = chunk[0];
                                let b = chunk[2];
                                chunk[0] = r;
                                chunk[2] = b;
                            }
                            _ => {
                                let b = chunk[0];
                                let r = chunk[2];
                                chunk[0] = r;
                                chunk[2] = b;
                            }
                        }
                        chunk[3] = 255;
                    }
                }

                if entry.cache_for_lock
                    && entry.output_id != 0
                    && w > 0
                    && h > 0
                    && entry.auto_destroy
                    && let (Some(pool), Some(buffer)) = (entry.pool.take(), entry.buffer.take())
                {
                    state.lock_backdrops.insert(
                        entry.output_id,
                        LockBackdrop {
                            pool,
                            buffer,
                            width: w,
                            height: h,
                        },
                    );
                }

                let damage = Value::List(
                    entry
                        .damage
                        .iter()
                        .map(|(x, y, width, height)| {
                            Value::Map(vec![
                                (Value::String("x".into()), Value::Int(*x as i64)),
                                (Value::String("y".into()), Value::Int(*y as i64)),
                                (Value::String("width".into()), Value::Int(*width as i64)),
                                (Value::String("height".into()), Value::Int(*height as i64)),
                            ])
                        })
                        .collect(),
                );
                let payload = Value::Map(vec![
                    (Value::String("frameId".into()), Value::Int(data.id as i64)),
                    (Value::String("width".into()), Value::Int(w as i64)),
                    (Value::String("height".into()), Value::Int(h as i64)),
                    (
                        Value::String("format".into()),
                        Value::Int(entry.format_value as i64),
                    ),
                    (
                        Value::String("formatName".into()),
                        Value::String(shm_format_name(entry.format).to_string()),
                    ),
                    (Value::String("flags".into()), Value::Int(flags as i64)),
                    (Value::String("yInvert".into()), Value::Bool(flags & 1 != 0)),
                    (
                        Value::String("tvSecHi".into()),
                        Value::Int(tv_sec_hi as i64),
                    ),
                    (
                        Value::String("tvSecLo".into()),
                        Value::Int(tv_sec_lo as i64),
                    ),
                    (Value::String("tvNsec".into()), Value::Int(tv_nsec as i64)),
                    (Value::String("damage".into()), damage),
                    (
                        Value::String("pixels".into()),
                        Value::Uint8List(rgba.clone()),
                    ),
                ]);
                state.emit("screencopy.ready", payload.clone());

                if let Some(engine) = &state.engine {
                    let response_handle =
                        entry.response_handle as *const FlutterPlatformMessageResponseHandle;
                    if !response_handle.is_null() {
                        let success = StandardMethodCodec::encode_success_envelope(&payload);
                        engine.send_platform_message_response(response_handle, &success);
                    }
                }
                if entry.auto_destroy {
                    entry.frame.destroy();
                } else {
                    state.active_screencopies.insert(data.id, entry);
                }
            }
            zwlr_screencopy_frame_v1::Event::Failed => {
                if let Some(entry) = state.active_screencopies.remove(&data.id) {
                    state.emit(
                        "screencopy.failed",
                        Value::Map(vec![(
                            Value::String("frameId".into()),
                            Value::Int(data.id as i64),
                        )]),
                    );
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

fn dnd_action_bits(action: wayland_client::WEnum<DndAction>) -> u32 {
    match action {
        wayland_client::WEnum::Value(value) => value.bits(),
        wayland_client::WEnum::Unknown(value) => value,
    }
}

fn shm_format_name(format: wayland_client::protocol::wl_shm::Format) -> &'static str {
    use wayland_client::protocol::wl_shm::Format;
    match format {
        Format::Argb8888 => "argb8888",
        Format::Xrgb8888 => "xrgb8888",
        Format::Abgr8888 => "abgr8888",
        Format::Xbgr8888 => "xbgr8888",
        Format::Rgb888 => "rgb888",
        Format::Bgr888 => "bgr888",
        Format::Rgba8888 => "rgba8888",
        Format::Bgra8888 => "bgra8888",
        _ => "unknown",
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

fn extract_present_damage(
    present_info: &FlutterPresentViewInfo,
    max_w: i32,
    max_h: i32,
) -> Vec<DamageRect> {
    if max_w <= 0 || max_h <= 0 || present_info.layers.is_null() || present_info.layers_count == 0 {
        return Vec::new();
    }

    let layers =
        unsafe { std::slice::from_raw_parts(present_info.layers, present_info.layers_count) };
    let mut rects = Vec::new();

    for &layer_ptr in layers {
        if layer_ptr.is_null() {
            return Vec::new();
        }
        let layer = unsafe { &*layer_ptr };
        if layer.type_
            != crate::flutter_sys::FlutterLayerContentType_kFlutterLayerContentTypeBackingStore
        {
            continue;
        }
        if layer.backing_store_present_info.is_null() {
            return Vec::new();
        }
        let present = unsafe { &*layer.backing_store_present_info };
        if present.paint_region.is_null() {
            return Vec::new();
        }
        let region = unsafe { &*present.paint_region };
        if region.rects_count == 0 || region.rects.is_null() {
            continue;
        }
        let region_rects = unsafe { std::slice::from_raw_parts(region.rects, region.rects_count) };
        let offset_x = if layer.offset.x.is_finite() {
            layer.offset.x
        } else {
            0.0
        };
        let offset_y = if layer.offset.y.is_finite() {
            layer.offset.y
        } else {
            0.0
        };
        for r in region_rects {
            if !r.left.is_finite()
                || !r.top.is_finite()
                || !r.right.is_finite()
                || !r.bottom.is_finite()
            {
                return Vec::new();
            }
            let left = ((r.left + offset_x).floor() as i32).clamp(0, max_w);
            let top = ((r.top + offset_y).floor() as i32).clamp(0, max_h);
            let right = ((r.right + offset_x).ceil() as i32).clamp(0, max_w);
            let bottom = ((r.bottom + offset_y).ceil() as i32).clamp(0, max_h);
            let width = right - left;
            let height = bottom - top;
            if width > 0 && height > 0 {
                rects.push(DamageRect {
                    x: left,
                    y: top,
                    width,
                    height,
                });
            }
        }
    }

    rects
}
