use std::collections::HashMap;
use std::os::fd::BorrowedFd;
use std::sync::{Arc, Mutex};

use wayland_client::{Connection, Dispatch, Proxy, QueueHandle};
use wayland_protocols::wp::primary_selection::zv1::client::{
    zwp_primary_selection_device_manager_v1::ZwpPrimarySelectionDeviceManagerV1,
    zwp_primary_selection_device_v1::{self, ZwpPrimarySelectionDeviceV1},
    zwp_primary_selection_offer_v1::{self, ZwpPrimarySelectionOfferV1},
    zwp_primary_selection_source_v1::{self, ZwpPrimarySelectionSourceV1},
};

use crate::bridge::Value;
use crate::clipboard::{MimeData, create_pipe, read_pipe_bytes, write_mime_data};
use crate::flutter_sys::FlutterPlatformMessageResponseHandle;
use crate::wayland::WaylandState;

#[derive(Debug, Clone, Default)]
pub struct PrimaryOfferData {
    pub id: Arc<Mutex<u64>>,
    pub mime_types: Arc<Mutex<Vec<String>>>,
}

#[derive(Debug, Default)]
pub struct PrimarySourceData {
    pub id: u64,
    pub mime_data: MimeData,
}

pub struct PrimarySourceState {
    pub source: ZwpPrimarySelectionSourceV1,
    pub mime_data: MimeData,
}

pub struct PrimaryOfferState {
    pub offer: ZwpPrimarySelectionOfferV1,
    pub mime_types: Arc<Mutex<Vec<String>>>,
}

pub struct PrimarySelectionState {
    pub manager: Option<ZwpPrimarySelectionDeviceManagerV1>,
    pub device: Option<ZwpPrimarySelectionDeviceV1>,
    pub sources: HashMap<u64, PrimarySourceState>,
    pub offers: HashMap<u64, PrimaryOfferState>,
    pub current_offer: Option<ZwpPrimarySelectionOfferV1>,
    pub current_offer_id: Option<u64>,
    pub next_object_id: u64,
}

impl PrimarySelectionState {
    pub fn new(manager: Option<ZwpPrimarySelectionDeviceManagerV1>) -> Self {
        Self {
            manager,
            device: None,
            sources: HashMap::new(),
            offers: HashMap::new(),
            current_offer: None,
            current_offer_id: None,
            next_object_id: 1,
        }
    }

    pub fn supported(&self) -> bool {
        self.manager.is_some()
    }
}

impl WaylandState {
    pub fn ensure_primary_selection_device(&mut self, qh: &QueueHandle<Self>) {
        if self.primary_selection.device.is_some() {
            return;
        }
        let Some(manager) = self.primary_selection.manager.clone() else {
            return;
        };
        let Some(seat) = self.seat.clone() else {
            return;
        };
        self.primary_selection.device = Some(manager.get_device(&seat, qh, ()));
        let _ = self.conn.flush();
    }

