---
name: Modify the Arcane host and protocols
description: Add or fix Wayland protocol plumbing in the Rust Arcane host and Dart bridge; use when a shell needs a Wayland protocol, a bridge method, a host-owned lifecycle change, or parity verification
---

# Modify the Arcane host and protocols

Arcane is a protocol host, not a shell. Before changing Rust, ask whether the need is already covered by a Dart service or an existing protocol. Desktop services (media, tray, network, Bluetooth, audio, notifications, power profiles, auth) belong in Dart packages, never in the host.

Read `AGENTS.md` sections 1, 6, and 7 before editing. They are normative.

## Where code goes

| Change | Location |
| --- | --- |
| Bind global and pass managers into state | `src/main.rs` |
| Protocol state, request handlers, event dispatch | `src/<protocol>.rs`, field and init in `src/wayland.rs` (`WaylandState`) |
| Bridge dispatch arms | `src/wayland.rs`, `handle_platform_message` match on `call.method` |
| StandardMethodCodec values | `src/bridge.rs` (`Value`) |
| Surface ownership and input/render hooks | `src/surfaces.rs`, `src/input.rs`, `src/render/` |
| Dart channel calls | `packages/arcane/lib/src/bridge.dart` |
| Typed Dart manager and protocol widgets | `packages/arcane/lib/src/<protocol>.dart`, export from `packages/arcane/lib/arcane.dart` |
| Scope and lifecycle documentation | `AGENTS.md` section 1 and section 6 |

Compositor-specific protocols stay in a separate optional crate/package. Generic Wayland protocols belong in Arcane core. Do not add shell widgets or daemon clients to Rust.

## Host module map

| File | Responsibility |
| --- | --- |
| `src/main.rs` | CLI entrypoint, Wayland registry/bootstrap, calloop loop, engine setup, compositor view presentation, fatal-signal reporting |
| `src/cli.rs`, `src/validation.rs`, `src/env.rs` | Argument parsing (`run`, `build`, `reload`, `send`, `stop`; `--renderer`, `--mode`, `--sdk`, `--engine`, `--watch`, `--debug`, `--verbose`), input/path validation, sanctioned env access |
| `src/ipc.rs`, `src/watcher.rs`, `src/reload.rs` | Per-display single-instance lock and IPC socket, inotify debounced watcher, JIT VM-service hot reload and AOT restart |
| `src/builder.rs`, `src/manifest.rs`, `src/sdk.rs` | Release `flutter assemble` bundle build with `-dTreeShakeIcons=true`, atomic output swap, `manifest.json` format 1 validation, SDK/engine resolution |
| `src/engine.rs`, `src/flutter_sys.rs` | Flutter embedder wrapper, task-runner queue and ping wakeup, multi-view add/remove, engine log forwarding, dynamic FFI symbol loading |
| `src/wayland.rs` | `WaylandState`, protocol state, SCTK dispatch handlers, `handle_platform_message` bridge, event emission |
| `src/surfaces.rs`, `src/input.rs`, `src/outputs.rs` | Surface lifecycle/configure tracking, key/pointer/touch/IME translation, lossless output and fractional-scale state |
| `src/render/{mod,vulkan,egl,shm}.rs` | `RenderBackend` trait and backend selection; Vulkan swapchains, EGL/GLES, software `wl_shm` |
| `src/memory.rs` | glibc arena limit before threads start and periodic `malloc_trim(0)` |
| `src/constants.rs` | `lib/main.dart` entrypoint and Flutter CLI argument templates |

Only `src/main.rs` binds globals; keep new protocol state reachable from `WaylandState`. Never read environment variables directly outside `src/env.rs`; only `HOME`, `PATH`, `WAYLAND_DISPLAY`, `XDG_CACHE_HOME`, and `XDG_RUNTIME_DIR` are sanctioned.

## Runtime and rendering contract

