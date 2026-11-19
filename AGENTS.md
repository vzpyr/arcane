# AGENTS.md — shellhost Architecture & Developer Guide

Single source of truth for AI agents and human contributors working on `shellhost`.

---

## 1. Project Mission & Architecture

`shellhost` is a zero-monolith Flutter shell host for Wayland written in Rust.

### Core Architectural Rules
- **Zero Monolith:** The Rust host knows nothing of desktop shell widgets (bars, launchers, docks, trays, notifications) or desktop system services (MPRIS, PulseAudio, NetworkManager, battery). All shell UI and system integrations live entirely in Dart/Flutter.
- **Single Engine & Dart VM, Multiple Views:** Exactly one Flutter Engine and one Dart VM drive all native Wayland surfaces simultaneously via Flutter's multi-view embedder API (`FlutterEngineAddView`, `FlutterEngineRemoveView`).
- **Single-Threaded Event Loop:** All event dispatching, engine task execution, Wayland communication, and rendering are orchestrated on a single thread using [`calloop`](https://docs.rs/calloop). Engine task runner callbacks wake the event loop via Calloop's ping mechanism.
- **Sanctioned Protocol Scope:** The Rust host communicates only via minimal Wayland protocols for windowing, surfaces, and seat input (`wl_compositor`, `wl_output`, `wl_seat`, `wl_shm`, `zwlr_layer_shell_v1`, `xdg_shell`, `zxdg_decoration_manager_v1`, `wp_fractional_scale_manager_v1`, `wp_viewporter`, `ext_background_effect_v1`, `ext_session_lock_v1`, `zwlr_screencopy_manager_v1`, `xdg_activation_v1`, `wp_cursor_shape_device_v1`, `wl_data_device_manager`, `zwlr_data_control_manager_v1`, `zwlr_gamma_control_manager_v1`, `zwlr_foreign_toplevel_manager_v1`).
- **Interactive Testing Constraint:** NEVER simulate cursor movements or dispatch compositor actions (`hyprctl dispatch`, etc.) automatically during interactive tests. Always prompt the user with clear instructions to test manually on screen.

---

## 2. Non-Negotiable Development Guidelines

- **Never write comments:** Code in this repository must not contain comments (no line, block, doc, or inner comments). Code must be self-explanatory.
- **Always format:** Run `cargo fmt --all` for Rust and `dart format packages/ examples/` for Dart before completing any task.
- **Commit style:** All commits must use a concise, single-line, fully lowercase message following conventional commits format: `type(scope): description`.
- **Test policy:** Tests may only be created temporarily during local debugging or verification. Never commit tests into the repository.
- **Dependencies:** Always use latest library versions unless they cause build or dependency conflicts. Sort dependencies alphabetically in `Cargo.toml` and `pubspec.yaml`.
- **No legacy or migration code:** This project is experimental. No legacy fallbacks, deprecated shims, or migration layers. Breaking changes are preferred over backwards compatibility.

---

## 3. Repository Layout

```
shellhost/
├── Cargo.toml / Cargo.lock   # Rust crate configuration (edition 2024)
├── build.rs                  # Downloads pinned Flutter engine and generates FFI bindings
├── engine.json               # Pinned Flutter engine commit hash, URLs, and checksums
├── .engine/                  # Downloaded engine artifacts (libflutter_engine.so, headers)
├── src/
│   ├── main.rs               # Entrypoint, CLI execution, signal handling, Calloop event loop
│   ├── cli.rs                # CLI argument parser (clap)
│   ├── validation.rs         # Validation layer for paths, environment, SDK, and bundles
│   ├── builder.rs            # AOT bundle builder (flutter assemble invocation, atomic swap)
│   ├── manifest.rs           # AOT bundle manifest schema and verification
│   ├── ipc.rs                # Single-instance lock and Unix domain socket IPC (reload/stop)
│   ├── reload.rs             # JIT VM service hot reload and AOT engine reload
│   ├── watcher.rs            # Inotify-based file watcher with debouncing for JIT auto-reload
│   ├── engine.rs             # Flutter C Embedder API wrapper and TaskRunnerState
│   ├── wayland.rs            # SCTK state handlers, Wayland dispatching, MethodChannel bridge
│   ├── surfaces.rs           # SurfaceManager: LayerSurface, WindowSurface, PopupSurface, LockSurface
│   ├── input.rs              # Keyboard (HID translation), pointer events, text input sync
│   ├── clipboard.rs          # Wayland clipboard and data control helpers
│   ├── gamma.rs              # Gamma control LUT and memfd helpers
│   ├── foreign_toplevel.rs   # Foreign toplevel handle and state tracking
│   ├── bridge.rs             # StandardMethodCodec serializer/deserializer
│   ├── outputs.rs            # Output detection, geometry, fractional scale tracking
│   └── render/
│       ├── mod.rs            # RenderBackend trait and backend selection
│       ├── egl.rs            # EGL / GLES backend (wayland-egl)
│       └── shm.rs            # Software fallback backend (wl_shm)
├── packages/
│   └── shellhost/            # Flutter package exposed to shell applications
│       └── lib/
│           ├── shellhost.dart        # Public exports
│           └── src/
│               ├── bridge.dart        # ShellBridge MethodChannel communication
│               ├── types.dart         # WlOutput, WlEdges, WlLayer, WlKeyboardInteractivity
│               ├── layer_surface.dart # LayerSurface widget (zwlr_layer_shell_v1)
│               ├── window_surface.dart# WindowSurface widget (xdg_toplevel)
│               ├── popup_surface.dart # PopupSurface widget (xdg_popup via xdg_positioner)
│               ├── lock_surface.dart  # LockSurface widget (ext_session_lock_v1)
│               ├── input_region.dart  # InputRegion and hit-test boundary widgets
│               ├── blur_region.dart   # BlurRegion background blur widget
│               ├── clipboard.dart     # GlobalClipboard system clipboard stream
│               ├── gamma.dart         # GammaController and color temperature
│               ├── foreign_toplevel.dart # ForeignToplevelManager for taskbars and docks
│               ├── drag_area.dart     # WindowDragArea interactive move handle
│               ├── screencopy.dart    # Screencopy protocol bindings
│               ├── headroom_helper.dart# Headroom margin and click-through helper
│               └── shell_outputs.dart # Multi-display InheritedWidget
└── examples/
    └── spike/                # Reference shell showcase app
```

---

## 4. Key Architectural Discoveries

1. **Flutter Keyboard Dual Dispatch:**
   - Calling `FlutterEngineSendKeyEvent` alone does not update Flutter's `HardwareKeyboard.logicalKeysPressed` or trigger shortcuts.
   - Dispatch both `FlutterEngineSendKeyEvent` with standard HID codes and a raw JSON event over the `flutter/keyevent` channel with GTK modifier bitmasks (`0x4` Ctrl, `0x1` Shift, `0x8` Alt).
2. **UTF-16 Selection Offsets:**
   - Dart strings and `TextSelection` offsets operate on UTF-16 code units.
   - Byte offsets break multibyte characters and emojis. Convert to and from UTF-16 code unit offsets using the helpers in [src/input.rs](src/input.rs).
3. **Popup Parenting across Boundaries:**
   - Nested views inside `ViewAnchor` cannot resolve parent views via standard `View.of(context)` due to `LookupBoundary`.
   - Traverse ancestor elements via `context.visitAncestorElements` to resolve parent `viewId`.
4. **Transparent Headroom & Input Regions:**
   - Layer surfaces extending beyond their exclusive zone for shadows or tooltips must set `captureAllInput: false`.
   - Define exact interactive boundaries with `InputRegion`. Transparent areas pass through to underlying windows via `wl_surface.set_input_region`.
5. **Compositor Keyboard Repeat:**
   - `wl_keyboard` does not repeat key events natively. Repeat timers must be driven by Calloop using the compositor-advertised `repeat_info`.

---

## 5. Verification Commands

All changes must pass these commands before completion:

```bash
# 1. Rust Clippy (zero warnings enforced)
cargo clippy -- -D warnings

# 2. Rust build
cargo check

# 3. Flutter analysis
flutter analyze packages/shellhost examples/spike

# 4. Format checks
cargo fmt --all -- --check
dart format --output=none --set-exit-if-changed packages/ examples/
```

### Running the Example Showcase
```bash
# Run in JIT mode with hot-reload
cargo run -- run examples/spike --watch

# Run forcing software renderer fallback
cargo run -- run examples/spike --renderer software

# Build standalone AOT release bundle
cargo run -- build examples/spike <output_dir>

# Run compiled AOT bundle
cargo run -- run <output_dir>
```
