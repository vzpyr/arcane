use crate::flutter_sys::*;
use wayland_client::protocol::wl_pointer::ButtonState;

#[derive(Default, Debug, Clone)]
pub struct TextInputPreedit {
    pub text: String,
    pub cursor_begin: i32,
    pub cursor_end: i32,
}

#[derive(Default, Debug)]
pub struct TextInputState {
    pub client_id: Option<i64>,
    pub input_action: String,
    pub text: String,
    pub selection_base: usize,
    pub selection_extent: usize,
    pub preedit: Option<TextInputPreedit>,
    pub last_sent_display: Option<String>,
}

pub fn utf16_to_byte_offset(s: &str, utf16_offset: usize) -> usize {
    let mut utf16_count = 0;
    for (byte_idx, ch) in s.char_indices() {
        if utf16_count >= utf16_offset {
            return byte_idx;
        }
        utf16_count += ch.len_utf16();
    }
    s.len()
}

pub fn byte_to_utf16_offset(s: &str, byte_offset: usize) -> usize {
    let byte_offset = byte_offset.min(s.len());
    s[..byte_offset].encode_utf16().count()
}

impl TextInputState {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn insert_text(&mut self, str_to_insert: &str) {
        let total_utf16 = self.text.encode_utf16().count();
        let sel_min = self
            .selection_base
            .min(self.selection_extent)
            .min(total_utf16);
        let sel_max = self
            .selection_base
            .max(self.selection_extent)
            .min(total_utf16);

        let start_byte = utf16_to_byte_offset(&self.text, sel_min);
        let end_byte = utf16_to_byte_offset(&self.text, sel_max);

        let mut new_text = String::with_capacity(self.text.len() + str_to_insert.len());
        new_text.push_str(&self.text[..start_byte]);
        new_text.push_str(str_to_insert);
        new_text.push_str(&self.text[end_byte..]);

        let inserted_utf16 = str_to_insert.encode_utf16().count();
        let new_utf16_pos = sel_min + inserted_utf16;

        self.text = new_text;
        self.selection_base = new_utf16_pos;
        self.selection_extent = new_utf16_pos;
    }

    pub fn backspace(&mut self) -> bool {
        let total_utf16 = self.text.encode_utf16().count();
        let sel_min = self
            .selection_base
            .min(self.selection_extent)
            .min(total_utf16);
        let sel_max = self
            .selection_base
            .max(self.selection_extent)
            .min(total_utf16);

        if sel_min != sel_max {
            let start_byte = utf16_to_byte_offset(&self.text, sel_min);
            let end_byte = utf16_to_byte_offset(&self.text, sel_max);
            let mut new_text = String::with_capacity(self.text.len());
            new_text.push_str(&self.text[..start_byte]);
            new_text.push_str(&self.text[end_byte..]);
            self.text = new_text;
            self.selection_base = sel_min;
            self.selection_extent = sel_min;
            true
        } else if sel_min > 0 {
            let start_byte = utf16_to_byte_offset(&self.text, sel_min);
            let prev_byte = self.text[..start_byte]
                .char_indices()
                .last()
                .map(|(idx, _)| idx)
                .unwrap_or(0);
            let deleted_utf16 = self.text[prev_byte..start_byte].encode_utf16().count();
            let mut new_text = String::with_capacity(self.text.len());
            new_text.push_str(&self.text[..prev_byte]);
            new_text.push_str(&self.text[start_byte..]);
            self.text = new_text;
            self.selection_base = sel_min.saturating_sub(deleted_utf16);
            self.selection_extent = self.selection_base;
            true
        } else {
            false
        }
    }

