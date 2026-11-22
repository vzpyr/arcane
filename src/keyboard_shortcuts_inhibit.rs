use std::collections::HashMap;

use wayland_client::{Connection, Dispatch, Proxy, QueueHandle};
use wayland_protocols::wp::keyboard_shortcuts_inhibit::zv1::client::{
    zwp_keyboard_shortcuts_inhibit_manager_v1::ZwpKeyboardShortcutsInhibitManagerV1,
    zwp_keyboard_shortcuts_inhibitor_v1::{self, ZwpKeyboardShortcutsInhibitorV1},
};

use crate::bridge::Value;
use crate::flutter_sys::FlutterPlatformMessageResponseHandle;
use crate::wayland::WaylandState;

#[derive(Debug, Clone)]
pub struct KeyboardShortcutsInhibitorData {
    pub id: u64,
}

pub struct KeyboardShortcutsInhibitorState {
    pub inhibitor: ZwpKeyboardShortcutsInhibitorV1,
    pub view_id: i64,
    pub active: bool,
}

pub struct KeyboardShortcutsInhibitState {
    pub manager: Option<ZwpKeyboardShortcutsInhibitManagerV1>,
    pub inhibitors: HashMap<u64, KeyboardShortcutsInhibitorState>,
    pub next_inhibitor_id: u64,
}

impl KeyboardShortcutsInhibitState {
    pub fn new(manager: Option<ZwpKeyboardShortcutsInhibitManagerV1>) -> Self {
        Self {
            manager,
            inhibitors: HashMap::new(),
            next_inhibitor_id: 1,
        }
    }

    pub fn supported(&self) -> bool {
        self.manager.is_some()
    }
}

impl WaylandState {
    pub fn handle_keyboard_shortcuts_inhibit_get_info(
        &self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let inhibitors = Value::List(
            self.keyboard_shortcuts_inhibit
                .inhibitors
                .iter()
                .map(|(&id, state)| {
                    Value::Map(vec![
                        (Value::String("id".into()), Value::Int(id as i64)),
                        (Value::String("viewId".into()), Value::Int(state.view_id)),
                        (Value::String("active".into()), Value::Bool(state.active)),
                    ])
                })
                .collect(),
        );
        self.respond(
            response_handle,
            Value::Map(vec![
                (
                    Value::String("supported".into()),
                    Value::Bool(self.keyboard_shortcuts_inhibit.supported()),
                ),
                (
                    Value::String("version".into()),
                    Value::Int(
                        self.keyboard_shortcuts_inhibit
                            .manager
                            .as_ref()
                            .map(|manager| manager.version() as i64)
                            .unwrap_or(0),
                    ),
                ),
                (Value::String("inhibitors".into()), inhibitors),
            ]),
        );
    }

    pub fn handle_keyboard_shortcuts_inhibit_inhibit_shortcuts(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let view_id = args
            .get_map_value("viewId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0);
        let Some(manager) = self.keyboard_shortcuts_inhibit.manager.clone() else {
            self.respond_error(
                response_handle,
                "UNSUPPORTED",
                "zwp_keyboard_shortcuts_inhibit_manager_v1 is not supported by compositor",
            );
            return;
        };
        let Some(surface) = self.surfaces.get(view_id) else {
            self.respond_error(response_handle, "NOT_FOUND", "Surface not found");
            return;
        };
        let Some(seat) = self.seat.clone() else {
            self.respond_error(
                response_handle,
                "NOT_FOUND",
                "No wl_seat available for keyboard shortcuts inhibitor",
            );
            return;
        };

        let id = self.keyboard_shortcuts_inhibit.next_inhibitor_id;
        self.keyboard_shortcuts_inhibit.next_inhibitor_id += 1;
        let inhibitor = manager.inhibit_shortcuts(
            surface.wl_surface(),
            &seat,
            &self.qh,
            KeyboardShortcutsInhibitorData { id },
        );
        self.keyboard_shortcuts_inhibit.inhibitors.insert(
            id,
            KeyboardShortcutsInhibitorState {
                inhibitor,
                view_id,
                active: false,
            },
        );
        let _ = self.conn.flush();
        self.respond(response_handle, Value::Int(id as i64));
    }

    pub fn handle_keyboard_shortcuts_inhibit_destroy_inhibitor(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let id = args
            .get_map_value("inhibitorId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u64;
        if let Some(state) = self.keyboard_shortcuts_inhibit.inhibitors.remove(&id) {
            state.inhibitor.destroy();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_keyboard_shortcuts_inhibit_destroy_manager(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if let Some(manager) = self.keyboard_shortcuts_inhibit.manager.take() {
            manager.destroy();
        }
        self.destroy_all_keyboard_shortcuts_inhibitors();
        let _ = self.conn.flush();
        self.respond_ok(response_handle);
    }

    pub fn destroy_all_keyboard_shortcuts_inhibitors(&mut self) {
        let inhibitors = std::mem::take(&mut self.keyboard_shortcuts_inhibit.inhibitors);
        for (_, state) in inhibitors {
            state.inhibitor.destroy();
        }
    }

    pub fn cleanup_keyboard_shortcuts_inhibitors(&mut self, view_id: i64) {
        let ids: Vec<u64> = self
            .keyboard_shortcuts_inhibit
            .inhibitors
            .iter()
            .filter_map(|(&id, state)| (state.view_id == view_id).then_some(id))
            .collect();
        for id in ids {
            if let Some(state) = self.keyboard_shortcuts_inhibit.inhibitors.remove(&id) {
                state.inhibitor.destroy();
            }
        }
        let _ = self.conn.flush();
    }
}

impl Dispatch<ZwpKeyboardShortcutsInhibitorV1, KeyboardShortcutsInhibitorData> for WaylandState {
    fn event(
        state: &mut Self,
        _proxy: &ZwpKeyboardShortcutsInhibitorV1,
        event: zwp_keyboard_shortcuts_inhibitor_v1::Event,
        data: &KeyboardShortcutsInhibitorData,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        let (event_name, active) = match event {
            zwp_keyboard_shortcuts_inhibitor_v1::Event::Active => {
                ("keyboardShortcutsInhibit.active", true)
            }
            zwp_keyboard_shortcuts_inhibitor_v1::Event::Inactive => {
                ("keyboardShortcutsInhibit.inactive", false)
            }
            _ => return,
        };
        let Some(entry) = state
            .keyboard_shortcuts_inhibit
            .inhibitors
            .get_mut(&data.id)
        else {
            return;
        };
        entry.active = active;
        let view_id = entry.view_id;
        state.emit(
            event_name,
            Value::Map(vec![
                (
                    Value::String("inhibitorId".into()),
                    Value::Int(data.id as i64),
                ),
                (Value::String("viewId".into()), Value::Int(view_id)),
            ]),
        );
    }
}
