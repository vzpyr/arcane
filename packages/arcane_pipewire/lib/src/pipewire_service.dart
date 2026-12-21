import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'libc_bindings.dart';
import 'pipewire_bindings.dart';
import 'pipewire_exceptions.dart';
import 'pipewire_graph_models.dart';
import 'pipewire_models.dart';
import 'pipewire_worker.dart';

part 'pipewire_capture.dart';

class PipewireService {
  PipewireService();

  final StreamController<PipewireState> _controller =
      StreamController<PipewireState>.broadcast();
  final Map<int, Completer<void>> _pending = {};

  PipewireState _state = const PipewireState.empty();
  Isolate? _isolate;
  ReceivePort? _receive;
  int? _readFd;
  int? _writeFd;
  Completer<void>? _ready;
  Completer<void>? _stopped;
  bool _started = false;
  bool _available = false;
  bool _exited = false;
  int _nextCommandId = 0;
  int _nextCaptureId = 0;
  final Map<int, PipewireCaptureStream> _captures = {};

  String? _lastError;
  String? _libraryVersion;

  static bool get isSupported => PipewireBindings.isAvailable;

  PipewireState get state => _state;

  List<PipewireNode> get sinks => _state.sinks;

  List<PipewireNode> get sources => _state.sources;

  List<PipewireNode> get playbackStreams => _state.playbackStreams;

  List<PipewireNode> get recordingStreams => _state.recordingStreams;

  List<PipewireNode> get videoStreams => _state.videoStreams;

  List<PipewireDevice> get devices => _state.devices;

  List<PipewirePort> get ports => _state.ports;

  List<PipewireLink> get links => _state.links;

  PipewireNode? get defaultSink => _state.defaultSink;

  PipewireNode? get defaultSource => _state.defaultSource;

  bool get isAvailable => _available;

  String? get lastError => _lastError;