    pub fn delete(&mut self) -> bool {
        let total_utf16 = self.text.encode_utf16().count();
        let sel_min = self
            .selection_base
            .min(self.selection_extent)
            .min(total_utf16);
        let sel_max = self
            .selection_base
            .max(self.selection_extent)
            .min(total_utf16);

        if sel_min != sel_max {
            let start_byte = utf16_to_byte_offset(&self.text, sel_min);
            let end_byte = utf16_to_byte_offset(&self.text, sel_max);
            let mut new_text = String::with_capacity(self.text.len());
            new_text.push_str(&self.text[..start_byte]);
            new_text.push_str(&self.text[end_byte..]);
            self.text = new_text;
            self.selection_base = sel_min;
            self.selection_extent = sel_min;
            true
        } else if sel_min < total_utf16 {
            let start_byte = utf16_to_byte_offset(&self.text, sel_min);
            let next_char_len = self.text[start_byte..]
                .chars()
                .next()
                .map(|c| c.len_utf8())
                .unwrap_or(0);
            let mut new_text = String::with_capacity(self.text.len());
            new_text.push_str(&self.text[..start_byte]);
            new_text.push_str(&self.text[start_byte + next_char_len..]);
            self.text = new_text;
            self.selection_base = sel_min;
            self.selection_extent = sel_min;
            true
        } else {
            false
        }
    }

    pub fn remove_before_selection(&mut self, inserted: &str) -> bool {
        let count = inserted.encode_utf16().count();
        if count == 0 {
            return false;
        }
        let total_utf16 = self.text.encode_utf16().count();
        let cursor = self.selection_base.min(total_utf16);
        if cursor < count {
            return false;
        }
        let start = utf16_to_byte_offset(&self.text, cursor - count);
        let end = utf16_to_byte_offset(&self.text, cursor);
        if self.text[start..end] != *inserted {
            return false;
        }
        let mut new_text = String::with_capacity(self.text.len());
        new_text.push_str(&self.text[..start]);
        new_text.push_str(&self.text[end..]);
        self.text = new_text;
        self.selection_base = cursor - count;
        self.selection_extent = cursor - count;
        true
    }

    pub fn delete_surrounding(&mut self, before: usize, after: usize) -> bool {
        if before == 0 && after == 0 {
            return false;
        }
        let total_utf16 = self.text.encode_utf16().count();
        let sel_min = self
            .selection_base
            .min(self.selection_extent)
            .min(total_utf16);
        let sel_max = self
            .selection_base
            .max(self.selection_extent)
            .min(total_utf16);
        let start_byte = utf16_to_byte_offset(&self.text, sel_min);
        let end_byte = utf16_to_byte_offset(&self.text, sel_max);
        let mut before_start = start_byte.saturating_sub(before);
        while before_start > 0 && !self.text.is_char_boundary(before_start) {
            before_start -= 1;
        }
        let mut after_end = (end_byte + after).min(self.text.len());
        while after_end < self.text.len() && !self.text.is_char_boundary(after_end) {
            after_end += 1;
        }
        if before_start == start_byte && after_end == end_byte {
            return false;
        }
        let mut new_text = String::with_capacity(self.text.len());
        new_text.push_str(&self.text[..before_start]);
        new_text.push_str(&self.text[after_end..]);
        let new_cursor = byte_to_utf16_offset(&new_text, before_start);
        self.text = new_text;
        self.selection_base = new_cursor;
        self.selection_extent = new_cursor;
        true
    }

    pub fn display_state(&self) -> (String, usize, usize, i64, i64) {
        let total_utf16 = self.text.encode_utf16().count();
        let sel_min = self
            .selection_base
            .min(self.selection_extent)
            .min(total_utf16);
        let sel_max = self
            .selection_base
            .max(self.selection_extent)
            .min(total_utf16);
        let Some(preedit) = &self.preedit else {
            return (
                self.text.clone(),
                self.selection_base,
                self.selection_extent,
                -1,
                -1,
            );
        };
        let start_byte = utf16_to_byte_offset(&self.text, sel_min);
        let end_byte = utf16_to_byte_offset(&self.text, sel_max);
        let mut display = String::with_capacity(
            self.text.len() + preedit.text.len().saturating_sub(end_byte - start_byte),
        );
        display.push_str(&self.text[..start_byte]);
        display.push_str(&preedit.text);
        display.push_str(&self.text[end_byte..]);
        let composing_base = sel_min;
        let composing_extent = composing_base + preedit.text.encode_utf16().count();
        if preedit.cursor_begin < 0 && preedit.cursor_end < 0 {
            return (
                display,
                composing_extent,
                composing_extent,
                composing_base as i64,
                composing_extent as i64,
            );
        }
        let cursor_begin = (preedit.cursor_begin.max(0) as usize).min(preedit.text.len());
        let cursor_end = (preedit.cursor_end.max(0) as usize).min(preedit.text.len());
        let selection_base = composing_base + byte_to_utf16_offset(&preedit.text, cursor_begin);
        let selection_extent = composing_base + byte_to_utf16_offset(&preedit.text, cursor_end);
        (
            display,
            selection_base,
            selection_extent,
            composing_base as i64,
            composing_extent as i64,
        )
    }
}

