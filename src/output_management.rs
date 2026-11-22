use std::collections::HashMap;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};

use wayland_client::protocol::wl_output::Transform;
use wayland_client::{Connection, Dispatch, Proxy, QueueHandle};
use wayland_protocols_wlr::output_management::v1::client::{
    zwlr_output_configuration_head_v1::{self, ZwlrOutputConfigurationHeadV1},
    zwlr_output_configuration_v1::{self, ZwlrOutputConfigurationV1},
    zwlr_output_head_v1::{self, ZwlrOutputHeadV1},
    zwlr_output_manager_v1::{self, ZwlrOutputManagerV1},
    zwlr_output_mode_v1::{self, ZwlrOutputModeV1},
};

use crate::bridge::Value;
use crate::flutter_sys::FlutterPlatformMessageResponseHandle;
use crate::wayland::WaylandState;

static NEXT_OUTPUT_MANAGEMENT_ID: AtomicU64 = AtomicU64::new(1);

#[derive(Debug, Clone, Default)]
pub struct OutputHeadSnapshot {
    pub head_id: u64,
    pub name: Option<String>,
    pub description: Option<String>,
    pub physical_width: Option<i32>,
    pub physical_height: Option<i32>,
    pub enabled: Option<bool>,
    pub current_mode_id: Option<u64>,
    pub position: Option<(i32, i32)>,
    pub transform: Option<i32>,
    pub scale: Option<f64>,
    pub make: Option<String>,
    pub model: Option<String>,
    pub serial_number: Option<String>,
    pub adaptive_sync: Option<u32>,
    pub mode_ids: Vec<u64>,
}

impl OutputHeadSnapshot {
    pub fn to_value(&self) -> Value {
        Value::Map(vec![
            (
                Value::String("headId".into()),
                Value::Int(self.head_id as i64),
            ),
            (
                Value::String("name".into()),
                self.name.clone().map(Value::String).unwrap_or(Value::Null),
            ),
            (
                Value::String("description".into()),
                self.description
                    .clone()
                    .map(Value::String)
                    .unwrap_or(Value::Null),
            ),
            (
                Value::String("physicalWidth".into()),
                self.physical_width
                    .map(|value| Value::Int(value as i64))
                    .unwrap_or(Value::Null),
            ),
            (
                Value::String("physicalHeight".into()),
                self.physical_height
                    .map(|value| Value::Int(value as i64))
                    .unwrap_or(Value::Null),
            ),
            (
                Value::String("enabled".into()),
                self.enabled.map(Value::Bool).unwrap_or(Value::Null),
            ),
            (
                Value::String("currentModeId".into()),
                self.current_mode_id
                    .map(|id| Value::Int(id as i64))
                    .unwrap_or(Value::Null),
            ),
            (
                Value::String("position".into()),
                self.position
                    .map(|(x, y)| {
                        Value::Map(vec![
                            (Value::String("x".into()), Value::Int(x as i64)),
                            (Value::String("y".into()), Value::Int(y as i64)),
                        ])
                    })
                    .unwrap_or(Value::Null),
            ),
            (
                Value::String("transform".into()),
                self.transform
                    .map(|value| Value::Int(value as i64))
                    .unwrap_or(Value::Null),
            ),
            (
                Value::String("scale".into()),
                self.scale.map(Value::Float).unwrap_or(Value::Null),
            ),
            (
                Value::String("make".into()),
                self.make.clone().map(Value::String).unwrap_or(Value::Null),
            ),
            (
                Value::String("model".into()),
                self.model.clone().map(Value::String).unwrap_or(Value::Null),
            ),
            (
                Value::String("serialNumber".into()),
                self.serial_number
                    .clone()
                    .map(Value::String)
                    .unwrap_or(Value::Null),
            ),
            (
                Value::String("adaptiveSync".into()),
                self.adaptive_sync
                    .map(|value| Value::Int(value as i64))
                    .unwrap_or(Value::Null),
            ),
            (
                Value::String("modeIds".into()),
                Value::List(
                    self.mode_ids
                        .iter()
                        .map(|&id| Value::Int(id as i64))
                        .collect(),
                ),
            ),
        ])
    }
}

