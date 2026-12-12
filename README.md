<div align="center">
  <p><img src="assets/arcane-banner.png"></p>
  <p>a zero-monolith flutter shell host for wayland</p>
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
- compositor protocols: broad protocol-level coverage exposed directly to dart, with every request, event, and field available

### services
- [`arcane_services`](packages/arcane_services): mpris, bluetooth, notifications, system tray, networkmanager, upower, power profiles, brightness, appearance, accounts, logind, polkit, and system stats
- [`arcane_extra`](packages/arcane_extra): modemmanager, iwd, networkd, systemd units, greetd, rtkit, suspend modes, location, file chooser, fprint, atspi, and lact (experimental)
- [`arcane_apps`](packages/arcane_apps): `.desktop` entries, icon theme lookup, application launching, url opening, and file manager reveal
- [`arcane_hyprland`](packages/arcane_hyprland): direct hyprland ipc with typed events, reactive state, and raw commands
- [`arcane_mango`](packages/arcane_mango): direct mangowm ipc with one-shot queries, persistent streams, and raw commands
- [`arcane_pam`](packages/arcane_pam): libpam authentication
- [`arcane_pipewire`](packages/arcane_pipewire): libpipewire audio graph, volumes, defaults, raw audio capture, and capture indicators
- [`arcane_wallpaper`](packages/arcane_wallpaper): background-layer wallpaper library with cropping and per-output assignments
- [`arcane_weather`](packages/arcane_weather): provider-agnostic weather and geocoding

### surface types
- LayerSurface (`zwlr_layer_shell_v1`): for bars, docks, panels, and launchers with custom layers, anchors, margins, exclusive zones, and keyboard interactivity modes
- WindowSurface (`xdg_shell`): for normal desktop windows and control centers with configurable min/max bounds, decorations, and interactive drag areas
- PopupSurface (`xdg_popup`): for menus, applets, and dropdowns anchored to parent surfaces with grab support
- LockSurface (`ext_session_lock_v1`): for multi-display lockscreens with secure session locking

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

you need to download/install a flutter sdk and add it to your `PATH` (required for jit mode and building aot bundles, not for running prebuilt aot bundles).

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

### custom engine & sdk

`--sdk`/`--engine` override the automatic resolution (sdk from path/cached engine download) with explicit paths (if you for whatever reason want to use a custom sdk/engine).

```bash
# use a custom sdk
arcane run ./path/to/shell --sdk /opt/flutter

# build and run with a custom engine
arcane build ./path/to/shell ./dist/shell --engine ./my-engine
arcane run ./dist/shell --engine ./my-engine
```

an engine directory must contain `engine.version`, `icudtl.dat`, and the library for the mode (`libflutter_engine.so` for jit, `libflutter_linux_gtk.so` for aot). the engine revision must match the sdk (when building) and the bundle manifest (when running an aot bundle), and the engine kind must match the mode, otherwise arcane refuses to start.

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