pub fn xkb_to_physical_key(raw_code: u32) -> u64 {
    let xkb_keycode = raw_code + 8;
    match xkb_keycode {
        0x09 => 0x00070029,
        0x0a => 0x0007001e,
        0x0b => 0x0007001f,
        0x0c => 0x00070020,
        0x0d => 0x00070021,
        0x0e => 0x00070022,
        0x0f => 0x00070023,
        0x10 => 0x00070024,
        0x11 => 0x00070025,
        0x12 => 0x00070026,
        0x13 => 0x00070027,
        0x14 => 0x0007002d,
        0x15 => 0x0007002e,
        0x16 => 0x0007002a,
        0x17 => 0x0007002b,
        0x18 => 0x00070014,
        0x19 => 0x0007001a,
        0x1a => 0x00070008,
        0x1b => 0x00070015,
        0x1c => 0x00070017,
        0x1d => 0x0007001c,
        0x1e => 0x00070018,
        0x1f => 0x0007000c,
        0x20 => 0x00070012,
        0x21 => 0x00070013,
        0x22 => 0x0007002f,
        0x23 => 0x00070030,
        0x24 => 0x00070028,
        0x25 => 0x000700e0,
        0x26 => 0x00070004,
        0x27 => 0x00070016,
        0x28 => 0x00070007,
        0x29 => 0x00070009,
        0x2a => 0x0007000a,
        0x2b => 0x0007000b,
        0x2c => 0x0007000d,
        0x2d => 0x0007000e,
        0x2e => 0x0007000f,
        0x2f => 0x00070033,
        0x30 => 0x00070034,
        0x31 => 0x00070035,
        0x32 => 0x000700e1,
        0x33 => 0x00070031,
        0x34 => 0x0007001d,
        0x35 => 0x0007001b,
        0x36 => 0x00070006,
        0x37 => 0x00070019,
        0x38 => 0x00070005,
        0x39 => 0x00070011,
        0x3a => 0x00070010,
        0x3b => 0x00070036,
        0x3c => 0x00070037,
        0x3d => 0x00070038,
        0x3e => 0x000700e5,
        0x3f => 0x00070055,
        0x40 => 0x000700e2,
        0x41 => 0x0007002c,
        0x42 => 0x00070039,
        0x43 => 0x0007003a,
        0x44 => 0x0007003b,
        0x45 => 0x0007003c,
        0x46 => 0x0007003d,
        0x47 => 0x0007003e,
        0x48 => 0x0007003f,
        0x49 => 0x00070040,
        0x4a => 0x00070041,
        0x4b => 0x00070042,
        0x4c => 0x00070043,
        0x5f => 0x00070044,
        0x60 => 0x00070045,
        0x6e => 0x0007004a,
        0x6f => 0x00070052,
        0x70 => 0x0007004b,
        0x71 => 0x00070050,
        0x72 => 0x0007004f,
        0x73 => 0x0007004d,
        0x74 => 0x00070051,
        0x75 => 0x0007004e,
        0x77 => 0x0007004c,
        0x85 => 0x000700e3,
        0x86 => 0x000700e7,
        _ => 0x01500000000 | (xkb_keycode as u64),
    }
}