#[derive(Debug, Clone, Default)]
pub struct OutputModeSnapshot {
    pub mode_id: u64,
    pub head_id: u64,
    pub width: Option<i32>,
    pub height: Option<i32>,
    pub refresh: Option<i32>,
    pub preferred: bool,
}

impl OutputModeSnapshot {
    pub fn to_value(&self) -> Value {
        Value::Map(vec![
            (
                Value::String("modeId".into()),
                Value::Int(self.mode_id as i64),
            ),
            (
                Value::String("headId".into()),
                Value::Int(self.head_id as i64),
            ),
            (
                Value::String("width".into()),
                self.width
                    .map(|value| Value::Int(value as i64))
                    .unwrap_or(Value::Null),
            ),
            (
                Value::String("height".into()),
                self.height
                    .map(|value| Value::Int(value as i64))
                    .unwrap_or(Value::Null),
            ),
            (
                Value::String("refresh".into()),
                self.refresh
                    .map(|value| Value::Int(value as i64))
                    .unwrap_or(Value::Null),
            ),
            (
                Value::String("preferred".into()),
                Value::Bool(self.preferred),
            ),
        ])
    }
}

#[derive(Debug)]
pub struct OutputHeadData {
    pub id: u64,
    pub pending: Arc<Mutex<OutputHeadSnapshot>>,
}

impl Default for OutputHeadData {
    fn default() -> Self {
        let id = NEXT_OUTPUT_MANAGEMENT_ID.fetch_add(1, Ordering::Relaxed);
        Self {
            id,
            pending: Arc::new(Mutex::new(OutputHeadSnapshot {
                head_id: id,
                ..Default::default()
            })),
        }
    }
}

#[derive(Debug)]
pub struct OutputModeData {
    pub id: u64,
    pub head_id: u64,
    pub pending: Arc<Mutex<OutputModeSnapshot>>,
}

impl Default for OutputModeData {
    fn default() -> Self {
        let id = NEXT_OUTPUT_MANAGEMENT_ID.fetch_add(1, Ordering::Relaxed);
        Self {
            id,
            head_id: 0,
            pending: Arc::new(Mutex::new(OutputModeSnapshot {
                mode_id: id,
                ..Default::default()
            })),
        }
    }
}

#[derive(Debug, Clone)]
pub struct OutputConfigurationHeadData {
    pub id: u64,
    pub config_id: u64,
    pub head_id: u64,
}

#[derive(Debug, Clone)]
pub struct OutputConfigurationData {
    pub id: u64,
}

pub struct OutputHeadState {
    pub head: ZwlrOutputHeadV1,
    pub snapshot: OutputHeadSnapshot,
}

pub struct OutputModeState {
    pub mode: ZwlrOutputModeV1,
    pub snapshot: OutputModeSnapshot,
}

pub struct OutputConfigurationHeadState {
    pub config_head: ZwlrOutputConfigurationHeadV1,
    pub head_id: u64,
}

pub struct OutputConfigurationState {
    pub config: ZwlrOutputConfigurationV1,
    pub serial: u32,
    pub heads: HashMap<u64, OutputConfigurationHeadState>,
}

pub struct OutputManagementState {
    pub manager: Option<ZwlrOutputManagerV1>,
    pub heads: HashMap<u64, OutputHeadState>,
    pub modes: HashMap<u64, OutputModeState>,
    pub configurations: HashMap<u64, OutputConfigurationState>,
    pub serial: Option<u32>,
    pub finished: bool,
}

impl OutputManagementState {
    pub fn new(manager: Option<ZwlrOutputManagerV1>) -> Self {
        Self {
            manager,
            heads: HashMap::new(),
            modes: HashMap::new(),
            configurations: HashMap::new(),
            serial: None,
            finished: false,
        }
    }

    pub fn supported(&self) -> bool {
        self.manager.is_some()
    }
}

fn transform_from_raw(value: i32) -> Transform {
    Transform::try_from(value as u32).unwrap_or(Transform::Normal)
}