- One Flutter engine and Dart VM drive every view through `FlutterEngineAddView`/`FlutterEngineRemoveView`. All Wayland, rendering, engine task callbacks, tracker files, and timers run on the single calloop thread; task callbacks wake it with the calloop ping.
- `--renderer auto` (default) tries Vulkan, then EGL/GL, then software. Explicit `--renderer vulkan`, `gl`, or `software` selects one backend and fails if it cannot initialize; never add silent fallback to an explicit choice.
- Vulkan prefers `VK_PRESENT_MODE_MAILBOX_KHR`, then `IMMEDIATE`, then `FIFO`; sets `avoid_backing_store_cache` so present-once swapchain images are not reused; uses premultiplied alpha when available so transparent layers do not composite black; and bounds acquire/fence waits so a stalled present drops a frame instead of freezing. Before the first `vkCreateInstance`, `prune_software_drivers` disables lvp/lavapipe/swiftshader manifests when hardware drivers exist unless `VK_LOADER_DRIVERS_DISABLE` is user-set. Keep values as manifest filenames.
- Do not add engine heap/resource-cache flags. Memory tuning stays in `src/memory.rs`.
- JIT run/watch compiles with `flutter build bundle`; `arcane build` produces an AOT bundle and manifest. Running an AOT bundle needs no Flutter SDK. Prefer an AOT-capable embedder (`libflutter_engine.so`) over a GTK shell library when present and verify engine revision compatibility.
- Fractional scaling uses `wp_fractional_scale_manager_v1` and `wp_viewporter`; physical sizes come from `render::physical_size` and scale updates reach Flutter via metrics and `surfaceScaleChanged`. Do not double-scale in Dart.
- Host-owned lifecycle stays in Rust: `ack_configure`, `wl_shm`/`wl_buffer` allocation, fd plumbing, and object destruction. Compositor wire details never leak into shell UI code.
- Do not add comments to Rust or Dart source.

## Add a protocol end to end

1. Check the dependency in sorted `Cargo.toml`. Add the protocol crate or required `wayland-protocols` feature only if missing. Use latest compatible versions.

2. In `src/main.rs`:
   - declare `mod <protocol>;` and import the generated client types;
   - bind the global optionally with `globals.bind(&qh, version_range, ()).ok()`;
   - pass the `Option<Manager>` through `WaylandState::new`.

3. Create `src/<protocol>.rs` following `src/output_power_management.rs` or `src/pointer_warp.rs`:
   - define `struct <Protocol>State` with `manager: Option<Manager>`, object registries such as `HashMap<u64, HandleState>`, and a `next_id: u64`;
   - provide `new(manager)` and `supported()`;
   - implement request handlers as `pub fn handle_<protocol>_<request>(&mut self, args: Value, response_handle: ...)` on `WaylandState`;
   - decode arguments with `args.get_map_value("...")` and typed getters, defaulting missing values explicitly;
   - return missing globals as `respond_error(response_handle, "UNSUPPORTED", "...")`;
   - map numeric IDs back to proxies, never expose raw proxies to Dart;
   - call `let _ = self.conn.flush();` after requests that send Wayland messages;
   - acknowledge mutating requests with `self.respond_ok(response_handle)`, queries with `self.respond(response_handle, value)`, and failures with `respond_error`.

4. Implement `Dispatch<Interface, Data>` for every interface:
   - register child objects with `wayland_client::event_created_child!`;
   - forward every event as `state.emit("<protocol>.<event>", payload)`;
   - include every field, using `Value::Null` for absent values, raw integers for unknown enum values, and protocol field names;
   - maintain object snapshots when the protocol defines `done` batching, while still emitting every raw event;
   - remove and destroy objects on terminal events (`closed`, `cancelled`, `failed`, `finished`) and clean up registries.

Value shapes:

```rust
state.emit(
    "<protocol>.<event>",
    Value::Map(vec![
        (Value::String("handleId".into()), Value::Int(data.id as i64)),
        (Value::String("title".into()), Value::String(title)),
        (Value::String("mode".into()), Value::Null),
    ]),
);
```

