import 'hyprland_models.dart';

class HyprlandState {
  const HyprlandState({
    required this.monitors,
    required this.workspaces,
    required this.activeWorkspace,
    required this.clients,
    required this.activeWindow,
    required this.layers,
    required this.devices,
    required this.binds,
    required this.version,
    required this.submap,
    required this.focusedMonitor,
    required this.activeSpecialWorkspaceName,
    required this.activeSpecialWorkspaceMonitor,
  });

  const HyprlandState.empty()
      : monitors = const [],
        workspaces = const [],
        activeWorkspace = null,
        clients = const [],
        activeWindow = null,
        layers = const {},
        devices = null,
        binds = const [],
        version = null,
        submap = 'default',
        focusedMonitor = null,
        activeSpecialWorkspaceName = null,
        activeSpecialWorkspaceMonitor = null;

  final List<HyprlandMonitor> monitors;
  final List<HyprlandWorkspace> workspaces;
  final HyprlandWorkspace? activeWorkspace;
  final List<HyprlandClient> clients;
  final HyprlandClient? activeWindow;
  final HyprlandLayerMap layers;
  final HyprlandDevices? devices;
  final List<HyprlandBind> binds;
  final HyprlandVersion? version;
  final String submap;
  final String? focusedMonitor;
  final String? activeSpecialWorkspaceName;
  final String? activeSpecialWorkspaceMonitor;

  bool get hasData =>
      version != null ||
      monitors.isNotEmpty ||
      workspaces.isNotEmpty ||
      clients.isNotEmpty;

  HyprlandMonitor? monitorByName(String name) {
    for (final monitor in monitors) {
      if (monitor.name == name) return monitor;
    }
    return null;
  }

  HyprlandWorkspace? workspaceById(int id) {
    for (final workspace in workspaces) {
      if (workspace.id == id) return workspace;
    }
    return null;
  }

  HyprlandWorkspace? workspaceByName(String name) {
    for (final workspace in workspaces) {
      if (workspace.name == name) return workspace;
    }
    return null;
  }

  HyprlandClient? clientByAddress(String address) {
    for (final client in clients) {
      if (client.address == address) return client;
    }
    return null;
  }

  List<HyprlandLayer> layersFor(String monitor, int level) {
    final levels = layers[monitor];
    if (levels == null) return const [];
    return levels[level] ?? const [];
  }
}
