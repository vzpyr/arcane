use std::collections::HashMap;

use smithay_client_toolkit::shm::raw::RawPool;
use wayland_client::{
    Connection, Dispatch, QueueHandle,
    protocol::{wl_buffer::WlBuffer, wl_output::WlOutput, wl_shm::Format},
};
use wayland_protocols::ext::image_capture_source::v1::client::{
    ext_foreign_toplevel_image_capture_source_manager_v1::ExtForeignToplevelImageCaptureSourceManagerV1,
    ext_image_capture_source_v1::{self, ExtImageCaptureSourceV1},
    ext_output_image_capture_source_manager_v1::ExtOutputImageCaptureSourceManagerV1,
};
use wayland_protocols::ext::image_copy_capture::v1::client::{
    ext_image_copy_capture_cursor_session_v1::{self, ExtImageCopyCaptureCursorSessionV1},
    ext_image_copy_capture_frame_v1::{self, ExtImageCopyCaptureFrameV1},
    ext_image_copy_capture_manager_v1::{ExtImageCopyCaptureManagerV1, Options},
    ext_image_copy_capture_session_v1::{self, ExtImageCopyCaptureSessionV1},
};

use crate::bridge::Value;
use crate::flutter_sys::FlutterPlatformMessageResponseHandle;
use crate::wayland::WaylandState;

#[derive(Debug, Clone)]
pub struct ImageCaptureSourceData {
    pub id: u64,
}

#[derive(Debug, Clone)]
pub struct CaptureSessionData {
    pub id: u64,
}

#[derive(Debug, Clone)]
pub struct CaptureFrameData {
    pub id: u64,
}

#[derive(Debug, Clone)]
pub struct CursorSessionData {
    pub id: u64,
}

pub enum ImageCaptureSourceKind {
    Output(u32),
    ForeignToplevel(u64),
}

pub struct ImageCaptureSourceState {
    pub source: ExtImageCaptureSourceV1,
    pub kind: ImageCaptureSourceKind,
}

pub struct CaptureSessionState {
    pub id: u64,
    pub session: ExtImageCopyCaptureSessionV1,
    pub source_id: u64,
    pub options: u32,
    pub width: u32,
    pub height: u32,
    pub shm_formats: Vec<u32>,
    pub dmabuf_formats: Vec<(u32, Vec<u8>)>,
    pub dmabuf_device: Option<Vec<u8>>,
    pub done: bool,
    pub stopped: bool,
    pub frame_id: Option<u64>,
}

pub struct CaptureFrameState {
    pub frame: ExtImageCopyCaptureFrameV1,
    pub session_id: u64,
    pub pool: Option<RawPool>,
    pub buffer: Option<WlBuffer>,
    pub width: u32,
    pub height: u32,
    pub stride: u32,
    pub format: Format,
    pub format_value: u32,
    pub transform: u32,
    pub damage: Vec<(i32, i32, i32, i32)>,
    pub presentation_time: Option<(u32, u32, u32)>,
    pub capture_started: bool,
    pub max_width: Option<u32>,
    pub max_height: Option<u32>,
}

pub struct CursorSessionState {
    pub cursor_session: ExtImageCopyCaptureCursorSessionV1,
    pub source_id: u64,
    pub session_id: Option<u64>,
    pub entered: bool,
    pub position: (i32, i32),
    pub hotspot: (i32, i32),
}

pub struct ImageCaptureReadyEvent {
    pub payload: Value,
}

pub struct ImageCaptureState {
    pub manager: Option<ExtImageCopyCaptureManagerV1>,
    pub output_source_manager: Option<ExtOutputImageCaptureSourceManagerV1>,
    pub toplevel_source_manager: Option<ExtForeignToplevelImageCaptureSourceManagerV1>,
    pub sources: HashMap<u64, ImageCaptureSourceState>,
    pub next_source_id: u64,
    pub sessions: HashMap<u64, CaptureSessionState>,
    pub next_session_id: u64,
    pub frames: HashMap<u64, CaptureFrameState>,
    pub next_frame_id: u64,
    pub cursor_sessions: HashMap<u64, CursorSessionState>,
    pub next_cursor_session_id: u64,
    pub frame_ready_tx: Option<calloop::channel::Sender<ImageCaptureReadyEvent>>,
}

impl ImageCaptureState {
    pub fn new(
        manager: Option<ExtImageCopyCaptureManagerV1>,
        output_source_manager: Option<ExtOutputImageCaptureSourceManagerV1>,
        toplevel_source_manager: Option<ExtForeignToplevelImageCaptureSourceManagerV1>,
    ) -> Self {
        Self {
            manager,
            output_source_manager,
            toplevel_source_manager,
            sources: HashMap::new(),
            next_source_id: 1,
            sessions: HashMap::new(),
            next_session_id: 1,
            frames: HashMap::new(),
            next_frame_id: 1,
            cursor_sessions: HashMap::new(),
            next_cursor_session_id: 1,
            frame_ready_tx: None,
        }
    }

    pub fn set_frame_ready_tx(&mut self, tx: calloop::channel::Sender<ImageCaptureReadyEvent>) {
        self.frame_ready_tx = Some(tx);
    }
}

impl WaylandState {
    pub fn handle_image_capture_get_info(
        &self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        self.respond(
            response_handle,
            Value::Map(vec![
                (
                    Value::String("captureSupported".into()),
                    Value::Bool(self.image_capture.manager.is_some()),
                ),
                (
                    Value::String("outputSourceSupported".into()),
                    Value::Bool(self.image_capture.output_source_manager.is_some()),
                ),
                (
                    Value::String("toplevelSourceSupported".into()),
                    Value::Bool(self.image_capture.toplevel_source_manager.is_some()),
                ),
                (
                    Value::String("sources".into()),
                    Value::List(
                        self.image_capture
                            .sources
                            .iter()
                            .map(|(&id, state)| {
                                let (kind, target) = match state.kind {
                                    ImageCaptureSourceKind::Output(output) => {
                                        ("output", output as i64)
                                    }
                                    ImageCaptureSourceKind::ForeignToplevel(handle) => {
                                        ("foreignToplevel", handle as i64)
                                    }
                                };
                                Value::Map(vec![
                                    (Value::String("id".into()), Value::Int(id as i64)),
                                    (Value::String("kind".into()), Value::String(kind.into())),
                                    (Value::String("target".into()), Value::Int(target)),
                                ])
                            })
                            .collect(),
                    ),
                ),
                (
                    Value::String("sessions".into()),
                    Value::List(
                        self.image_capture
                            .sessions
                            .keys()
                            .map(|&id| Value::Int(id as i64))
                            .collect(),
                    ),
                ),
            ]),
        );
    }

