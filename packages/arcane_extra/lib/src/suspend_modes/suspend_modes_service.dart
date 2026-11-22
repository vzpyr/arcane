import 'dart:async';
import 'dart:io';

class SuspendMode {
  final String name;
  final bool active;

  const SuspendMode({required this.name, required this.active});

  @override
  String toString() => active ? '[$name]' : name;
}

class SuspendModesService {
  SuspendModesService({String path = '/sys/power/mem_sleep'}) : path = path;

  final String path;
  final StreamController<SuspendModesService> _changedController =
      StreamController<SuspendModesService>.broadcast();

  List<SuspendMode> _modes = const [];
  String? _activeMode;
  String _raw = '';
  bool _started = false;

  List<SuspendMode> get modes => _modes;

  List<String> get availableModes =>
      _modes.map((mode) => mode.name).toList(growable: false);

  String? get activeMode => _activeMode;

  String get raw => _raw;

  bool get isAvailable => File(path).existsSync();

  Stream<SuspendModesService> get onChanged => _changedController.stream;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    await refresh();
  }

  Future<void> refresh() async {
    try {
      _raw = await File(path).readAsString();
      final activeMatch = RegExp(r'\[([^\]]+)\]').firstMatch(_raw);
      _activeMode = activeMatch?.group(1);
      _modes = _raw
          .split(RegExp(r'\s+'))
          .where((token) => token.isNotEmpty)
          .map(
            (token) => SuspendMode(
              name: token.replaceAll('[', '').replaceAll(']', ''),
              active: token.startsWith('['),
            ),
          )
          .toList(growable: false);
    } on FileSystemException {
      _raw = '';
      _activeMode = null;
      _modes = const [];
    }
    if (!_changedController.isClosed) _changedController.add(this);
  }

  Future<void> setMode(String mode) async {
    if (!availableModes.contains(mode)) {
      throw SuspendModeException('Unsupported suspend mode "$mode"');
    }
    try {
      await File(path).writeAsString('$mode\n');
    } on FileSystemException catch (error) {
      throw SuspendModeException(
        'Failed to write suspend mode "$mode": ${error.message}',
      );
    }
    await refresh();
  }

  Future<void> stop() async {
    _started = false;
  }

  Future<void> dispose() async {
    await stop();
    await _changedController.close();
  }
}

class SuspendModeException implements Exception {
  final String message;

  const SuspendModeException(this.message);

  @override
  String toString() => 'SuspendModeException: $message';
}