  String? get libraryVersion => _libraryVersion;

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
    _exited = false;
    _stopped = null;
    if (!PipewireBindings.isAvailable) {
      _started = false;
      _setUnavailable('libpipewire-0.3 is not installed');
      return;
    }
    final fds = _createSocketPair();
    if (fds == null) {
      _started = false;
      _setUnavailable('Could not create PipeWire command socket');
      return;
    }
    _readFd = fds[0];
    _writeFd = fds[1];
    _receive = ReceivePort();
    _receive!.listen(_onMessage);
    final ready = Completer<void>();
    _ready = ready;
    try {
      _isolate = await Isolate.spawn(
        pipewireWorkerMain,
        [_receive!.sendPort, _readFd!],
      );
      _isolate!.addErrorListener(_receive!.sendPort);
      _isolate!.addOnExitListener(_receive!.sendPort);
    } catch (error) {
      final readFd = _readFd;
      if (readFd != null) LibcBindings.close(readFd);
      _readFd = null;
      final writeFd = _writeFd;
      if (writeFd != null) LibcBindings.close(writeFd);
      _writeFd = null;
      _receive?.close();
      _receive = null;
      _started = false;
      _setUnavailable('$error');
      return;
    }
    await ready.future.timeout(
      const Duration(seconds: 5),
      onTimeout: () {
        _setUnavailable('PipeWire worker did not start');
      },
    );
  }

  Future<void> refresh() async {
    if (!_controller.isClosed) _controller.add(_state);
  }

  Future<void> setVolume(PipewireNode node, double level) =>
      setVolumeById(node.id, level);

  Future<void> setVolumeById(int id, double level) {
    final clamped = level.clamp(0.0, 1.0).toDouble();
    return _command('setVolume', {'nodeId': id, 'value': clamped});
  }

  Future<void> setMute(PipewireNode node, bool muted) =>
      setMuteById(node.id, muted);

  Future<void> setMuteById(int id, bool muted) =>
      _command('setMute', {'nodeId': id, 'mute': muted});

  Future<void> toggleMute(PipewireNode node) =>
      setMuteById(node.id, !node.mute);

  Future<void> setDefault(PipewireNode node) =>
      _command('setDefault', {'nodeId': node.id});

  Future<void> setDefaultSink(PipewireNode node) => setDefault(node);

  Future<void> setDefaultSource(PipewireNode node) => setDefault(node);

  Future<void> setDeviceProfile(int deviceId, int profileIndex) =>
      _command('setDeviceProfile', {
        'deviceId': deviceId,
        'profileIndex': profileIndex,
      });

  Future<void> setDeviceRoute(
    int deviceId,
    int routeIndex,
    int deviceRouteId,
  ) =>
      _command('setDeviceRoute', {
        'deviceId': deviceId,
        'routeIndex': routeIndex,
        'deviceRouteId': deviceRouteId,
      });

  Future<void> createLink(int outputPortId, int inputPortId) =>
      _command('createLink', {
        'outputPortId': outputPortId,
        'inputPortId': inputPortId,
      });

  Future<void> destroyLink(int linkId) =>
      _command('destroyLink', {'linkId': linkId});

  Future<void> setMetadataProperty(
    int subjectId,
    String key,
    String? type,
    String? value,
  ) =>
      _command('setMetadataProperty', {
        'subjectId': subjectId,
        'key': key,
        'type': type,
        'value': value,
      });

  PipewireCaptureStream createCaptureStream({
    int? targetNodeId,
    bool sinkMonitor = false,
    int sampleRate = 48000,
    int channels = 2,
  }) {
    if (sampleRate <= 0) {
      throw ArgumentError.value(sampleRate, 'sampleRate', 'Must be positive');
    }
    if (channels <= 0 || channels > 64) {
      throw ArgumentError.value(
          channels, 'channels', 'Must be between 1 and 64');
    }
    final capture = PipewireCaptureStream._(
      this,
      ++_nextCaptureId,
      targetNodeId: targetNodeId,
      sinkMonitor: sinkMonitor,
      sampleRate: sampleRate,
      channels: channels,
    );
    _captures[capture.id] = capture;
    return capture;
  }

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

  Future<void> stop() async {
    if (!_started) return;
    _started = false;
    final stopped = Completer<void>();
    _stopped = stopped;
    try {
      final writeFd = _writeFd;
      _writeFd = null;
      if (writeFd != null) {
        try {
          _writeCommandToFd(writeFd, const {'cmd': 'stop'});
        } catch (_) {}
        LibcBindings.close(writeFd);
      }
      if (!_exited) {
        await stopped.future.timeout(const Duration(seconds: 2));
      }
    } catch (_) {
      _isolate?.kill(priority: Isolate.immediate);
      _exited = true;
    }
    _isolate = null;
    _receive?.close();
    _receive = null;
    _readFd = null;
    _available = false;
    _state = const PipewireState.empty();
    for (final capture in _captures.values.toList(growable: false)) {
      capture._handleStopped();
    }
    _failPending(
      const PipewireUnavailableException('PipeWire service stopped'),
    );
    _completeReady();
  }

  Future<void> dispose() async {
    await stop();
    for (final capture in _captures.values.toList(growable: false)) {
      await capture._closeFromService();
    }
    _captures.clear();
    await _controller.close();
  }

  Future<void> _command(
    String name, [
    Map<String, Object?> arguments = const {},
  ]) async {
    if (!_available) {
      throw const PipewireUnavailableException('PipeWire is not available');
    }
    final commandId = ++_nextCommandId;
    final completer = Completer<void>();
    _pending[commandId] = completer;
    try {
      _writeCommand({'cmd': name, 'commandId': commandId, ...arguments});
    } catch (error) {
      _pending.remove(commandId);
      rethrow;
    }
    await completer.future.timeout(
      const Duration(seconds: 5),
      onTimeout: () {
        _pending.remove(commandId);
        throw const PipewireCommandException('PipeWire command timed out');
      },
    );
  }

  Future<void> _startCapture(PipewireCaptureStream capture) => _command(
        'startCapture',
        {
          'streamId': capture.id,
          'targetNodeId': capture.targetNodeId,
          'sinkMonitor': capture.sinkMonitor,
          'sampleRate': capture.sampleRate,
          'channels': capture.channels,
        },
      );

  Future<void> _stopCapture(PipewireCaptureStream capture) async {
    if (!_available) return;
    try {
      await _command('stopCapture', {'streamId': capture.id});
    } catch (_) {}
  }

  void _writeCommand(Map<String, Object?> command) {
    final fd = _writeFd;
    if (fd == null) {
      throw const PipewireUnavailableException(
        'PipeWire worker is not running',
      );
    }
    _writeCommandToFd(fd, command);
  }

  void _writeCommandToFd(int fd, Map<String, Object?> command) {
    final bytes = utf8.encode('${jsonEncode(command)}\n');
    final buffer = malloc<Uint8>(bytes.length);
    try {
      buffer.asTypedList(bytes.length).setAll(0, bytes);
      var offset = 0;
      while (offset < bytes.length) {
        final written = LibcBindings.send(
          fd,
          buffer + offset,
          bytes.length - offset,
          msgNoSignal,
        );
        if (written <= 0) {
          throw const PipewireCommandException(
            'Could not send command to PipeWire worker',
          );
        }
        offset += written;
      }
    } finally {
      malloc.free(buffer);
    }
  }

  List<int>? _createSocketPair() {
    final fds = calloc<Int32>(2);
    try {
      if (LibcBindings.socketPair(fds) != 0) return null;
      return [fds[0], fds[1]];
    } finally {
      calloc.free(fds);
    }
  }

  void _onMessage(Object? message) {
    if (message == null) {
      _exited = true;
      _completeStopped();
      if (_started) _setUnavailable('PipeWire worker exited');
      return;
    }
    if (message is List) {
      _lastError =
          message.isEmpty ? 'PipeWire worker error' : '${message.first}';
      return;
    }
    if (message is! Map) return;
    switch (message['type']) {
      case 'ready':
        _available = true;
        _lastError = null;
        _libraryVersion = message['version'] as String?;
        _completeReady();
        break;
      case 'unavailable':
        _setUnavailable(
          '${message['message'] ?? 'PipeWire is not available'}',
        );
        break;
      case 'state':
        final state = message['state'];
        if (state is PipewireState) {
          _state = state;
          if (!_controller.isClosed) _controller.add(state);
        }
        break;
      case 'error':
        _lastError = '${message['message']}';
        break;
      case 'captureReady':
        final streamId = message['streamId'];
        final nodeId = message['nodeId'];
        if (streamId is int) {
          _captures[streamId]?._handleReady(nodeId is int ? nodeId : null);
        }
        break;
      case 'captureState':
        final streamId = message['streamId'];
        if (streamId is int) {
          _captures[streamId]?._handleState(
            '${message['state']}',
            message['error'] as String?,
          );
        }
        break;
      case 'captureFrame':
        final streamId = message['streamId'];
        final samples = message['samples'];
        final peak = message['peak'];
        if (streamId is int && samples is Float32List && peak is num) {
          _captures[streamId]?._handleFrame(
            PipewireAudioFrame(samples: samples, peak: peak.toDouble()),
          );
        }
        break;
      case 'commandDone':
        _pending.remove(message['id'])?.complete();
        break;
      case 'commandError':
        _pending.remove(message['id'])?.completeError(
              PipewireCommandException('${message['message']}'),
            );
        break;
      case 'stopped':
        _exited = true;
        _completeStopped();
        break;
    }
  }

  void _setUnavailable(String message) {
    _available = false;
    _lastError = message;
    _state = const PipewireState.empty();
    if (!_controller.isClosed) _controller.add(_state);
    _completeReady();
    _failPending(PipewireUnavailableException(message));
  }

  void _failPending(Object error) {
    for (final completer in _pending.values) {
      if (!completer.isCompleted) completer.completeError(error);
    }
    _pending.clear();
  }

  void _completeReady() {
    final ready = _ready;
    if (ready != null && !ready.isCompleted) ready.complete();
  }

  void _completeStopped() {
    final stopped = _stopped;
    if (stopped != null && !stopped.isCompleted) stopped.complete();
  }
}