    pub fn handle_image_capture_create_output_source(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let output_id = args
            .get_map_value("outputId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u32;
        let Some(manager) = self.image_capture.output_source_manager.clone() else {
            self.respond_error(
                response_handle,
                "UNSUPPORTED",
                "ext_output_image_capture_source_manager_v1 is not supported",
            );
            return;
        };
        let Some(output) = self.find_output(output_id as i64) else {
            self.respond_error(response_handle, "NOT_FOUND", "Output not found");
            return;
        };
        let id = self.image_capture.next_source_id;
        self.image_capture.next_source_id += 1;
        let source = manager.create_source(&output, &self.qh, ImageCaptureSourceData { id });
        self.image_capture.sources.insert(
            id,
            ImageCaptureSourceState {
                source,
                kind: ImageCaptureSourceKind::Output(output_id),
            },
        );
        let _ = self.conn.flush();
        self.respond(response_handle, Value::Int(id as i64));
    }

    pub fn handle_image_capture_create_toplevel_source(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let handle_id = args
            .get_map_value("handleId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        let Some(manager) = self.image_capture.toplevel_source_manager.clone() else {
            self.respond_error(
                response_handle,
                "UNSUPPORTED",
                "ext_foreign_toplevel_image_capture_source_manager_v1 is not supported",
            );
            return;
        };
        let Some(toplevel) = self.ext_foreign_toplevel.handles.get(&handle_id) else {
            self.respond_error(
                response_handle,
                "NOT_FOUND",
                "ext_foreign_toplevel_handle_v1 not found",
            );
            return;
        };
        let id = self.image_capture.next_source_id;
        self.image_capture.next_source_id += 1;
        let source =
            manager.create_source(&toplevel.handle, &self.qh, ImageCaptureSourceData { id });
        self.image_capture.sources.insert(
            id,
            ImageCaptureSourceState {
                source,
                kind: ImageCaptureSourceKind::ForeignToplevel(handle_id),
            },
        );
        let _ = self.conn.flush();
        self.respond(response_handle, Value::Int(id as i64));
    }

    pub fn handle_image_capture_destroy_source(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let source_id = args
            .get_map_value("sourceId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        if let Some(state) = self.image_capture.sources.remove(&source_id) {
            state.source.destroy();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_image_capture_create_session(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let source_id = args
            .get_map_value("sourceId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        let options = args
            .get_map_value("options")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u32;
        let Some(manager) = self.image_capture.manager.clone() else {
            self.respond_error(
                response_handle,
                "UNSUPPORTED",
                "ext_image_copy_capture_manager_v1 is not supported",
            );
            return;
        };
        let Some(source) = self.image_capture.sources.get(&source_id) else {
            self.respond_error(
                response_handle,
                "NOT_FOUND",
                "Image capture source not found",
            );
            return;
        };
        let id = self.image_capture.next_session_id;
        self.image_capture.next_session_id += 1;
        let session = manager.create_session(
            &source.source,
            Options::from_bits_retain(options),
            &self.qh,
            CaptureSessionData { id },
        );
        self.image_capture.sessions.insert(
            id,
            CaptureSessionState {
                id,
                session,
                source_id,
                options,
                width: 0,
                height: 0,
                shm_formats: Vec::new(),
                dmabuf_formats: Vec::new(),
                dmabuf_device: None,
                done: false,
                stopped: false,
                frame_id: None,
            },
        );
        let _ = self.conn.flush();
        self.respond(response_handle, Value::Int(id as i64));
    }

    pub fn handle_image_capture_create_pointer_cursor_session(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let source_id = args
            .get_map_value("sourceId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        let Some(manager) = self.image_capture.manager.clone() else {
            self.respond_error(
                response_handle,
                "UNSUPPORTED",
                "ext_image_copy_capture_manager_v1 is not supported",
            );
            return;
        };
        let Some(source) = self.image_capture.sources.get(&source_id) else {
            self.respond_error(
                response_handle,
                "NOT_FOUND",
                "Image capture source not found",
            );
            return;
        };
        let Some(pointer) = self.pointer.clone() else {
            self.respond_error(response_handle, "NOT_FOUND", "wl_pointer is not available");
            return;
        };
        let id = self.image_capture.next_cursor_session_id;
        self.image_capture.next_cursor_session_id += 1;
        let cursor_session = manager.create_pointer_cursor_session(
            &source.source,
            &pointer,
            &self.qh,
            CursorSessionData { id },
        );
        self.image_capture.cursor_sessions.insert(
            id,
            CursorSessionState {
                cursor_session,
                source_id,
                session_id: None,
                entered: false,
                position: (0, 0),
                hotspot: (0, 0),
            },
        );
        let _ = self.conn.flush();
        self.respond(response_handle, Value::Int(id as i64));
    }

    pub fn handle_image_capture_cursor_session_get_session(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let cursor_session_id = args
            .get_map_value("cursorSessionId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        let Some(cursor) = self
            .image_capture
            .cursor_sessions
            .get_mut(&cursor_session_id)
        else {
            self.respond_error(response_handle, "NOT_FOUND", "Cursor session not found");
            return;
        };
        if cursor.session_id.is_some() {
            self.respond_error(
                response_handle,
                "INVALID",
                "get_capture_session was already sent",
            );
            return;
        }
        let id = self.image_capture.next_session_id;
        self.image_capture.next_session_id += 1;
        let source_id = cursor.source_id;
        let session = cursor
            .cursor_session
            .get_capture_session(&self.qh, CaptureSessionData { id });
        cursor.session_id = Some(id);
        self.image_capture.sessions.insert(
            id,
            CaptureSessionState {
                id,
                session,
                source_id,
                options: 0,
                width: 0,
                height: 0,
                shm_formats: Vec::new(),
                dmabuf_formats: Vec::new(),
                dmabuf_device: None,
                done: false,
                stopped: false,
                frame_id: None,
            },
        );
        let _ = self.conn.flush();
        self.respond(response_handle, Value::Int(id as i64));
    }

    pub fn handle_image_capture_destroy_cursor_session(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let cursor_session_id = args
            .get_map_value("cursorSessionId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        if let Some(state) = self
            .image_capture
            .cursor_sessions
            .remove(&cursor_session_id)
        {
            state.cursor_session.destroy();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_image_capture_destroy_output_source_manager(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if let Some(manager) = self.image_capture.output_source_manager.take() {
            manager.destroy();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_image_capture_destroy_toplevel_source_manager(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if let Some(manager) = self.image_capture.toplevel_source_manager.take() {
            manager.destroy();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_image_capture_destroy_manager(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if let Some(manager) = self.image_capture.manager.take() {
            manager.destroy();
        }
        let _ = self.conn.flush();
        self.respond_ok(response_handle);
    }

    pub fn handle_image_capture_destroy_session(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let session_id = args
            .get_map_value("sessionId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        if let Some(state) = self.image_capture.sessions.remove(&session_id) {
            if let Some(frame_id) = state.frame_id
                && let Some(mut frame) = self.image_capture.frames.remove(&frame_id)
            {
                if let Some(buffer) = frame.buffer.take() {
                    buffer.destroy();
                }
                frame.frame.destroy();
            }
            state.session.destroy();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_image_capture_session_get_info(
        &self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let session_id = args
            .get_map_value("sessionId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        let Some(state) = self.image_capture.sessions.get(&session_id) else {
            self.respond_error(response_handle, "NOT_FOUND", "Capture session not found");
            return;
        };
        self.respond(response_handle, session_value(state));
    }

    pub fn handle_image_capture_frame_create(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let session_id = args
            .get_map_value("sessionId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        let Some(session) = self.image_capture.sessions.get(&session_id) else {
            self.respond_error(response_handle, "NOT_FOUND", "Capture session not found");
            return;
        };
        if session.frame_id.is_some() {
            self.respond_error(
                response_handle,
                "INVALID",
                "A frame already exists for this session",
            );
            return;
        }
        if !session.done || session.width == 0 || session.height == 0 {
            self.respond_error(
                response_handle,
                "NOT_READY",
                "Capture session constraints are not available yet",
            );
            return;
        }
        let Some(format_value) = args
            .get_map_value("format")
            .and_then(|v| v.as_i64())
            .map(|v| v as u32)
            .or_else(|| choose_shm_format(&session.shm_formats))
        else {
            self.respond_error(
                response_handle,
                "UNSUPPORTED",
                "Capture session did not advertise a supported shm format",
            );
            return;
        };
        if !session.shm_formats.contains(&format_value) {
            self.respond_error(
                response_handle,
                "INVALID",
                "Requested shm format was not advertised by the capture session",
            );
            return;
        }
        let Some(format) = format_from_value(format_value) else {
            self.respond_error(
                response_handle,
                "UNSUPPORTED",
                "Capture session advertised an unknown shm format",
            );
            return;
        };

        let max_width = args
            .get_map_value("maxWidth")
            .and_then(|v| v.as_i64())
            .and_then(|v| u32::try_from(v).ok())
            .filter(|v| *v > 0);
        let max_height = args
            .get_map_value("maxHeight")
            .and_then(|v| v.as_i64())
            .and_then(|v| u32::try_from(v).ok())
            .filter(|v| *v > 0);

        let width = session.width;
        let height = session.height;
        let stride = width * 4;
        let Ok(mut pool) = RawPool::new((stride * height) as usize, &self.shm) else {
            self.respond_error(response_handle, "FAILED", "Failed to allocate shm pool");
            return;
        };
        let buffer = pool.create_buffer(
            0,
            width as i32,
            height as i32,
            stride as i32,
            format,
            (),
            &self.qh,
        );

        let id = self.image_capture.next_frame_id;
        self.image_capture.next_frame_id += 1;
        let session = self.image_capture.sessions.get_mut(&session_id).unwrap();
        let frame = session
            .session
            .create_frame(&self.qh, CaptureFrameData { id });
        frame.attach_buffer(&buffer);
        frame.damage_buffer(0, 0, width as i32, height as i32);
        session.frame_id = Some(id);
        self.image_capture.frames.insert(
            id,
            CaptureFrameState {
                frame,
                session_id,
                pool: Some(pool),
                buffer: Some(buffer),
                width,
                height,
                stride,
                format,
                format_value,
                transform: 0,
                damage: Vec::new(),
                presentation_time: None,
                capture_started: false,
                max_width,
                max_height,
            },
        );
        let _ = self.conn.flush();
        self.respond(
            response_handle,
            Value::Map(vec![
                (Value::String("frameId".into()), Value::Int(id as i64)),
                (Value::String("width".into()), Value::Int(width as i64)),
                (Value::String("height".into()), Value::Int(height as i64)),
                (Value::String("stride".into()), Value::Int(stride as i64)),
                (
                    Value::String("format".into()),
                    Value::Int(format_value as i64),
                ),
                (
                    Value::String("formatName".into()),
                    Value::String(shm_format_name(format).into()),
                ),
            ]),
        );
    }

    pub fn handle_image_capture_frame_attach_buffer(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let frame_id = args
            .get_map_value("frameId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        let Some(frame) = self.image_capture.frames.get_mut(&frame_id) else {
            self.respond_error(response_handle, "NOT_FOUND", "Capture frame not found");
            return;
        };
        if frame.capture_started {
            self.respond_error(
                response_handle,
                "INVALID",
                "Buffer cannot be attached after capture",
            );
            return;
        }
        if frame.buffer.is_none() {
            let Ok(mut pool) = RawPool::new((frame.stride * frame.height) as usize, &self.shm)
            else {
                self.respond_error(response_handle, "FAILED", "Failed to allocate shm pool");
                return;
            };
            let buffer = pool.create_buffer(
                0,
                frame.width as i32,
                frame.height as i32,
                frame.stride as i32,
                frame.format,
                (),
                &self.qh,
            );
            frame.buffer = Some(buffer);
            frame.pool = Some(pool);
        }
        if let Some(buffer) = &frame.buffer {
            frame.frame.attach_buffer(buffer);
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_image_capture_frame_damage_buffer(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let frame_id = args
            .get_map_value("frameId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        let x = args
            .get_map_value("x")
            .and_then(|v| v.as_f64())
            .unwrap_or(0.0)
            .round() as i32;
        let y = args
            .get_map_value("y")
            .and_then(|v| v.as_f64())
            .unwrap_or(0.0)
            .round() as i32;
        let width = args
            .get_map_value("width")
            .and_then(|v| v.as_f64())
            .unwrap_or(0.0)
            .round() as i32;
        let height = args
            .get_map_value("height")
            .and_then(|v| v.as_f64())
            .unwrap_or(0.0)
            .round() as i32;
        let Some(frame) = self.image_capture.frames.get_mut(&frame_id) else {
            self.respond_error(response_handle, "NOT_FOUND", "Capture frame not found");
            return;
        };
        if frame.capture_started {
            self.respond_error(
                response_handle,
                "INVALID",
                "Buffer cannot be damaged after capture",
            );
            return;
        }
        if x < 0
            || y < 0
            || width <= 0
            || height <= 0
            || (x as u64 + width as u64) > frame.width as u64
            || (y as u64 + height as u64) > frame.height as u64
        {
            self.respond_error(
                response_handle,
                "INVALID",
                "Buffer damage rectangle exceeds frame bounds",
            );
            return;
        }
        frame.frame.damage_buffer(x, y, width, height);
        let _ = self.conn.flush();
        self.respond_ok(response_handle);
    }

    pub fn handle_image_capture_frame_capture(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let frame_id = args
            .get_map_value("frameId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        let Some(frame) = self.image_capture.frames.get_mut(&frame_id) else {
            self.respond_error(response_handle, "NOT_FOUND", "Capture frame not found");
            return;
        };
        if frame.capture_started {
            self.respond_error(response_handle, "INVALID", "Frame was already captured");
            return;
        }
        if frame.buffer.is_none() {
            self.respond_error(
                response_handle,
                "INVALID",
                "No buffer attached to capture frame",
            );
            return;
        }
        frame.frame.capture();
        frame.capture_started = true;
        let _ = self.conn.flush();
        self.respond_ok(response_handle);
    }

    pub fn handle_image_capture_frame_destroy(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let frame_id = args
            .get_map_value("frameId")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u64;
        if let Some(mut state) = self.image_capture.frames.remove(&frame_id) {
            if let Some(session) = self.image_capture.sessions.get_mut(&state.session_id) {
                session.frame_id = None;
            }
            if let Some(buffer) = state.buffer.take() {
                buffer.destroy();
            }
            state.frame.destroy();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    fn find_output(&self, output_id: i64) -> Option<WlOutput> {
        self.output_state.outputs().find(|output| {
            self.output_state
                .info(output)
                .map(|info| info.id as i64 == output_id)
                .unwrap_or(false)
        })
    }
}

fn session_value(state: &CaptureSessionState) -> Value {
    Value::Map(vec![
        (
            Value::String("sessionId".into()),
            Value::Int(state.id as i64),
        ),
        (
            Value::String("sourceId".into()),
            Value::Int(state.source_id as i64),
        ),
        (
            Value::String("options".into()),
            Value::Int(state.options as i64),
        ),
        (
            Value::String("width".into()),
            Value::Int(state.width as i64),
        ),
        (
            Value::String("height".into()),
            Value::Int(state.height as i64),
        ),
        (
            Value::String("shmFormats".into()),
            Value::List(
                state
                    .shm_formats
                    .iter()
                    .map(|&f| Value::Int(f as i64))
                    .collect(),
            ),
        ),
        (
            Value::String("dmabufFormats".into()),
            Value::List(
                state
                    .dmabuf_formats
                    .iter()
                    .map(|(format, modifiers)| {
                        Value::Map(vec![
                            (Value::String("format".into()), Value::Int(*format as i64)),
                            (
                                Value::String("modifiers".into()),
                                Value::Uint8List(modifiers.clone()),
                            ),
                        ])
                    })
                    .collect(),
            ),
        ),
        (
            Value::String("dmabufDevice".into()),
            state
                .dmabuf_device
                .clone()
                .map(Value::Uint8List)
                .unwrap_or(Value::Null),
        ),
        (Value::String("done".into()), Value::Bool(state.done)),
        (Value::String("stopped".into()), Value::Bool(state.stopped)),
    ])
}

fn choose_shm_format(formats: &[u32]) -> Option<u32> {
    const PREFERRED: [u32; 4] = [
        Format::Argb8888 as u32,
        Format::Xrgb8888 as u32,
        Format::Abgr8888 as u32,
        Format::Xbgr8888 as u32,
    ];
    PREFERRED
        .iter()
        .copied()
        .find(|candidate| formats.contains(candidate))
        .or_else(|| formats.first().copied())
}

fn format_from_value(value: u32) -> Option<Format> {
    [
        Format::Argb8888,
        Format::Xrgb8888,
        Format::Abgr8888,
        Format::Xbgr8888,
    ]
    .iter()
    .copied()
    .find(|format| *format as u32 == value)
}

fn shm_format_name(format: Format) -> &'static str {
    match format {
        Format::Argb8888 => "argb8888",
        Format::Xrgb8888 => "xrgb8888",
        Format::Abgr8888 => "abgr8888",
        Format::Xbgr8888 => "xbgr8888",
        _ => "unknown",
    }
}

fn to_rgba(pool: &mut RawPool, width: u32, height: u32, stride: u32, format: Format) -> Vec<u8> {
    let mut rgba = vec![0u8; (width * height * 4) as usize];
    let mmap = pool.mmap();
    let row_bytes = (width * 4) as usize;
    let stride_bytes = stride as usize;
    let swap_rb = !matches!(format, Format::Abgr8888 | Format::Xbgr8888);
    let force_opaque = !matches!(format, Format::Argb8888 | Format::Abgr8888);

    for y in 0..height as usize {
        let src_start = y * stride_bytes;
        let src_end = src_start + row_bytes;
        let dst_start = y * row_bytes;
        let dst_end = dst_start + row_bytes;
        if src_end > mmap.len() || dst_end > rgba.len() {
            continue;
        }
        let src_row = &mmap[src_start..src_end];
        let dst_row = &mut rgba[dst_start..dst_end];
        if !swap_rb && !force_opaque {
            dst_row.copy_from_slice(src_row);
            continue;
        }
        for (src_px, dst_px) in src_row
            .as_chunks::<4>()
            .0
            .iter()
            .zip(dst_row.as_chunks_mut::<4>().0.iter_mut())
        {
            if swap_rb {
                dst_px[0] = src_px[2];
                dst_px[1] = src_px[1];
                dst_px[2] = src_px[0];
            } else {
                dst_px[0] = src_px[0];
                dst_px[1] = src_px[1];
                dst_px[2] = src_px[2];
            }
            dst_px[3] = if force_opaque { 255 } else { src_px[3] };
        }
    }
    rgba
}

fn target_dimensions(
    width: u32,
    height: u32,
    max_width: Option<u32>,
    max_height: Option<u32>,
) -> Option<(u32, u32)> {
    if (max_width.is_none() && max_height.is_none()) || width == 0 || height == 0 {
        return None;
    }
    let scale_width = max_width
        .map(|max| max as f64 / width as f64)
        .unwrap_or(f64::INFINITY);
    let scale_height = max_height
        .map(|max| max as f64 / height as f64)
        .unwrap_or(f64::INFINITY);
    let scale = scale_width.min(scale_height).min(1.0);
    if scale >= 1.0 {
        return None;
    }
    let target_width = ((width as f64 * scale).round() as u32).max(1);
    let target_height = ((height as f64 * scale).round() as u32).max(1);
    if target_width == width && target_height == height {
        None
    } else {
        Some((target_width, target_height))
    }
}

fn downscale_shm_to_rgba(
    mmap: &[u8],
    width: u32,
    height: u32,
    stride: u32,
    format: Format,
    target_width: u32,
    target_height: u32,
) -> Vec<u8> {
    let source_width = width as usize;
    let source_height = height as usize;
    let stride_bytes = stride as usize;
    let target_w = target_width as usize;
    let target_h = target_height as usize;
    let swap_rb = !matches!(format, Format::Abgr8888 | Format::Xbgr8888);
    let force_opaque = !matches!(format, Format::Argb8888 | Format::Abgr8888);
    let mut out = vec![0u8; target_w * target_h * 4];

    for target_y in 0..target_h {
        let source_y_start = target_y * source_height / target_h;
        let source_y_end = (((target_y + 1) * source_height / target_h).max(source_y_start + 1))
            .min(source_height);
        for target_x in 0..target_w {
            let source_x_start = target_x * source_width / target_w;
            let source_x_end = (((target_x + 1) * source_width / target_w).max(source_x_start + 1))
                .min(source_width);
            let mut c0 = 0u32;
            let mut c1 = 0u32;
            let mut c2 = 0u32;
            let mut c3 = 0u32;
            let mut count = 0u32;
            for source_y in source_y_start..source_y_end {
                let row = source_y * stride_bytes;
                for source_x in source_x_start..source_x_end {
                    let index = row + source_x * 4;
                    if index + 4 > mmap.len() {
                        continue;
                    }
                    c0 += mmap[index] as u32;
                    c1 += mmap[index + 1] as u32;
                    c2 += mmap[index + 2] as u32;
                    c3 += mmap[index + 3] as u32;
                    count += 1;
                }
            }
            if count == 0 {
                continue;
            }
            let dst = (target_y * target_w + target_x) * 4;
            if swap_rb {
                out[dst] = (c2 / count) as u8;
                out[dst + 1] = (c1 / count) as u8;
                out[dst + 2] = (c0 / count) as u8;
            } else {
                out[dst] = (c0 / count) as u8;
                out[dst + 1] = (c1 / count) as u8;
                out[dst + 2] = (c2 / count) as u8;
            }
            out[dst + 3] = if force_opaque {
                255
            } else {
                (c3 / count) as u8
            };
        }
    }
    out
}

fn scale_to_fit(
    src: Vec<u8>,
    width: u32,
    height: u32,
    max_width: Option<u32>,
    max_height: Option<u32>,
) -> (Vec<u8>, u32, u32) {
    let Some((target_width, target_height)) =
        target_dimensions(width, height, max_width, max_height)
    else {
        return (src, width, height);
    };
    let scaled = box_downscale(&src, width, height, target_width, target_height);
    (scaled, target_width, target_height)
}

fn box_downscale(
    src: &[u8],
    width: u32,
    height: u32,
    target_width: u32,
    target_height: u32,
) -> Vec<u8> {
    let mut out = vec![0u8; (target_width * target_height * 4) as usize];
    let source_width = width as usize;
    let source_height = height as usize;
    let target_width_usize = target_width as usize;
    let target_height_usize = target_height as usize;
    for target_y in 0..target_height_usize {
        let source_y_start = target_y * source_height / target_height_usize;
        let source_y_end = (((target_y + 1) * source_height / target_height_usize)
            .max(source_y_start + 1))
        .min(source_height);
        for target_x in 0..target_width_usize {
            let source_x_start = target_x * source_width / target_width_usize;
            let source_x_end = (((target_x + 1) * source_width / target_width_usize)
                .max(source_x_start + 1))
            .min(source_width);
            let mut red = 0u32;
            let mut green = 0u32;
            let mut blue = 0u32;
            let mut alpha = 0u32;
            let mut count = 0u32;
            for source_y in source_y_start..source_y_end {
                let row = source_y * source_width * 4;
                for source_x in source_x_start..source_x_end {
                    let index = row + source_x * 4;
                    if index + 4 > src.len() {
                        continue;
                    }
                    red += src[index] as u32;
                    green += src[index + 1] as u32;
                    blue += src[index + 2] as u32;
                    alpha += src[index + 3] as u32;
                    count += 1;
                }
            }
            if count == 0 {
                continue;
            }
            let target_index = (target_y * target_width_usize + target_x) * 4;
            out[target_index] = (red / count) as u8;
            out[target_index + 1] = (green / count) as u8;
            out[target_index + 2] = (blue / count) as u8;
            out[target_index + 3] = (alpha / count) as u8;
        }
    }
    out
}

fn rotate_ccw(src: &[u8], width: u32, height: u32) -> (Vec<u8>, u32, u32) {
    let (w, h) = (width as usize, height as usize);
    let mut out = vec![0u8; src.len()];
    for y in 0..h {
        for x in 0..w {
            let dst_x = y;
            let dst_y = w - 1 - x;
            let src_idx = (y * w + x) * 4;
            let dst_idx = (dst_y * h + dst_x) * 4;
            out[dst_idx..dst_idx + 4].copy_from_slice(&src[src_idx..src_idx + 4]);
        }
    }
    (out, height, width)
}

fn rotate_cw(src: &[u8], width: u32, height: u32) -> (Vec<u8>, u32, u32) {
    let (w, h) = (width as usize, height as usize);
    let mut out = vec![0u8; src.len()];
    for y in 0..h {
        for x in 0..w {
            let dst_x = h - 1 - y;
            let dst_y = x;
            let src_idx = (y * w + x) * 4;
            let dst_idx = (dst_y * h + dst_x) * 4;
            out[dst_idx..dst_idx + 4].copy_from_slice(&src[src_idx..src_idx + 4]);
        }
    }
    (out, height, width)
}

fn rotate_180(src: &[u8], width: u32, height: u32) -> (Vec<u8>, u32, u32) {
    let mut out = vec![0u8; src.len()];
    for (index, chunk) in src.as_chunks::<4>().0.iter().enumerate() {
        let dst = src.len() - 4 - index * 4;
        out[dst..dst + 4].copy_from_slice(chunk);
    }
    (out, width, height)
}

fn flip_horizontal(src: &[u8], width: u32, height: u32) -> (Vec<u8>, u32, u32) {
    let (w, h) = (width as usize, height as usize);
    let mut out = vec![0u8; src.len()];
    for y in 0..h {
        for x in 0..w {
            let src_idx = (y * w + x) * 4;
            let dst_idx = (y * w + (w - 1 - x)) * 4;
            out[dst_idx..dst_idx + 4].copy_from_slice(&src[src_idx..src_idx + 4]);
        }
    }
    (out, width, height)
}

fn flip_vertical(src: &[u8], width: u32, height: u32) -> (Vec<u8>, u32, u32) {
    let (w, h) = (width as usize, height as usize);
    let mut out = vec![0u8; src.len()];
    for y in 0..h {
        let src_start = y * w * 4;
        let dst_start = (h - 1 - y) * w * 4;
        out[dst_start..dst_start + w * 4].copy_from_slice(&src[src_start..src_start + w * 4]);
    }
    (out, width, height)
}

fn apply_transform(src: Vec<u8>, width: u32, height: u32, transform: u32) -> (Vec<u8>, u32, u32) {
    match transform {
        1 => rotate_ccw(&src, width, height),
        2 => rotate_180(&src, width, height),
        3 => rotate_cw(&src, width, height),
        4 => flip_horizontal(&src, width, height),
        5 => {
            let (flipped, w, h) = flip_horizontal(&src, width, height);
            rotate_ccw(&flipped, w, h)
        }
        6 => flip_vertical(&src, width, height),
        7 => {
            let (flipped, w, h) = flip_vertical(&src, width, height);
            rotate_ccw(&flipped, w, h)
        }
        _ => (src, width, height),
    }
}

impl Dispatch<ExtImageCaptureSourceV1, ImageCaptureSourceData> for WaylandState {
    fn event(
        _state: &mut Self,
        _proxy: &ExtImageCaptureSourceV1,
        _event: ext_image_capture_source_v1::Event,
        _data: &ImageCaptureSourceData,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
    }
}

impl Dispatch<ExtImageCopyCaptureSessionV1, CaptureSessionData> for WaylandState {
    fn event(
        state: &mut Self,
        _proxy: &ExtImageCopyCaptureSessionV1,
        event: ext_image_copy_capture_session_v1::Event,
        data: &CaptureSessionData,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        let emission = {
            let Some(session) = state.image_capture.sessions.get_mut(&data.id) else {
                return;
            };
            match event {
                ext_image_copy_capture_session_v1::Event::BufferSize { width, height } => {
                    session.width = width;
                    session.height = height;
                    Some((
                        "imageCapture.bufferSize",
                        Value::Map(vec![
                            (
                                Value::String("sessionId".into()),
                                Value::Int(data.id as i64),
                            ),
                            (Value::String("width".into()), Value::Int(width as i64)),
                            (Value::String("height".into()), Value::Int(height as i64)),
                        ]),
                    ))
                }
                ext_image_copy_capture_session_v1::Event::ShmFormat { format } => {
                    let value = match format {
                        wayland_client::WEnum::Value(value) => value as u32,
                        wayland_client::WEnum::Unknown(value) => value,
                    };
                    if !session.shm_formats.contains(&value) {
                        session.shm_formats.push(value);
                    }
                    Some((
                        "imageCapture.shmFormat",
                        Value::Map(vec![
                            (
                                Value::String("sessionId".into()),
                                Value::Int(data.id as i64),
                            ),
                            (Value::String("format".into()), Value::Int(value as i64)),
                        ]),
                    ))
                }
                ext_image_copy_capture_session_v1::Event::DmabufDevice { device } => {
                    session.dmabuf_device = Some(device.clone());
                    Some((
                        "imageCapture.dmabufDevice",
                        Value::Map(vec![
                            (
                                Value::String("sessionId".into()),
                                Value::Int(data.id as i64),
                            ),
                            (Value::String("device".into()), Value::Uint8List(device)),
                        ]),
                    ))
                }
                ext_image_copy_capture_session_v1::Event::DmabufFormat { format, modifiers } => {
                    session.dmabuf_formats.push((format, modifiers.clone()));
                    Some((
                        "imageCapture.dmabufFormat",
                        Value::Map(vec![
                            (
                                Value::String("sessionId".into()),
                                Value::Int(data.id as i64),
                            ),
                            (Value::String("format".into()), Value::Int(format as i64)),
                            (
                                Value::String("modifiers".into()),
                                Value::Uint8List(modifiers),
                            ),
                        ]),
                    ))
                }
                ext_image_copy_capture_session_v1::Event::Done => {
                    session.done = true;
                    Some(("imageCapture.sessionDone", session_value(session)))
                }
                ext_image_copy_capture_session_v1::Event::Stopped => {
                    session.stopped = true;
                    Some((
                        "imageCapture.sessionStopped",
                        Value::Map(vec![(
                            Value::String("sessionId".into()),
                            Value::Int(data.id as i64),
                        )]),
                    ))
                }
                _ => None,
            }
        };
        if let Some((name, payload)) = emission {
            state.emit(name, payload);
        }
    }
}

#[allow(clippy::too_many_arguments)]
fn build_frame_ready_payload(
    frame_id: u64,
    session_id: u64,
    mut pool: Option<RawPool>,
    raw_width: u32,
    raw_height: u32,
    stride: u32,
    format: Format,
    format_value: u32,
    transform: u32,
    max_width: Option<u32>,
    max_height: Option<u32>,
    damage_rects: Vec<(i32, i32, i32, i32)>,
    presentation_time: Option<(u32, u32, u32)>,
) -> Value {
    let (pixels, width, height) = match pool.as_mut() {
        Some(pool) => {
            if matches!(transform, 0 | 8..)
                && let Some((target_width, target_height)) =
                    target_dimensions(raw_width, raw_height, max_width, max_height)
            {
                let pixels = downscale_shm_to_rgba(
                    pool.mmap(),
                    raw_width,
                    raw_height,
                    stride,
                    format,
                    target_width,
                    target_height,
                );
                (pixels, target_width, target_height)
            } else {
                let rgba = to_rgba(pool, raw_width, raw_height, stride, format);
                let (transformed, transformed_width, transformed_height) =
                    apply_transform(rgba, raw_width, raw_height, transform);
                scale_to_fit(
                    transformed,
                    transformed_width,
                    transformed_height,
                    max_width,
                    max_height,
                )
            }
        }
        None => (Vec::new(), raw_width, raw_height),
    };
    let damage = Value::List(
        damage_rects
            .into_iter()
            .map(|(x, y, w, h)| {
                Value::Map(vec![
                    (Value::String("x".into()), Value::Int(x as i64)),
                    (Value::String("y".into()), Value::Int(y as i64)),
                    (Value::String("width".into()), Value::Int(w as i64)),
                    (Value::String("height".into()), Value::Int(h as i64)),
                ])
            })
            .collect(),
    );
    let (tv_sec_hi, tv_sec_lo, tv_nsec) = presentation_time.unwrap_or((0, 0, 0));
    Value::Map(vec![
        (Value::String("frameId".into()), Value::Int(frame_id as i64)),
        (
            Value::String("sessionId".into()),
            Value::Int(session_id as i64),
        ),
        (Value::String("width".into()), Value::Int(width as i64)),
        (Value::String("height".into()), Value::Int(height as i64)),
        (
            Value::String("bufferWidth".into()),
            Value::Int(raw_width as i64),
        ),
        (
            Value::String("bufferHeight".into()),
            Value::Int(raw_height as i64),
        ),
        (
            Value::String("stride".into()),
            Value::Int((width * 4) as i64),
        ),
        (
            Value::String("format".into()),
            Value::Int(format_value as i64),
        ),
        (
            Value::String("formatName".into()),
            Value::String(shm_format_name(format).into()),
        ),
        (
            Value::String("transform".into()),
            Value::Int(transform as i64),
        ),
        (
            Value::String("tvSecHi".into()),
            Value::Int(tv_sec_hi as i64),
        ),
        (
            Value::String("tvSecLo".into()),
            Value::Int(tv_sec_lo as i64),
        ),
        (Value::String("tvNsec".into()), Value::Int(tv_nsec as i64)),
        (Value::String("damage".into()), damage),
        (Value::String("pixels".into()), Value::Uint8List(pixels)),
    ])
}

impl Dispatch<ExtImageCopyCaptureFrameV1, CaptureFrameData> for WaylandState {
    fn event(
        state: &mut Self,
        _proxy: &ExtImageCopyCaptureFrameV1,
        event: ext_image_copy_capture_frame_v1::Event,
        data: &CaptureFrameData,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        match event {
            ext_image_copy_capture_frame_v1::Event::Ready => {
                let Some(mut entry) = state.image_capture.frames.remove(&data.id) else {
                    return;
                };
                if let Some(session) = state.image_capture.sessions.get_mut(&entry.session_id) {
                    session.frame_id = None;
                }
                if let Some(buffer) = entry.buffer.take() {
                    buffer.destroy();
                }
                entry.frame.destroy();

                let frame_id = data.id;
                let session_id = entry.session_id;
                let pool = entry.pool.take();
                let raw_width = entry.width;
                let raw_height = entry.height;
                let stride = entry.stride;
                let format = entry.format;
                let format_value = entry.format_value;
                let transform = entry.transform;
                let max_width = entry.max_width;
                let max_height = entry.max_height;
                let damage_rects = entry.damage;
                let presentation_time = entry.presentation_time;

                if let Some(tx) = state.image_capture.frame_ready_tx.clone() {
                    std::thread::spawn(move || {
                        let payload = build_frame_ready_payload(
                            frame_id,
                            session_id,
                            pool,
                            raw_width,
                            raw_height,
                            stride,
                            format,
                            format_value,
                            transform,
                            max_width,
                            max_height,
                            damage_rects,
                            presentation_time,
                        );
                        let _ = tx.send(ImageCaptureReadyEvent { payload });
                    });
                } else {
                    let payload = build_frame_ready_payload(
                        frame_id,
                        session_id,
                        pool,
                        raw_width,
                        raw_height,
                        stride,
                        format,
                        format_value,
                        transform,
                        max_width,
                        max_height,
                        damage_rects,
                        presentation_time,
                    );
                    state.emit("imageCapture.frameReady", payload);
                }
            }
            ext_image_copy_capture_frame_v1::Event::Failed { reason } => {
                let Some(mut entry) = state.image_capture.frames.remove(&data.id) else {
                    return;
                };
                if let Some(session) = state.image_capture.sessions.get_mut(&entry.session_id) {
                    session.frame_id = None;
                }
                let reason = match reason {
                    wayland_client::WEnum::Value(value) => value as u32,
                    wayland_client::WEnum::Unknown(value) => value,
                };
                state.emit(
                    "imageCapture.frameFailed",
                    Value::Map(vec![
                        (Value::String("frameId".into()), Value::Int(data.id as i64)),
                        (Value::String("reason".into()), Value::Int(reason as i64)),
                    ]),
                );
                if let Some(buffer) = entry.buffer.take() {
                    buffer.destroy();
                }
                entry.frame.destroy();
            }
            _ => {
                let emission = {
                    let Some(frame) = state.image_capture.frames.get_mut(&data.id) else {
                        return;
                    };
                    match event {
                        ext_image_copy_capture_frame_v1::Event::Transform { transform } => {
                            let raw = match transform {
                                wayland_client::WEnum::Value(value) => value as u32,
                                wayland_client::WEnum::Unknown(value) => value,
                            };
                            frame.transform = raw;
                            Some((
                                "imageCapture.frameTransform",
                                Value::Map(vec![
                                    (Value::String("frameId".into()), Value::Int(data.id as i64)),
                                    (Value::String("transform".into()), Value::Int(raw as i64)),
                                ]),
                            ))
                        }
                        ext_image_copy_capture_frame_v1::Event::Damage {
                            x,
                            y,
                            width,
                            height,
                        } => {
                            frame.damage.push((x, y, width, height));
                            Some((
                                "imageCapture.frameDamage",
                                Value::Map(vec![
                                    (Value::String("frameId".into()), Value::Int(data.id as i64)),
                                    (Value::String("x".into()), Value::Int(x as i64)),
                                    (Value::String("y".into()), Value::Int(y as i64)),
                                    (Value::String("width".into()), Value::Int(width as i64)),
                                    (Value::String("height".into()), Value::Int(height as i64)),
                                ]),
                            ))
                        }
                        ext_image_copy_capture_frame_v1::Event::PresentationTime {
                            tv_sec_hi,
                            tv_sec_lo,
                            tv_nsec,
                        } => {
                            frame.presentation_time = Some((tv_sec_hi, tv_sec_lo, tv_nsec));
                            Some((
                                "imageCapture.framePresentationTime",
                                Value::Map(vec![
                                    (Value::String("frameId".into()), Value::Int(data.id as i64)),
                                    (
                                        Value::String("tvSecHi".into()),
                                        Value::Int(tv_sec_hi as i64),
                                    ),
                                    (
                                        Value::String("tvSecLo".into()),
                                        Value::Int(tv_sec_lo as i64),
                                    ),
                                    (Value::String("tvNsec".into()), Value::Int(tv_nsec as i64)),
                                ]),
                            ))
                        }
                        _ => None,
                    }
                };
                if let Some((name, payload)) = emission {
                    state.emit(name, payload);
                }
            }
        }
    }
}

impl Dispatch<ExtImageCopyCaptureCursorSessionV1, CursorSessionData> for WaylandState {
    fn event(
        state: &mut Self,
        _proxy: &ExtImageCopyCaptureCursorSessionV1,
        event: ext_image_copy_capture_cursor_session_v1::Event,
        data: &CursorSessionData,
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        let emission = {
            let Some(cursor) = state.image_capture.cursor_sessions.get_mut(&data.id) else {
                return;
            };
            match event {
                ext_image_copy_capture_cursor_session_v1::Event::Enter => {
                    cursor.entered = true;
                    Some((
                        "imageCapture.cursorEnter",
                        Value::Map(vec![(
                            Value::String("cursorSessionId".into()),
                            Value::Int(data.id as i64),
                        )]),
                    ))
                }
                ext_image_copy_capture_cursor_session_v1::Event::Leave => {
                    cursor.entered = false;
                    Some((
                        "imageCapture.cursorLeave",
                        Value::Map(vec![(
                            Value::String("cursorSessionId".into()),
                            Value::Int(data.id as i64),
                        )]),
                    ))
                }
                ext_image_copy_capture_cursor_session_v1::Event::Position { x, y } => {
                    cursor.position = (x, y);
                    Some((
                        "imageCapture.cursorPosition",
                        Value::Map(vec![
                            (
                                Value::String("cursorSessionId".into()),
                                Value::Int(data.id as i64),
                            ),
                            (Value::String("x".into()), Value::Int(x as i64)),
                            (Value::String("y".into()), Value::Int(y as i64)),
                        ]),
                    ))
                }
                ext_image_copy_capture_cursor_session_v1::Event::Hotspot { x, y } => {
                    cursor.hotspot = (x, y);
                    Some((
                        "imageCapture.cursorHotspot",
                        Value::Map(vec![
                            (
                                Value::String("cursorSessionId".into()),
                                Value::Int(data.id as i64),
                            ),
                            (Value::String("x".into()), Value::Int(x as i64)),
                            (Value::String("y".into()), Value::Int(y as i64)),
                        ]),
                    ))
                }
                _ => None,
            }
        };
        if let Some((name, payload)) = emission {
            state.emit(name, payload);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn solid_rgba(width: u32, height: u32, value: [u8; 4]) -> Vec<u8> {
        value
            .iter()
            .copied()
            .cycle()
            .take((width * height * 4) as usize)
            .collect()
    }

    #[test]
    fn scale_to_fit_keeps_source_without_limits() {
        let src = solid_rgba(4, 4, [1, 2, 3, 4]);
        let (out, width, height) = scale_to_fit(src.clone(), 4, 4, None, None);
        assert_eq!((width, height), (4, 4));
        assert_eq!(out, src);
    }

    #[test]
    fn scale_to_fit_preserves_aspect_ratio() {
        let src = solid_rgba(8, 4, [10, 20, 30, 40]);
        let (out, width, height) = scale_to_fit(src, 8, 4, Some(4), None);
        assert_eq!((width, height), (4, 2));
        assert_eq!(out, solid_rgba(4, 2, [10, 20, 30, 40]));
    }

    #[test]
    fn scale_to_fit_never_upscales() {
        let src = solid_rgba(4, 2, [1, 1, 1, 255]);
        let (out, width, height) = scale_to_fit(src.clone(), 4, 2, Some(100), Some(100));
        assert_eq!((width, height), (4, 2));
        assert_eq!(out, src);
    }

    #[test]
    fn downscale_shm_converts_xrgb_and_scales_in_one_pass() {
        let xrgb_src = vec![
            10, 20, 30, 0, 10, 20, 30, 0, 10, 20, 30, 0, 10, 20, 30, 0, 10, 20, 30, 0, 10, 20, 30,
            0, 10, 20, 30, 0, 10, 20, 30, 0,
        ];
        let out = downscale_shm_to_rgba(&xrgb_src, 4, 2, 16, Format::Xrgb8888, 2, 1);
        assert_eq!(out, vec![30, 20, 10, 255, 30, 20, 10, 255]);
    }
}
