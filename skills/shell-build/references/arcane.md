# Arcane implementation notes

These are the Arcane-specific constraints and workflow details that are easy to get wrong. For full APIs, read the package exports under `packages/`, the surface/protocol implementations in `packages/arcane/lib/src/`, and `AGENTS.md`.

## Architecture and entrypoint

- Arcane is a zero-monolith Rust Wayland host. It owns Wayland protocols, surfaces, rendering, input, and the Flutter engine; shell UI, policy, services, and state live in Dart/Flutter.
- One Flutter engine and Dart VM drive multiple native views. There is no implicit root view. Boot with `runWidget`, never `runApp`.
- Root shape: `ShellApp(child: Builder(... ShellOutputs.of(context) ... ViewCollection(views: [...])))`. `ShellApp` provides output changes; `ViewCollection` is a non-rendering list of active surfaces.
- Surface widgets (`LayerSurface`, `WindowSurface`, `PopupSurface`, `LockSurface`) must live in a non-rendering zone, never inside a `Scaffold`, `Container`, or `Positioned`.
- Each surface mounts its own Flutter `View` and has isolated context. `Theme`, `Directionality`, `MediaQuery`, `Overlay`, `Localizations`, shortcuts, and navigator state cannot sit above `ViewCollection` and reach inside surfaces. Wrap the child inside each surface with the shared theme/scope it needs. A shared `ShellSurfaceScope` pattern (see `~/Code/liz/lib/theme/shell_surface_scope.dart` when present) is useful for this.
- Key per-output surfaces with `ValueKey(output.id)`. Output metadata can be null; never assume a resolution or single monitor. Use logical pixels; the host handles fractional scale and viewporter, so do not double-scale geometry.
- On shutdown (`ShellBridge.instance.onShutdown`), dispose services/controllers and acknowledge with `ShellBridge.instance.acknowledgeShutdown()`.

## Surfaces and compositor behavior

- `LayerSurface` geometry is validated: `width == 0` is legal only when anchored left+right; `height == 0` only when anchored top+bottom.
- Changing `layer`, `namespace`, `output`, or `keyboardInteractivity` recreates the surface. Anchor/size/exclusiveZone/margin update in place. If keyboard interactivity must change dynamically, use `LayerSurfaceController.setKeyboardInteractivity` instead of rebuilding with a new prop.
- Transparent surfaces must set `captureAllInput: false` and wrap only interactive areas in `InputRegion`. Collapsed panels must disable/unmount their input regions. For click-outside dismissal in a transparent headroom surface, use a scrim while open, `Escape`, or focus-change handling; clicks outside the input region go straight to the underlying window.
- Unified headroom: for bars/panels/menus/tooltips that should visually merge or slide, use one `LayerSurface` large enough for the resting chrome plus expanded content, keep `exclusiveZone` at the resting chrome thickness, and animate inside Flutter rather than resizing the native surface every frame. Put the chrome above the panel's tucked origin so the panel emerges from behind it. Separate `PopupSurface`s are for detached compositor-positioned grab menus, not fluid bar-attached morphing.
- A four-sided seamless frame cannot reserve four edges from one layer surface (one exclusive zone per surface). Use a visual surface with `exclusiveZone: -1` plus invisible edge-anchored spacer surfaces for the reserved edges. This avoids seams and compositor gap configuration.
- `BlurRegion`/`backgroundBlur` use `ext_background_effect_v1`; they do nothing if the compositor lacks it. Prefer scoped `BlurRegion`s over blurring the whole transparent surface. Blur regions are rectangular; rounded/fillet silhouettes may need inset bounds, dense tint, or compositor masking.
- Compositor layer rules are user configuration. When blur/alpha/namespace behavior requires rules, tell the user which namespace(s) and rules are needed for their compositor; do not edit compositor config silently. Always provide an opaque/reduced-effects fallback.
- `LockSurface` ordering matters: call `SessionLockManager.instance.lock()`, then mount one `LockSurface` per output immediately, and wait for `onLocked` confirmation. If the lock surface cannot be created, unlock cleanly.
- Text inputs need a keyboard-capable surface (`WindowSurface`, `PopupSurface`, `LockSurface`, or a layer surface with `onDemand`/`exclusive` keyboard interactivity). `TextField`/IME uses `zwp_text_input_v3` through the host.
- `HeadroomScope` with `createObserver()` can toggle `captureAllInput` for modal routes inside a headroom surface.
- Use `ArcaneUnsupportedProtocolException` / `supported` checks for optional protocols and degrade gracefully.