pub fn xkb_to_logical_key(keysym: u32) -> u64 {
    match keysym {
        0xff08 => 0x00100000008,
        0xff09 | 0xfe20 => 0x00100000009,
        0xff0d => 0x0010000000d,
        0xff8d => 0x0010000000d,
        0xff1b => 0x0010000001b,
        0xffff => 0x0010000007f,
        0xff50 => 0x00100000306,
        0xff51 => 0x00100000302,
        0xff52 => 0x00100000304,
        0xff53 => 0x00100000303,
        0xff54 => 0x00100000301,
        0xff55 => 0x00100000308,
        0xff56 => 0x00100000307,
        0xff57 => 0x00100000305,

        0xffe1 => 0x00200000102,
        0xffe2 => 0x00200000103,
        0xffe3 => 0x00200000100,
        0xffe4 => 0x00200000101,
        0xffe5 => 0x00100000104,
        0xffe9 => 0x00200000104,
        0xffea => 0x00200000105,
        0xffeb => 0x00200000106,
        0xffec => 0x00200000107,

        k if k < 0x10000 => {
            let lower = if (65..=90).contains(&k) { k + 32 } else { k };
            lower as u64
        }
        k => 0x01500000000 | (k as u64),
    }
}

pub struct InputState {
    pub current_view_id: Option<i64>,
    pub keyboard_focused_view_id: Option<i64>,
    pub pointer_x: f64,
    pub pointer_y: f64,
    pub buttons: i64,
    pub scroll_multiplier: f64,
}

impl Default for InputState {
    fn default() -> Self {
        Self {
            current_view_id: None,
            keyboard_focused_view_id: None,
            pointer_x: 0.0,
            pointer_y: 0.0,
            buttons: 0,
            scroll_multiplier: 2.5,
        }
    }
}

impl InputState {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn make_key_event(
        type_: FlutterKeyEventType,
        raw_code: u32,
        keysym: u32,
        character: Option<*const std::os::raw::c_char>,
    ) -> FlutterKeyEvent {
        let timestamp_micros = unsafe { FlutterEngineGetCurrentTime() / 1000 } as f64;
        let physical = xkb_to_physical_key(raw_code);
        let logical = xkb_to_logical_key(keysym);

        FlutterKeyEvent {
            struct_size: std::mem::size_of::<FlutterKeyEvent>(),
            timestamp: timestamp_micros,
            type_,
            physical,
            logical,
            character: character.unwrap_or(std::ptr::null()),
            synthesized: false,
            device_type: FlutterKeyEventDeviceType_kFlutterKeyEventDeviceTypeKeyboard,
        }
    }

    #[allow(clippy::too_many_arguments)]
    pub fn make_pointer_event(
        &self,
        phase: FlutterPointerPhase,
        view_id: i64,
        x: f64,
        y: f64,
        buttons: i64,
        signal_kind: FlutterPointerSignalKind,
        scroll_delta_x: f64,
        scroll_delta_y: f64,
    ) -> FlutterPointerEvent {
        let timestamp_micros = unsafe { FlutterEngineGetCurrentTime() / 1000 } as usize;

        FlutterPointerEvent {
            struct_size: std::mem::size_of::<FlutterPointerEvent>(),
            phase,
            timestamp: timestamp_micros,
            x,
            y,
            device: 0,
            signal_kind,
            scroll_delta_x,
            scroll_delta_y,
            device_kind: FlutterPointerDeviceKind_kFlutterPointerDeviceKindMouse,
            buttons,
            pan_x: 0.0,
            pan_y: 0.0,
            scale: 1.0,
            rotation: 0.0,
            view_id,
            pressure: 0.0,
            pressure_min: 0.0,
            pressure_max: 0.0,
        }
    }

    pub fn update_button(&mut self, button: u32, state: ButtonState) -> i64 {
        let mask = match button {
            0x110 => 1,
            0x111 => 2,
            0x112 => 4,
            _ => 1,
        };

        match state {
            ButtonState::Pressed => self.buttons |= mask,
            ButtonState::Released => self.buttons &= !mask,
            _ => {}
        }

        self.buttons
    }
}