5. In `src/wayland.rs`:
   - add the state field to `WaylandState` and initialize it in `WaylandState::new`;
   - add one `match call.method.as_str()` arm per Dart request in `handle_platform_message`, calling the handler;
   - implement any surface/seat/output mapping helpers in the host, not in Dart.

6. In Dart:
   - add a `ShellBridge` method in `packages/arcane/lib/src/bridge.dart` with the exact same string as the Rust arm;
   - use `_invoke` or `_channel.invokeMethod` so `UNSUPPORTED` maps to `ArcaneUnsupportedProtocolException`;
   - expose raw events through `ShellBridge.instance.onEventNamed("<protocol>.<event>")`;
   - add a manager/controller with numeric IDs, broadcast streams per event, every request as a method mirroring Rust names, and `dispose()` cancelling subscriptions and closing controllers;
   - export the new file from `packages/arcane/lib/arcane.dart`;
   - keep widgets as thin wrappers over the canonical manager API.

7. Update `AGENTS.md` section 1 sanctioned protocol scope and section 6 with host-owned lifecycle and any deliberate policy. Do not add comments to Rust or Dart source.

8. Run the parity checker and full verification:

```bash
python3 skills/arcane-host/scripts/bridge_parity.py .
cargo fmt --all
dart format packages/
cargo clippy -- -D warnings
cargo check
cargo fmt --all -- --check
dart format --output=none --set-exit-if-changed packages/
flutter analyze packages/
```

If any shell project outside this repository changed, format and analyze it too. For shell design, run/debug steps, and manual verification, see `@shell-build`; for surface widgets and Dart protocol wrappers, inspect `packages/arcane/lib/src/` and `AGENTS.md`.

## Protocol fidelity rules

- Expose every request, event, and field from the XML.
- Do not invent defaults for missing data; use nullable fields or `Value::Null`.
- Preserve unknown enum values as raw integers.
- Keep fds host-side; expose bytes, pixel buffers, or file paths.
- Let the host own `ack_configure`, `wl_shm`/`wl_buffer` allocation, fd plumbing, and protocol object destruction required by the protocol.
- Do not add policy timeouts, speed multipliers, or one-shot capture shortcuts to the host. Convenience wrappers are allowed only in Dart and must build on the canonical API.
- Never edit only one side of the bridge. Every Dart request needs a Rust arm and every emitted Rust event should have a Dart subscription path.

## Host internals you may need

- `WaylandState` owns the connection, queue handle, surface manager, input state, and all protocol state. Keep all event dispatching and Wayland communication on the single calloop thread.
- `self.emit(name, payload)` sends a method call on channel `arcane`; `self.respond` / `respond_ok` / `respond_error` complete the pending Dart call. Use `StandardMethodCodec` shapes supported by `Value`.
- Surfaces are tracked by numeric view IDs in `SurfaceManager`; outputs by output IDs in `State`/output helpers; seats by the active seat state. Map bridge arguments to these IDs rather than exposing raw proxies.
- Input and keyboard handling must keep Flutter dual dispatch in sync: physical `FlutterEngineSendKeyEvent` plus raw `flutter/keyevent` JSON with GTK modifier masks.
- Text selection and preedit offsets are UTF-16 on the Dart side and bytes on the Wayland side; convert in `src/input.rs`.
- Renderer and memory policy changes are documented in `AGENTS.md` section 6.1; do not silently add fallbacks or defaults.

## Debugging host changes

- Run the shell with `--verbose --debug` so surface, configure, protocol, and engine logs are visible.
- Invalid layer configs return `INVALID_CONFIG`; missing globals return `UNSUPPORTED`. Preserve those codes.
- Verify `bridge_parity.py` after any bridge rename. It accepts `setScrollMultiplier` as the Rust alias for Dart `setScrollSpeedMultiplier`.
- Exercise protocol behavior through real IPC or user actions. Never simulate pointer movement or dispatch compositor actions automatically; give the user exact manual steps to verify hardware- or compositor-sensitive behavior.

## Do not commit tests

Tests may be created only temporarily for local verification and must be removed before completion. Do not add test files to the repository.
