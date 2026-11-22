import 'dart:async';
import 'dart:convert';
import 'dart:io';

class PipewireNode {
  const PipewireNode({
    required this.id,
    required this.name,
    required this.description,
    required this.mediaClass,
    required this.state,
    required this.volume,
    required this.mute,
    required this.channelVolumes,
    required this.channelMap,
    required this.appName,
    required this.appIcon,
    required this.processId,
    required this.isDefault,
    required this.mediaRole,
    required this.capturesSink,
  });

  final int id;
  final String name;
  final String description;
  final String mediaClass;
  final String state;
  final double volume;
  final bool mute;
  final List<double> channelVolumes;
  final List<String> channelMap;
  final String appName;
  final String appIcon;
  final int? processId;
  final bool isDefault;
  final String mediaRole;
  final bool capturesSink;

  bool get isRunning => state == 'running';

  bool get isSink => mediaClass == 'Audio/Sink';

  bool get isSource => mediaClass == 'Audio/Source';

  bool get isPlaybackStream => mediaClass == 'Stream/Output/Audio';

  bool get isRecordingStream => mediaClass == 'Stream/Input/Audio';

  bool get isVideo => mediaClass.contains('Video');

  bool get isCapture =>
      isRecordingStream || (isVideo && mediaClass.startsWith('Stream/Input'));

  bool get isMicrophoneCapture => isRecordingStream && !capturesSink;

  bool get isCameraCapture => isCapture && mediaRole == 'Camera';

  bool get isScreenCapture => isCapture && mediaRole == 'Screen';

  String get label {
    if (description.isNotEmpty) return description;
    if (appName.isNotEmpty) return appName;
    return name;
  }

  PipewireNode _copyWith({bool? isDefault}) {
    return PipewireNode(
      id: id,
      name: name,
      description: description,
      mediaClass: mediaClass,
      state: state,
      volume: volume,
      mute: mute,
      channelVolumes: channelVolumes,
      channelMap: channelMap,
      appName: appName,
      appIcon: appIcon,
      processId: processId,
      isDefault: isDefault ?? this.isDefault,
      mediaRole: mediaRole,
      capturesSink: capturesSink,
    );
  }
}

class PipewireState {
  final List<PipewireNode> sinks;
  final List<PipewireNode> sources;
  final List<PipewireNode> playbackStreams;
  final List<PipewireNode> recordingStreams;
  final List<PipewireNode> videoStreams;
  final PipewireNode? defaultSink;
  final PipewireNode? defaultSource;
  final String coreVersion;
  final String hostName;

  const PipewireState({
    required this.sinks,
    required this.sources,
    required this.playbackStreams,
    required this.recordingStreams,
    required this.videoStreams,
    required this.defaultSink,
    required this.defaultSource,
    required this.coreVersion,
    required this.hostName,
  });

  const PipewireState.empty()
      : sinks = const [],
        sources = const [],
        playbackStreams = const [],
        recordingStreams = const [],
        videoStreams = const [],
        defaultSink = null,
        defaultSource = null,
        coreVersion = '',
        hostName = '';

  bool get isMicrophoneInUse => recordingStreams.any(
        (node) => node.isRunning && node.isMicrophoneCapture,
      );

  bool get isCameraInUse =>
      videoStreams.any((node) => node.isRunning && node.isCameraCapture);

  bool get isScreenCaptureInUse =>
      videoStreams.any((node) => node.isRunning && node.isScreenCapture);

  bool get isVideoCaptureInUse =>
      videoStreams.any((node) => node.isRunning && node.isCapture);

  bool get isCaptureInUse => isMicrophoneInUse || isVideoCaptureInUse;

  List<PipewireNode> get activeCaptureNodes => [
        ...recordingStreams.where(
          (node) => node.isRunning && node.isMicrophoneCapture,
        ),
        ...videoStreams.where((node) => node.isRunning && node.isCapture),
      ];
}

class PipewireService {
  PipewireService({
    String pwDump = 'pw-dump',
    String wpctl = 'wpctl',
    Duration pollInterval = const Duration(seconds: 2),
    bool autoPoll = true,
  })  : _pwDump = pwDump,
        _wpctl = wpctl,
        _pollInterval = pollInterval,
        _autoPoll = autoPoll;

  final String _pwDump;
  final String _wpctl;
  final Duration _pollInterval;
  final bool _autoPoll;
  final StreamController<PipewireState> _controller =
      StreamController<PipewireState>.broadcast();

