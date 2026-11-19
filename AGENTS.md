# AGENTS.md — shellhost Architecture & Developer Guide

This document is the single source of truth for AI agents and human contributors working on `shellhost`. Read this before proposing changes, debugging issues, or implementing new features.

---

## 1. Project Mission & Constraints

`shellhost` is a **zero-monolith Flutter shell host for Wayland** written in Rust.

### Core Principles
1. **Zero Monolith:** The Rust host knows **nothing** of desktop shell widgets (bars, app launchers, system trays, battery monitors, notifications) or desktop protocols (MPRIS, PulseAudio/PipeWire, NetworkManager, brightness, etc.). All desktop shell logic lives entirely in Dart/Flutter.
2. **Single Engine & VM, Multiple Views:** Exactly **one** Flutter Engine instance and one Dart VM instance drive all native Wayland surfaces simultaneously using Flutter's multi-view embedder API (`FlutterEngineAddView`, `FlutterEngineRemoveView`).
3. **Single-Threaded Event Loop:** All event dispatching, task execution, Wayland communication, and rendering coordination are driven on a single thread using [`calloop`](https://docs.rs/calloop). Engine tasks wake the event loop via Calloop's ping mechanism (`calloop::ping`).
4. **Sanctioned Protocol Scope:** The Rust host communicates only via standard, minimal Wayland protocols for windowing, surfaces, and seat input (e.g., `wl_compositor`, `wl_output`, `wl_seat`, `wl_shm`, `zwlr_layer_shell_v1`, `xdg_shell`, `zxdg_decoration_manager_v1`, `wp_fractional_scale_manager_v1`, `wp_viewporter`, `ext_background_effect_v1`, `wl_data_device_manager`, `zwlr_data_control_manager_v1`, `zwlr_gamma_control_manager_v1`, `zwlr_foreign_toplevel_manager_v1`). Additional core Wayland windowing protocols (such as session lock, screencopy, activation, or cursor shape) may be integrated as needed, but desktop services and widget logic remain strictly in Dart.
5. **Interactive Testing Constraint:** **NEVER** simulate cursor movements or dispatch Hyprland actions (`hyprctl dispatch movecursor`, etc.) automatically during interactive tests. Always prompt the user with clear instructions for what to test on screen.

---

## 2. Repository Layout

```
shellhost/
├── Cargo.toml / Cargo.lock   # Rust crate configuration (smithay-client-toolkit 0.21, wayland-client 0.31)
├── build.rs                  # Downloads pinned Flutter engine artifacts and generates bindings
├── engine.json               # Pinned Flutter engine commit hash, URLs, and checksums
├── .engine/                  # Local engine artifacts (libflutter_engine.so, headers, icudtl.dat)
├── src/
│   ├── main.rs               # CLI commands (run, build, reload, stop), Calloop loop, engine bootstrap
│   ├── cli.rs                # CLI parser, generated help, option definitions
│   ├── validation.rs         # Validation layer for paths, environment, SDK, bundles
│   ├── builder.rs            # AOT bundle builder, atomic swap, temp directory
│   ├── manifest.rs           # AOT bundle manifest.json schema and validation
│   ├── ipc.rs                # Single-instance mutual exclusion, Unix socket server/client
│   ├── reload.rs             # JIT hot-reload (VM service) and AOT engine reload
│   ├── watcher.rs            # Inotify-based file watcher with debouncing
│   ├── engine.rs             # Flutter C Embedder API wrapper, TaskRunnerState, AOT lifecycle
│   ├── wayland.rs            # SCTK state handlers, registry, seat, fractional scale, viewporter
│   ├── surfaces.rs           # SurfaceManager: tracks LayerSurface, WindowSurface, PopupSurface
│   ├── input.rs              # Keyboard (xkbcommon), pointer events, text input synchronization
│   ├── clipboard.rs          # System clipboard & data control pipe helpers
│   ├── gamma.rs              # Output gamma LUTs and memfd helpers
│   ├── foreign_toplevel.rs   # Foreign toplevel management & handle state tracking
│   ├── bridge.rs             # StandardMethodCodec bridge, MethodChannel handler
│   ├── outputs.rs            # Multi-monitor detection, geometry, scale tracking
│   └── render/
│       ├── mod.rs            # RenderBackend trait
│       ├── egl.rs            # EGL / GLES backend (wayland-egl)
│       └── shm.rs            # Software backend (wl_shm memory pool fallback)
├── packages/
│   └── shellhost/            # Official Flutter package published to apps
│       ├── lib/
│       │   ├── shellhost.dart        # Public exports
│       │   └── src/
│       │       ├── types.dart         # WlOutput, WlEdges, WlLayer, WlKeyboardInteractivity
│       │       ├── bridge.dart        # ShellBridge MethodChannel singleton
│       │       ├── layer_surface.dart # LayerSurface widget (zwlr_layer_shell_v1)
│       │       ├── window_surface.dart# WindowSurface widget (xdg_toplevel)
│       │       ├── popup_surface.dart # PopupSurface widget (xdg_popup via xdg_positioner)
│       │       ├── input_region.dart  # InputRegion, InputRegionScope, RenderInputRegion
│       │       ├── blur_region.dart   # BlurRegion, BlurRegionScope, backgroundBlur
│       │       ├── clipboard.dart     # GlobalClipboard (read/write/history stream)
│       │       ├── gamma.dart         # GammaController & ColorTemperature (Kelvin/Night Light)
│       │       ├── foreign_toplevel.dart # ForeignToplevel & ForeignToplevelManager (taskbars/docks)
│       │       ├── drag_area.dart     # WindowDragArea (interactive window moving)
│       │       ├── headroom_helper.dart# HeadroomScope & HeadroomOverlayHelper
│       │       └── shell_outputs.dart # ShellApp & ShellOutputs multi-display InheritedWidget
│       └── test/
│           └── shellhost_test.dart    # Unit tests for types, serialization, and bridge
├── examples/
│   └── spike/                # Reference dogfood app running simultaneous surfaces
└── tests/
    ├── test_software_init.rs # Headless software renderer engine init test
    └── test_aot_init.rs      # Headless AOT FFI validation test
```

---

## 3. Critical Architectural Discoveries & Hard-Won Lessons

### 1. Flutter Keyboard: `KeyEventManager` Requires Raw Channel Events
- **Issue:** Calling `FlutterEngineSendKeyEvent` alone does not update `HardwareKeyboard.logicalKeysPressed` or trigger Flutter shortcut activators (e.g. `LogicalKeySet(LogicalKeyboardKey.control, LogicalKeyboardKey.keyA)`).
- **Solution:** Flutter's `KeyEventManager` expects a dual dispatch:
  1. `FlutterEngineSendKeyEvent(...)` with standard HID codes.
  2. A raw JSON message sent to the channel `flutter/keyevent` with the GTK modifier bitmask (e.g., `0x4` for Control, `0x1` for Shift, `0x8` for Mod1/Alt). Both must be dispatched on key down, repeat, and key up.
- **Reference:** See `InputState::process_key` in [src/input.rs](src/input.rs).

### 2. UTF-16 Code Unit Selection Offsets
- **Issue:** Dart strings and `TextSelection(baseOffset, extentOffset)` are indexed in **UTF-16 code units**. Rust byte offsets break on multibyte characters (`ä`, `ö`, `ü`, `€`, emojis), causing Flutter's `TextEditingValue` updates to be rejected.
- **Solution:** `src/input.rs` contains UTF-16 code unit offset helpers:
  - `utf16_to_byte_offset(text, utf16_offset)`
  - `byte_to_utf16_offset(text, byte_offset)`
  Always translate selection offsets to and from UTF-16 code units when synchronizing with `flutter/textinput`.

### 3. Dynamic Popup Parenting across `LookupBoundary`
- **Issue:** `ViewAnchor` wraps its nested view child inside a `LookupBoundary`. Calling `View.of(context)` or `View.maybeOf(context)` inside the popup fails to find the parent view.
- **Solution:** In `PopupSurface`, we inspect ancestors directly using `context.visitAncestorElements(...)` to locate the enclosing `View(view: ...)` and extract its `viewId`.
- **Reference:** See `PopupSurface._resolveParentViewId` in [packages/shellhost/lib/src/popup_surface.dart](packages/shellhost/lib/src/popup_surface.dart).

### 4. Headroom Margins & Click-Through Input Regions
- **Issue:** A top bar often wants tooltips, dropdowns, or shadows that extend below the 32px bar into the desktop, but transparent areas must let clicks pass straight through to windows underneath.
- **Solution:**
  - Create the `LayerSurface` with extra height (e.g., 96px total = 32px bar + 64px headroom).
  - Set `exclusiveZone: 32` so only the bar reserves screen space.
  - Set `captureAllInput: false` and wrap the interactive bar in an `InputRegion`.
  - The host sends `wl_surface.set_input_region` matching only interactive bounding boxes. Transparent pixels are click-through.

### 5. Wayland Keyboard Repeat
- **Issue:** Wayland compositors (`wl_keyboard`) do **not** send repeated keydown events when a key is held.
- **Solution:** SCTK's `get_keyboard_with_repeat` must be initialized with a Calloop `LoopHandle` to drive timers internally using the compositor's advertised `repeat_info`. Seat capabilities must be handled dynamically when advertised to prevent crashes.

### 6. AOT Engine vs. JIT Engine
- **Engine Mode:** Upstream Google prebuilt binaries for `linux-x64-embedder.zip` are compiled in JIT mode. `FlutterEngineCreateAOTData` validates `flutter::DartVM::IsRunningPrecompiledCode()`, returning `kInvalidArguments` if invoked with a JIT engine.
- **Pipeline:** `shellhost build` produces the AOT ELF bundle (`app.so` + `flutter_assets`) via `flutter assemble`. `shellhost run` automatically detects whether a path is an AOT bundle or JIT project.

---

## 4. Verification & Testing Commands

Before submitting any code changes, ensure all of the following commands pass cleanly:

```bash
# 1. Rust Clippy (zero warnings enforced)
cargo clippy -- -D warnings

# 2. Rust unit and integration tests
cargo test

# 3. Dart package unit tests
cd packages/shellhost && flutter test && cd ../..

# 4. Flutter analyzer (both package and spike)
flutter analyze packages/shellhost examples/spike
```

### Building & Running the Dogfood Spike
```bash
# Run in JIT development mode
cargo run -- run examples/spike

# Run forcing software fallback backend
cargo run -- run examples/spike --renderer software

# Build AOT release bundle
cargo run -- build examples/spike dist/spike

# Run built AOT bundle
cargo run -- run dist/spike
```

---

## 5. Adding New Features: Checklist & Guidelines

### Adding a New MethodChannel Bridge Call
1. Add the method name and serialized parameters in [packages/shellhost/lib/src/bridge.dart](packages/shellhost/lib/src/bridge.dart).
2. Add the corresponding Rust handler in `WaylandState::handle_shellhost_method` in [src/wayland.rs](src/wayland.rs).
3. If returning a response, encode it using `StandardMethodCodec::encode_success_envelope` or `encode_error_envelope` in [src/bridge.rs](src/bridge.rs).
4. Add unit test coverage in [packages/shellhost/test/shellhost_test.dart](packages/shellhost/test/shellhost_test.dart).

### Adding a Wayland Protocol
- Keep Wayland protocols strictly within the sanctioned desktop shell scope.
- Do NOT bring in media player, battery, or status protocols into Rust. Implement those as standard Dart plugins using platform D-Bus or file reading.
- Ensure all Wayland requests happen strictly on the main thread inside Calloop dispatch callbacks.
