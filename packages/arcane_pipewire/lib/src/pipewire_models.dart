import 'pipewire_graph_models.dart';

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
    this.properties = const {},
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
  final Map<String, String> properties;

  String get objectPath => '$id';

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
}

class PipewireState {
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
    this.devices = const [],
    this.ports = const [],
    this.links = const [],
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
        hostName = '',
        devices = const [],
        ports = const [],
        links = const [];

  final List<PipewireNode> sinks;
  final List<PipewireNode> sources;
  final List<PipewireNode> playbackStreams;
  final List<PipewireNode> recordingStreams;
  final List<PipewireNode> videoStreams;
  final PipewireNode? defaultSink;
  final PipewireNode? defaultSource;
  final String coreVersion;
  final String hostName;
  final List<PipewireDevice> devices;
  final List<PipewirePort> ports;
  final List<PipewireLink> links;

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
