use std::collections::HashMap;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use wayland_client::protocol::{wl_output::WlOutput, wl_seat::WlSeat, wl_surface::WlSurface};
use wayland_protocols_wlr::foreign_toplevel::v1::client::{
    zwlr_foreign_toplevel_handle_v1::ZwlrForeignToplevelHandleV1,
    zwlr_foreign_toplevel_manager_v1::ZwlrForeignToplevelManagerV1,
};

use crate::bridge::Value;

static NEXT_HANDLE_ID: AtomicU64 = AtomicU64::new(1);

#[derive(Debug, Clone, Default)]
pub struct ToplevelSnapshot {
    pub handle_id: u64,
    pub title: String,
    pub app_id: String,
    pub outputs: Vec<u32>,
    pub state: Vec<u32>,
    pub maximized: bool,
    pub minimized: bool,
    pub activated: bool,
    pub fullscreen: bool,
    pub parent_handle_id: Option<u64>,
}

impl ToplevelSnapshot {
    pub fn to_value(&self) -> Value {
        let map = vec![
            (
                Value::String("handleId".into()),
                Value::Int(self.handle_id as i64),
            ),
            (
                Value::String("title".into()),
                Value::String(self.title.clone()),
            ),
            (
                Value::String("appId".into()),
                Value::String(self.app_id.clone()),
            ),
            (
                Value::String("outputIds".into()),
                Value::List(
                    self.outputs
                        .iter()
                        .map(|&id| Value::Int(id as i64))
                        .collect(),
                ),
            ),
            (
                Value::String("state".into()),
                Value::List(self.state.iter().map(|&s| Value::Int(s as i64)).collect()),
            ),
            (
                Value::String("maximized".into()),
                Value::Bool(self.maximized),
            ),
            (
                Value::String("minimized".into()),
                Value::Bool(self.minimized),
            ),
            (
                Value::String("activated".into()),
                Value::Bool(self.activated),
            ),
            (
                Value::String("fullscreen".into()),
                Value::Bool(self.fullscreen),
            ),
            (
                Value::String("parentHandleId".into()),
                match self.parent_handle_id {
                    Some(id) => Value::Int(id as i64),
                    None => Value::Null,
                },
            ),
        ];
        Value::Map(map)
    }
}

#[derive(Debug, Clone)]
pub struct ToplevelHandleData {
    pub id: u64,
    pub pending: Arc<Mutex<ToplevelSnapshot>>,
}

impl Default for ToplevelHandleData {
    fn default() -> Self {
        let id = NEXT_HANDLE_ID.fetch_add(1, Ordering::Relaxed);
        Self {
            id,
            pending: Arc::new(Mutex::new(ToplevelSnapshot {
                handle_id: id,
                ..Default::default()
            })),
        }
    }
}

pub struct ForeignToplevelState {
    pub handle: ZwlrForeignToplevelHandleV1,
    pub snapshot: ToplevelSnapshot,
}

pub struct ForeignToplevelManager {
    pub manager: Option<ZwlrForeignToplevelManagerV1>,
    pub toplevels: HashMap<u64, ForeignToplevelState>,
}

impl Default for ForeignToplevelManager {
    fn default() -> Self {
        Self::new(None)
    }
}

impl ForeignToplevelManager {
    pub fn new(manager: Option<ZwlrForeignToplevelManagerV1>) -> Self {
        Self {
            manager,
            toplevels: HashMap::new(),
        }
    }

    pub fn insert_or_update(
        &mut self,
        handle: ZwlrForeignToplevelHandleV1,
        snapshot: ToplevelSnapshot,
    ) {
        let id = snapshot.handle_id;
        self.toplevels
            .insert(id, ForeignToplevelState { handle, snapshot });
    }

    pub fn remove(&mut self, id: u64) -> Option<ForeignToplevelState> {
        self.toplevels.remove(&id)
    }

    pub fn handle(&self, id: u64) -> Option<&ZwlrForeignToplevelHandleV1> {
        self.toplevels.get(&id).map(|state| &state.handle)
    }

    pub fn activate(&self, id: u64, seat: &WlSeat) -> bool {
        match self.handle(id) {
            Some(handle) => {
                handle.activate(seat);
                true
            }
            None => false,
        }
    }

    pub fn close(&self, id: u64) -> bool {
        match self.handle(id) {
            Some(handle) => {
                handle.close();
                true
            }
            None => false,
        }
    }

    pub fn set_maximized(&self, id: u64) -> bool {
        match self.handle(id) {
            Some(handle) => {
                handle.set_maximized();
                true
            }
            None => false,
        }
    }

    pub fn unset_maximized(&self, id: u64) -> bool {
        match self.handle(id) {
            Some(handle) => {
                handle.unset_maximized();
                true
            }
            None => false,
        }
    }

    pub fn set_minimized(&self, id: u64) -> bool {
        match self.handle(id) {
            Some(handle) => {
                handle.set_minimized();
                true
            }
            None => false,
        }
    }

    pub fn unset_minimized(&self, id: u64) -> bool {
        match self.handle(id) {
            Some(handle) => {
                handle.unset_minimized();
                true
            }
            None => false,
        }
    }

    pub fn set_fullscreen(&self, id: u64, output: Option<&WlOutput>) -> bool {
        match self.handle(id) {
            Some(handle) => {
                handle.set_fullscreen(output);
                true
            }
            None => false,
        }
    }

    pub fn unset_fullscreen(&self, id: u64) -> bool {
        match self.handle(id) {
            Some(handle) => {
                handle.unset_fullscreen();
                true
            }
            None => false,
        }
    }

    pub fn set_rectangle(
        &self,
        id: u64,
        surface: &WlSurface,
        x: i32,
        y: i32,
        width: i32,
        height: i32,
    ) -> bool {
        match self.handle(id) {
            Some(handle) => {
                handle.set_rectangle(surface, x, y, width, height);
                true
            }
            None => false,
        }
    }

    pub fn destroy(&mut self, id: u64) -> bool {
        match self.toplevels.remove(&id) {
            Some(state) => {
                state.handle.destroy();
                true
            }
            None => false,
        }
    }

    pub fn stop(&mut self) {
        if let Some(manager) = self.manager.take() {
            manager.stop();
        }
        self.clear();
    }

    pub fn clear(&mut self) {
        for (_, state) in self.toplevels.drain() {
            state.handle.destroy();
        }
    }
}
