# AGENTS.md — Arcane Architecture & Developer Guide

Single source of truth for AI agents and human contributors working on `Arcane`.

---

## 1. Project Mission & Architecture

`Arcane` is a zero-monolith Flutter shell host for Wayland written in Rust.

### Core Architectural Rules
- **Zero Monolith:** The Rust host knows nothing of desktop shell widgets (bars, launchers, docks, trays, notifications) or desktop system services (MPRIS, PulseAudio, NetworkManager, battery). All shell UI and system integrations live entirely in Dart/Flutter.
- **Single Engine & Dart VM, Multiple Views:** Exactly one Flutter Engine and one Dart VM drive all native Wayland surfaces simultaneously via Flutter's multi-view embedder API (`FlutterEngineAddView`, `FlutterEngineRemoveView`).
- **Single-Threaded Event Loop:** All event dispatching, engine task execution, Wayland communication, and rendering are orchestrated on a single thread using [`calloop`](https://docs.rs/calloop). Engine task runner callbacks wake the event loop via Calloop's ping mechanism.
- **Sanctioned Protocol Scope:** The Rust host communicates only via minimal Wayland protocols for windowing, surfaces, and seat input (`wl_compositor`, `wl_output`, `wl_seat`, `wl_shm`, `zwlr_layer_shell_v1`, `xdg_shell`, `zxdg_decoration_manager_v1`, `wp_fractional_scale_manager_v1`, `wp_viewporter`, `ext_background_effect_v1`, `ext_session_lock_v1`, `zwlr_screencopy_manager_v1`, `xdg_activation_v1`, `wp_cursor_shape_device_v1`, `wl_data_device_manager`, `zwlr_data_control_manager_v1`, `ext_data_control_v1`, `zwp_primary_selection_unstable_v1`, `zwlr_gamma_control_manager_v1`, `zwlr_foreign_toplevel_manager_v1`, `ext_foreign_toplevel_list_v1`, `ext_workspace_v1`, `zwlr_output_management_v1`, `zwlr_output_power_management_v1`, `wp_pointer_warp_v1`, `ext_idle_notify_v1`, `zwp_idle_inhibit_manager_v1`, `zwp_keyboard_shortcuts_inhibit_v1`, `ext_image_copy_capture_v1`, `ext_image_capture_source_v1`, `zwp_text_input_v3`).
- **Interactive Testing Constraint:** NEVER simulate cursor movements or dispatch compositor actions (`hyprctl dispatch`, etc.) automatically during interactive tests. Always prompt the user with clear instructions to test manually on screen.

---

## 2. Non-Negotiable Development Guidelines

- **Never write comments:** Code in this repository must not contain comments (no line, block, doc, or inner comments). Code must be self-explanatory.
- **Always format:** Run `cargo fmt --all` for Rust and `dart format packages/` for Dart before completing any task.
- **Commit style:** All commits must use a concise, single-line, fully lowercase message following conventional commits format: `type(scope): description`.
- **Test policy:** Tests may only be created temporarily during local debugging or verification. Never commit tests into the repository.
- **Dependencies:** Always use latest library versions unless they cause build or dependency conflicts. Sort dependencies alphabetically in `Cargo.toml` and `pubspec.yaml`.
- **No legacy or migration code:** This project is experimental. No legacy fallbacks, deprecated shims, or migration layers. Breaking changes are preferred over backwards compatibility.

---

## 3. Repository Layout

```
arcane/
├── Cargo.toml / Cargo.lock   # Rust crate configuration (edition 2024)
├── src/
│   ├── main.rs               # Entrypoint, CLI execution, signal handling, Calloop event loop
│   ├── cli.rs                # CLI argument parser (clap)
│   ├── validation.rs         # Validation layer for paths, environment, SDK, and bundles
│   ├── builder.rs            # AOT bundle builder (flutter assemble invocation, atomic swap)
│   ├── manifest.rs           # AOT bundle manifest schema and verification
│   ├── ipc.rs                # Single-instance lock and Unix domain socket IPC (reload/stop/send)
│   ├── reload.rs             # JIT VM service hot reload and AOT engine reload
│   ├── watcher.rs            # Inotify-based file watcher with debouncing for JIT auto-reload
│   ├── engine.rs             # Flutter C Embedder API wrapper and TaskRunnerState
│   ├── flutter_sys.rs        # Dynamic Flutter embedder FFI bindings (dlopen)
│   ├── wayland.rs            # SCTK state handlers, Wayland dispatching, MethodChannel bridge
│   ├── surfaces.rs           # SurfaceManager: LayerSurface, WindowSurface, PopupSurface, LockSurface
│   ├── input.rs              # Keyboard (HID translation), pointer events, text input sync
│   ├── keyboard_shortcuts_inhibit.rs # Keyboard shortcuts inhibitor objects and seat binding
│   ├── clipboard.rs          # Wayland clipboard and data control helpers
│   ├── gamma.rs              # Gamma control LUT and memfd helpers
│   ├── foreign_toplevel.rs   # Foreign toplevel handle and state tracking
│   ├── bridge.rs             # StandardMethodCodec serializer/deserializer
│   ├── outputs.rs            # Output detection, geometry, fractional scale tracking
│   └── render/
│       ├── mod.rs            # RenderBackend trait and backend selection
│       ├── egl.rs            # EGL / GLES backend (wayland-egl)
│       └── shm.rs            # Software fallback backend (wl_shm)
└── packages/
    ├── arcane/               # Flutter package exposed to shell applications
    │   └── lib/
    │       ├── arcane.dart           # Public exports
    │       └── src/
    │           ├── bridge.dart        # ShellBridge MethodChannel communication
    │           ├── types.dart         # WlOutput, WlEdges, WlLayer, WlKeyboardInteractivity
    │           ├── layer_surface.dart # LayerSurface widget (zwlr_layer_shell_v1)
    │           ├── window_surface.dart# WindowSurface widget (xdg_toplevel)
    │           ├── popup_surface.dart # PopupSurface widget (xdg_popup via xdg_positioner)
    │           ├── lock_surface.dart  # LockSurface widget (ext_session_lock_v1)
    │           ├── input_region.dart  # InputRegion and hit-test boundary widgets
    │           ├── blur_region.dart   # BlurRegion background blur widget
    │           ├── clipboard.dart     # GlobalClipboard, data device, data control
    │           ├── gamma.dart         # GammaController and color temperature
    │           ├── foreign_toplevel.dart # ForeignToplevelManager for taskbars and docks
    │           ├── keyboard.dart      # Keyboard focus, key, modifier, keymap, repeat streams
    │           ├── keyboard_shortcuts_inhibit.dart # Keyboard shortcuts inhibitor manager and objects
    │           ├── seat.dart          # Seat name and capability stream
    │           ├── surface.dart       # Surface enter/leave/transform/scale streams
    │           ├── session_lock.dart  # Session lock manager and lock events
    │           ├── activation.dart    # XDG activation token objects
    │           ├── cursor_shape.dart  # Cursor shape device objects
    │           ├── background_effect.dart # Background blur capabilities and effects
    │           ├── drag_area.dart     # WindowDragArea interactive move handle
    │           ├── screencopy.dart    # Screencopy protocol bindings
    │           ├── headroom_helper.dart# Headroom margin and click-through helper
    │           └── shell_outputs.dart # Multi-display InheritedWidget
    ├── arcane_services/      # Pure-Dart desktop services package
    │   └── lib/
    │       ├── arcane_services.dart   # Public exports
    │       └── src/
    │           ├── core/                # Shared bus and value helpers
    │           ├── accounts/            # org.freedesktop.Accounts
    │           ├── appearance/          # XDG desktop portal appearance
    │           ├── bluetooth/           # org.bluez
    │           ├── brightness/          # sysfs backlights
    │           ├── logind/              # org.freedesktop.login1 including inhibitors
    │           ├── mpris/               # org.mpris.MediaPlayer2
    │           ├── network/             # org.freedesktop.NetworkManager
    │           ├── notifications/       # org.freedesktop.Notifications
    │           ├── polkit/              # PolicyKit authority client and authentication agent
    │           ├── power_profiles/      # net.hadess.PowerProfiles
    │           ├── system/              # /proc, /sys, df system stats
    │           ├── tray/                # StatusNotifierWatcher, StatusNotifierItem, DBusMenu
    │           └── upower/              # org.freedesktop.UPower
    ├── arcane_airpods/       # Apple AirPods AAP L2CAP over FFI + BLE Continuity service
    ├── arcane_apps/          # .desktop entries, icon themes, launching, URL opening
    ├── arcane_extra/         # Optional experimental D-Bus services
    ├── arcane_hyprland/      # Pure-Dart Hyprland IPC client, typed events, reactive state
    ├── arcane_mango/         # Pure-Dart MangoWM IPC client, JSON queries and streams
    ├── arcane_pam/           # libpam authentication over FFI
    ├── arcane_pipewire/      # libpipewire client over FFI, nodes, volumes, defaults
    ├── arcane_wallpaper/     # Flutter wallpaper library, controller, and background layer
    └── arcane_weather/       # provider-agnostic weather and geocoding (Open-Meteo, MET Norway)
```

---

## 4. Key Technical Invariants

- **Flutter Keyboard Dual Dispatch:** Flutter requires both `FlutterEngineSendKeyEvent` (physical/logical keysyms) and raw JSON events over `flutter/keyevent` (GTK modifier bitmasks `0x4` Ctrl, `0x1` Shift, `0x8` Alt) for `HardwareKeyboard` state and shortcuts to function.
- **UTF-16 Selection Offsets:** Dart strings and `TextEditingValue` selection offsets operate on UTF-16 code units. Always convert to and from byte offsets using [src/input.rs](src/input.rs) when syncing with `flutter/textinput`.
- **Popup View Resolution:** `ViewAnchor` places nested views behind a `LookupBoundary`. Resolve the parent `viewId` using `context.visitAncestorElements` rather than `View.of(context)`.
- **Transparent Headroom & Hit-testing:** Layer surfaces extending beyond their exclusive zone for shadows or popups must set `captureAllInput: false` and declare interactive regions with `InputRegion`. Transparent areas pass through via `wl_surface.set_input_region`.
- **Compositor Keyboard Repeat:** Wayland compositors do not emit repeat events. Client-side repeat timers must be driven via Calloop using the compositor's advertised `repeat_info`.
- **Fractional Scale via Viewporter:** Multi-resolution surfaces attach physical-pixel buffers and rely on `wp_viewport` for logical scaling. Do not double-scale geometry in Flutter.

---

## 5. Verification Commands

All changes must pass these commands before completion:

```bash
# 1. Rust Clippy (zero warnings enforced)
cargo clippy -- -D warnings

# 2. Rust build
cargo check

# 3. Flutter analysis
flutter analyze packages/arcane <project_dir>

# 4. Format checks
cargo fmt --all -- --check
dart format --output=none --set-exit-if-changed packages/
```

### Running a Shell Project
```bash
# Run in JIT mode with hot-reload
cargo run -- run <project_dir> --watch

# Run forcing software renderer fallback
cargo run -- run <project_dir> --renderer software

# Build standalone AOT release bundle
cargo run -- build <project_dir> <output_dir>

# Run compiled AOT bundle
cargo run -- run <output_dir>
```

---

## 6. Protocol Mapping Notes & Deliberate Policies

Most of this section is **not** an exception list. It records where protocol variables live and which lifecycle operations the host must own because it is the Wayland client. The only actual non-protocol host policy is `setScrollSpeedMultiplier`.

### 6.1 Actual non-protocol policy

- **`setScrollSpeedMultiplier`**: Host-side pointer axis multiplier. It is not a Wayland protocol request. It is kept so a shell can change wheel/trackpad speed globally, including third-party Flutter scrollables. The Dart-only equivalent is a custom `ScrollController` whose `createScrollPosition` returns a `ScrollPositionWithSingleContext` overriding `pointerScroll(delta)`; `ScrollPhysics` does not affect pointer-scroll deltas. Do not add per-scrollable speed logic to the host; this method is the single global policy knob.
- **Renderer selection**: The host ships three renderer backends. `--renderer auto` (the default) tries Vulkan, then OpenGL (EGL), then software (`wl_shm`). The explicit `--renderer vulkan`, `--renderer gl`, and `--renderer software` select exactly one backend and abort with an error if it cannot initialize; they never silently fall back. The Vulkan backend drives the embedder's `FlutterRendererType_kVulkan` config with a per-view `VkSwapchainKHR` and presents through the host compositor. Vulkan is preferred because it avoids Mesa's GL stack (`libgallium` and most of `libLLVM`). Backend choice is host policy, not a protocol surface.
- **Vulkan present contract**: A swapchain image may be presented only once after being acquired, so the Vulkan backend sets `FlutterCompositor.avoid_backing_store_cache` to `true`. With the backing-store cache enabled the engine reuses one render target, and presenting that same image every frame is undefined behaviour that shows up as coloured artifacting. Skia renders premultiplied, so the swapchain uses `VK_COMPOSITE_ALPHA_PRE_MULTIPLIED_BIT_KHR` when the surface supports it; `VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR` makes every transparent layer region composite as black. Acquire and fence waits are bounded, not `UINT64_MAX`, so a stalled presentation drops a frame instead of freezing the raster thread.
- **Vulkan present mode**: The backend selects `VK_PRESENT_MODE_MAILBOX_KHR`, then `VK_PRESENT_MODE_IMMEDIATE_KHR`, then `VK_PRESENT_MODE_FIFO_KHR`. A shell maps many swapchains onto the host's single graphics queue; with `FIFO` every present serializes on vblank, so `vkAcquireNextImageKHR` starves for hundreds of milliseconds when an overlay surface appears. A Wayland compositor already synchronizes presentation, so the mailbox/immediate modes remove that client-side stall without tearing.
- **Engine memory tuning**: Do not pass `--old-gen-heap-size` or `--resource-cache-max-bytes-threshold`. The heap switch is a hard Dart VM limit that would abort shells with large live sets. The resource-cache switch bounds the Skia GPU resource cache, which the engine already sizes from the viewport (`W * H * 12 * 4`); capping it below that working set only forces eviction and re-rasterization, and measured no reliable system-RAM win.
- **Host memory tuning**: `memory.rs` calls `mallopt(M_ARENA_MAX, 2)` before any thread exists and `malloc_trim(0)` every two minutes from the event loop; glibc per-thread arenas dominate idle RSS and never return mid-arena chunks without an explicit trim. Before the first `vkCreateInstance`, `render::vulkan::prune_software_drivers` parses the ICD manifests in the standard `icd.d` directories and sets `VK_LOADER_DRIVERS_DISABLE` to the software-driver manifest filenames (lvp/lavapipe/swiftshader) when at least one hardware driver exists and the user has not set the variable themselves. The value must be the manifest filename (e.g. `lvp_icd.json`), not the driver name; a software-only system keeps every driver so explicit `--renderer vulkan` still fails or works on its own terms.
- **AOT engine resolution**: A release engine directory may hold either the GTK shell (`libflutter_linux_gtk.so`, loaded through the headless `fl_*` probe) or an AOT-capable embedder (`libflutter_engine.so`, loaded through `FlutterEngineGetProcAddresses`). The embedder is preferred when present because it links none of GTK/Pango/Cairo/fontconfig/epoxy/gio/glib. Both are revision-matched to the SDK and the bundle manifest before use. Any engine can be selected explicitly with `--engine <dir>` and any SDK with `--sdk <dir>`.
- **Bundle build**: `arcane build` runs `flutter assemble` with `-dTreeShakeIcons=true`, matching `flutter build`, so unused Material icon glyphs are dropped from the shipped font. If a shell uses dynamically constructed `IconData` the tree shaker detects it and keeps the full font.
- **Desktop services**: `packages/arcane_services` is the pure-Dart home for MPRIS, BlueZ, NetworkManager, UPower, PowerProfiles, notifications, StatusNotifierItem/DBusMenu, brightness, appearance, AccountsService, logind (including inhibitors), polkit, system info, GPU stats, and system stats. It is not a host protocol surface and must never move into Rust. Every service is constructed and started independently; there is no aggregate class. Optional, experimental services live in `arcane_extra`.
- **PipeWire audio**: `packages/arcane_pipewire` is the sibling FFI package for PipeWire nodes, volumes, mutes, defaults, and capture indicators. It binds `libpipewire-0.3` directly, runs its own main loop inside a dedicated isolate, and uses `spa_pod` parameter objects. It must not be reimplemented with `pw-dump`, `wpctl`, or other CLI subprocesses.
- **App layer**: `.desktop` parsing, icon theme lookup, and launching live in `packages/arcane_apps` because they are shell-facing libraries, not D-Bus services. They must not move into the Rust host.
- **Auth and shell extras**: PAM lives in `packages/arcane_pam` because it is a native FFI dependency. Wallpaper lives in `packages/arcane_wallpaper` because it is Flutter shell state plus a background layer surface. Weather lives in `packages/arcane_weather` because it is a provider-agnostic HTTP service. None of these belong in the Rust host.

### 6.2 Convenience APIs over protocol APIs

These are thin wrappers, not alternative protocol surfaces. The full protocol API always exists alongside them.

- **Text clipboard convenience**: `getGlobalClipboardText` and `setGlobalClipboardText` wrap the MIME/bytes API. The canonical API is `GlobalClipboard`, `DataSource`, `DataDevice`, `DataOffer`, `DataControlSource`, and `DataControlOffer`. Text-only behavior is never the only path.
- **Clipboard MIME/bytes**: `getClipboardData(mime)` and `setClipboardData(mime, bytes)` are the canonical read/write operations. `setClipboardMimeData(map)` writes multiple representations in one source. Primary selection is exposed separately through `readPrimary`, `writePrimary`, and `dataControlSetPrimarySelection`.
- **`captureOutput` convenience**: Returns a decoded RGBA `ScreenSnapshot`. The canonical screencopy API is `ScreencopyManager` and `ScreencopyFrame`, which exposes `buffer`, `flags`, `damage`, `linuxDmabuf`, `bufferDone`, `ready`, `failed`, `copy`, `copyWithDamage`, and `destroy`. `captureOutput` is a convenience over that, not a replacement.

### 6.3 Lossless snapshots, not raw event order

These aggregate protocol events but do not drop protocol variables. They are not curated domain models.

- **Output snapshot**: `WlOutput` is a lossless snapshot of `wl_output` plus `zxdg_output_v1` fields. It is not raw event order. `outputAdded`, `outputUpdated`, and `outputRemoved` expose lifecycle events, and `surfaceScaleChanged` exposes per-surface fractional scale. Do not reintroduce invented defaults such as `1920x1080` or `Output-{id}` in the host; missing data is `null` and the shell decides.
- **Foreign toplevel snapshot**: `ForeignToplevel` is a `done`-batched snapshot, which is the protocol's own state model. Raw per-event streams (`title`, `appId`, `outputEnter`, `outputLeave`, `state`, `parent`, `done`, `closed`, `finished`) are also exposed.

### 6.4 Protocol coverage and host-owned lifecycle

These are protocol mappings or necessary host responsibilities, not policies.

- **Keyboard streams**: `onFocusChanged`, `onEnter`, `onLeave`, `onKey`, `onModifiers`, `onRepeatInfo`, and `onKeymap` mirror `wl_keyboard` variables. They are exposed because shell UI needs focus, layout, modifier, keymap, and repeat state. Do not replace them with a derived model that drops fields.
- **Host-owned lifecycle**: `ack_configure` for layer and lock surfaces, `wl_shm` and `wl_buffer` allocation for screencopy, and manager object destruction remain host-side because the host owns those Wayland objects. The protocol variables that a shell can meaningfully control are exposed through the controllers.
- **Raw pointer and touch**: `wl_pointer` and `wl_touch` are consumed by the Flutter engine and are not re-exposed as raw streams. Keyboard events are exposed because keyboard focus, layout, modifiers, keymap, and repeat info are needed by shell UI, for example lock-screen layout and caps/num indicators.
- **`GammaController`**: The host exposes the protocol's `gamma_size`, `set_gamma`, `reset`, `destroy`, and `failed`. Color-temperature math is Dart-side policy, not a host feature.
- **Surface controllers**: `WindowSurfaceController`, `LayerSurfaceController`, and `PopupSurfaceController` expose the protocol requests and configure events. The widgets themselves remain convenience wrappers; controllers are the canonical way to issue runtime protocol requests.
- **Session lock flow**: `SessionLockManager.lock()` returns the lock id and `onLocked` fires when the compositor confirms the lock. Lock surfaces should be created and committed immediately after `lock()` so the compositor can present the first locked frame without intermediate blank frames; `onLocked` is the compositor's confirmation that the session is locked. `unlock()` emits both `sessionLock.unlocked` and the legacy `sessionLockFinished` bridge event so existing shells clear their lock state.
- **Idle protocol flow**: `IdleManager` exposes `get_idle_notification`, `get_input_idle_notification`, `idled`, `resumed`, `create_inhibitor`, and both manager/object destructors. The host owns the notification and inhibitor objects; the shell owns timeout values and inhibition policy. Notifications are bound to the host's active seat because Arcane tracks a single seat.
- **Keyboard shortcuts inhibit flow**: `KeyboardShortcutsInhibitManager` exposes `inhibit_shortcuts`, the `active` and `inactive` events, and the manager/inhibitor destructors. The host owns the inhibitor objects and binds them to the surface mapped from the supplied view ID and to the host's active seat because Arcane tracks a single seat. Inhibitors are destroyed when their view or surface is destroyed, when the engine is recreated, and when the manager is destroyed.
- **Image copy capture flow**: `ImageCaptureManager` exposes sources, sessions, frames, cursor sessions, and every raw constraint/frame event. The host allocates and attaches `wl_shm` buffers, applies damage, and destroys frames after `ready`/`failed` as the protocol requires. Sessions accept the raw `options` bitfield and frames accept any advertised shm format. `captureToplevel` and `captureOutput` are Dart-side convenience flows over the canonical session/frame API. Cursor sessions use the host's active pointer because Arcane tracks a single pointer.
- **Foreign toplevel list**: `ExtForeignToplevelList` mirrors `ext_foreign_toplevel_list_v1` and `ext_foreign_toplevel_handle_v1`, including `identifier`, `done` batching, `closed`, and `finished`. It is separate from the wlr foreign toplevel manager because the protocol intentionally provides only handles.
- **Text input flow**: `zwp_text_input_v3` is host-owned because the Flutter engine consumes committed text and preedit. The host enables/disables text input from `flutter/textinput` show/hide state, forwards preedit/commit/delete events into `TextInputClient.updateEditingState`, and exposes raw `textInputV3.*` events plus every request for advanced shells. Locally typed keys are reconciled with IME commits by removing pending local inserts before applying `commit_string` or `preedit_string`. The text input object is created for the host's active seat.
- **Workspace flow**: `ext_workspace_manager_v1` groups and workspaces are host-assigned numeric IDs because the protocol objects cannot cross the bridge. Raw `extWorkspaceGroup.*` and `extWorkspaceHandle.*` events carry every protocol field, and `extWorkspace.done` carries the `done`-batched group/workspace snapshots. The shell owns ordering, activation, and assignment policy.
- **Output management flow**: `zwlr_output_manager_v1` heads, modes, configurations, and configuration heads are host-assigned numeric IDs. The host keeps configuration objects alive until the shell destroys them and exposes every request, including `test`, `apply`, custom modes, transforms, scale, and adaptive sync. Fixed-point protocol values are converted to `double` at the bridge boundary.
- **Output power flow**: `zwlr_output_power_manager_v1` power objects are host-assigned numeric IDs and are created per output on request. The shell owns idle/power policy.
- **Primary selection and ext data control flow**: The host owns source/offer objects, pipe creation, and fd plumbing for `zwp_primary_selection_unstable_v1` and `ext_data_control_v1`. Selection serials are supplied by the shell; the host only falls back to its last input serial when the shell omits one. The existing `zwlr_data_control_manager_v1` and `wl_data_device_manager` paths remain available, and convenience clipboard methods prefer whichever data-control manager is present.
- **Pointer warp flow**: `wp_pointer_warp_v1` uses the host's single `wl_pointer` because Arcane tracks one pointer. The shell supplies the target view, surface-local coordinates, and enter serial; the host does not synthesize pointer motion.

---

## 7. Adding New Protocols — Strict Mapping Checklist

Arcane is a protocol host, not a domain-model library. When adding a protocol, the default is to expose the protocol itself, not a convenience abstraction. This section is mandatory for future protocol work.

### 7.1 Non-negotiable rules

- **Expose every request, event, and field** the protocol defines. If the protocol XML has it, the Dart API must have it.
- **No curated models.** Do not choose a subset of fields, invent defaults, or silently drop unknown enum values. Missing values are `null`; unknown enum values are preserved as their raw integer.
- **No host policy.** Timeouts, speed multipliers, text-only clipboard behavior, one-shot captures, and similar decisions belong in Dart unless they are required to drive the protocol.
- **Raw events first.** If the protocol defines events, expose each event with all fields. A `done`-batched snapshot is allowed only when the protocol itself defines `done` batching, and the raw events must remain available.
- **Protocol vocabulary.** Name classes after the protocol interfaces (`ExtIdleNotification`, `ExtImageCopyCaptureFrame`), not invented domain nouns (`IdleState`, `WindowPreview`).
- **Host-owned lifecycle must be explicit.** Buffer allocation, `ack_configure`, object destruction, and fd plumbing stay host-side; document why in section 6.
- **Zero monolith.** Generic Wayland protocols belong in Arcane core. Compositor-specific protocols (Hyprland focus grab, global shortcuts, toplevel export) belong in a separate optional crate/package.
- **No service wrappers.** Do not add BlueZ, MPRIS, NetworkManager, PAM, or polkit wrappers to Arcane. Those are Dart packages.
- **No comments in code.** Format Rust and Dart. Do not commit tests.

### 7.2 Rust host checklist

1. Bind the global in `src/main.rs`, keep the proxy optional, and return an `UNSUPPORTED` error if it is absent.
2. Add the protocol object state to `WaylandState` with a stable numeric ID allocator.
3. Implement `wayland_client::Dispatch` for every interface; use `event_created_child!` for child objects.
4. Forward every event to Dart as `<protocol>.<event>` with every field. Use `Value::Null` for absent values.
5. Implement every request as `<protocol><Request>`. Map IDs back to proxies; respond success or a precise error.
6. Store object registries (`HashMap<u64, State>`) and clean them up on `closed`, `cancelled`, `failed`, `finished`, and `destroy`.
7. Map `wl_surface`, `wl_output`, and `wl_seat` proxies to view IDs, output IDs, and seat IDs. Never expose raw proxies over the bridge.
8. Keep fds host-side. Expose bytes, pixels, or file paths, never raw file descriptors.
9. Add the protocol to the sanctioned scope list in section 1.
10. Document host-owned lifecycle and any deliberate policy in section 6.

### 7.3 Dart package checklist

1. Add typed event classes for every event, with every field. No lossy constructors.
2. Add a broadcast stream per event (`onX`) and a manager/object class carrying the numeric ID.
3. Add every request as a method on the object or manager. Mirror Rust method names.
4. Add a controller for surface-scoped protocols and attach/detach the view ID in `initState`/`dispose`.
5. Keep convenience wrappers thin and build them on the canonical API. Never let a convenience wrapper be the only path.
6. Export new files from `packages/arcane/lib/arcane.dart`.
7. Update any consumer, then run analysis and build.

### 7.4 Parity checks

Before declaring a protocol complete:

- Extract Dart `invokeMethod` names and Rust match arms. Every Dart method must have a Rust arm.
- Extract Rust `emit` names and Dart `onEventNamed` subscriptions. Every Dart subscription must have a Rust emit.
- For each protocol interface, list requests and events from the XML and tick them off one by one.
- Confirm that every field is present in both the Rust serialization and the Dart parser.
- Run `cargo clippy -- -D warnings`, `cargo fmt --check`, `dart format --set-exit-if-changed`, `flutter analyze`, and `arcane build`.
- Manual testing only. Never simulate cursor movement or dispatch compositor actions.

---

## 8. Service Scope & Boundary Rules

- **Core scope**: `packages/arcane_services` only ships pure-Dart services that are (1) required for a standard desktop shell (bar, tray, notifications, quick settings, OSD, lock screen, power menu, auth prompt), (2) clients, agents, or shell-owned providers (never XDG desktop portal backends), and (3) live-verified against a real daemon.
- **No aggregate**: there is no aggregate class. Every service is constructed independently and nothing starts on import.
- **One concern, one module**: no duplicate backends for the same subsystem.
- **Audio boundary**: Audio is handled exclusively by `packages/arcane_pipewire` (`libpipewire-0.3` FFI), a `libpipewire-0.3` Audio Graph Controller + Passive Audio Monitor. A feature is in scope if and only if it passes all three gates:
  1. **Role Gate**: Controls or inspects the PipeWire graph (`Node`, `Device`, `Port`, `Link`, `Metadata`) or passively reads raw audio (`pw_stream`). Rejects audio playback, video streams, MIDI, DSP (`pw_filter`), and server module loading.
  2. **Primitive Gate**: Exposes raw PipeWire primitives (graph objects, `spa_pod` params, raw `properties` maps, raw `Float32List` PCM and peak floats). Rejects FFT, visualizer math, Cava smoothing, equalizers, and routing policy.
  3. **Single-Library Gate**: Uses `libpipewire-0.3` via Dart FFI only. Rejects `libwireplumber`, `libcava`, ALSA, JACK, and PulseAudio.
- **Audio file playback**: Notification chimes and other audio file playback are app-level Flutter functionality (`pub.dev`), not an `arcane` service.
- **Sibling packages**: native FFI, Flutter-dependent, HTTP, non-daemon libraries, and optional compositor IPC clients live in their own sibling packages (`arcane_airpods`, `arcane_pam`, `arcane_pipewire`, `arcane_wallpaper`, `arcane_weather`, `arcane_apps`, `arcane_hyprland`, `arcane_mango`).
- **Compositor IPC boundary**: `packages/arcane_hyprland` and `packages/arcane_mango` are optional pure-Dart compositor unix-socket clients for queries, event streams, and escape-hatch commands. `hyprctl`/`mmsg` subprocesses and polling timers are forbidden. Compositor-specific Wayland protocols remain out of scope for the Rust host; generic Wayland protocols belong in Arcane core.
- **Out of scope**: everything outside this scope (control-center daemons, software centers, hardware niche daemons, portal backends) is strictly out of scope for this repository. Users can use `ArcaneBus` directly or `arcane_extra`.
- **Consumer requirement**: never add a new service module without a named shell widget consumer.
- **Transport hierarchy**: (1) event-driven D-Bus/IPC with zero polling timers is mandatory for all daemons; (2) native FFI lives in sibling packages when no D-Bus API exists, except libc calls inside `arcane_services` for kernel statistics that have no `/proc` or `/sys` interface (for example `statvfs` filesystem usage); (3) `/proc` and `/sys` reads are allowed only where the Linux kernel has no push API, and timers never auto-start; (4) CLI subprocess wrappers are banned in core. PipeWire is FFI-only through `arcane_pipewire`.
- **Feature and escape hatch**: core services map 100% of their primary shell-facing interfaces (no dropped fields, no obscure sub-protocols) and expose `objectPath` plus `DBusRemoteObject` on every handle.
- **Resilience contract**: missing daemons never crash initialization (`isAvailable = false` plus `NameOwnerChanged` recovery); conflicting agents/providers throw typed conflict exceptions; all handles, timers, processes, isolates, and FFI memory are freed on `dispose()`.
