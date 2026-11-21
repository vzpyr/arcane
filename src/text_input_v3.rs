use std::time::{Duration, Instant};

use wayland_client::{
    Connection, Dispatch, Proxy, QueueHandle,
    protocol::{wl_seat::WlSeat, wl_surface::WlSurface},
};
use wayland_protocols::wp::text_input::zv3::client::{
    zwp_text_input_manager_v3::ZwpTextInputManagerV3,
    zwp_text_input_v3::{self, ChangeCause, ContentHint, ContentPurpose, ZwpTextInputV3},
};

use crate::bridge::Value;
use crate::flutter_sys::FlutterPlatformMessageResponseHandle;
use crate::input::utf16_to_byte_offset;
use crate::wayland::WaylandState;

const CHANGE_CAUSE_INPUT_METHOD: u32 = 0;
const CHANGE_CAUSE_OTHER: u32 = 1;

const HINT_COMPLETION: u32 = 0x1;
const HINT_SPELLCHECK: u32 = 0x2;
const HINT_AUTO_CAPITALIZATION: u32 = 0x4;
const HINT_UPPERCASE: u32 = 0x10;
const HINT_TITLECASE: u32 = 0x20;
const HINT_HIDDEN_TEXT: u32 = 0x40;
const HINT_SENSITIVE_DATA: u32 = 0x80;
const HINT_MULTILINE: u32 = 0x200;

const PURPOSE_NORMAL: u32 = 0;
const PURPOSE_ALPHA: u32 = 1;
const PURPOSE_DIGITS: u32 = 2;
const PURPOSE_NUMBER: u32 = 3;
const PURPOSE_PHONE: u32 = 4;
const PURPOSE_URL: u32 = 5;
const PURPOSE_EMAIL: u32 = 6;
const PURPOSE_NAME: u32 = 7;
const PURPOSE_PASSWORD: u32 = 8;
const PURPOSE_PIN: u32 = 9;
const PURPOSE_DATE: u32 = 10;
const PURPOSE_TIME: u32 = 11;
const PURPOSE_DATETIME: u32 = 12;
const PURPOSE_TERMINAL: u32 = 13;

#[derive(Debug, Clone)]
pub struct TextInputV3Preedit {
    pub text: String,
    pub cursor_begin: i32,
    pub cursor_end: i32,
}

#[derive(Debug, Default)]
pub struct TextInputV3Pending {
    pub preedit: Option<(Option<String>, i32, i32)>,
    pub commit: Option<String>,
    pub delete: Option<(u32, u32)>,
    pub action: Option<u32>,
    pub preedit_hints: Vec<(u32, u32, u32)>,
}

pub struct TextInputV3State {
    pub manager: Option<ZwpTextInputManagerV3>,
    pub text_input: Option<ZwpTextInputV3>,
    pub wants_enabled: bool,
    pub enabled: bool,
    pub entered_view_id: Option<i64>,
    pub entered_surface: Option<WlSurface>,
    pub commit_count: u32,
    pub pending: TextInputV3Pending,
    pub preedit: Option<TextInputV3Preedit>,
    pub language: Option<String>,
    pub content_hint: u32,
    pub content_purpose: u32,
    pub cursor_rect: Option<(i32, i32, i32, i32)>,
    pub available_actions: Vec<u32>,
    pub pending_local_inserts: Vec<String>,
    pub ime_active: bool,
    pub last_ime_event: Option<Instant>,
    pub has_sent_surrounding: bool,
}

impl TextInputV3State {
    pub fn new(manager: Option<ZwpTextInputManagerV3>) -> Self {
        Self {
            manager,
            text_input: None,
            wants_enabled: false,
            enabled: false,
            entered_view_id: None,
            entered_surface: None,
            commit_count: 0,
            pending: TextInputV3Pending::default(),
            preedit: None,
            language: None,
            content_hint: 0,
            content_purpose: PURPOSE_NORMAL,
            cursor_rect: None,
            available_actions: Vec::new(),
            pending_local_inserts: Vec::new(),
            ime_active: false,
            last_ime_event: None,
            has_sent_surrounding: false,
        }
    }

    pub fn mark_local_insert(&mut self, text: &str) {
        if self.enabled {
            self.pending_local_inserts.push(text.to_string());
        }
    }

