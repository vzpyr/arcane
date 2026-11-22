use std::collections::HashMap;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};

use wayland_client::{Connection, Dispatch, Proxy, QueueHandle};
use wayland_protocols::ext::workspace::v1::client::{
    ext_workspace_group_handle_v1::{self, ExtWorkspaceGroupHandleV1},
    ext_workspace_handle_v1::{self, ExtWorkspaceHandleV1},
    ext_workspace_manager_v1::{self, ExtWorkspaceManagerV1},
};

use crate::bridge::Value;
use crate::flutter_sys::FlutterPlatformMessageResponseHandle;
use crate::wayland::WaylandState;

static NEXT_WORKSPACE_OBJECT_ID: AtomicU64 = AtomicU64::new(1);

#[derive(Debug, Clone, Default)]
pub struct WorkspaceGroupSnapshot {
    pub group_id: u64,
    pub capabilities: u32,
    pub output_ids: Vec<i64>,
    pub workspace_ids: Vec<u64>,
}

impl WorkspaceGroupSnapshot {
    pub fn to_value(&self) -> Value {
        Value::Map(vec![
            (
                Value::String("groupId".into()),
                Value::Int(self.group_id as i64),
            ),
            (
                Value::String("capabilities".into()),
                Value::Int(self.capabilities as i64),
            ),
            (
                Value::String("outputIds".into()),
                Value::List(self.output_ids.iter().map(|&id| Value::Int(id)).collect()),
            ),
            (
                Value::String("workspaceIds".into()),
                Value::List(
                    self.workspace_ids
                        .iter()
                        .map(|&id| Value::Int(id as i64))
                        .collect(),
                ),
            ),
        ])
    }
}

#[derive(Debug, Clone, Default)]
pub struct WorkspaceSnapshot {
    pub workspace_id: u64,
    pub id: Option<String>,
    pub name: Option<String>,
    pub coordinates: Vec<u32>,
    pub state: u32,
    pub capabilities: u32,
}

impl WorkspaceSnapshot {
    pub fn to_value(&self) -> Value {
        Value::Map(vec![
            (
                Value::String("workspaceId".into()),
                Value::Int(self.workspace_id as i64),
            ),
            (
                Value::String("id".into()),
                self.id.clone().map(Value::String).unwrap_or(Value::Null),
            ),
            (
                Value::String("name".into()),
                self.name.clone().map(Value::String).unwrap_or(Value::Null),
            ),
            (
                Value::String("coordinates".into()),
                Value::List(
                    self.coordinates
                        .iter()
                        .map(|&coordinate| Value::Int(coordinate as i64))
                        .collect(),
                ),
            ),
            (Value::String("state".into()), Value::Int(self.state as i64)),
            (
                Value::String("capabilities".into()),
                Value::Int(self.capabilities as i64),
            ),
        ])
    }
}

#[derive(Debug)]
pub struct WorkspaceGroupData {
    pub id: u64,
    pub pending: Arc<Mutex<WorkspaceGroupSnapshot>>,
}

impl Default for WorkspaceGroupData {
    fn default() -> Self {
        let id = NEXT_WORKSPACE_OBJECT_ID.fetch_add(1, Ordering::Relaxed);
        Self {
            id,
            pending: Arc::new(Mutex::new(WorkspaceGroupSnapshot {
                group_id: id,
                ..Default::default()
            })),
        }
    }
}

#[derive(Debug)]
pub struct WorkspaceData {
    pub id: u64,
    pub pending: Arc<Mutex<WorkspaceSnapshot>>,
}

impl Default for WorkspaceData {
    fn default() -> Self {
        let id = NEXT_WORKSPACE_OBJECT_ID.fetch_add(1, Ordering::Relaxed);
        Self {
            id,
            pending: Arc::new(Mutex::new(WorkspaceSnapshot {
                workspace_id: id,
                ..Default::default()
            })),
        }
    }
}

pub struct WorkspaceGroupState {
    pub group: ExtWorkspaceGroupHandleV1,
    pub snapshot: WorkspaceGroupSnapshot,
}

