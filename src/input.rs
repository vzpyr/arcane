use crate::flutter_sys::*;
use wayland_client::protocol::wl_pointer::ButtonState;

#[derive(Default, Debug)]
pub struct TextInputState {
    pub client_id: Option<i64>,
    pub input_action: String,
    pub text: String,
    pub selection_base: usize,
    pub selection_extent: usize,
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
        let sel_min = self.selection_base.min(self.selection_extent).min(total_utf16);
        let sel_max = self.selection_base.max(self.selection_extent).min(total_utf16);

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
        let sel_min = self.selection_base.min(self.selection_extent).min(total_utf16);
        let sel_max = self.selection_base.max(self.selection_extent).min(total_utf16);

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
        let sel_min = self.selection_base.min(self.selection_extent).min(total_utf16);
        let sel_max = self.selection_base.max(self.selection_extent).min(total_utf16);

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
}

pub fn xkb_to_physical_key(raw_code: u32) -> u64 {
    let xkb_keycode = raw_code + 8;
    match xkb_keycode {
        0x09 => 0x00070029, // escape
        0x0a => 0x0007001e, // digit1
        0x0b => 0x0007001f, // digit2
        0x0c => 0x00070020, // digit3
        0x0d => 0x00070021, // digit4
        0x0e => 0x00070022, // digit5
        0x0f => 0x00070023, // digit6
        0x10 => 0x00070024, // digit7
        0x11 => 0x00070025, // digit8
        0x12 => 0x00070026, // digit9
        0x13 => 0x00070027, // digit0
        0x14 => 0x0007002d, // minus
        0x15 => 0x0007002e, // equal
        0x16 => 0x0007002a, // backspace
        0x17 => 0x0007002b, // tab
        0x18 => 0x00070014, // keyQ
        0x19 => 0x0007001a, // keyW
        0x1a => 0x00070008, // keyE
        0x1b => 0x00070015, // keyR
        0x1c => 0x00070017, // keyT
        0x1d => 0x0007001c, // keyY
        0x1e => 0x00070018, // keyU
        0x1f => 0x0007000c, // keyI
        0x20 => 0x00070012, // keyO
        0x21 => 0x00070013, // keyP
        0x22 => 0x0007002f, // bracketLeft
        0x23 => 0x00070030, // bracketRight
        0x24 => 0x00070028, // enter
        0x25 => 0x000700e0, // controlLeft
        0x26 => 0x00070004, // keyA
        0x27 => 0x00070016, // keyS
        0x28 => 0x00070007, // keyD
        0x29 => 0x00070009, // keyF
        0x2a => 0x0007000a, // keyG
        0x2b => 0x0007000b, // keyH
        0x2c => 0x0007000d, // keyJ
        0x2d => 0x0007000e, // keyK
        0x2e => 0x0007000f, // keyL
        0x2f => 0x00070033, // semicolon
        0x30 => 0x00070034, // quote
        0x31 => 0x00070035, // backquote
        0x32 => 0x000700e1, // shiftLeft
        0x33 => 0x00070031, // backslash
        0x34 => 0x0007001d, // keyZ
        0x35 => 0x0007001b, // keyX
        0x36 => 0x00070006, // keyC
        0x37 => 0x00070019, // keyV
        0x38 => 0x00070005, // keyB
        0x39 => 0x00070011, // keyN
        0x3a => 0x00070010, // keyM
        0x3b => 0x00070036, // comma
        0x3c => 0x00070037, // period
        0x3d => 0x00070038, // slash
        0x3e => 0x000700e5, // shiftRight
        0x3f => 0x00070055, // numpadMultiply
        0x40 => 0x000700e2, // altLeft
        0x41 => 0x0007002c, // space
        0x42 => 0x00070039, // capsLock
        0x43 => 0x0007003a, // f1
        0x44 => 0x0007003b, // f2
        0x45 => 0x0007003c, // f3
        0x46 => 0x0007003d, // f4
        0x47 => 0x0007003e, // f5
        0x48 => 0x0007003f, // f6
        0x49 => 0x00070040, // f7
        0x4a => 0x00070041, // f8
        0x4b => 0x00070042, // f9
        0x4c => 0x00070043, // f10
        0x5f => 0x00070044, // f11
        0x60 => 0x00070045, // f12
        0x6e => 0x0007004a, // home
        0x6f => 0x00070052, // arrowUp
        0x70 => 0x0007004b, // pageUp
        0x71 => 0x00070050, // arrowLeft
        0x72 => 0x0007004f, // arrowRight
        0x73 => 0x0007004d, // end
        0x74 => 0x00070051, // arrowDown
        0x75 => 0x0007004e, // pageDown
        0x77 => 0x0007004c, // delete
        0x85 => 0x000700e3, // metaLeft
        0x86 => 0x000700e7, // metaRight
        _ => 0x01500000000 | (xkb_keycode as u64),
    }
}

pub fn xkb_to_logical_key(keysym: u32) -> u64 {
    match keysym {
        0xff08 => 0x00100000008, // backspace
        0xff09 => 0x00100000009, // tab
        0xff0d => 0x0010000000d, // return / enter
        0xff8d => 0x0010000000d, // numpad enter
        0xff1b => 0x0010000001b, // escape
        0xffff => 0x0010000007f, // delete
        0xff50 => 0x00100000306, // home
        0xff51 => 0x00100000302, // left
        0xff52 => 0x00100000304, // up
        0xff53 => 0x00100000301, // right
        0xff54 => 0x00100000303, // down
        0xff55 => 0x00100000307, // page_up
        0xff56 => 0x00100000308, // page_down
        0xff57 => 0x00100000305, // end

        // Modifiers (Flutter modifier plane: 0x00200000000)
        0xffe1 => 0x00200000102, // shift_l
        0xffe2 => 0x00200000103, // shift_r
        0xffe3 => 0x00200000100, // control_l
        0xffe4 => 0x00200000101, // control_r
        0xffe5 => 0x00100000104, // caps_lock
        0xffe9 => 0x00200000104, // alt_l
        0xffea => 0x00200000105, // alt_r
        0xffeb => 0x00200000106, // super_l
        0xffec => 0x00200000107, // super_r

        // Unicode BMP code points
        k if k < 0x10000 => {
            let lower = if (65..=90).contains(&k) {
                k + 32
            } else {
                k
            };
            lower as u64
        }
        k => 0x01500000000 | (k as u64),
    }
}

#[derive(Default)]
pub struct InputState {
    pub current_view_id: Option<i64>,
    pub keyboard_focused_view_id: Option<i64>,
    pub pointer_x: f64,
    pub pointer_y: f64,
    pub buttons: i64,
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
            0x110 => 1, // Primary (left)
            0x111 => 2, // Secondary (right)
            0x112 => 4, // Middle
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