    pub fn should_suppress_local_insert(&self) -> bool {
        if self.preedit.is_some() {
            return true;
        }
        if !self.ime_active {
            return false;
        }
        self.last_ime_event
            .map(|at| at.elapsed() < Duration::from_secs(2))
            .unwrap_or(false)
    }
}

impl WaylandState {
    pub fn create_text_input_v3(&mut self, qh: &QueueHandle<WaylandState>, seat: &WlSeat) {
        if self.text_input_v3.text_input.is_some() {
            return;
        }
        let Some(manager) = self.text_input_v3.manager.clone() else {
            return;
        };
        let text_input = manager.get_text_input(seat, qh, ());
        self.text_input_v3.text_input = Some(text_input);
    }

    pub fn text_input_v3_enable(&mut self) {
        let Some(text_input) = self.text_input_v3.text_input.clone() else {
            return;
        };
        if self.text_input_v3.entered_surface.is_none() {
            return;
        }
        if self.text_input_v3.enabled {
            self.text_input_v3_sync_state(CHANGE_CAUSE_OTHER);
            return;
        }
        text_input.enable();
        self.text_input_v3.enabled = true;
        self.text_input_v3.ime_active = false;
        self.text_input_v3.has_sent_surrounding = false;
        self.text_input_v3.pending_local_inserts.clear();
        self.text_input_v3_sync_state(CHANGE_CAUSE_OTHER);
        let _ = self.conn.flush();
    }

    pub fn text_input_v3_disable(&mut self) {
        let Some(text_input) = self.text_input_v3.text_input.clone() else {
            return;
        };
        if !self.text_input_v3.enabled {
            return;
        }
        text_input.disable();
        text_input.commit();
        self.text_input_v3.commit_count += 1;
        self.text_input_v3.enabled = false;
        self.text_input_v3.ime_active = false;
        self.text_input_v3.pending_local_inserts.clear();
        self.text_input_v3.preedit = None;
        self.text_input.preedit = None;
        self.send_text_input_update();
        let _ = self.conn.flush();
    }

    pub fn text_input_v3_sync_state(&mut self, cause: u32) {
        if !self.text_input_v3.enabled {
            return;
        }
        let Some(text_input) = self.text_input_v3.text_input.clone() else {
            return;
        };
        let total_utf16 = self.text_input.text.encode_utf16().count();
        let cursor_utf16 = self.text_input.selection_base.min(total_utf16);
        let anchor_utf16 = self.text_input.selection_extent.min(total_utf16);
        let cursor_byte = utf16_to_byte_offset(&self.text_input.text, cursor_utf16);
        let anchor_byte = utf16_to_byte_offset(&self.text_input.text, anchor_utf16);
        let (surrounding, cursor, anchor) =
            clamp_surrounding(&self.text_input.text, cursor_byte, anchor_byte);
        if !surrounding.is_empty() || self.text_input_v3.has_sent_surrounding {
            text_input.set_surrounding_text(surrounding, cursor, anchor);
            self.text_input_v3.has_sent_surrounding = true;
        }
        text_input.set_text_change_cause(change_cause(cause));
        text_input.set_content_type(
            ContentHint::from_bits_retain(self.text_input_v3.content_hint),
            content_purpose(self.text_input_v3.content_purpose),
        );
        if let Some((x, y, width, height)) = self.text_input_v3.cursor_rect {
            text_input.set_cursor_rectangle(x, y, width, height);
        }
        text_input.commit();
        self.text_input_v3.commit_count += 1;
        let _ = self.conn.flush();
    }

    pub fn text_input_v3_sync_after_edit(&mut self) {
        if self.text_input_v3.enabled {
            self.text_input_v3_sync_state(CHANGE_CAUSE_OTHER);
        }
    }

    fn text_input_v3_apply_done(&mut self) {
        let pending = std::mem::take(&mut self.text_input_v3.pending);
        self.text_input_v3.preedit = None;
        self.text_input.preedit = None;
        if pending.preedit.is_some() || pending.commit.is_some() {
            let inserts = std::mem::take(&mut self.text_input_v3.pending_local_inserts);
            for text in inserts.iter().rev() {
                self.text_input.remove_before_selection(text);
            }
        }
        if let Some((before, after)) = pending.delete {
            self.text_input
                .delete_surrounding(before as usize, after as usize);
        }
        if let Some(text) = pending.commit
            && !text.is_empty()
        {
            self.text_input.insert_text(&text);
        }
        if let Some((Some(text), cursor_begin, cursor_end)) = pending.preedit
            && !text.is_empty()
        {
            self.text_input_v3.preedit = Some(TextInputV3Preedit {
                text: text.clone(),
                cursor_begin,
                cursor_end,
            });
            self.text_input.preedit = Some(crate::input::TextInputPreedit {
                text,
                cursor_begin,
                cursor_end,
            });
        }
        self.send_text_input_update();
        if let Some(action) = pending.action
            && action == 1
        {
            self.send_text_input_action();
        }
        self.text_input_v3_sync_state(CHANGE_CAUSE_INPUT_METHOD);
    }