pub struct WorkspaceHandleState {
    pub workspace: ExtWorkspaceHandleV1,
    pub snapshot: WorkspaceSnapshot,
}

pub struct ExtWorkspaceState {
    pub manager: Option<ExtWorkspaceManagerV1>,
    pub groups: HashMap<u64, WorkspaceGroupState>,
    pub workspaces: HashMap<u64, WorkspaceHandleState>,
    pub finished: bool,
}

impl ExtWorkspaceState {
    pub fn new(manager: Option<ExtWorkspaceManagerV1>) -> Self {
        Self {
            manager,
            groups: HashMap::new(),
            workspaces: HashMap::new(),
            finished: false,
        }
    }

    pub fn supported(&self) -> bool {
        self.manager.is_some()
    }
}

fn parse_coordinates(raw: &[u8]) -> Vec<u32> {
    raw.as_chunks::<4>()
        .0
        .iter()
        .map(|chunk| u32::from_ne_bytes(*chunk))
        .collect()
}

impl WaylandState {
    pub fn handle_ext_workspace_get_info(
        &self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let groups = Value::List(
            self.ext_workspace
                .groups
                .values()
                .map(|state| state.snapshot.to_value())
                .collect(),
        );
        let workspaces = Value::List(
            self.ext_workspace
                .workspaces
                .values()
                .map(|state| state.snapshot.to_value())
                .collect(),
        );
        self.respond(
            response_handle,
            Value::Map(vec![
                (
                    Value::String("supported".into()),
                    Value::Bool(self.ext_workspace.supported()),
                ),
                (
                    Value::String("version".into()),
                    Value::Int(
                        self.ext_workspace
                            .manager
                            .as_ref()
                            .map(|manager| manager.version() as i64)
                            .unwrap_or(0),
                    ),
                ),
                (
                    Value::String("finished".into()),
                    Value::Bool(self.ext_workspace.finished),
                ),
                (Value::String("groups".into()), groups),
                (Value::String("workspaces".into()), workspaces),
            ]),
        );
    }

