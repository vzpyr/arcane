use std::collections::HashMap;
use std::os::fd::BorrowedFd;
use std::sync::{Arc, Mutex};

use wayland_client::{Connection, Dispatch, Proxy, QueueHandle};
use wayland_protocols::ext::data_control::v1::client::{
    ext_data_control_device_v1::{self, ExtDataControlDeviceV1},
    ext_data_control_manager_v1::ExtDataControlManagerV1,
    ext_data_control_offer_v1::{self, ExtDataControlOfferV1},
    ext_data_control_source_v1::{self, ExtDataControlSourceV1},
};

use crate::bridge::Value;
use crate::clipboard::{MimeData, create_pipe, read_pipe_bytes, write_mime_data};
use crate::flutter_sys::FlutterPlatformMessageResponseHandle;
use crate::wayland::WaylandState;

#[derive(Debug, Clone, Default)]
pub struct ExtDataControlOfferData {
    pub id: Arc<Mutex<u64>>,
    pub mime_types: Arc<Mutex<Vec<String>>>,
}

#[derive(Debug, Default)]
pub struct ExtDataControlSourceData {
    pub id: u64,
    pub mime_data: MimeData,
}

pub struct ExtDataControlSourceState {
    pub source: ExtDataControlSourceV1,
    pub mime_data: MimeData,
}

pub struct ExtDataControlOfferState {
    pub offer: ExtDataControlOfferV1,
    pub mime_types: Arc<Mutex<Vec<String>>>,
}

pub struct ExtDataControlState {
    pub manager: Option<ExtDataControlManagerV1>,
    pub device: Option<ExtDataControlDeviceV1>,
    pub sources: HashMap<u64, ExtDataControlSourceState>,
    pub offers: HashMap<u64, ExtDataControlOfferState>,
    pub current_offer: Option<ExtDataControlOfferV1>,
    pub current_offer_id: Option<u64>,
    pub primary_offer: Option<ExtDataControlOfferV1>,
    pub primary_offer_id: Option<u64>,
    pub next_object_id: u64,
}

impl ExtDataControlState {
    pub fn new(manager: Option<ExtDataControlManagerV1>) -> Self {
        Self {
            manager,
            device: None,
            sources: HashMap::new(),
            offers: HashMap::new(),
            current_offer: None,
            current_offer_id: None,
            primary_offer: None,
            primary_offer_id: None,
            next_object_id: 1,
        }
    }

    pub fn supported(&self) -> bool {
        self.manager.is_some()
    }
}

impl WaylandState {
    pub fn ensure_ext_data_control_device(&mut self, qh: &QueueHandle<Self>) {
        if self.ext_data_control.device.is_some() {
            return;
        }
        let Some(manager) = self.ext_data_control.manager.clone() else {
            return;
        };
        let Some(seat) = self.seat.clone() else {
            return;
        };
        self.ext_data_control.device = Some(manager.get_data_device(&seat, qh, ()));
        let _ = self.conn.flush();
    }

