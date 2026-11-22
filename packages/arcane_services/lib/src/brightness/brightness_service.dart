import 'dart:async';
import 'dart:io';

class BacklightDevice {
  final BrightnessService _service;
  final String name;
  final String path;
  final String? type;
  final int brightness;
  final int maxBrightness;
  final int actualBrightness;
  final bool isKeyboard;

  const BacklightDevice.internal({
    required BrightnessService service,
    required this.name,
    required this.path,
    required this.type,
    required this.brightness,
    required this.maxBrightness,
    required this.actualBrightness,
    required this.isKeyboard,
  }) : _service = service;

  double get percent => maxBrightness == 0 ? 0 : brightness / maxBrightness;

  double get actualPercent =>
      maxBrightness == 0 ? 0 : actualBrightness / maxBrightness;

  Future<void> setBrightness(int value) =>
      _service.setDeviceBrightness(this, value);

  Future<void> setPercent(double value) =>
      _service.setDevicePercent(this, value);

  Future<void> refresh() => _service.refresh();
}

class BrightnessState {
  final List<BacklightDevice> backlights;
  final List<BacklightDevice> keyboardBacklights;

  const BrightnessState({
    required this.backlights,
    required this.keyboardBacklights,
  });

  const BrightnessState.empty()
      : backlights = const [],
        keyboardBacklights = const [];

  BacklightDevice? get primary => backlights.isEmpty ? null : backlights.first;
}

class BrightnessService {
  BrightnessService({
    String backlightRoot = '/sys/class/backlight',
    String ledRoot = '/sys/class/leds',
    Duration pollInterval = const Duration(seconds: 2),
    bool autoPoll = true,
  })  : _backlightRoot = backlightRoot,
        _ledRoot = ledRoot,
        _pollInterval = pollInterval,
        _autoPoll = autoPoll;

  final String _backlightRoot;
  final String _ledRoot;
  final Duration _pollInterval;
  final bool _autoPoll;
  final StreamController<BrightnessState> _controller =
      StreamController<BrightnessState>.broadcast();

  BrightnessState _state = const BrightnessState.empty();
  Timer? _pollTimer;
  bool _started = false;
  bool _refreshing = false;
  bool _pendingRefresh = false;

  BrightnessState get state => _state;

  List<BacklightDevice> get backlights => _state.backlights;

  List<BacklightDevice> get keyboardBacklights => _state.keyboardBacklights;

  BacklightDevice? get primary => _state.primary;

  bool get isAvailable => backlights.isNotEmpty;

  Stream<BrightnessState> get onChanged => _controller.stream;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    await refresh();
    if (_autoPoll) {
      _pollTimer = Timer.periodic(_pollInterval, (_) => _scheduleRefresh());
    }
  }

  Future<void> refresh() async {
    final backlights = <BacklightDevice>[];
    final keyboardBacklights = <BacklightDevice>[];
    await for (final entity in _listDirectory(_backlightRoot)) {
      final device =
          await _readDevice(entity.path, _basename(entity.path), false);
      if (device != null) backlights.add(device);
    }
    await for (final entity in _listDirectory(_ledRoot)) {
      final name = _basename(entity.path);
      if (!name.contains('kbd_backlight') &&
          !name.contains('::kbd_backlight')) {
        continue;
      }
      final device = await _readDevice(entity.path, name, true);
      if (device != null) keyboardBacklights.add(device);
    }
    backlights.sort((a, b) => a.name.compareTo(b.name));
    keyboardBacklights.sort((a, b) => a.name.compareTo(b.name));
    _state = BrightnessState(
      backlights: List.unmodifiable(backlights),
      keyboardBacklights: List.unmodifiable(keyboardBacklights),
    );
    if (!_controller.isClosed) _controller.add(_state);
  }

  Stream<FileSystemEntity> _listDirectory(String path) async* {
    final directory = Directory(path);
    if (!await directory.exists()) return;
    try {
      await for (final entity in directory.list(followLinks: true)) {
        if (entity is Directory) yield entity;
      }
    } catch (_) {
      return;
    }
  }

  Future<BacklightDevice?> _readDevice(
    String path,
    String name,
    bool isKeyboard,
  ) async {
    final maxBrightness = await _readInt('$path/max_brightness');
    final brightness = await _readInt('$path/brightness');
    if (maxBrightness == null || brightness == null) return null;
    final actualBrightness =
        await _readInt('$path/actual_brightness') ?? brightness;
    final type = await _readString('$path/type');
    return BacklightDevice.internal(
      service: this,
      name: name,
      path: path,
      type: type,
      brightness: brightness,
      maxBrightness: maxBrightness,
      actualBrightness: actualBrightness,
      isKeyboard: isKeyboard,
    );
  }

  String _basename(String path) => path.split('/').last;

  Future<int?> _readInt(String path) async {
    final text = await _readString(path);
    return text == null ? null : int.tryParse(text.trim());
  }

  Future<String?> _readString(String path) async {
    try {
      return await File(path).readAsString();
    } catch (_) {
      return null;
    }
  }

  Future<void> setDeviceBrightness(
    BacklightDevice device,
    int value,
  ) async {
    final clamped = value.clamp(0, device.maxBrightness);
    await File('${device.path}/brightness').writeAsString('$clamped');
    _scheduleRefresh();
  }

  Future<void> setDevicePercent(
    BacklightDevice device,
    double value,
  ) {
    final clamped = value.clamp(0.0, 1.0);
    return setDeviceBrightness(
      device,
      (clamped * device.maxBrightness).round(),
    );
  }

  Future<void> setPrimaryPercent(double value) async {
    final device = primary;
    if (device == null) return;
    await setDevicePercent(device, value);
  }

  void _scheduleRefresh() {
    if (_refreshing) {
      _pendingRefresh = true;
      return;
    }
    unawaited(_runRefresh());
  }

  Future<void> _runRefresh() async {
    _refreshing = true;
    do {
      _pendingRefresh = false;
      try {
        await refresh();
      } catch (_) {
        _pendingRefresh = false;
      }
    } while (_pendingRefresh);
    _refreshing = false;
  }

  Future<void> stop() async {
    if (!_started) return;
    _started = false;
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  Future<void> dispose() => stop();
}
