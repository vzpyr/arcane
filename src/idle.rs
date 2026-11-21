use std::collections::HashMap;

use wayland_client::{Connection, Dispatch, Proxy, QueueHandle};
use wayland_protocols::ext::idle_notify::v1::client::{
    ext_idle_notification_v1::{self, ExtIdleNotificationV1},
    ext_idle_notifier_v1::ExtIdleNotifierV1,
};
use wayland_protocols::wp::idle_inhibit::zv1::client::{
    zwp_idle_inhibit_manager_v1::ZwpIdleInhibitManagerV1, zwp_idle_inhibitor_v1::ZwpIdleInhibitorV1,
};

use crate::bridge::Value;
use crate::flutter_sys::FlutterPlatformMessageResponseHandle;
use crate::wayland::WaylandState;

#[derive(Debug, Clone)]
pub struct IdleNotificationData {
    pub id: u64,
}

pub struct IdleNotificationState {
    pub notification: ExtIdleNotificationV1,
    pub timeout: u32,
    pub input_only: bool,
    pub idle: bool,
}

pub struct IdleInhibitorState {
    pub inhibitor: ZwpIdleInhibitorV1,
    pub view_id: i64,
}

pub struct IdleState {
    pub notifier: Option<ExtIdleNotifierV1>,
    pub notifications: HashMap<u64, IdleNotificationState>,
    pub next_notification_id: u64,
    pub inhibit_manager: Option<ZwpIdleInhibitManagerV1>,
    pub inhibitors: HashMap<u64, IdleInhibitorState>,
    pub next_inhibitor_id: u64,
}

impl IdleState {
    pub fn new(
        notifier: Option<ExtIdleNotifierV1>,
        inhibit_manager: Option<ZwpIdleInhibitManagerV1>,
    ) -> Self {
        Self {
            notifier,
            notifications: HashMap::new(),
            next_notification_id: 1,
            inhibit_manager,
            inhibitors: HashMap::new(),
            next_inhibitor_id: 1,
        }
    }
}

