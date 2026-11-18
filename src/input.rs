use crate::flutter_sys::*;
use wayland_client::protocol::wl_pointer::ButtonState;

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
        let physical = ((raw_code + 8) as u64) | 0x00070000;
        let logical = 0x1100000000 | (keysym as u64);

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
        // Linux evdev button codes: BTN_LEFT = 0x110 (272), BTN_RIGHT = 0x111 (273), BTN_MIDDLE = 0x112 (274)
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