    pub fn handle_primary_selection_get_info(
        &self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let offers = Value::List(
            self.primary_selection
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
                    Value::Bool(self.primary_selection.supported()),
                ),
                (
                    Value::String("version".into()),
                    Value::Int(
                        self.primary_selection
                            .manager
                            .as_ref()
                            .map(|manager| manager.version() as i64)
                            .unwrap_or(0),
                    ),
                ),
                (
                    Value::String("deviceCreated".into()),
                    Value::Bool(self.primary_selection.device.is_some()),
                ),
                (
                    Value::String("currentOfferId".into()),
                    self.primary_selection
                        .current_offer_id
                        .map(|id| Value::Int(id as i64))
                        .unwrap_or(Value::Null),
                ),
                (Value::String("offers".into()), offers),
            ]),
        );
    }

    pub fn handle_primary_selection_get_device(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if self.primary_selection.manager.is_none() {
            self.respond_error(
                response_handle,
                "UNSUPPORTED",
                "zwp_primary_selection_device_manager_v1 is not supported by compositor",
            );
            return;
        }
        if self.seat.is_none() {
            self.respond_error(
                response_handle,
                "NOT_FOUND",
                "No wl_seat available for primary selection",
            );
            return;
        }
        let qh = self.qh.clone();
        self.ensure_primary_selection_device(&qh);
        self.respond_ok(response_handle);
    }

    pub fn handle_primary_selection_destroy_device(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if let Some(device) = self.primary_selection.device.take() {
            device.destroy();
        }
        if let Some(offer) = self.primary_selection.current_offer.take() {
            offer.destroy();
        }
        if let Some(offer_id) = self.primary_selection.current_offer_id.take() {
            self.primary_selection.offers.remove(&offer_id);
        }
        for (_, state) in self.primary_selection.offers.drain() {
            state.offer.destroy();
        }
        let _ = self.conn.flush();
        self.respond_ok(response_handle);
    }

    pub fn handle_primary_selection_destroy_manager(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        self.handle_primary_selection_destroy_device(response_handle);
        for (_, state) in self.primary_selection.sources.drain() {
            state.source.destroy();
        }
        if let Some(manager) = self.primary_selection.manager.take() {
            manager.destroy();
        }
        let _ = self.conn.flush();
    }

    pub fn handle_primary_selection_create_source(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let Some(manager) = self.primary_selection.manager.clone() else {
            self.respond_error(
                response_handle,
                "UNSUPPORTED",
                "zwp_primary_selection_device_manager_v1 is not supported by compositor",
            );
            return;
        };
        let id = self.primary_selection.next_object_id;
        self.primary_selection.next_object_id += 1;
        let mime_data: MimeData = Arc::new(Mutex::new(HashMap::new()));
        let source = manager.create_source(
            &self.qh,
            PrimarySourceData {
                id,
                mime_data: mime_data.clone(),
            },
        );
        self.primary_selection
            .sources
            .insert(id, PrimarySourceState { source, mime_data });
        let _ = self.conn.flush();
        self.respond(response_handle, Value::Int(id as i64));
    }

    pub fn handle_primary_selection_source_offer(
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
        if let Some(state) = self.primary_selection.sources.get(&source_id) {
            state.source.offer(mime.to_string());
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_primary_selection_source_set_data(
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
            && let Some(state) = self.primary_selection.sources.get(&source_id)
        {
            state.mime_data.lock().unwrap().insert(mime, bytes.clone());
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_primary_selection_source_destroy(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let source_id = args
            .get_map_value("sourceId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u64;
        if let Some(state) = self.primary_selection.sources.remove(&source_id) {
            state.source.destroy();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_primary_selection_set_selection(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let source_id = args
            .get_map_value("sourceId")
            .and_then(|value| value.as_i64())
            .map(|value| value as u64);
        let serial = args
            .get_map_value("serial")
            .and_then(|value| value.as_i64())
            .map(|value| value as u32)
            .or(self.last_keyboard_serial)
            .or(self.last_pointer_button_serial)
            .or(self.last_pointer_enter_serial)
            .unwrap_or(0);
        let source = source_id
            .and_then(|id| self.primary_selection.sources.get(&id))
            .map(|state| state.source.clone());
        if let Some(device) = &self.primary_selection.device {
            device.set_selection(source.as_ref(), serial);
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_primary_selection_offer_receive(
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
        let Some(state) = self.primary_selection.offers.get(&offer_id) else {
            self.respond_error(
                response_handle,
                "NOT_FOUND",
                "Primary selection offer not found",
            );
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

    pub fn handle_primary_selection_offer_destroy(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let offer_id = args
            .get_map_value("offerId")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as u64;
        if let Some(state) = self.primary_selection.offers.remove(&offer_id) {
            state.offer.destroy();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }
}

impl Dispatch<ZwpPrimarySelectionDeviceV1, ()> for WaylandState {
    wayland_client::event_created_child!(WaylandState, ZwpPrimarySelectionDeviceV1, [
        0 => (ZwpPrimarySelectionOfferV1, PrimaryOfferData::default())
    ]);

    fn event(
        state: &mut Self,
        _proxy: &ZwpPrimarySelectionDeviceV1,
        event: zwp_primary_selection_device_v1::Event,
        _data: &(),
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        match event {
            zwp_primary_selection_device_v1::Event::DataOffer { offer } => {
                let offer_id = state.primary_selection.next_object_id;
                state.primary_selection.next_object_id += 1;
                let mime_types = if let Some(offer_data) = offer.data::<PrimaryOfferData>() {
                    *offer_data.id.lock().unwrap() = offer_id;
                    offer_data.mime_types.clone()
                } else {
                    Arc::new(Mutex::new(Vec::new()))
                };
                state.primary_selection.offers.insert(
                    offer_id,
                    PrimaryOfferState {
                        offer: offer.clone(),
                        mime_types,
                    },
                );
                state.emit(
                    "primarySelection.dataOffer",
                    Value::Map(vec![(
                        Value::String("offerId".into()),
                        Value::Int(offer_id as i64),
                    )]),
                );
            }
            zwp_primary_selection_device_v1::Event::Selection { id } => {
                if let Some(previous) = state.primary_selection.current_offer.take() {
                    previous.destroy();
                }
                if let Some(previous_id) = state.primary_selection.current_offer_id.take() {
                    state.primary_selection.offers.remove(&previous_id);
                }
                let offer_id = id.as_ref().and_then(|offer| {
                    offer
                        .data::<PrimaryOfferData>()
                        .map(|offer_data| *offer_data.id.lock().unwrap())
                });
                if let Some(offer) = id {
                    state.primary_selection.current_offer = Some(offer);
                }
                state.primary_selection.current_offer_id = offer_id;
                state.emit(
                    "primarySelection.selection",
                    Value::Map(vec![(
                        Value::String("offerId".into()),
                        offer_id
                            .map(|id| Value::Int(id as i64))
                            .unwrap_or(Value::Null),
                    )]),
                );
            }
            _ => {}
        }
    }
}

impl Dispatch<ZwpPrimarySelectionOfferV1, PrimaryOfferData> for WaylandState {
    fn event(
        state: &mut Self,
        _proxy: &ZwpPrimarySelectionOfferV1,
        event: zwp_primary_selection_offer_v1::Event,
        data: &PrimaryOfferData,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        if let zwp_primary_selection_offer_v1::Event::Offer { mime_type } = event {
            data.mime_types.lock().unwrap().push(mime_type.clone());
            state.emit(
                "primarySelectionOffer.offer",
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

impl Dispatch<ZwpPrimarySelectionSourceV1, PrimarySourceData> for WaylandState {
    fn event(
        state: &mut Self,
        _proxy: &ZwpPrimarySelectionSourceV1,
        event: zwp_primary_selection_source_v1::Event,
        data: &PrimarySourceData,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        match event {
            zwp_primary_selection_source_v1::Event::Send { mime_type, fd } => {
                write_mime_data(&data.mime_data, &mime_type, fd);
                state.emit(
                    "primarySelectionSource.send",
                    Value::Map(vec![
                        (Value::String("sourceId".into()), Value::Int(data.id as i64)),
                        (Value::String("mimeType".into()), Value::String(mime_type)),
                    ]),
                );
            }
            zwp_primary_selection_source_v1::Event::Cancelled => {
                state.emit(
                    "primarySelectionSource.cancelled",
                    Value::Map(vec![(
                        Value::String("sourceId".into()),
                        Value::Int(data.id as i64),
                    )]),
                );
                state.primary_selection.sources.remove(&data.id);
            }
            _ => {}
        }
    }
}