impl WaylandState {
    pub fn handle_idle_destroy_notifier(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if let Some(notifier) = self.idle.notifier.take() {
            notifier.destroy();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_idle_destroy_inhibit_manager(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if let Some(manager) = self.idle.inhibit_manager.take() {
            manager.destroy();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_idle_get_info(
        &self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let notifications = Value::List(
            self.idle
                .notifications
                .iter()
                .map(|(&id, state)| {
                    Value::Map(vec![
                        (Value::String("id".into()), Value::Int(id as i64)),
                        (
                            Value::String("timeout".into()),
                            Value::Int(state.timeout as i64),
                        ),
                        (
                            Value::String("inputOnly".into()),
                            Value::Bool(state.input_only),
                        ),
                        (Value::String("idle".into()), Value::Bool(state.idle)),
                    ])
                })
                .collect(),
        );
        let inhibitors = Value::List(
            self.idle
                .inhibitors
                .iter()
                .map(|(&id, state)| {
                    Value::Map(vec![
                        (Value::String("id".into()), Value::Int(id as i64)),
                        (Value::String("viewId".into()), Value::Int(state.view_id)),
                    ])
                })
                .collect(),
        );
        self.respond(
            response_handle,
            Value::Map(vec![
                (
                    Value::String("notificationSupported".into()),
                    Value::Bool(self.idle.notifier.is_some()),
                ),
                (
                    Value::String("inhibitSupported".into()),
                    Value::Bool(self.idle.inhibit_manager.is_some()),
                ),
                (
                    Value::String("notifierVersion".into()),
                    Value::Int(
                        self.idle
                            .notifier
                            .as_ref()
                            .map(|n| n.version() as i64)
                            .unwrap_or(0),
                    ),
                ),
                (Value::String("notifications".into()), notifications),
                (Value::String("inhibitors".into()), inhibitors),
            ]),
        );
    }

    pub fn handle_idle_create_notification(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let timeout = args
            .get_map_value("timeout")
            .and_then(|v| v.as_i64())
            .unwrap_or(0)
            .max(0) as u32;
        let input_only = args
            .get_map_value("inputOnly")
            .and_then(|v| v.as_bool())
            .unwrap_or(false);

        let Some(notifier) = self.idle.notifier.clone() else {
            self.respond_error(
                response_handle,
                "UNSUPPORTED",
                "ext_idle_notifier_v1 is not supported by compositor",
            );
            return;
        };
        let Some(seat) = self.seat.clone() else {
            self.respond_error(
                response_handle,
                "NOT_FOUND",
                "No wl_seat available for idle notification",
            );
            return;
        };

        let id = self.idle.next_notification_id;
        self.idle.next_notification_id += 1;
        let data = IdleNotificationData { id };
        let notification = if input_only && notifier.version() >= 2 {
            notifier.get_input_idle_notification(timeout, &seat, &self.qh, data)
        } else {
            notifier.get_idle_notification(timeout, &seat, &self.qh, data)
        };
        self.idle.notifications.insert(
            id,
            IdleNotificationState {
                notification,
                timeout,
                input_only,
                idle: false,
            },
        );
        let _ = self.conn.flush();
        self.respond(response_handle, Value::Int(id as i64));
    }

    pub fn handle_idle_destroy_notification(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let id = args
            .get_map_value("notificationId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        if let Some(state) = self.idle.notifications.remove(&id) {
            state.notification.destroy();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_idle_create_inhibitor(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let view_id = args
            .get_map_value("viewId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        let Some(manager) = self.idle.inhibit_manager.clone() else {
            self.respond_error(
                response_handle,
                "UNSUPPORTED",
                "zwp_idle_inhibit_manager_v1 is not supported by compositor",
            );
            return;
        };
        let Some(surface) = self.surfaces.get(view_id) else {
            self.respond_error(response_handle, "NOT_FOUND", "Surface not found");
            return;
        };

        let id = self.idle.next_inhibitor_id;
        self.idle.next_inhibitor_id += 1;
        let inhibitor = manager.create_inhibitor(surface.wl_surface(), &self.qh, ());
        self.idle
            .inhibitors
            .insert(id, IdleInhibitorState { inhibitor, view_id });
        let _ = self.conn.flush();
        self.respond(response_handle, Value::Int(id as i64));
    }

    pub fn handle_idle_destroy_inhibitor(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let id = args
            .get_map_value("inhibitorId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        if let Some(state) = self.idle.inhibitors.remove(&id) {
            state.inhibitor.destroy();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }
}

impl Dispatch<ExtIdleNotificationV1, IdleNotificationData> for WaylandState {
    fn event(
        state: &mut Self,
        _proxy: &ExtIdleNotificationV1,
        event: ext_idle_notification_v1::Event,
        data: &IdleNotificationData,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        match event {
            ext_idle_notification_v1::Event::Idled => {
                if let Some(entry) = state.idle.notifications.get_mut(&data.id) {
                    entry.idle = true;
                }
                state.emit(
                    "idle.idled",
                    Value::Map(vec![(
                        Value::String("notificationId".into()),
                        Value::Int(data.id as i64),
                    )]),
                );
            }
            ext_idle_notification_v1::Event::Resumed => {
                if let Some(entry) = state.idle.notifications.get_mut(&data.id) {
                    entry.idle = false;
                }
                state.emit(
                    "idle.resumed",
                    Value::Map(vec![(
                        Value::String("notificationId".into()),
                        Value::Int(data.id as i64),
                    )]),
                );
            }
            _ => {}
        }
    }
}

impl Dispatch<ZwpIdleInhibitorV1, ()> for WaylandState {
    fn event(
        _state: &mut Self,
        _proxy: &ZwpIdleInhibitorV1,
        _event: <ZwpIdleInhibitorV1 as Proxy>::Event,
        _data: &(),
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
    }
}