  PipewireState _state = const PipewireState.empty();
  Timer? _timer;
  bool _started = false;
  bool _refreshing = false;
  bool _pendingRefresh = false;
  bool _available = false;

  PipewireState get state => _state;

  List<PipewireNode> get sinks => _state.sinks;

  List<PipewireNode> get sources => _state.sources;

  List<PipewireNode> get playbackStreams => _state.playbackStreams;

  List<PipewireNode> get recordingStreams => _state.recordingStreams;

  List<PipewireNode> get videoStreams => _state.videoStreams;

  PipewireNode? get defaultSink => _state.defaultSink;

  PipewireNode? get defaultSource => _state.defaultSource;

  bool get isAvailable => _available;

  bool get isMicrophoneInUse => _state.isMicrophoneInUse;

  bool get isCameraInUse => _state.isCameraInUse;

  bool get isScreenCaptureInUse => _state.isScreenCaptureInUse;

  bool get isVideoCaptureInUse => _state.isVideoCaptureInUse;

  bool get isCaptureInUse => _state.isCaptureInUse;

  List<PipewireNode> get activeCaptureNodes => _state.activeCaptureNodes;

  Stream<PipewireState> get onChanged => _controller.stream;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    await refresh();
    if (_autoPoll) {
      _timer = Timer.periodic(_pollInterval, (_) => _scheduleRefresh());
    }
  }

  Future<void> refresh() async {
    if (_refreshing) {
      _pendingRefresh = true;
      return;
    }
    _refreshing = true;
    try {
      final output = await _run(_pwDump, const []);
      final decoded = jsonDecode(output);
      if (decoded is! List) {
        _available = false;
        _state = const PipewireState.empty();
      } else {
        _state = _parse(decoded);
        _available = true;
      }
    } catch (_) {
      _available = false;
      _state = const PipewireState.empty();
    } finally {
      _refreshing = false;
      if (_pendingRefresh) {
        _pendingRefresh = false;
        _scheduleRefresh();
      }
    }
    if (!_controller.isClosed) _controller.add(_state);
  }

  Future<void> setVolume(PipewireNode node, double level) =>
      setVolumeById(node.id, level);

  Future<void> setVolumeById(int id, double level) async {
    final clamped = level.clamp(0.0, 1.0);
    await _run(_wpctl, ['set-volume', '$id', clamped.toStringAsFixed(4)]);
    await refresh();
  }

  Future<void> setMute(PipewireNode node, bool muted) =>
      setMuteById(node.id, muted);

  Future<void> setMuteById(int id, bool muted) async {
    await _run(_wpctl, ['set-mute', '$id', muted ? '1' : '0']);
    await refresh();
  }

  Future<void> toggleMute(PipewireNode node) =>
      setMuteById(node.id, !node.mute);

  Future<void> setDefault(PipewireNode node) async {
    await _run(_wpctl, ['set-default', '${node.id}']);
    await refresh();
  }

  Future<void> setDefaultSink(PipewireNode node) => setDefault(node);

  Future<void> setDefaultSource(PipewireNode node) => setDefault(node);

  PipewireNode? nodeById(int id) {
    for (final node in [
      ..._state.sinks,
      ..._state.sources,
      ..._state.playbackStreams,
      ..._state.recordingStreams,
      ..._state.videoStreams,
    ]) {
      if (node.id == id) return node;
    }
    return null;
  }

  PipewireState _parse(List<dynamic> objects) {
    final defaults = <String, String>{};
    var coreVersion = '';
    var hostName = '';
    for (final object in objects) {
      if (object is! Map) continue;
      final type = object['type'];
      if (type == 'PipeWire:Interface:Core') {
        final info = object['info'];
        if (info is Map) {
          coreVersion = '${info['version'] ?? ''}';
          hostName = '${info['host-name'] ?? ''}';
        }
      }
      if (type != 'PipeWire:Interface:Metadata') continue;
      final metadata = object['metadata'];
      if (metadata is! List) continue;
      for (final entry in metadata) {
        if (entry is! Map) continue;
        final key = entry['key'];
        if (key != 'default.audio.sink' && key != 'default.audio.source') {
          continue;
        }
        final value = entry['value'];
        if (value is Map && value['name'] is String) {
          defaults['$key'] = value['name'] as String;
        }
      }
    }
    final nodes = <PipewireNode>[];
    for (final object in objects) {
      if (object is! Map) continue;
      if (object['type'] != 'PipeWire:Interface:Node') continue;
      final node = _parseNode(object, defaults);
      if (node != null) nodes.add(node);
    }
    final sinks = nodes.where((node) => node.isSink).toList();
    final sources = nodes.where((node) => node.isSource).toList();
    final playback = nodes.where((node) => node.isPlaybackStream).toList();
    final recording = nodes.where((node) => node.isRecordingStream).toList();
    final video = nodes.where((node) => node.isVideo).toList();
    PipewireNode? byName(String? name) {
      if (name == null || name.isEmpty) return null;
      for (final node in nodes) {
        if (node.name == name) return node;
      }
      return null;
    }

    final defaultSink = byName(defaults['default.audio.sink']);
    final defaultSource = byName(defaults['default.audio.source']);
    return PipewireState(
      sinks: List.unmodifiable(_withDefault(sinks, defaultSink)),
      sources: List.unmodifiable(_withDefault(sources, defaultSource)),
      playbackStreams: List.unmodifiable(playback),
      recordingStreams: List.unmodifiable(recording),
      videoStreams: List.unmodifiable(video),
      defaultSink: defaultSink,
      defaultSource: defaultSource,
      coreVersion: coreVersion,
      hostName: hostName,
    );
  }

  List<PipewireNode> _withDefault(
    List<PipewireNode> nodes,
    PipewireNode? defaultNode,
  ) {
    if (defaultNode == null) return nodes;
    return [
      for (final node in nodes)
        node.id == defaultNode.id ? node._copyWith(isDefault: true) : node,
    ];
  }

  PipewireNode? _parseNode(
    Map<dynamic, dynamic> object,
    Map<String, String> defaults,
  ) {
    final info = object['info'];
    if (info is! Map) return null;
    final props = info['props'];
    if (props is! Map) return null;
    final mediaClass = '${props['media.class'] ?? ''}';
    if (mediaClass.isEmpty) return null;
    final params = info['params'];
    var volume = 1.0;
    var mute = false;
    var channelVolumes = const <double>[];
    var channelMap = const <String>[];
    if (params is Map) {
      final propsList = params['Props'];
      if (propsList is List && propsList.isNotEmpty) {
        final first = propsList.first;
        if (first is Map) {
          volume = _asDouble(first['volume']) ?? 1.0;
          mute = first['mute'] == true;
          final volumes = first['channelVolumes'];
          if (volumes is List) {
            channelVolumes =
                volumes.map(_asDouble).whereType<double>().toList();
          }
          final map = first['channelMap'];
          if (map is List) {
            channelMap = map.map((item) => '$item').toList();
          }
        }
      }
    }
    final name = '${props['node.name'] ?? ''}';
    return PipewireNode(
      id: _asInt(object['id']) ?? 0,
      name: name,
      description: '${props['node.description'] ?? props['node.nick'] ?? ''}',
      mediaClass: mediaClass,
      state: '${info['state'] ?? ''}',
      volume: volume,
      mute: mute,
      channelVolumes: List.unmodifiable(channelVolumes),
      channelMap: List.unmodifiable(channelMap),
      appName: '${props['application.name'] ?? props['node.nick'] ?? ''}',
      appIcon: '${props['application.icon-name'] ?? ''}',
      processId: _asInt(props['application.process.id']),
      mediaRole: '${props['media.role'] ?? ''}',
      capturesSink: props['stream.capture.sink'] == true,
      isDefault: name.isNotEmpty &&
          (defaults['default.audio.sink'] == name ||
              defaults['default.audio.source'] == name),
    );
  }

  void _scheduleRefresh() {
    if (!_started) return;
    unawaited(refresh());
  }

  Future<String> _run(String executable, List<String> arguments) async {
    final result = await Process.run(executable, arguments);
    if (result.exitCode != 0) {
      throw ProcessException(
        executable,
        arguments,
        '${result.stderr}'.trim(),
        result.exitCode,
      );
    }
    return '${result.stdout}';
  }

  Future<void> stop() async {
    if (!_started) return;
    _started = false;
    _timer?.cancel();
    _timer = null;
  }

  Future<void> dispose() async {
    await stop();
    await _controller.close();
  }
}

int? _asInt(Object? value) {
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

double? _asDouble(Object? value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}
