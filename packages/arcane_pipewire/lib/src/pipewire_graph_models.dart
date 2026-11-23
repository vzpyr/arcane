enum PipewireDirection { input, output, unknown }

PipewireDirection pipewireDirectionFromCode(int code) {
  return switch (code) {
    0 => PipewireDirection.input,
    1 => PipewireDirection.output,
    _ => PipewireDirection.unknown,
  };
}

enum PipewireLinkState {
  error,
  unlinked,
  init,
  negotiating,
  allocating,
  paused,
  active,
  unknown,
}

PipewireLinkState pipewireLinkStateFromCode(int code) {
  return switch (code) {
    -2 => PipewireLinkState.error,
    -1 => PipewireLinkState.unlinked,
    0 => PipewireLinkState.init,
    1 => PipewireLinkState.negotiating,
    2 => PipewireLinkState.allocating,
    3 => PipewireLinkState.paused,
    4 => PipewireLinkState.active,
    _ => PipewireLinkState.unknown,
  };
}

class PipewireProfile {
  const PipewireProfile({
    required this.index,
    required this.name,
    required this.description,
    required this.priority,
    required this.available,
    required this.info,
  });

  final int index;
  final String name;
  final String description;
  final int priority;
  final bool available;
  final Map<String, String> info;

  String get label {
    if (description.isNotEmpty) return description;
    if (name.isNotEmpty) return name;
    return 'Profile $index';
  }
}

class PipewireRoute {
  const PipewireRoute({
    required this.index,
    required this.direction,
    required this.device,
    required this.name,
    required this.description,
    required this.priority,
    required this.available,
    required this.profiles,
    required this.devices,
    required this.profile,
    required this.info,
    required this.volume,
    required this.mute,
    required this.channelVolumes,
    required this.channelMap,
  });

  final int index;
  final PipewireDirection direction;
  final int device;
  final String name;
  final String description;
  final int priority;
  final bool available;
  final List<int> profiles;
  final List<int> devices;
  final int? profile;
  final Map<String, String> info;
  final double? volume;
  final bool? mute;
  final List<double>? channelVolumes;
  final List<String>? channelMap;

  String get label {
    if (description.isNotEmpty) return description;
    if (name.isNotEmpty) return name;
    return 'Route $index';
  }
}

class PipewireDevice {
  const PipewireDevice({
    required this.id,
    required this.name,
    required this.description,
    required this.mediaClass,
    required this.properties,
    required this.profiles,
    required this.activeProfile,
    required this.routes,
    required this.activeRoutes,
  });

  final int id;
  final String name;
  final String description;
  final String mediaClass;
  final Map<String, String> properties;
  final List<PipewireProfile> profiles;
  final PipewireProfile? activeProfile;
  final List<PipewireRoute> routes;
  final List<PipewireRoute> activeRoutes;

  String get label {
    if (description.isNotEmpty) return description;
    if (name.isNotEmpty) return name;
    return 'Device $id';
  }
}

class PipewirePort {
  const PipewirePort({
    required this.id,
    required this.nodeId,
    required this.direction,
    required this.name,
    required this.alias,
    required this.channel,
    required this.properties,
  });

  final int id;
  final int nodeId;
  final PipewireDirection direction;
  final String name;
  final String alias;
  final String channel;
  final Map<String, String> properties;

  String get label {
    if (alias.isNotEmpty) return alias;
    if (name.isNotEmpty) return name;
    return 'Port $id';
  }
}

class PipewireLink {
  const PipewireLink({
    required this.id,
    required this.outputNodeId,
    required this.outputPortId,
    required this.inputNodeId,
    required this.inputPortId,
    required this.state,
    required this.properties,
  });

  final int id;
  final int outputNodeId;
  final int outputPortId;
  final int inputNodeId;
  final int inputPortId;
  final PipewireLinkState state;
  final Map<String, String> properties;
}
