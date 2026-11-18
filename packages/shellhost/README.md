# shellhost

A zero-monolith Flutter shell host library for Wayland compositors.

`shellhost` enables you to run Wayland desktop shell components—such as status bars, app launchers, floating windows, notifications, and popups—as independent native Wayland surfaces driven by a single Flutter engine and Dart VM via Flutter's multi-view embedder API.

## Features

- **LayerSurface**: Create `zwlr_layer_shell_v1` surfaces (panels, bars, wallpaper, overlays) with configurable anchor edges, exclusive zones, margins, and keyboard interactivity.
- **WindowSurface**: Create `xdg_toplevel` floating windows with decorations or client-side frames, resizing constraints, interactive dragging via `WindowDragArea`, and close request callbacks.
- **PopupSurface**: Create Wayland `xdg_popup` surfaces positioned via `xdg_positioner` attached to parent layer or window surfaces, with grab dismissal.
- **Click-Through Headroom & Input Regions**: Mark precise interactive clickable regions with `InputRegion` so clicks on transparent areas pass straight through to windows underneath.
- **Multi-Monitor Awareness**: React to connected outputs using `ShellApp` and `ShellOutputs.of(context)`.
- **Keyboard, Repeat, & Text Input**: Fully compliant with Flutter's Linux USB HID key mappings, repeat timers, GTK modifier codes, UTF-16 code unit indexing, and international character support.

## Usage

```dart
import 'package:flutter/material.dart';
import 'package:shellhost/shellhost.dart';

void main() {
  runApp(const MyShellApp());
}

class MyShellApp extends StatelessWidget {
  const MyShellApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ShellApp(
      child: Builder(
        builder: (context) {
          final outputs = ShellOutputs.of(context);
          return ViewCollection(
            views: [
              for (final output in outputs)
                LayerSurface(
                  output: output,
                  layer: WlLayer.top,
                  anchor: const WlEdges(top: true, left: true, right: true),
                  size: const Size(0, 40),
                  exclusiveZone: 40,
                  child: const MyTopBar(),
                ),
            ],
          );
        },
      ),
    );
  }
}
```
