import 'dart:async';

import 'bridge.dart';

class OutputPowerModeEvent {
  final int powerId;
  final int mode;

  const OutputPowerModeEvent({required this.powerId, required this.mode});
}

class OutputPowerInfo {
  final int powerId;
  final int outputId;
  final int? mode;

  const OutputPowerInfo({
    required this.powerId,
    required this.outputId,
    this.mode,
  });

  factory OutputPowerInfo.fromMap(Map<dynamic, dynamic> map) {
    return OutputPowerInfo(
      powerId: (map['powerId'] as num?)?.toInt() ?? 0,
      outputId: (map['outputId'] as num?)?.toInt() ?? 0,
      mode: (map['mode'] as num?)?.toInt(),
    );
  }
}

class OutputPower {
  final int powerId;
  final int outputId;
  final int? mode;

  const OutputPower({
    required this.powerId,
    required this.outputId,
    this.mode,
  });

  Future<void> setMode(int mode) =>
      ShellBridge.instance.outputPowerSetMode(powerId, mode);

  Future<void> destroy() => ShellBridge.instance.outputPowerDestroy(powerId);

  Stream<int> get onMode => ShellBridge.instance
      .onEventNamed('outputPower.mode')
      .where((event) => (event.data?['powerId'] as num?)?.toInt() == powerId)
      .map((event) => (event.data?['mode'] as num?)?.toInt() ?? 0);

  Stream<void> get onFailed => ShellBridge.instance
      .onEventNamed('outputPower.failed')
      .where((event) => (event.data?['powerId'] as num?)?.toInt() == powerId)
      .map((_) {});
}

class OutputPowerManager {
  static final OutputPowerManager instance = OutputPowerManager._();

  final List<StreamSubscription<dynamic>> _subscriptions = [];

  void _track(StreamSubscription<dynamic> subscription) {
    _subscriptions.add(subscription);
  }

  final Map<int, OutputPowerInfo> _outputs = {};
  final StreamController<OutputPowerModeEvent> _modeController =
      StreamController<OutputPowerModeEvent>.broadcast();
  final StreamController<int> _failedController =
      StreamController<int>.broadcast();

  bool _supported = false;
  int _version = 0;
  bool _initialized = false;

  OutputPowerManager._() {
    _track(
        ShellBridge.instance.onEventNamed('outputPower.mode').listen((event) {
      final powerId = (event.data?['powerId'] as num?)?.toInt() ?? 0;
      final mode = (event.data?['mode'] as num?)?.toInt() ?? 0;
      final current = _outputs[powerId];
      if (current != null) {
        _outputs[powerId] = OutputPowerInfo(
          powerId: current.powerId,
          outputId: current.outputId,
          mode: mode,
        );
      }
      _modeController.add(OutputPowerModeEvent(powerId: powerId, mode: mode));
    }));
    _track(
        ShellBridge.instance.onEventNamed('outputPower.failed').listen((event) {
      final powerId = (event.data?['powerId'] as num?)?.toInt() ?? 0;
      _outputs.remove(powerId);
      _failedController.add(powerId);
    }));
    unawaited(refresh());
  }

  bool get supported => _supported;
  int get version => _version;
  bool get isInitialized => _initialized;
  List<OutputPowerInfo> get outputs => List.unmodifiable(_outputs.values);

  Stream<OutputPowerModeEvent> get onMode => _modeController.stream;
  Stream<int> get onFailed => _failedController.stream;

  Future<void> refresh() async {
    final info = await ShellBridge.instance.outputPowerGetInfo();
    _supported = info['supported'] as bool? ?? false;
    _version = (info['version'] as num?)?.toInt() ?? 0;
    final raw = info['outputs'] as List? ?? const [];
    _outputs
      ..clear()
      ..addEntries(raw
          .whereType<Map>()
          .map(OutputPowerInfo.fromMap)
          .map((output) => MapEntry(output.powerId, output)));
    _initialized = true;
  }

  Future<OutputPower?> getOutputPower(int outputId) async {
    if (!_initialized) {
      await refresh();
    }
    if (!_supported) return null;
    final powerId =
        await ShellBridge.instance.outputPowerGetOutputPower(outputId);
    if (powerId == 0) return null;
    final power = OutputPower(
      powerId: powerId,
      outputId: outputId,
      mode: _outputs[powerId]?.mode,
    );
    _outputs[powerId] = OutputPowerInfo(
      powerId: powerId,
      outputId: outputId,
      mode: power.mode,
    );
    return power;
  }

  Future<void> destroyManager() async {
    await ShellBridge.instance.outputPowerDestroyManager();
    _outputs.clear();
    _supported = false;
  }

  Future<void> dispose() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    await _modeController.close();
    await _failedController.close();
  }
}
