<div align="center">
  <p><img src="assets/arcane-banner.png"></p>
  <p>a zero-monolith flutter shell host for wayland.</p>
  <p>
    <a href="#features">features</a> |
    <a href="#how-to-use">how to use</a> |
    <a href="#how-to-build">how to build</a> |
    <a href="#why">why</a> |
  	<a href="#erm">erm</a> |
    <a href="#license">license</a>
  </p>
</div>

# features

### architecture
- zero monolith: rust knows nothing about your shell or services (all ui and logic are in flutter/dart)
- single multi-view engine: one flutter engine and dart vm driving multiple native wayland surfaces simultaneously via flutter's multi-view embedder api
- single-threaded event loop: orchestrated on a single thread using `calloop`, bridging engine task runners, wayland event dispatching, and rendering without locking or synchronization overhead

### surface types
- LayerSurface (`zwlr_layer_shell_v1`): for bars, docks, panels, and launchers with custom layers, anchors, margins, exclusive zones, and keyboard interactivity modes
- WindowSurface (`xdg_shell`): for normal desktop windows and control centers with configurable min/max bounds, decorations, and interactive drag areas
- PopupSurface (`xdg_popup`): for menus, applets, and dropdowns anchored to parent surfaces with grab support
- LockSurface (`ext_session_lock_v1`): for multi-display lockscreens with secure session locking

### compositor protocols
- background blur (`ext_background_effect_v1`): `BlurRegion` widget for real-time compositor blur underneath transparent surfaces
- input regions (`wl_surface.set_input_region`): `InputRegion` widget that allow clicks and touches to pass through transparent headroom to underlying windows
- foreign toplevels (`zwlr_foreign_toplevel_manager_v1`): track and control running desktop windows
- gamma controls (`zwlr_gamma_control_manager_v1`): hardware gamma adjustments and color temperature calculation (kelvin to rgb ramps)
- system clipboard (`zwlr_data_control_manager_v1`/`ext_data_control_v1`/`wl_data_device_manager`): global clipboard read/write
- primary selection (`zwp_primary_selection_unstable_v1`): middle-click primary selection sources, offers, and serial-aware selection
- workspaces (`ext_workspace_v1`): list, activate, deactivate, assign, create, and remove compositor workspaces and groups
- output management (`zwlr_output_management_v1`): enumerate heads and modes, then test or apply custom modes, positions, transforms, scale, and adaptive sync
- output power management (`zwlr_output_power_management_v1`): per-output on/off power modes
- pointer warp (`wp_pointer_warp_v1`): request surface-local pointer repositioning using the active pointer and enter serial
- screencopy (`zwlr_screencopy_manager_v1`): capture display frames
- image copy capture (`ext_image_copy_capture_v1`/`ext_image_capture_source_v1`): capture outputs and foreign toplevels into shm buffers
- foreign toplevel list (`ext_foreign_toplevel_list_v1`): minimal toplevel handles for capture and identification
- idle notifications (`ext_idle_notify_v1`) and idle inhibition (`zwp_idle_inhibit_manager_v1`): monitor inactivity and keep the display awake
- text input (`zwp_text_input_v3`): input method support, including preedit text and CJK composition
- cursor shape (`wp_cursor_shape_device_v1`): compositor-driven cursor shapes

### rendering & display
- gpu/cpu: hardware-accelerated egl (`wayland-egl`) with automatic fallback (or optionally forced) to software (`wl_shm`)
- fractional scaling: sharp rendering on mixed-dpi displays using `wp_fractional_scale_manager_v1`/`wp_viewporter` without double scaling
- multi-monitor awareness: dynamic output hotplugging and per-display geometry tracking (`wl_output`)

### developer workflow
- daemon ipc: control the running instance via the cli
- jit mode: run/test raw projects with dart vm service integration and hot reloading/file watching (requires flutter sdk)
- build: build production bundles with atomic swap and manifest verification (requires flutter sdk)
- aot mode: run production bundles (does not require flutter sdk)

# how to use

### development (jit)

run a flutter project directly. changes can be watched and hot-reloaded automatically:

```bash
# run with file watcher
arcane run ./path/to/shell --watch
```

### production (aot)

build a self-contained release bundle and run it without requiring the flutter sdk afterwards:

```bash
# compile a bundle
arcane build ./path/to/shell ./dist/shell

# run the bundle
arcane run ./dist/shell
```

### daemon control

arcane enforces a single running instance per session and can be controlled remotely over unix sockets:

```bash
# reload the running shell (jit = hot-reload, aot = restart)
arcane reload

# stop the running instance
arcane stop

# send an action or message to the shell
arcane send toggle-launcher
```

in `hyprland.conf`:

```ini
bind = $mainMod, SPACE, exec, arcane send toggle-launcher
```

### software rendering

force software rasterization via `wl_shm` if wanting to run without gpu acceleration:

```bash
arcane run ./path/to/shell --renderer software
```

# how to build

you need a modern rust toolchain (rust 1.85+/2024) and these packages:

- arch: `sudo pacman -S git libxkbcommon pkgconf wayland`
- debian/ubuntu: `sudo apt install build-essential git libwayland-dev libxkbcommon-dev pkg-config`
- fedora: `sudo dnf install gcc git libxkbcommon-devel pkgconf-pkg-config wayland-devel`

once you have all requirements:

```bash
git clone https://github.com/user/arcane.git
cd arcane
cargo build --release
```

the standalone binary will land in `target/release/arcane`. required flutter engine artifacts are fetched automatically to `~/.cache/arcane/` on demand at runtime.

# why

arcane brings flutter's declarative ui ecosystem to native wayland surfaces.

- dart over qml/js: a soundly typed language with async/await, streams, and pub.dev packages (no custom c++ plugins required)
- zero-monolith design: the host strictly handles wayland protocols and surface lifecycles, while widgets and services stay in user space
- graphics & shaders: smoothly run rich animations, custom canvas painting, gesture recognition, and custom glsl shaders
- stateful hot reload: update ui and logic instantly on save without restarting the shell or losing state

# erm

yes, ai is involved.

# license

[gpl-3.0](LICENSE)