    pub fn handle_ext_data_control_get_info(
        &self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let offers = Value::List(
            self.ext_data_control
                .offers
                .iter()
                .map(|(&id, state)| {
                    Value::Map(vec![
                        (Value::String("offerId".into()), Value::Int(id as i64)),
                        (
                            Value::String("mimeTypes".into()),
                            Value::List(
                                state
                                    .mime_types
                                    .lock()
                                    .unwrap()
                                    .iter()
                                    .cloned()
                                    .map(Value::String)
                                    .collect(),
                            ),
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
                    Value::Bool(self.ext_data_control.supported()),
                ),
                (
                    Value::String("version".into()),
                    Value::Int(
                        self.ext_data_control
                            .manager
                            .as_ref()
                            .map(|manager| manager.version() as i64)
                            .unwrap_or(0),
                    ),
                ),
                (
                    Value::String("deviceCreated".into()),
                    Value::Bool(self.ext_data_control.device.is_some()),
                ),
                (
                    Value::String("currentOfferId".into()),
                    self.ext_data_control
                        .current_offer_id
                        .map(|id| Value::Int(id as i64))
                        .unwrap_or(Value::Null),
                ),
                (
                    Value::String("primaryOfferId".into()),
                    self.ext_data_control
                        .primary_offer_id
                        .map(|id| Value::Int(id as i64))
                        .unwrap_or(Value::Null),
                ),
                (Value::String("offers".into()), offers),
            ]),
        );
    }

    pub fn handle_ext_data_control_get_device(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if self.ext_data_control.manager.is_none() {
            self.respond_error(
                response_handle,
                "UNSUPPORTED",
                "ext_data_control_manager_v1 is not supported by compositor",
            );
            return;
        }
        if self.seat.is_none() {
            self.respond_error(
                response_handle,
                "NOT_FOUND",
                "No wl_seat available for data control",
            );
            return;
        }
        let qh = self.qh.clone();
        self.ensure_ext_data_control_device(&qh);
        self.respond_ok(response_handle);
    }

    pub fn handle_ext_data_control_destroy_device(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if let Some(device) = self.ext_data_control.device.take() {
            device.destroy();
        }
        if let Some(offer) = self.ext_data_control.current_offer.take() {
            offer.destroy();
        }
        if let Some(offer) = self.ext_data_control.primary_offer.take() {
            offer.destroy();
        }
        if let Some(offer_id) = self.ext_data_control.current_offer_id.take() {
            self.ext_data_control.offers.remove(&offer_id);
        }
        if let Some(offer_id) = self.ext_data_control.primary_offer_id.take() {
            self.ext_data_control.offers.remove(&offer_id);
        }
        for (_, state) in self.ext_data_control.offers.drain() {
            state.offer.destroy();
        }
        let _ = self.conn.flush();
        self.respond_ok(response_handle);
    }

    pub fn handle_ext_data_control_destroy_manager(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        self.handle_ext_data_control_destroy_device(response_handle);
        for (_, state) in self.ext_data_control.sources.drain() {
            state.source.destroy();
        }
        if let Some(manager) = self.ext_data_control.manager.take() {
            manager.destroy();
        }
        let _ = self.conn.flush();
    }

    pub fn handle_ext_data_control_create_source(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let Some(manager) = self.ext_data_control.manager.clone() else {
            self.respond_error(
                response_handle,
                "UNSUPPORTED",
                "ext_data_control_manager_v1 is not supported by compositor",
            );
            return;
        };
        let id = self.ext_data_control.next_object_id;
        self.ext_data_control.next_object_id += 1;
        let mime_data: MimeData = Arc::new(Mutex::new(HashMap::new()));
        let source = manager.create_data_source(
            &self.qh,
            ExtDataControlSourceData {
                id,
                mime_data: mime_data.clone(),
            },
        );
        self.ext_data_control
            .sources
            .insert(id, ExtDataControlSourceState { source, mime_data });
        let _ = self.conn.flush();
        self.respond(response_handle, Value::Int(id as i64));
    }

    pub fn handle_ext_data_control_source_offer(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let source_id = args
            .get_map_value("sourceId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u64;
        let mime = args
            .get_map_value("mimeType")
            .and_then(|value| value.as_str())
            .unwrap_or("");
        if let Some(state) = self.ext_data_control.sources.get(&source_id) {
            state.source.offer(mime.to_string());
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_ext_data_control_source_set_data(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let source_id = args
            .get_map_value("sourceId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u64;
        let mime = args
            .get_map_value("mimeType")
            .and_then(|value| value.as_str())
            .unwrap_or("")
            .to_string();
        if let Some(Value::Uint8List(bytes)) = args.get_map_value("bytes")
            && let Some(state) = self.ext_data_control.sources.get(&source_id)
        {
            state.mime_data.lock().unwrap().insert(mime, bytes.clone());
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_ext_data_control_source_destroy(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let source_id = args
            .get_map_value("sourceId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u64;
        if let Some(state) = self.ext_data_control.sources.remove(&source_id) {
            state.source.destroy();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_ext_data_control_set_selection(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let source_id = args
            .get_map_value("sourceId")
            .and_then(|value| value.as_i64())
            .map(|value| value as u64);
        let source = source_id
            .and_then(|id| self.ext_data_control.sources.get(&id))
            .map(|state| state.source.clone());
        if let Some(device) = &self.ext_data_control.device {
            device.set_selection(source.as_ref());
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_ext_data_control_set_primary_selection(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let source_id = args
            .get_map_value("sourceId")
            .and_then(|value| value.as_i64())
            .map(|value| value as u64);
        let source = source_id
            .and_then(|id| self.ext_data_control.sources.get(&id))
            .map(|state| state.source.clone());
        if let Some(device) = &self.ext_data_control.device {
            device.set_primary_selection(source.as_ref());
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_ext_data_control_offer_receive(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let offer_id = args
            .get_map_value("offerId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u64;
        let mime = args
            .get_map_value("mimeType")
            .and_then(|value| value.as_str())
            .unwrap_or("")
            .to_string();
        let Some(state) = self.ext_data_control.offers.get(&offer_id) else {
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

    pub fn handle_ext_data_control_offer_destroy(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let offer_id = args
            .get_map_value("offerId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u64;
        if let Some(state) = self.ext_data_control.offers.remove(&offer_id) {
            state.offer.destroy();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }
}

impl Dispatch<ExtDataControlDeviceV1, ()> for WaylandState {
    wayland_client::event_created_child!(WaylandState, ExtDataControlDeviceV1, [
        0 => (ExtDataControlOfferV1, ExtDataControlOfferData::default())
    ]);

    fn event(
        state: &mut Self,
        _proxy: &ExtDataControlDeviceV1,
        event: ext_data_control_device_v1::Event,
        _data: &(),
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        match event {
            ext_data_control_device_v1::Event::DataOffer { id } => {
                let offer_id = state.ext_data_control.next_object_id;
                state.ext_data_control.next_object_id += 1;
                let mime_types = if let Some(offer_data) = id.data::<ExtDataControlOfferData>() {
                    *offer_data.id.lock().unwrap() = offer_id;
                    offer_data.mime_types.clone()
                } else {
                    Arc::new(Mutex::new(Vec::new()))
                };
                state.ext_data_control.offers.insert(
                    offer_id,
                    ExtDataControlOfferState {
                        offer: id.clone(),
                        mime_types,
                    },
                );
                state.emit(
                    "extDataControl.dataOffer",
                    Value::Map(vec![(
                        Value::String("offerId".into()),
                        Value::Int(offer_id as i64),
                    )]),
                );
            }
            ext_data_control_device_v1::Event::Selection { id } => {
                if let Some(previous) = state.ext_data_control.current_offer.take() {
                    previous.destroy();
                }
                if let Some(previous_id) = state.ext_data_control.current_offer_id.take() {
                    state.ext_data_control.offers.remove(&previous_id);
                }
                let offer_id = id.as_ref().and_then(|offer| {
                    offer
                        .data::<ExtDataControlOfferData>()
                        .map(|offer_data| *offer_data.id.lock().unwrap())
                });
                if let Some(offer) = id {
                    state.ext_data_control.current_offer = Some(offer);
                }
                state.ext_data_control.current_offer_id = offer_id;
                let mimes = offer_id
                    .and_then(|id| state.ext_data_control.offers.get(&id))
                    .map(|state| state.mime_types.lock().unwrap().clone())
                    .unwrap_or_default();
                state.notify_clipboard_changed(&mimes);
                state.emit(
                    "extDataControl.selection",
                    Value::Map(vec![(
                        Value::String("offerId".into()),
                        offer_id
                            .map(|id| Value::Int(id as i64))
                            .unwrap_or(Value::Null),
                    )]),
                );
            }
            ext_data_control_device_v1::Event::PrimarySelection { id } => {
                if let Some(previous) = state.ext_data_control.primary_offer.take() {
                    previous.destroy();
                }
                if let Some(previous_id) = state.ext_data_control.primary_offer_id.take() {
                    state.ext_data_control.offers.remove(&previous_id);
                }
                let offer_id = id.as_ref().and_then(|offer| {
                    offer
                        .data::<ExtDataControlOfferData>()
                        .map(|offer_data| *offer_data.id.lock().unwrap())
                });
                if let Some(offer) = id {
                    state.ext_data_control.primary_offer = Some(offer);
                }
                state.ext_data_control.primary_offer_id = offer_id;
                state.emit(
                    "extDataControl.primarySelection",
                    Value::Map(vec![(
                        Value::String("offerId".into()),
                        offer_id
                            .map(|id| Value::Int(id as i64))
                            .unwrap_or(Value::Null),
                    )]),
                );
            }
            ext_data_control_device_v1::Event::Finished => {
                if let Some(offer) = state.ext_data_control.current_offer.take() {
                    offer.destroy();
                }
                if let Some(offer) = state.ext_data_control.primary_offer.take() {
                    offer.destroy();
                }
                if let Some(offer_id) = state.ext_data_control.current_offer_id.take() {
                    state.ext_data_control.offers.remove(&offer_id);
                }
                if let Some(offer_id) = state.ext_data_control.primary_offer_id.take() {
                    state.ext_data_control.offers.remove(&offer_id);
                }
                for (_, offer_state) in state.ext_data_control.offers.drain() {
                    offer_state.offer.destroy();
                }
                state.ext_data_control.device = None;
                state.emit("extDataControl.finished", Value::Null);
            }
            _ => {}
        }
    }
}

impl Dispatch<ExtDataControlOfferV1, ExtDataControlOfferData> for WaylandState {
    fn event(
        state: &mut Self,
        _proxy: &ExtDataControlOfferV1,
        event: ext_data_control_offer_v1::Event,
        data: &ExtDataControlOfferData,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        if let ext_data_control_offer_v1::Event::Offer { mime_type } = event {
            data.mime_types.lock().unwrap().push(mime_type.clone());
            state.emit(
                "extDataControlOffer.offer",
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

impl Dispatch<ExtDataControlSourceV1, ExtDataControlSourceData> for WaylandState {
    fn event(
        state: &mut Self,
        _proxy: &ExtDataControlSourceV1,
        event: ext_data_control_source_v1::Event,
        data: &ExtDataControlSourceData,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        match event {
            ext_data_control_source_v1::Event::Send { mime_type, fd } => {
                write_mime_data(&data.mime_data, &mime_type, fd);
                state.emit(
                    "extDataControlSource.send",
                    Value::Map(vec![
                        (Value::String("sourceId".into()), Value::Int(data.id as i64)),
                        (Value::String("mimeType".into()), Value::String(mime_type)),
                    ]),
                );
            }
            ext_data_control_source_v1::Event::Cancelled => {
                state.emit(
                    "extDataControlSource.cancelled",
                    Value::Map(vec![(
                        Value::String("sourceId".into()),
                        Value::Int(data.id as i64),
                    )]),
                );
                state.ext_data_control.sources.remove(&data.id);
            }
            _ => {}
        }
    }
}
