use std::collections::HashMap;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};

use wayland_client::{Connection, Dispatch, Proxy, QueueHandle};
use wayland_protocols::ext::foreign_toplevel_list::v1::client::{
    ext_foreign_toplevel_handle_v1::{self, ExtForeignToplevelHandleV1},
    ext_foreign_toplevel_list_v1::{self, ExtForeignToplevelListV1},
};

use crate::bridge::Value;
use crate::flutter_sys::FlutterPlatformMessageResponseHandle;
use crate::wayland::WaylandState;

static NEXT_EXT_HANDLE_ID: AtomicU64 = AtomicU64::new(1);

#[derive(Debug, Clone, Default)]
pub struct ExtToplevelSnapshot {
    pub handle_id: u64,
    pub title: Option<String>,
    pub app_id: Option<String>,
    pub identifier: Option<String>,
}

impl ExtToplevelSnapshot {
    pub fn to_value(&self) -> Value {
        Value::Map(vec![
            (
                Value::String("handleId".into()),
                Value::Int(self.handle_id as i64),
            ),
            (
                Value::String("title".into()),
                self.title.clone().map(Value::String).unwrap_or(Value::Null),
            ),
            (
                Value::String("appId".into()),
                self.app_id
                    .clone()
                    .map(Value::String)
                    .unwrap_or(Value::Null),
            ),
            (
                Value::String("identifier".into()),
                self.identifier
                    .clone()
                    .map(Value::String)
                    .unwrap_or(Value::Null),
            ),
        ])
    }
}

#[derive(Debug)]
pub struct ExtToplevelHandleData {
    pub id: u64,
    pub pending: Arc<Mutex<ExtToplevelSnapshot>>,
}

impl Default for ExtToplevelHandleData {
    fn default() -> Self {
        let id = NEXT_EXT_HANDLE_ID.fetch_add(1, Ordering::Relaxed);
        Self {
            id,
            pending: Arc::new(Mutex::new(ExtToplevelSnapshot {
                handle_id: id,
                ..Default::default()
            })),
        }
    }
}

pub struct ExtToplevelHandleState {
    pub handle: ExtForeignToplevelHandleV1,
    pub snapshot: ExtToplevelSnapshot,
}

pub struct ExtForeignToplevelListState {
    pub list: Option<ExtForeignToplevelListV1>,
    pub handles: HashMap<u64, ExtToplevelHandleState>,
    pub finished: bool,
}

impl ExtForeignToplevelListState {
    pub fn new(list: Option<ExtForeignToplevelListV1>) -> Self {
        Self {
            list,
            handles: HashMap::new(),
            finished: false,
        }
    }
}

impl WaylandState {
    pub fn handle_ext_foreign_toplevel_get_list(
        &self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let list = Value::List(
            self.ext_foreign_toplevel
                .handles
                .values()
                .map(|state| state.snapshot.to_value())
                .collect(),
        );
        self.respond(
            response_handle,
            Value::Map(vec![
                (
                    Value::String("supported".into()),
                    Value::Bool(self.ext_foreign_toplevel.list.is_some()),
                ),
                (
                    Value::String("finished".into()),
                    Value::Bool(self.ext_foreign_toplevel.finished),
                ),
                (Value::String("toplevels".into()), list),
            ]),
        );
    }

    pub fn handle_ext_foreign_toplevel_stop(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if let Some(list) = &self.ext_foreign_toplevel.list {
            list.stop();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_ext_foreign_toplevel_destroy_handle(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let handle_id = args
            .get_map_value("handleId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        if let Some(state) = self.ext_foreign_toplevel.handles.remove(&handle_id) {
            state.handle.destroy();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_ext_foreign_toplevel_destroy_list(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        for (_, state) in self.ext_foreign_toplevel.handles.drain() {
            state.handle.destroy();
        }
        if let Some(list) = self.ext_foreign_toplevel.list.take() {
            list.destroy();
        }
        self.ext_foreign_toplevel.finished = false;
        let _ = self.conn.flush();
        self.respond_ok(response_handle);
    }
}

impl Dispatch<ExtForeignToplevelListV1, ()> for WaylandState {
    wayland_client::event_created_child!(WaylandState, ExtForeignToplevelListV1, [
        0 => (ExtForeignToplevelHandleV1, ExtToplevelHandleData::default())
    ]);

    fn event(
        state: &mut Self,
        _proxy: &ExtForeignToplevelListV1,
        event: ext_foreign_toplevel_list_v1::Event,
        _data: &(),
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        match event {
            ext_foreign_toplevel_list_v1::Event::Toplevel { toplevel } => {
                if let Some(data) = toplevel.data::<ExtToplevelHandleData>() {
                    state.emit(
                        "extForeignToplevel.toplevel",
                        Value::Map(vec![(
                            Value::String("handleId".into()),
                            Value::Int(data.id as i64),
                        )]),
                    );
                }
            }
            ext_foreign_toplevel_list_v1::Event::Finished => {
                state.ext_foreign_toplevel.finished = true;
                state.emit("extForeignToplevel.finished", Value::Null);
            }
            _ => {}
        }
    }
}

impl Dispatch<ExtForeignToplevelHandleV1, ExtToplevelHandleData> for WaylandState {
    fn event(
        state: &mut Self,
        proxy: &ExtForeignToplevelHandleV1,
        event: ext_foreign_toplevel_handle_v1::Event,
        data: &ExtToplevelHandleData,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        match event {
            ext_foreign_toplevel_handle_v1::Event::Title { title } => {
                data.pending.lock().unwrap().title = Some(title.clone());
                state.emit(
                    "extForeignToplevel.title",
                    Value::Map(vec![
                        (Value::String("handleId".into()), Value::Int(data.id as i64)),
                        (Value::String("title".into()), Value::String(title)),
                    ]),
                );
            }
            ext_foreign_toplevel_handle_v1::Event::AppId { app_id } => {
                data.pending.lock().unwrap().app_id = Some(app_id.clone());
                state.emit(
                    "extForeignToplevel.appId",
                    Value::Map(vec![
                        (Value::String("handleId".into()), Value::Int(data.id as i64)),
                        (Value::String("appId".into()), Value::String(app_id)),
                    ]),
                );
            }
            ext_foreign_toplevel_handle_v1::Event::Identifier { identifier } => {
                data.pending.lock().unwrap().identifier = Some(identifier.clone());
                state.emit(
                    "extForeignToplevel.identifier",
                    Value::Map(vec![
                        (Value::String("handleId".into()), Value::Int(data.id as i64)),
                        (
                            Value::String("identifier".into()),
                            Value::String(identifier),
                        ),
                    ]),
                );
            }
            ext_foreign_toplevel_handle_v1::Event::Done => {
                let snapshot = data.pending.lock().unwrap().clone();
                state.ext_foreign_toplevel.handles.insert(
                    data.id,
                    ExtToplevelHandleState {
                        handle: proxy.clone(),
                        snapshot: snapshot.clone(),
                    },
                );
                state.emit("extForeignToplevel.done", snapshot.to_value());
            }
            ext_foreign_toplevel_handle_v1::Event::Closed => {
                state.ext_foreign_toplevel.handles.remove(&data.id);
                state.emit(
                    "extForeignToplevel.closed",
                    Value::Map(vec![(
                        Value::String("handleId".into()),
                        Value::Int(data.id as i64),
                    )]),
                );
                proxy.destroy();
            }
            _ => {}
        }
    }
}
