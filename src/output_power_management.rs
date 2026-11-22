use std::collections::HashMap;

use wayland_client::{Connection, Dispatch, Proxy, QueueHandle};
use wayland_protocols_wlr::output_power_management::v1::client::{
    zwlr_output_power_manager_v1::ZwlrOutputPowerManagerV1,
    zwlr_output_power_v1::{self, ZwlrOutputPowerV1},
};

use crate::bridge::Value;
use crate::flutter_sys::FlutterPlatformMessageResponseHandle;
use crate::wayland::WaylandState;

#[derive(Debug, Clone)]
pub struct OutputPowerData {
    pub id: u64,
}

pub struct OutputPowerHandleState {
    pub power: ZwlrOutputPowerV1,
    pub output_id: i64,
    pub mode: Option<u32>,
}

pub struct OutputPowerManagementState {
    pub manager: Option<ZwlrOutputPowerManagerV1>,
    pub outputs: HashMap<u64, OutputPowerHandleState>,
    pub next_id: u64,
}

impl OutputPowerManagementState {
    pub fn new(manager: Option<ZwlrOutputPowerManagerV1>) -> Self {
        Self {
            manager,
            outputs: HashMap::new(),
            next_id: 1,
        }
    }

    pub fn supported(&self) -> bool {
        self.manager.is_some()
    }
}

impl WaylandState {
    pub fn handle_output_power_get_info(
        &self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let outputs = Value::List(
            self.output_power
                .outputs
                .iter()
                .map(|(&id, state)| {
                    Value::Map(vec![
                        (Value::String("powerId".into()), Value::Int(id as i64)),
                        (
                            Value::String("outputId".into()),
                            Value::Int(state.output_id),
                        ),
                        (
                            Value::String("mode".into()),
                            state
                                .mode
                                .map(|mode| Value::Int(mode as i64))
                                .unwrap_or(Value::Null),
                        ),
                    ])
                })
                .collect(),
        );
        self.respond(
            response_handle,
            Value::Map(vec![
                (
                    Value::String("supported".into()),
                    Value::Bool(self.output_power.supported()),
                ),
                (
                    Value::String("version".into()),
                    Value::Int(
                        self.output_power
                            .manager
                            .as_ref()
                            .map(|manager| manager.version() as i64)
                            .unwrap_or(0),
                    ),
                ),
                (Value::String("outputs".into()), outputs),
            ]),
        );
    }

    pub fn handle_output_power_get_output_power(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let Some(manager) = self.output_power.manager.clone() else {
            self.respond_error(
                response_handle,
                "UNSUPPORTED",
                "zwlr_output_power_manager_v1 is not supported by compositor",
            );
            return;
        };
        let output_id = args
            .get_map_value("outputId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0);
        let Some(output) = self.output_proxy(output_id) else {
            self.respond_error(response_handle, "NOT_FOUND", "Unknown output");
            return;
        };
        let id = self.output_power.next_id;
        self.output_power.next_id += 1;
        let power = manager.get_output_power(&output, &self.qh, OutputPowerData { id });
        self.output_power.outputs.insert(
            id,
            OutputPowerHandleState {
                power,
                output_id,
                mode: None,
            },
        );
        let _ = self.conn.flush();
        self.respond(response_handle, Value::Int(id as i64));
    }

    pub fn handle_output_power_set_mode(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let power_id = args
            .get_map_value("powerId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u64;
        let mode = args
            .get_map_value("mode")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u32;
        let Some(state) = self.output_power.outputs.get(&power_id) else {
            self.respond_error(
                response_handle,
                "NOT_FOUND",
                "Output power object not found",
            );
            return;
        };
        let mode =
            zwlr_output_power_v1::Mode::try_from(mode).unwrap_or(zwlr_output_power_v1::Mode::Off);
        state.power.set_mode(mode);
        let _ = self.conn.flush();
        self.respond_ok(response_handle);
    }

    pub fn handle_output_power_destroy(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let power_id = args
            .get_map_value("powerId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u64;
        if let Some(state) = self.output_power.outputs.remove(&power_id) {
            state.power.destroy();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_output_power_destroy_manager(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        for (_, state) in self.output_power.outputs.drain() {
            state.power.destroy();
        }
        if let Some(manager) = self.output_power.manager.take() {
            manager.destroy();
        }
        let _ = self.conn.flush();
        self.respond_ok(response_handle);
    }
}

impl Dispatch<ZwlrOutputPowerV1, OutputPowerData> for WaylandState {
    fn event(
        state: &mut Self,
        proxy: &ZwlrOutputPowerV1,
        event: zwlr_output_power_v1::Event,
        data: &OutputPowerData,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        match event {
            zwlr_output_power_v1::Event::Mode { mode } => {
                let mode: u32 = mode.into();
                if let Some(entry) = state.output_power.outputs.get_mut(&data.id) {
                    entry.mode = Some(mode);
                }
                state.emit(
                    "outputPower.mode",
                    Value::Map(vec![
                        (Value::String("powerId".into()), Value::Int(data.id as i64)),
                        (Value::String("mode".into()), Value::Int(mode as i64)),
                    ]),
                );
            }
            zwlr_output_power_v1::Event::Failed => {
                state.output_power.outputs.remove(&data.id);
                state.emit(
                    "outputPower.failed",
                    Value::Map(vec![(
                        Value::String("powerId".into()),
                        Value::Int(data.id as i64),
                    )]),
                );
                proxy.destroy();
            }
            _ => {}
        }
    }
}