impl WaylandState {
    pub fn handle_output_management_get_info(
        &self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let heads = Value::List(
            self.output_management
                .heads
                .values()
                .map(|state| state.snapshot.to_value())
                .collect(),
        );
        let modes = Value::List(
            self.output_management
                .modes
                .values()
                .map(|state| state.snapshot.to_value())
                .collect(),
        );
        self.respond(
            response_handle,
            Value::Map(vec![
                (
                    Value::String("supported".into()),
                    Value::Bool(self.output_management.supported()),
                ),
                (
                    Value::String("version".into()),
                    Value::Int(
                        self.output_management
                            .manager
                            .as_ref()
                            .map(|manager| manager.version() as i64)
                            .unwrap_or(0),
                    ),
                ),
                (
                    Value::String("serial".into()),
                    self.output_management
                        .serial
                        .map(|serial| Value::Int(serial as i64))
                        .unwrap_or(Value::Null),
                ),
                (
                    Value::String("finished".into()),
                    Value::Bool(self.output_management.finished),
                ),
                (Value::String("heads".into()), heads),
                (Value::String("modes".into()), modes),
            ]),
        );
    }

    pub fn handle_output_management_stop(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if let Some(manager) = &self.output_management.manager {
            manager.stop();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_output_management_destroy_head(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let head_id = args
            .get_map_value("headId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u64;
        if let Some(state) = self.output_management.heads.remove(&head_id) {
            if state.head.version() >= 3 {
                state.head.release();
            }
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_output_management_destroy_mode(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let mode_id = args
            .get_map_value("modeId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u64;
        if let Some(state) = self.output_management.modes.remove(&mode_id) {
            if state.mode.version() >= 3 {
                state.mode.release();
            }
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_output_management_create_configuration(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let Some(manager) = self.output_management.manager.clone() else {
            self.respond_error(
                response_handle,
                "UNSUPPORTED",
                "zwlr_output_manager_v1 is not supported by compositor",
            );
            return;
        };
        let serial = args
            .get_map_value("serial")
            .and_then(|value| value.as_i64())
            .map(|value| value as u32)
            .or(self.output_management.serial)
            .unwrap_or(0);
        let id = NEXT_OUTPUT_MANAGEMENT_ID.fetch_add(1, Ordering::Relaxed);
        let config = manager.create_configuration(serial, &self.qh, OutputConfigurationData { id });
        self.output_management.configurations.insert(
            id,
            OutputConfigurationState {
                config,
                serial,
                heads: HashMap::new(),
            },
        );
        let _ = self.conn.flush();
        self.respond(response_handle, Value::Int(id as i64));
    }

    pub fn handle_output_management_enable_head(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let config_id = args
            .get_map_value("configurationId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u64;
        let head_id = args
            .get_map_value("headId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u64;
        let Some(head) = self
            .output_management
            .heads
            .get(&head_id)
            .map(|state| state.head.clone())
        else {
            self.respond_error(response_handle, "NOT_FOUND", "Output head not found");
            return;
        };
        let Some(configuration) = self.output_management.configurations.get_mut(&config_id) else {
            self.respond_error(
                response_handle,
                "NOT_FOUND",
                "Output configuration not found",
            );
            return;
        };
        let id = NEXT_OUTPUT_MANAGEMENT_ID.fetch_add(1, Ordering::Relaxed);
        let config_head = configuration.config.enable_head(
            &head,
            &self.qh,
            OutputConfigurationHeadData {
                id,
                config_id,
                head_id,
            },
        );
        configuration.heads.insert(
            head_id,
            OutputConfigurationHeadState {
                config_head,
                head_id,
            },
        );
        let _ = self.conn.flush();
        self.respond(response_handle, Value::Int(id as i64));
    }

    pub fn handle_output_management_disable_head(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let config_id = args
            .get_map_value("configurationId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u64;
        let head_id = args
            .get_map_value("headId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u64;
        let Some(head) = self
            .output_management
            .heads
            .get(&head_id)
            .map(|state| state.head.clone())
        else {
            self.respond_error(response_handle, "NOT_FOUND", "Output head not found");
            return;
        };
        let Some(configuration) = self.output_management.configurations.get_mut(&config_id) else {
            self.respond_error(
                response_handle,
                "NOT_FOUND",
                "Output configuration not found",
            );
            return;
        };
        configuration.config.disable_head(&head);
        configuration.heads.remove(&head_id);
        let _ = self.conn.flush();
        self.respond_ok(response_handle);
    }

    pub fn handle_output_management_configuration_apply(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let config_id = args
            .get_map_value("configurationId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u64;
        if let Some(configuration) = self.output_management.configurations.get(&config_id) {
            configuration.config.apply();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_output_management_configuration_test(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let config_id = args
            .get_map_value("configurationId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u64;
        if let Some(configuration) = self.output_management.configurations.get(&config_id) {
            configuration.config.test();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_output_management_configuration_destroy(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let config_id = args
            .get_map_value("configurationId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u64;
        if let Some(configuration) = self.output_management.configurations.remove(&config_id) {
            configuration.config.destroy();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    fn config_head(&self, config_head_id: u64) -> Option<&ZwlrOutputConfigurationHeadV1> {
        self.output_management
            .configurations
            .values()
            .find_map(|configuration| {
                configuration
                    .heads
                    .values()
                    .find(|state| {
                        state
                            .config_head
                            .data::<OutputConfigurationHeadData>()
                            .map(|data| data.id)
                            == Some(config_head_id)
                    })
                    .map(|state| &state.config_head)
            })
    }

    pub fn handle_output_management_configuration_head_set_mode(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let config_head_id = args
            .get_map_value("configurationHeadId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u64;
        let mode_id = args
            .get_map_value("modeId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u64;
        let Some(mode) = self
            .output_management
            .modes
            .get(&mode_id)
            .map(|state| state.mode.clone())
        else {
            self.respond_error(response_handle, "NOT_FOUND", "Output mode not found");
            return;
        };
        let Some(config_head) = self.config_head(config_head_id) else {
            self.respond_error(
                response_handle,
                "NOT_FOUND",
                "Output configuration head not found",
            );
            return;
        };
        config_head.set_mode(&mode);
        let _ = self.conn.flush();
        self.respond_ok(response_handle);
    }

    pub fn handle_output_management_configuration_head_set_custom_mode(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let config_head_id = args
            .get_map_value("configurationHeadId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u64;
        let width = args
            .get_map_value("width")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as i32;
        let height = args
            .get_map_value("height")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as i32;
        let refresh = args
            .get_map_value("refresh")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as i32;
        let Some(config_head) = self.config_head(config_head_id) else {
            self.respond_error(
                response_handle,
                "NOT_FOUND",
                "Output configuration head not found",
            );
            return;
        };
        config_head.set_custom_mode(width, height, refresh);
        let _ = self.conn.flush();
        self.respond_ok(response_handle);
    }

    pub fn handle_output_management_configuration_head_set_position(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let config_head_id = args
            .get_map_value("configurationHeadId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u64;
        let x = args
            .get_map_value("x")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as i32;
        let y = args
            .get_map_value("y")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as i32;
        let Some(config_head) = self.config_head(config_head_id) else {
            self.respond_error(
                response_handle,
                "NOT_FOUND",
                "Output configuration head not found",
            );
            return;
        };
        config_head.set_position(x, y);
        let _ = self.conn.flush();
        self.respond_ok(response_handle);
    }

    pub fn handle_output_management_configuration_head_set_transform(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let config_head_id = args
            .get_map_value("configurationHeadId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u64;
        let transform = args
            .get_map_value("transform")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as i32;
        let Some(config_head) = self.config_head(config_head_id) else {
            self.respond_error(
                response_handle,
                "NOT_FOUND",
                "Output configuration head not found",
            );
            return;
        };
        config_head.set_transform(transform_from_raw(transform));
        let _ = self.conn.flush();
        self.respond_ok(response_handle);
    }

    pub fn handle_output_management_configuration_head_set_scale(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let config_head_id = args
            .get_map_value("configurationHeadId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u64;
        let scale = args
            .get_map_value("scale")
            .and_then(|value| value.as_f64())
            .unwrap_or(1.0);
        let Some(config_head) = self.config_head(config_head_id) else {
            self.respond_error(
                response_handle,
                "NOT_FOUND",
                "Output configuration head not found",
            );
            return;
        };
        config_head.set_scale(scale);
        let _ = self.conn.flush();
        self.respond_ok(response_handle);
    }

    pub fn handle_output_management_configuration_head_set_adaptive_sync(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let config_head_id = args
            .get_map_value("configurationHeadId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u64;
        let state = args
            .get_map_value("state")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u32;
        let Some(config_head) = self.config_head(config_head_id) else {
            self.respond_error(
                response_handle,
                "NOT_FOUND",
                "Output configuration head not found",
            );
            return;
        };
        if config_head.version() >= 4 {
            let adaptive_sync = zwlr_output_head_v1::AdaptiveSyncState::try_from(state)
                .unwrap_or(zwlr_output_head_v1::AdaptiveSyncState::Disabled);
            config_head.set_adaptive_sync(adaptive_sync);
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }
}

impl Dispatch<ZwlrOutputManagerV1, ()> for WaylandState {
    wayland_client::event_created_child!(WaylandState, ZwlrOutputManagerV1, [
        0 => (ZwlrOutputHeadV1, OutputHeadData::default())
    ]);

    fn event(
        state: &mut Self,
        _proxy: &ZwlrOutputManagerV1,
        event: zwlr_output_manager_v1::Event,
        _data: &(),
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        match event {
            zwlr_output_manager_v1::Event::Head { head } => {
                if let Some(data) = head.data::<OutputHeadData>() {
                    let snapshot = data.pending.lock().unwrap().clone();
                    state.output_management.heads.insert(
                        data.id,
                        OutputHeadState {
                            head: head.clone(),
                            snapshot,
                        },
                    );
                    state.emit(
                        "outputManagement.head",
                        Value::Map(vec![(
                            Value::String("headId".into()),
                            Value::Int(data.id as i64),
                        )]),
                    );
                }
            }
            zwlr_output_manager_v1::Event::Done { serial } => {
                state.output_management.serial = Some(serial);
                for head in state.output_management.heads.values_mut() {
                    if let Some(data) = head.head.data::<OutputHeadData>() {
                        head.snapshot = data.pending.lock().unwrap().clone();
                    }
                }
                let heads = Value::List(
                    state
                        .output_management
                        .heads
                        .values()
                        .map(|state| state.snapshot.to_value())
                        .collect(),
                );
                state.emit(
                    "outputManagement.done",
                    Value::Map(vec![
                        (Value::String("serial".into()), Value::Int(serial as i64)),
                        (Value::String("heads".into()), heads),
                    ]),
                );
            }
            zwlr_output_manager_v1::Event::Finished => {
                state.output_management.finished = true;
                state.output_management.heads.clear();
                state.output_management.modes.clear();
                state.output_management.configurations.clear();
                state.emit("outputManagement.finished", Value::Null);
            }
            _ => {}
        }
    }
}

impl Dispatch<ZwlrOutputHeadV1, OutputHeadData> for WaylandState {
    wayland_client::event_created_child!(WaylandState, ZwlrOutputHeadV1, [
        3 => (ZwlrOutputModeV1, OutputModeData::default())
    ]);

    fn event(
        state: &mut Self,
        proxy: &ZwlrOutputHeadV1,
        event: zwlr_output_head_v1::Event,
        data: &OutputHeadData,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        match event {
            zwlr_output_head_v1::Event::Name { name } => {
                data.pending.lock().unwrap().name = Some(name.clone());
                if let Some(entry) = state.output_management.heads.get_mut(&data.id) {
                    entry.snapshot.name = Some(name.clone());
                }
                state.emit(
                    "outputManagementHead.name",
                    Value::Map(vec![
                        (Value::String("headId".into()), Value::Int(data.id as i64)),
                        (Value::String("name".into()), Value::String(name)),
                    ]),
                );
            }
            zwlr_output_head_v1::Event::Description { description } => {
                data.pending.lock().unwrap().description = Some(description.clone());
                if let Some(entry) = state.output_management.heads.get_mut(&data.id) {
                    entry.snapshot.description = Some(description.clone());
                }
                state.emit(
                    "outputManagementHead.description",
                    Value::Map(vec![
                        (Value::String("headId".into()), Value::Int(data.id as i64)),
                        (
                            Value::String("description".into()),
                            Value::String(description),
                        ),
                    ]),
                );
            }
            zwlr_output_head_v1::Event::PhysicalSize { width, height } => {
                let mut pending = data.pending.lock().unwrap();
                pending.physical_width = Some(width);
                pending.physical_height = Some(height);
                drop(pending);
                if let Some(entry) = state.output_management.heads.get_mut(&data.id) {
                    entry.snapshot.physical_width = Some(width);
                    entry.snapshot.physical_height = Some(height);
                }
                state.emit(
                    "outputManagementHead.physicalSize",
                    Value::Map(vec![
                        (Value::String("headId".into()), Value::Int(data.id as i64)),
                        (Value::String("width".into()), Value::Int(width as i64)),
                        (Value::String("height".into()), Value::Int(height as i64)),
                    ]),
                );
            }
            zwlr_output_head_v1::Event::Mode { mode } => {
                if let Some(mode_data) = mode.data::<OutputModeData>() {
                    let mode_id = mode_data.id;
                    let snapshot = {
                        let mut pending = mode_data.pending.lock().unwrap();
                        pending.head_id = data.id;
                        pending.clone()
                    };
                    state.output_management.modes.insert(
                        mode_id,
                        OutputModeState {
                            mode: mode.clone(),
                            snapshot: snapshot.clone(),
                        },
                    );
                    let mut pending = data.pending.lock().unwrap();
                    if !pending.mode_ids.contains(&mode_id) {
                        pending.mode_ids.push(mode_id);
                    }
                    let head_snapshot = pending.clone();
                    drop(pending);
                    if let Some(entry) = state.output_management.heads.get_mut(&data.id) {
                        entry.snapshot = head_snapshot;
                    }
                    state.emit(
                        "outputManagementHead.mode",
                        Value::Map(vec![
                            (Value::String("headId".into()), Value::Int(data.id as i64)),
                            (Value::String("modeId".into()), Value::Int(mode_id as i64)),
                        ]),
                    );
                }
            }
            zwlr_output_head_v1::Event::Enabled { enabled } => {
                data.pending.lock().unwrap().enabled = Some(enabled != 0);
                if let Some(entry) = state.output_management.heads.get_mut(&data.id) {
                    entry.snapshot.enabled = Some(enabled != 0);
                }
                state.emit(
                    "outputManagementHead.enabled",
                    Value::Map(vec![
                        (Value::String("headId".into()), Value::Int(data.id as i64)),
                        (Value::String("enabled".into()), Value::Bool(enabled != 0)),
                    ]),
                );
            }
            zwlr_output_head_v1::Event::CurrentMode { mode } => {
                let mode_id = mode.data::<OutputModeData>().map(|data| data.id);
                data.pending.lock().unwrap().current_mode_id = mode_id;
                if let Some(entry) = state.output_management.heads.get_mut(&data.id) {
                    entry.snapshot.current_mode_id = mode_id;
                }
                state.emit(
                    "outputManagementHead.currentMode",
                    Value::Map(vec![
                        (Value::String("headId".into()), Value::Int(data.id as i64)),
                        (
                            Value::String("modeId".into()),
                            mode_id
                                .map(|id| Value::Int(id as i64))
                                .unwrap_or(Value::Null),
                        ),
                    ]),
                );
            }
            zwlr_output_head_v1::Event::Position { x, y } => {
                data.pending.lock().unwrap().position = Some((x, y));
                if let Some(entry) = state.output_management.heads.get_mut(&data.id) {
                    entry.snapshot.position = Some((x, y));
                }
                state.emit(
                    "outputManagementHead.position",
                    Value::Map(vec![
                        (Value::String("headId".into()), Value::Int(data.id as i64)),
                        (Value::String("x".into()), Value::Int(x as i64)),
                        (Value::String("y".into()), Value::Int(y as i64)),
                    ]),
                );
            }
            zwlr_output_head_v1::Event::Transform { transform } => {
                let transform = match transform {
                    wayland_client::WEnum::Value(value) => value as i32,
                    wayland_client::WEnum::Unknown(value) => value as i32,
                };
                data.pending.lock().unwrap().transform = Some(transform);
                if let Some(entry) = state.output_management.heads.get_mut(&data.id) {
                    entry.snapshot.transform = Some(transform);
                }
                state.emit(
                    "outputManagementHead.transform",
                    Value::Map(vec![
                        (Value::String("headId".into()), Value::Int(data.id as i64)),
                        (
                            Value::String("transform".into()),
                            Value::Int(transform as i64),
                        ),
                    ]),
                );
            }
            zwlr_output_head_v1::Event::Scale { scale } => {
                data.pending.lock().unwrap().scale = Some(scale);
                if let Some(entry) = state.output_management.heads.get_mut(&data.id) {
                    entry.snapshot.scale = Some(scale);
                }
                state.emit(
                    "outputManagementHead.scale",
                    Value::Map(vec![
                        (Value::String("headId".into()), Value::Int(data.id as i64)),
                        (Value::String("scale".into()), Value::Float(scale)),
                    ]),
                );
            }
            zwlr_output_head_v1::Event::Make { make } => {
                data.pending.lock().unwrap().make = Some(make.clone());
                if let Some(entry) = state.output_management.heads.get_mut(&data.id) {
                    entry.snapshot.make = Some(make.clone());
                }
                state.emit(
                    "outputManagementHead.make",
                    Value::Map(vec![
                        (Value::String("headId".into()), Value::Int(data.id as i64)),
                        (Value::String("make".into()), Value::String(make)),
                    ]),
                );
            }
            zwlr_output_head_v1::Event::Model { model } => {
                data.pending.lock().unwrap().model = Some(model.clone());
                if let Some(entry) = state.output_management.heads.get_mut(&data.id) {
                    entry.snapshot.model = Some(model.clone());
                }
                state.emit(
                    "outputManagementHead.model",
                    Value::Map(vec![
                        (Value::String("headId".into()), Value::Int(data.id as i64)),
                        (Value::String("model".into()), Value::String(model)),
                    ]),
                );
            }
            zwlr_output_head_v1::Event::SerialNumber { serial_number } => {
                data.pending.lock().unwrap().serial_number = Some(serial_number.clone());
                if let Some(entry) = state.output_management.heads.get_mut(&data.id) {
                    entry.snapshot.serial_number = Some(serial_number.clone());
                }
                state.emit(
                    "outputManagementHead.serialNumber",
                    Value::Map(vec![
                        (Value::String("headId".into()), Value::Int(data.id as i64)),
                        (
                            Value::String("serialNumber".into()),
                            Value::String(serial_number),
                        ),
                    ]),
                );
            }
            zwlr_output_head_v1::Event::AdaptiveSync {
                state: adaptive_sync,
            } => {
                let adaptive_sync = match adaptive_sync {
                    wayland_client::WEnum::Value(value) => value as u32,
                    wayland_client::WEnum::Unknown(value) => value,
                };
                data.pending.lock().unwrap().adaptive_sync = Some(adaptive_sync);
                if let Some(entry) = state.output_management.heads.get_mut(&data.id) {
                    entry.snapshot.adaptive_sync = Some(adaptive_sync);
                }
                state.emit(
                    "outputManagementHead.adaptiveSync",
                    Value::Map(vec![
                        (Value::String("headId".into()), Value::Int(data.id as i64)),
                        (
                            Value::String("state".into()),
                            Value::Int(adaptive_sync as i64),
                        ),
                    ]),
                );
            }
            zwlr_output_head_v1::Event::Finished => {
                state.output_management.heads.remove(&data.id);
                state
                    .output_management
                    .modes
                    .retain(|_, mode| mode.snapshot.head_id != data.id);
                state.emit(
                    "outputManagementHead.finished",
                    Value::Map(vec![(
                        Value::String("headId".into()),
                        Value::Int(data.id as i64),
                    )]),
                );
                if proxy.version() >= 3 {
                    proxy.release();
                }
            }
            _ => {}
        }
    }
}

impl Dispatch<ZwlrOutputModeV1, OutputModeData> for WaylandState {
    fn event(
        state: &mut Self,
        proxy: &ZwlrOutputModeV1,
        event: zwlr_output_mode_v1::Event,
        data: &OutputModeData,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        match event {
            zwlr_output_mode_v1::Event::Size { width, height } => {
                let mut pending = data.pending.lock().unwrap();
                pending.width = Some(width);
                pending.height = Some(height);
                drop(pending);
                if let Some(entry) = state.output_management.modes.get_mut(&data.id) {
                    entry.snapshot.width = Some(width);
                    entry.snapshot.height = Some(height);
                }
                state.emit(
                    "outputManagementMode.size",
                    Value::Map(vec![
                        (Value::String("modeId".into()), Value::Int(data.id as i64)),
                        (Value::String("width".into()), Value::Int(width as i64)),
                        (Value::String("height".into()), Value::Int(height as i64)),
                    ]),
                );
            }
            zwlr_output_mode_v1::Event::Refresh { refresh } => {
                data.pending.lock().unwrap().refresh = Some(refresh);
                if let Some(entry) = state.output_management.modes.get_mut(&data.id) {
                    entry.snapshot.refresh = Some(refresh);
                }
                state.emit(
                    "outputManagementMode.refresh",
                    Value::Map(vec![
                        (Value::String("modeId".into()), Value::Int(data.id as i64)),
                        (Value::String("refresh".into()), Value::Int(refresh as i64)),
                    ]),
                );
            }
            zwlr_output_mode_v1::Event::Preferred => {
                data.pending.lock().unwrap().preferred = true;
                if let Some(entry) = state.output_management.modes.get_mut(&data.id) {
                    entry.snapshot.preferred = true;
                }
                state.emit(
                    "outputManagementMode.preferred",
                    Value::Map(vec![(
                        Value::String("modeId".into()),
                        Value::Int(data.id as i64),
                    )]),
                );
            }
            zwlr_output_mode_v1::Event::Finished => {
                let head_id = state
                    .output_management
                    .modes
                    .get(&data.id)
                    .map(|mode| mode.snapshot.head_id);
                state.output_management.modes.remove(&data.id);
                if let Some(head_id) = head_id
                    && let Some(head) = state.output_management.heads.get_mut(&head_id)
                {
                    head.snapshot.mode_ids.retain(|&mode_id| mode_id != data.id);
                    if let Some(head_data) = head.head.data::<OutputHeadData>() {
                        head_data
                            .pending
                            .lock()
                            .unwrap()
                            .mode_ids
                            .retain(|&mode_id| mode_id != data.id);
                    }
                }
                state.emit(
                    "outputManagementMode.finished",
                    Value::Map(vec![(
                        Value::String("modeId".into()),
                        Value::Int(data.id as i64),
                    )]),
                );
                if proxy.version() >= 3 {
                    proxy.release();
                }
            }
            _ => {}
        }
    }
}

impl Dispatch<ZwlrOutputConfigurationV1, OutputConfigurationData> for WaylandState {
    fn event(
        state: &mut Self,
        _proxy: &ZwlrOutputConfigurationV1,
        event: zwlr_output_configuration_v1::Event,
        data: &OutputConfigurationData,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        let config_id = data.id;
        match event {
            zwlr_output_configuration_v1::Event::Succeeded => {
                state.emit(
                    "outputManagementConfiguration.succeeded",
                    Value::Map(vec![(
                        Value::String("configurationId".into()),
                        Value::Int(config_id as i64),
                    )]),
                );
            }
            zwlr_output_configuration_v1::Event::Failed => {
                state.emit(
                    "outputManagementConfiguration.failed",
                    Value::Map(vec![(
                        Value::String("configurationId".into()),
                        Value::Int(config_id as i64),
                    )]),
                );
            }
            zwlr_output_configuration_v1::Event::Cancelled => {
                state.emit(
                    "outputManagementConfiguration.cancelled",
                    Value::Map(vec![(
                        Value::String("configurationId".into()),
                        Value::Int(config_id as i64),
                    )]),
                );
            }
            _ => {}
        }
    }
}

impl Dispatch<ZwlrOutputConfigurationHeadV1, OutputConfigurationHeadData> for WaylandState {
    fn event(
        _state: &mut Self,
        _proxy: &ZwlrOutputConfigurationHeadV1,
        _event: zwlr_output_configuration_head_v1::Event,
        _data: &OutputConfigurationHeadData,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
    }
}