    pub fn handle_text_input_v3_get_state(
        &self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let preedit = self.text_input_v3.preedit.as_ref().map(|preedit| {
            Value::Map(vec![
                (
                    Value::String("text".into()),
                    Value::String(preedit.text.clone()),
                ),
                (
                    Value::String("cursorBegin".into()),
                    Value::Int(preedit.cursor_begin as i64),
                ),
                (
                    Value::String("cursorEnd".into()),
                    Value::Int(preedit.cursor_end as i64),
                ),
            ])
        });
        self.respond(
            response_handle,
            Value::Map(vec![
                (
                    Value::String("supported".into()),
                    Value::Bool(self.text_input_v3.manager.is_some()),
                ),
                (
                    Value::String("created".into()),
                    Value::Bool(self.text_input_v3.text_input.is_some()),
                ),
                (
                    Value::String("enabled".into()),
                    Value::Bool(self.text_input_v3.enabled),
                ),
                (
                    Value::String("wantsEnabled".into()),
                    Value::Bool(self.text_input_v3.wants_enabled),
                ),
                (
                    Value::String("viewId".into()),
                    self.text_input_v3
                        .entered_view_id
                        .map(Value::Int)
                        .unwrap_or(Value::Null),
                ),
                (
                    Value::String("contentHint".into()),
                    Value::Int(self.text_input_v3.content_hint as i64),
                ),
                (
                    Value::String("contentPurpose".into()),
                    Value::Int(self.text_input_v3.content_purpose as i64),
                ),
                (
                    Value::String("language".into()),
                    self.text_input_v3
                        .language
                        .clone()
                        .map(Value::String)
                        .unwrap_or(Value::Null),
                ),
                (
                    Value::String("preedit".into()),
                    preedit.unwrap_or(Value::Null),
                ),
            ]),
        );
    }

    pub fn handle_text_input_v3_create(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if let Some(seat) = self.seat.clone() {
            let qh = self.qh.clone();
            self.create_text_input_v3(&qh, &seat);
        }
        self.respond(
            response_handle,
            Value::Bool(self.text_input_v3.text_input.is_some()),
        );
    }