## Services and state

- Services live in `packages/arcane_services`, `packages/arcane_extra`, and sibling packages. Construct only the services a shell uses; there is no aggregate class and nothing starts on import.
- Typical lifecycle: construct, subscribe to `on...` streams, `await start()`, check `isAvailable`, react to availability changes, and dispose/cancel in teardown. Missing daemons must not crash initialization.
- Do not shell out to CLI tools (`wpctl`, `nmcli`, `bluetoothctl`, `hyprctl`, `mmsg`, etc.) or add polling timers for event-driven daemons. `SystemMonitor`/`GpuMonitor`/brightness read kernel sysfs/procfs where Linux has no push API; brightness polling is explicit.
- Services throw typed exceptions (`ArcaneServiceException`, `ArcaneServiceUnavailableException`, `ArcaneServiceConflictException`). Catch conflicts for singleton bus names and surface a meaningful error.
- For sliders/toggles where latency would feel broken, use optimistic local state and reconcile with service events; roll back or show failure if an operation fails. Prevent double-triggering during pending actions.
- Keep controllers separate from widgets and expose listenable/immutable state; rebuild only affected subtrees. Dispose timers, subscriptions, isolates, and FFI handles.
- Persist configuration under `$XDG_CONFIG_HOME/<shell>/` (falling back to `$HOME/.config/<shell>/`) with atomic writes and safe handling of corrupt/missing files.
- Expose useful IPC commands on `ShellBridge.instance.onMessage` (`arcane send <name> [payload]`) so features can be exercised from the CLI.

## Package map

Read each package's exports for exact APIs.

| Package | Role |
| --- | --- |
| `arcane` | Wayland surfaces, controllers, input/blur regions, outputs, bridge IPC, and generic protocols |
| `arcane_services` | Event-driven desktop services: media, tray, notifications, network, Bluetooth, UPower, power profiles, brightness, appearance, logind, polkit, accounts, system stats/GPU |
| `arcane_extra` | Optional services: accessibility, file chooser, fingerprint, greeter, iwd, networkd, systemd, rtkit, suspend modes, location, modem, LACT |
| `arcane_pipewire` | PipeWire audio graph, volumes/defaults, capture indicators, raw audio capture |
| `arcane_wallpaper` | Wallpaper controller/library and background layer widget |
| `arcane_apps` | `.desktop` indexing, icon lookup, launching, URI opening |
| `arcane_weather` | Weather/geocoding providers and models |
| `arcane_pam` | PAM authentication (including interactive sessions) |
| `arcane_airpods` | AirPods/Beats AAP/BLE integration |
| `arcane_hyprland`, `arcane_mango` | Optional compositor IPC clients |
| `arcane_host` (Rust `src/`) | Wayland host and engine; touch only when a generic Wayland capability is missing, following `@arcane-host` |

## Development workflow

Scaffold from the Arcane repo:

```bash
skills/shell-build/scripts/new-shell.sh /path/to/my-shell
cd /path/to/my-shell
cargo run --manifest-path /home/me/Code/arcane/Cargo.toml -- run . --watch
```

Run with an installed binary:

```bash
arcane run /path/to/shell --watch
arcane reload
arcane send <message> [payload]
arcane stop
arcane build /path/to/shell /path/to/dist
```

Useful flags: `--debug`, `--verbose`, `--renderer auto|vulkan|gl|software`, `--mode jit|aot`, `--sdk DIR`, `--engine DIR`. One instance runs per `WAYLAND_DISPLAY`.

- Format and analyze the shell: `dart format lib/` and `flutter analyze .`.
- Run with `--watch` for hot reload; dependency/native changes need a restart. `--verbose --debug` shows surface/protocol/engine logs.
- Never simulate cursor movement or dispatch compositor actions automatically. Ask the user to verify pointer, compositor, blur, hardware, and multi-output behavior manually with clear steps.
- Never write comments in Rust or Dart source. Do not commit tests; temporary tests must be removed before finishing.
- If repository packages or Rust change, run the full checks from `AGENTS.md` (`cargo clippy -- -D warnings`, `cargo check`, `flutter analyze`, `cargo fmt --all -- --check`, `dart format --output=none --set-exit-if-changed packages/`).

`~/Code/liz` is a substantial existing Arcane shell. When present, it is useful for studying engineering patterns (view theme scoping, headroom panels, controller/service lifecycle, persistence, pointer/keyboard handling), but do not copy its visual language or feature set into other shells.
