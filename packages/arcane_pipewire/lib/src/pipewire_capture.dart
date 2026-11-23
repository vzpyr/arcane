part of 'pipewire_service.dart';

class PipewireAudioFrame {
  const PipewireAudioFrame({required this.samples, required this.peak});

  final Float32List samples;
  final double peak;
}

class PipewireCaptureStream {
  PipewireCaptureStream._(
    this._service,
    this.id, {
    this.targetNodeId,
    this.sinkMonitor = false,
    this.sampleRate = 48000,
    this.channels = 2,
  });

  final PipewireService _service;
  final int id;
  final int? targetNodeId;
  final bool sinkMonitor;
  final int sampleRate;
  final int channels;

  final StreamController<PipewireAudioFrame> _frameController =
      StreamController<PipewireAudioFrame>.broadcast();
  final StreamController<String> _stateController =
      StreamController<String>.broadcast();

  int? _nodeId;
  String? _lastError;
  bool _started = false;
  bool _closed = false;

  Stream<PipewireAudioFrame> get frames => _frameController.stream;

  Stream<String> get onStateChanged => _stateController.stream;

  bool get isStarted => _started;

  int? get nodeId => _nodeId;

  String? get lastError => _lastError;

  Future<void> start() async {
    if (_closed) {
      throw StateError('PipewireCaptureStream is closed');
    }
    if (_started) return;
    _lastError = null;
    _started = true;
    try {
      await _service._startCapture(this);
    } catch (error) {
      _started = false;
      await _service._stopCapture(this);
      rethrow;
    }
  }

  Future<void> stop() async {
    if (!_started) return;
    _started = false;
    await _service._stopCapture(this);
  }

  Future<void> close() async {
    if (_closed) return;
    await stop();
    _closed = true;
    _service._captures.remove(id);
    await _frameController.close();
    await _stateController.close();
  }

  Future<void> dispose() => close();

  void _handleFrame(PipewireAudioFrame frame) {
    if (_closed || !_started) return;
    if (!_frameController.isClosed) _frameController.add(frame);
  }

  void _handleState(String state, String? error) {
    _lastError = error;
    if (!_stateController.isClosed) _stateController.add(state);
  }

  void _handleReady(int? nodeId) {
    _nodeId = nodeId;
  }

  void _handleStopped() {
    _started = false;
  }

  Future<void> _closeFromService() async {
    if (_closed) return;
    _closed = true;
    _started = false;
    await _frameController.close();
    await _stateController.close();
  }
}