    pub fn handle_text_input_v3_destroy_manager(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if let Some(manager) = self.text_input_v3.manager.take() {
            manager.destroy();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_text_input_v3_enable(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        self.text_input_v3.wants_enabled = true;
        self.text_input_v3_enable();
        self.respond_ok(response_handle);
    }

    pub fn handle_text_input_v3_disable(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        self.text_input_v3.wants_enabled = false;
        self.text_input_v3_disable();
        self.respond_ok(response_handle);
    }

    pub fn handle_text_input_v3_set_surrounding_text(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let text = args
            .get_map_value("text")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string();
        let cursor = args
            .get_map_value("cursor")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as i32;
        let anchor = args
            .get_map_value("anchor")
            .and_then(|v| v.as_i64())
            .unwrap_or(cursor as i64) as i32;
        if let Some(text_input) = &self.text_input_v3.text_input {
            text_input.set_surrounding_text(text, cursor, anchor);
            self.text_input_v3.has_sent_surrounding = true;
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_text_input_v3_set_text_change_cause(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let cause = args
            .get_map_value("cause")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u32;
        if let Some(text_input) = &self.text_input_v3.text_input {
            text_input.set_text_change_cause(change_cause(cause));
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_text_input_v3_set_content_type(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let hint = args
            .get_map_value("hint")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u32;
        let purpose = args
            .get_map_value("purpose")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as u32;
        self.text_input_v3.content_hint = hint;
        self.text_input_v3.content_purpose = purpose;
        if let Some(text_input) = &self.text_input_v3.text_input {
            text_input.set_content_type(
                ContentHint::from_bits_retain(hint),
                content_purpose(purpose),
            );
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_text_input_v3_set_cursor_rectangle(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let x = args
            .get_map_value("x")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as i32;
        let y = args
            .get_map_value("y")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as i32;
        let width = args
            .get_map_value("width")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as i32;
        let height = args
            .get_map_value("height")
            .and_then(|v| v.as_i64())
            .unwrap_or(0) as i32;
        self.text_input_v3.cursor_rect = Some((x, y, width, height));
        if let Some(text_input) = &self.text_input_v3.text_input {
            text_input.set_cursor_rectangle(x, y, width, height);
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_text_input_v3_commit(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if let Some(text_input) = &self.text_input_v3.text_input {
            text_input.commit();
            self.text_input_v3.commit_count += 1;
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_text_input_v3_set_available_actions(
        &mut self,
        args: Value,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        let actions: Vec<u32> = args
            .get_map_value("actions")
            .and_then(|v| v.as_list())
            .map(|list| {
                list.iter()
                    .filter_map(|v| v.as_i64())
                    .map(|v| v as u32)
                    .collect()
            })
            .unwrap_or_default();
        self.text_input_v3.available_actions = actions.clone();
        if let Some(text_input) = &self.text_input_v3.text_input
            && text_input.version() >= 2
        {
            let mut bytes = Vec::with_capacity(actions.len() * 4);
            for action in &actions {
                bytes.extend_from_slice(&action.to_ne_bytes());
            }
            text_input.set_available_actions(bytes);
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_text_input_v3_show_input_panel(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if let Some(text_input) = &self.text_input_v3.text_input
            && text_input.version() >= 2
        {
            text_input.show_input_panel();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_text_input_v3_hide_input_panel(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if let Some(text_input) = &self.text_input_v3.text_input
            && text_input.version() >= 2
        {
            text_input.hide_input_panel();
            let _ = self.conn.flush();
        }
        self.respond_ok(response_handle);
    }

    pub fn handle_text_input_v3_destroy(
        &mut self,
        response_handle: *const FlutterPlatformMessageResponseHandle,
    ) {
        if let Some(text_input) = self.text_input_v3.text_input.take() {
            text_input.destroy();
            let _ = self.conn.flush();
        }
        self.text_input_v3.enabled = false;
        self.text_input_v3.wants_enabled = false;
        self.text_input_v3.entered_surface = None;
        self.text_input_v3.entered_view_id = None;
        self.text_input_v3.preedit = None;
        self.respond_ok(response_handle);
    }

    pub fn text_input_v3_set_content_type(&mut self, hint: u32, purpose: u32) {
        self.text_input_v3.content_hint = hint;
        self.text_input_v3.content_purpose = purpose;
        if self.text_input_v3.enabled {
            self.text_input_v3_sync_state(CHANGE_CAUSE_OTHER);
        }
    }
}

pub fn content_type_from_flutter_config(config: &serde_json::Value) -> (u32, u32) {
    let mut hint = 0u32;
    let mut purpose = PURPOSE_NORMAL;
    let input_type = config
        .get("inputType")
        .and_then(|value| value.get("name"))
        .and_then(|value| value.as_str())
        .unwrap_or("TextInputType.text");
    match input_type {
        "TextInputType.multiline" => {
            hint |= HINT_MULTILINE;
        }
        "TextInputType.number" => purpose = PURPOSE_NUMBER,
        "TextInputType.numberWithOptions" => purpose = PURPOSE_NUMBER,
        "TextInputType.phone" => purpose = PURPOSE_PHONE,
        "TextInputType.datetime" => purpose = PURPOSE_DATETIME,
        "TextInputType.emailAddress" => purpose = PURPOSE_EMAIL,
        "TextInputType.url" => purpose = PURPOSE_URL,
        "TextInputType.name" => purpose = PURPOSE_NAME,
        "TextInputType.streetAddress" => purpose = PURPOSE_NORMAL,
        "TextInputType.visiblePassword" => purpose = PURPOSE_PASSWORD,
        "TextInputType.text" => purpose = PURPOSE_NORMAL,
        "TextInputType.none" => purpose = PURPOSE_NORMAL,
        _ => purpose = PURPOSE_NORMAL,
    }
    if config
        .get("obscureText")
        .and_then(|value| value.as_bool())
        .unwrap_or(false)
    {
        hint |= HINT_HIDDEN_TEXT | HINT_SENSITIVE_DATA;
        purpose = PURPOSE_PASSWORD;
    }
    if config
        .get("autocorrect")
        .and_then(|value| value.as_bool())
        .unwrap_or(false)
    {
        hint |= HINT_SPELLCHECK | HINT_COMPLETION;
    }
    if config
        .get("enableSuggestions")
        .and_then(|value| value.as_bool())
        .unwrap_or(true)
    {
        hint |= HINT_COMPLETION;
    }
    match config
        .get("textCapitalization")
        .and_then(|value| value.as_str())
        .unwrap_or("TextCapitalization.none")
    {
        "TextCapitalization.characters" => hint |= HINT_UPPERCASE,
        "TextCapitalization.words" => hint |= HINT_TITLECASE,
        "TextCapitalization.sentences" => hint |= HINT_AUTO_CAPITALIZATION,
        _ => {}
    }
    (hint, purpose)
}

fn clamp_surrounding(text: &str, cursor: usize, anchor: usize) -> (String, i32, i32) {
    const MAX_BYTES: usize = 4000;
    if text.len() <= MAX_BYTES {
        return (text.to_string(), cursor as i32, anchor as i32);
    }
    let mut start = cursor.saturating_sub(MAX_BYTES / 2);
    while start > 0 && !text.is_char_boundary(start) {
        start -= 1;
    }
    let mut end = (start + MAX_BYTES).min(text.len());
    while end < text.len() && !text.is_char_boundary(end) {
        end += 1;
    }
    let trimmed = &text[start..end];
    let new_cursor = cursor.saturating_sub(start).min(trimmed.len()) as i32;
    let new_anchor = anchor.saturating_sub(start).min(trimmed.len()) as i32;
    (trimmed.to_string(), new_cursor, new_anchor)
}

fn change_cause(cause: u32) -> ChangeCause {
    match cause {
        CHANGE_CAUSE_OTHER => ChangeCause::Other,
        _ => ChangeCause::InputMethod,
    }
}

fn content_purpose(purpose: u32) -> ContentPurpose {
    match purpose {
        PURPOSE_ALPHA => ContentPurpose::Alpha,
        PURPOSE_DIGITS => ContentPurpose::Digits,
        PURPOSE_NUMBER => ContentPurpose::Number,
        PURPOSE_PHONE => ContentPurpose::Phone,
        PURPOSE_URL => ContentPurpose::Url,
        PURPOSE_EMAIL => ContentPurpose::Email,
        PURPOSE_NAME => ContentPurpose::Name,
        PURPOSE_PASSWORD => ContentPurpose::Password,
        PURPOSE_PIN => ContentPurpose::Pin,
        PURPOSE_DATE => ContentPurpose::Date,
        PURPOSE_TIME => ContentPurpose::Time,
        PURPOSE_DATETIME => ContentPurpose::Datetime,
        PURPOSE_TERMINAL => ContentPurpose::Terminal,
        _ => ContentPurpose::Normal,
    }
}

impl Dispatch<ZwpTextInputV3, ()> for WaylandState {
    fn event(
        state: &mut Self,
        _proxy: &ZwpTextInputV3,
        event: zwp_text_input_v3::Event,
        _data: &(),
        _conn: &Connection,
        _qh: &QueueHandle<Self>,
    ) {
        match event {
            zwp_text_input_v3::Event::Enter { surface } => {
                let view_id = state
                    .surfaces
                    .find_by_wl_surface(&surface)
                    .map(|(view_id, _)| view_id);
                state.text_input_v3.entered_view_id = view_id;
                state.text_input_v3.entered_surface = Some(surface);
                state.emit(
                    "textInputV3.enter",
                    Value::Map(vec![(
                        Value::String("viewId".into()),
                        view_id.map(Value::Int).unwrap_or(Value::Null),
                    )]),
                );
                if state.text_input_v3.wants_enabled {
                    state.text_input_v3_enable();
                }
            }
            zwp_text_input_v3::Event::Leave { surface } => {
                let matches = state
                    .text_input_v3
                    .entered_surface
                    .as_ref()
                    .map(|entered| entered == &surface)
                    .unwrap_or(false);
                if matches {
                    let view_id = state.text_input_v3.entered_view_id;
                    state.text_input_v3_disable();
                    state.text_input_v3.entered_surface = None;
                    state.text_input_v3.entered_view_id = None;
                    state.text_input_v3.ime_active = false;
                    state.text_input_v3.pending_local_inserts.clear();
                    state.text_input_v3.preedit = None;
                    state.text_input.preedit = None;
                    state.send_text_input_update();
                    state.emit(
                        "textInputV3.leave",
                        Value::Map(vec![(
                            Value::String("viewId".into()),
                            view_id.map(Value::Int).unwrap_or(Value::Null),
                        )]),
                    );
                }
            }
            zwp_text_input_v3::Event::PreeditString {
                text,
                cursor_begin,
                cursor_end,
            } => {
                state.text_input_v3.ime_active = true;
                state.text_input_v3.last_ime_event = Some(Instant::now());
                state.text_input_v3.pending.preedit =
                    Some((text.clone(), cursor_begin, cursor_end));
                state.emit(
                    "textInputV3.preedit",
                    Value::Map(vec![
                        (
                            Value::String("text".into()),
                            text.map(Value::String).unwrap_or(Value::Null),
                        ),
                        (
                            Value::String("cursorBegin".into()),
                            Value::Int(cursor_begin as i64),
                        ),
                        (
                            Value::String("cursorEnd".into()),
                            Value::Int(cursor_end as i64),
                        ),
                    ]),
                );
            }
            zwp_text_input_v3::Event::CommitString { text } => {
                state.text_input_v3.ime_active = true;
                state.text_input_v3.last_ime_event = Some(Instant::now());
                let value = text.clone().unwrap_or_default();
                state.text_input_v3.pending.commit = Some(value);
                state.emit(
                    "textInputV3.commit",
                    Value::Map(vec![(
                        Value::String("text".into()),
                        text.map(Value::String).unwrap_or(Value::Null),
                    )]),
                );
            }
            zwp_text_input_v3::Event::DeleteSurroundingText {
                before_length,
                after_length,
            } => {
                state.text_input_v3.ime_active = true;
                state.text_input_v3.last_ime_event = Some(Instant::now());
                state.text_input_v3.pending.delete = Some((before_length, after_length));
                state.emit(
                    "textInputV3.deleteSurroundingText",
                    Value::Map(vec![
                        (
                            Value::String("beforeLength".into()),
                            Value::Int(before_length as i64),
                        ),
                        (
                            Value::String("afterLength".into()),
                            Value::Int(after_length as i64),
                        ),
                    ]),
                );
            }
            zwp_text_input_v3::Event::Done { serial } => {
                state.emit(
                    "textInputV3.done",
                    Value::Map(vec![(
                        Value::String("serial".into()),
                        Value::Int(serial as i64),
                    )]),
                );
                state.text_input_v3_apply_done();
            }
            zwp_text_input_v3::Event::Action { action, serial } => {
                let action_value = match action {
                    wayland_client::WEnum::Value(value) => value as u32,
                    wayland_client::WEnum::Unknown(value) => value,
                };
                state.text_input_v3.pending.action = Some(action_value);
                state.emit(
                    "textInputV3.action",
                    Value::Map(vec![
                        (
                            Value::String("action".into()),
                            Value::Int(action_value as i64),
                        ),
                        (Value::String("serial".into()), Value::Int(serial as i64)),
                    ]),
                );
            }
            zwp_text_input_v3::Event::Language { language } => {
                state.text_input_v3.language = Some(language.clone());
                state.emit(
                    "textInputV3.language",
                    Value::Map(vec![(
                        Value::String("language".into()),
                        Value::String(language),
                    )]),
                );
            }
            zwp_text_input_v3::Event::PreeditHint { start, end, hint } => {
                let hint_value = match hint {
                    wayland_client::WEnum::Value(value) => value as u32,
                    wayland_client::WEnum::Unknown(value) => value,
                };
                state
                    .text_input_v3
                    .pending
                    .preedit_hints
                    .push((start, end, hint_value));
                state.emit(
                    "textInputV3.preeditHint",
                    Value::Map(vec![
                        (Value::String("start".into()), Value::Int(start as i64)),
                        (Value::String("end".into()), Value::Int(end as i64)),
                        (Value::String("hint".into()), Value::Int(hint_value as i64)),
                    ]),
                );
            }
            _ => {}
        }
    }
}
