use wayland_client::{Connection, Dispatch, Proxy, QueueHandle};
use wayland_protocols::wp::pointer_warp::v1::client::wp_pointer_warp_v1::WpPointerWarpV1;

use crate::bridge::Value;
use crate::flutter_sys::FlutterPlatformMessageResponseHandle;
use crate::wayland::WaylandState;

pub struct PointerWarpState {
    pub manager: Option<WpPointerWarpV1>,
}

impl PointerWarpState {
    pub fn new(manager: Option<WpPointerWarpV1>) -> Self {
        Self { manager }
    }

    pub fn supported(&self) -> bool {
        self.manager.is_some()
    }
}

impl WaylandState {
    pub fn handle_pointer_warp_get_info(
        &self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        self.respond(
            response_handle,
            Value::Map(vec![
                (
                    Value::String("supported".into()),
                    Value::Bool(self.pointer_warp.supported()),
                ),
                (
                    Value::String("version".into()),
                    Value::Int(
                        self.pointer_warp
                            .manager
                            .as_ref()
                            .map(|manager| manager.version() as i64)
                            .unwrap_or(0),
                    ),
                ),
            ]),
        );
    }

    pub fn handle_pointer_warp_warp(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let Some(manager) = self.pointer_warp.manager.clone() else {
            self.respond_error(
                response_handle,
                "UNSUPPORTED",
                "wp_pointer_warp_v1 is not supported by compositor",
            );
            return;
        };
        let view_id = args
            .get_map_value("viewId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0);
        let Some(surface) = self.surfaces.get(view_id) else {
            self.respond_error(response_handle, "NOT_FOUND", "Surface not found");
            return;
        };
        let Some(pointer) = self.pointer.clone() else {
            self.respond_error(response_handle, "NOT_FOUND", "No wl_pointer available");
            return;
        };
        let x = args
            .get_map_value("x")
            .and_then(|value| value.as_f64())
            .unwrap_or(0.0);
        let y = args
            .get_map_value("y")
            .and_then(|value| value.as_f64())
            .unwrap_or(0.0);
        let serial = args
            .get_map_value("serial")
            .and_then(|value| value.as_i64())
            .map(|value| value as u32)
            .or(self.last_pointer_enter_serial)
            .unwrap_or(0);

        manager.warp_pointer(surface.wl_surface(), &pointer, x, y, serial);
        let _ = self.conn.flush();
        self.respond_ok(response_handle);
    }

    pub fn handle_pointer_warp_destroy(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if let Some(manager) = self.pointer_warp.manager.take() {
            manager.destroy();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }
}

impl Dispatch<WpPointerWarpV1, ()> for WaylandState {
    fn event(
        _state: &mut Self,
        _proxy: &WpPointerWarpV1,
        _event: <WpPointerWarpV1 as Proxy>::Event,
        _data: &(),
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
    }
}
