use std::collections::HashMap;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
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

    pub fn clear(&mut self) {
        for (_, state) in self.toplevels.drain() {
            state.handle.destroy();
        }
    }
}
