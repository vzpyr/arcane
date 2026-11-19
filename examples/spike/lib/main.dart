import 'package:flutter/material.dart';
import 'package:shellhost/shellhost.dart';
import 'state/shell_state.dart';
import 'surfaces/launcher_surface.dart';
import 'surfaces/monitor_window.dart';
import 'surfaces/settings_window.dart';
import 'surfaces/side_panel.dart';
import 'surfaces/top_bar.dart';

void main() {
  runWidget(const ShowcaseShellApp());
}

class ShowcaseShellApp extends StatelessWidget {
  const ShowcaseShellApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ShellState.instance,
      builder: (context, _) {
        final state = ShellState.instance;

        return ShellApp(
          child: ViewCollection(
            views: [
              const LayerSurface(
                namespace: 'shellhost-top-bar',
                layer: WlLayer.top,
                anchor: WlEdges(top: true, left: true, right: true),
                size: Size(0, 52),
                exclusiveZone: 46,
                captureAllInput: false,
                child: TopBarSurface(),
              ),
              if (state.showSidePanel)
                const LayerSurface(
                  namespace: 'shellhost-side-panel',
                  layer: WlLayer.top,
                  anchor: WlEdges(top: true, bottom: true, right: true),
                  size: Size(360, 0),
                  exclusiveZone: 0,
                  captureAllInput: true,
                  child: SidePanelSurface(),
                ),
              if (state.showSettings)
                WindowSurface(
                  title: 'System Settings',
                  appId: 'shellhost-settings',
                  initialSize: const Size(880, 580),
                  minSize: const Size(680, 440),
                  decorated: false,
                  onCloseRequested: state.toggleSettings,
                  child: const SettingsWindowSurface(),
                ),
              if (state.showMonitor)
                WindowSurface(
                  title: 'System Diagnostics & Monitor',
                  appId: 'shellhost-monitor',
                  initialSize: const Size(840, 540),
                  minSize: const Size(640, 400),
                  decorated: false,
                  onCloseRequested: state.toggleMonitor,
                  child: const MonitorWindowSurface(),
                ),
              if (state.showLauncher)
                const LayerSurface(
                  namespace: 'shellhost-launcher-overlay',
                  layer: WlLayer.overlay,
                  anchor: WlEdges.all(),
                  size: Size(0, 0),
                  exclusiveZone: -1,
                  keyboardInteractivity: WlKeyboardInteractivity.onDemand,
                  captureAllInput: true,
                  child: LauncherSurface(),
                ),
            ],
          ),
        );
      },
    );
  }
}