    pub fn handle_ext_workspace_commit(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if let Some(manager) = &self.ext_workspace.manager {
            manager.commit();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_ext_workspace_stop(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if let Some(manager) = &self.ext_workspace.manager {
            manager.stop();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_ext_workspace_destroy_group(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let group_id = args
            .get_map_value("groupId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u64;
        if let Some(state) = self.ext_workspace.groups.remove(&group_id) {
            state.group.destroy();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_ext_workspace_create_workspace(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let group_id = args
            .get_map_value("groupId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u64;
        let name = args
            .get_map_value("name")
            .and_then(|value| value.as_str())
            .unwrap_or("")
            .to_string();
        let Some(state) = self.ext_workspace.groups.get(&group_id) else {
            self.respond_error(response_handle, "NOT_FOUND", "Workspace group not found");
            return;
        };
        state.group.create_workspace(name);
        let _ = self.conn.flush();
        self.respond_ok(response_handle);
    }

    pub fn handle_ext_workspace_destroy_workspace(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let workspace_id = args
            .get_map_value("workspaceId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u64;
        if let Some(state) = self.ext_workspace.workspaces.remove(&workspace_id) {
            state.workspace.destroy();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_ext_workspace_activate(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let workspace_id = args
            .get_map_value("workspaceId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u64;
        if let Some(state) = self.ext_workspace.workspaces.get(&workspace_id) {
            state.workspace.activate();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_ext_workspace_deactivate(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let workspace_id = args
            .get_map_value("workspaceId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u64;
        if let Some(state) = self.ext_workspace.workspaces.get(&workspace_id) {
            state.workspace.deactivate();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_ext_workspace_assign(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let workspace_id = args
            .get_map_value("workspaceId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u64;
        let group_id = args
            .get_map_value("groupId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u64;
        let Some(group) = self
            .ext_workspace
            .groups
            .get(&group_id)
            .map(|state| state.group.clone())
        else {
            self.respond_error(response_handle, "NOT_FOUND", "Workspace group not found");
            return;
        };
        if let Some(state) = self.ext_workspace.workspaces.get(&workspace_id) {
            state.workspace.assign(&group);
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_ext_workspace_remove(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let workspace_id = args
            .get_map_value("workspaceId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u64;
        if let Some(state) = self.ext_workspace.workspaces.get(&workspace_id) {
            state.workspace.remove();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }
}

impl Dispatch<ExtWorkspaceManagerV1, ()> for WaylandState {
    wayland_client::event_created_child!(WaylandState, ExtWorkspaceManagerV1, [
        0 => (ExtWorkspaceGroupHandleV1, WorkspaceGroupData::default()),
        1 => (ExtWorkspaceHandleV1, WorkspaceData::default())
    ]);

    fn event(
        state: &mut Self,
        _proxy: &ExtWorkspaceManagerV1,
        event: ext_workspace_manager_v1::Event,
        _data: &(),
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        match event {
            ext_workspace_manager_v1::Event::WorkspaceGroup { workspace_group } => {
                if let Some(data) = workspace_group.data::<WorkspaceGroupData>() {
                    let snapshot = data.pending.lock().unwrap().clone();
                    state.ext_workspace.groups.insert(
                        data.id,
                        WorkspaceGroupState {
                            group: workspace_group.clone(),
                            snapshot,
                        },
                    );
                    state.emit(
                        "extWorkspace.workspaceGroup",
                        Value::Map(vec![(
                            Value::String("groupId".into()),
                            Value::Int(data.id as i64),
                        )]),
                    );
                }
            }
            ext_workspace_manager_v1::Event::Workspace { workspace } => {
                if let Some(data) = workspace.data::<WorkspaceData>() {
                    let snapshot = data.pending.lock().unwrap().clone();
                    state.ext_workspace.workspaces.insert(
                        data.id,
                        WorkspaceHandleState {
                            workspace: workspace.clone(),
                            snapshot,
                        },
                    );
                    state.emit(
                        "extWorkspace.workspace",
                        Value::Map(vec![(
                            Value::String("workspaceId".into()),
                            Value::Int(data.id as i64),
                        )]),
                    );
                }
            }
            ext_workspace_manager_v1::Event::Done => {
                for state_entry in state.ext_workspace.groups.values_mut() {
                    if let Some(data) = state_entry.group.data::<WorkspaceGroupData>() {
                        state_entry.snapshot = data.pending.lock().unwrap().clone();
                    }
                }
                for state_entry in state.ext_workspace.workspaces.values_mut() {
                    if let Some(data) = state_entry.workspace.data::<WorkspaceData>() {
                        state_entry.snapshot = data.pending.lock().unwrap().clone();
                    }
                }
                let groups = Value::List(
                    state
                        .ext_workspace
                        .groups
                        .values()
                        .map(|state| state.snapshot.to_value())
                        .collect(),
                );
                let workspaces = Value::List(
                    state
                        .ext_workspace
                        .workspaces
                        .values()
                        .map(|state| state.snapshot.to_value())
                        .collect(),
                );
                state.emit(
                    "extWorkspace.done",
                    Value::Map(vec![
                        (Value::String("groups".into()), groups),
                        (Value::String("workspaces".into()), workspaces),
                    ]),
                );
            }
            ext_workspace_manager_v1::Event::Finished => {
                state.ext_workspace.finished = true;
                state.emit("extWorkspace.finished", Value::Null);
            }
            _ => {}
        }
    }
}

impl Dispatch<ExtWorkspaceGroupHandleV1, WorkspaceGroupData> for WaylandState {
    fn event(
        state: &mut Self,
        proxy: &ExtWorkspaceGroupHandleV1,
        event: ext_workspace_group_handle_v1::Event,
        data: &WorkspaceGroupData,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        match event {
            ext_workspace_group_handle_v1::Event::Capabilities { capabilities } => {
                let capabilities: u32 = capabilities.into();
                data.pending.lock().unwrap().capabilities = capabilities;
                if let Some(entry) = state.ext_workspace.groups.get_mut(&data.id) {
                    entry.snapshot.capabilities = capabilities;
                }
                state.emit(
                    "extWorkspaceGroup.capabilities",
                    Value::Map(vec![
                        (Value::String("groupId".into()), Value::Int(data.id as i64)),
                        (
                            Value::String("capabilities".into()),
                            Value::Int(capabilities as i64),
                        ),
                    ]),
                );
            }
            ext_workspace_group_handle_v1::Event::OutputEnter { output } => {
                if let Some(info) = state.output_state.info(&output) {
                    let mut pending = data.pending.lock().unwrap();
                    if !pending.output_ids.contains(&(info.id as i64)) {
                        pending.output_ids.push(info.id as i64);
                    }
                    let snapshot = pending.clone();
                    drop(pending);
                    if let Some(entry) = state.ext_workspace.groups.get_mut(&data.id) {
                        entry.snapshot = snapshot;
                    }
                    state.emit(
                        "extWorkspaceGroup.outputEnter",
                        Value::Map(vec![
                            (Value::String("groupId".into()), Value::Int(data.id as i64)),
                            (Value::String("outputId".into()), Value::Int(info.id as i64)),
                        ]),
                    );
                }
            }
            ext_workspace_group_handle_v1::Event::OutputLeave { output } => {
                if let Some(info) = state.output_state.info(&output) {
                    let mut pending = data.pending.lock().unwrap();
                    pending.output_ids.retain(|&id| id != info.id as i64);
                    let snapshot = pending.clone();
                    drop(pending);
                    if let Some(entry) = state.ext_workspace.groups.get_mut(&data.id) {
                        entry.snapshot = snapshot;
                    }
                    state.emit(
                        "extWorkspaceGroup.outputLeave",
                        Value::Map(vec![
                            (Value::String("groupId".into()), Value::Int(data.id as i64)),
                            (Value::String("outputId".into()), Value::Int(info.id as i64)),
                        ]),
                    );
                }
            }
            ext_workspace_group_handle_v1::Event::WorkspaceEnter { workspace } => {
                if let Some(workspace_data) = workspace.data::<WorkspaceData>() {
                    let workspace_id = workspace_data.id;
                    let mut pending = data.pending.lock().unwrap();
                    if !pending.workspace_ids.contains(&workspace_id) {
                        pending.workspace_ids.push(workspace_id);
                    }
                    let snapshot = pending.clone();
                    drop(pending);
                    if let Some(entry) = state.ext_workspace.groups.get_mut(&data.id) {
                        entry.snapshot = snapshot;
                    }
                    state.emit(
                        "extWorkspaceGroup.workspaceEnter",
                        Value::Map(vec![
                            (Value::String("groupId".into()), Value::Int(data.id as i64)),
                            (
                                Value::String("workspaceId".into()),
                                Value::Int(workspace_id as i64),
                            ),
                        ]),
                    );
                }
            }
            ext_workspace_group_handle_v1::Event::WorkspaceLeave { workspace } => {
                if let Some(workspace_data) = workspace.data::<WorkspaceData>() {
                    let workspace_id = workspace_data.id;
                    let mut pending = data.pending.lock().unwrap();
                    pending.workspace_ids.retain(|&id| id != workspace_id);
                    let snapshot = pending.clone();
                    drop(pending);
                    if let Some(entry) = state.ext_workspace.groups.get_mut(&data.id) {
                        entry.snapshot = snapshot;
                    }
                    state.emit(
                        "extWorkspaceGroup.workspaceLeave",
                        Value::Map(vec![
                            (Value::String("groupId".into()), Value::Int(data.id as i64)),
                            (
                                Value::String("workspaceId".into()),
                                Value::Int(workspace_id as i64),
                            ),
                        ]),
                    );
                }
            }
            ext_workspace_group_handle_v1::Event::Removed => {
                state.ext_workspace.groups.remove(&data.id);
                state.emit(
                    "extWorkspaceGroup.removed",
                    Value::Map(vec![(
                        Value::String("groupId".into()),
                        Value::Int(data.id as i64),
                    )]),
                );
                proxy.destroy();
            }
            _ => {}
        }
    }
}

impl Dispatch<ExtWorkspaceHandleV1, WorkspaceData> for WaylandState {
    fn event(
        state: &mut Self,
        proxy: &ExtWorkspaceHandleV1,
        event: ext_workspace_handle_v1::Event,
        data: &WorkspaceData,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        match event {
            ext_workspace_handle_v1::Event::Id { id } => {
                data.pending.lock().unwrap().id = Some(id.clone());
                if let Some(entry) = state.ext_workspace.workspaces.get_mut(&data.id) {
                    entry.snapshot.id = Some(id.clone());
                }
                state.emit(
                    "extWorkspaceHandle.id",
                    Value::Map(vec![
                        (
                            Value::String("workspaceId".into()),
                            Value::Int(data.id as i64),
                        ),
                        (Value::String("id".into()), Value::String(id)),
                    ]),
                );
            }
            ext_workspace_handle_v1::Event::Name { name } => {
                data.pending.lock().unwrap().name = Some(name.clone());
                if let Some(entry) = state.ext_workspace.workspaces.get_mut(&data.id) {
                    entry.snapshot.name = Some(name.clone());
                }
                state.emit(
                    "extWorkspaceHandle.name",
                    Value::Map(vec![
                        (
                            Value::String("workspaceId".into()),
                            Value::Int(data.id as i64),
                        ),
                        (Value::String("name".into()), Value::String(name)),
                    ]),
                );
            }
            ext_workspace_handle_v1::Event::Coordinates { coordinates } => {
                let parsed = parse_coordinates(&coordinates);
                data.pending.lock().unwrap().coordinates = parsed.clone();
                if let Some(entry) = state.ext_workspace.workspaces.get_mut(&data.id) {
                    entry.snapshot.coordinates = parsed.clone();
                }
                state.emit(
                    "extWorkspaceHandle.coordinates",
                    Value::Map(vec![
                        (
                            Value::String("workspaceId".into()),
                            Value::Int(data.id as i64),
                        ),
                        (
                            Value::String("coordinates".into()),
                            Value::List(
                                parsed
                                    .iter()
                                    .map(|&coordinate| Value::Int(coordinate as i64))
                                    .collect(),
                            ),
                        ),
                    ]),
                );
            }
            ext_workspace_handle_v1::Event::State {
                state: workspace_state,
            } => {
                let workspace_state: u32 = workspace_state.into();
                data.pending.lock().unwrap().state = workspace_state;
                if let Some(entry) = state.ext_workspace.workspaces.get_mut(&data.id) {
                    entry.snapshot.state = workspace_state;
                }
                state.emit(
                    "extWorkspaceHandle.state",
                    Value::Map(vec![
                        (
                            Value::String("workspaceId".into()),
                            Value::Int(data.id as i64),
                        ),
                        (
                            Value::String("state".into()),
                            Value::Int(workspace_state as i64),
                        ),
                    ]),
                );
            }
            ext_workspace_handle_v1::Event::Capabilities { capabilities } => {
                let capabilities: u32 = capabilities.into();
                data.pending.lock().unwrap().capabilities = capabilities;
                if let Some(entry) = state.ext_workspace.workspaces.get_mut(&data.id) {
                    entry.snapshot.capabilities = capabilities;
                }
                state.emit(
                    "extWorkspaceHandle.capabilities",
                    Value::Map(vec![
                        (
                            Value::String("workspaceId".into()),
                            Value::Int(data.id as i64),
                        ),
                        (
                            Value::String("capabilities".into()),
                            Value::Int(capabilities as i64),
                        ),
                    ]),
                );
            }
            ext_workspace_handle_v1::Event::Removed => {
                state.ext_workspace.workspaces.remove(&data.id);
                state.emit(
                    "extWorkspaceHandle.removed",
                    Value::Map(vec![(
                        Value::String("workspaceId".into()),
                        Value::Int(data.id as i64),
                    )]),
                );
                proxy.destroy();
            }
            _ => {}
        }
    }
}
