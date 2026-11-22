import 'dart:async';

import 'bridge.dart';

class OutputHead {
  final int headId;
  final String? name;
  final String? description;
  final int? physicalWidth;
  final int? physicalHeight;
  final bool? enabled;
  final int? currentModeId;
  final int? x;
  final int? y;
  final int? transform;
  final double? scale;
  final String? make;
  final String? model;
  final String? serialNumber;
  final int? adaptiveSync;
  final List<int> modeIds;

  const OutputHead({
    required this.headId,
    this.name,
    this.description,
    this.physicalWidth,
    this.physicalHeight,
    this.enabled,
    this.currentModeId,
    this.x,
    this.y,
    this.transform,
    this.scale,
    this.make,
    this.model,
    this.serialNumber,
    this.adaptiveSync,
    this.modeIds = const [],
  });

  factory OutputHead.fromMap(Map<dynamic, dynamic> map) {
    final position = map['position'];
    final positionMap = position is Map ? position : null;
    final rawModes = map['modeIds'] as List? ?? const [];
    return OutputHead(
      headId: (map['headId'] as num?)?.toInt() ?? 0,
      name: map['name'] as String?,
      description: map['description'] as String?,
      physicalWidth: (map['physicalWidth'] as num?)?.toInt(),
      physicalHeight: (map['physicalHeight'] as num?)?.toInt(),
      enabled: map['enabled'] as bool?,
      currentModeId: (map['currentModeId'] as num?)?.toInt(),
      x: (positionMap?['x'] as num?)?.toInt(),
      y: (positionMap?['y'] as num?)?.toInt(),
      transform: (map['transform'] as num?)?.toInt(),
      scale: (map['scale'] as num?)?.toDouble(),
      make: map['make'] as String?,
      model: map['model'] as String?,
      serialNumber: map['serialNumber'] as String?,
      adaptiveSync: (map['adaptiveSync'] as num?)?.toInt(),
      modeIds: rawModes.whereType<num>().map((value) => value.toInt()).toList(),
    );
  }

  Future<void> destroy() =>
      ShellBridge.instance.outputManagementDestroyHead(headId);
}

class OutputMode {
  final int modeId;
  final int headId;
  final int? width;
  final int? height;
  final int? refresh;
  final bool preferred;

  const OutputMode({
    required this.modeId,
    required this.headId,
    this.width,
    this.height,
    this.refresh,
    this.preferred = false,
  });

  factory OutputMode.fromMap(Map<dynamic, dynamic> map) {
    return OutputMode(
      modeId: (map['modeId'] as num?)?.toInt() ?? 0,
      headId: (map['headId'] as num?)?.toInt() ?? 0,
      width: (map['width'] as num?)?.toInt(),
      height: (map['height'] as num?)?.toInt(),
      refresh: (map['refresh'] as num?)?.toInt(),
      preferred: map['preferred'] as bool? ?? false,
    );
  }

  Future<void> destroy() =>
      ShellBridge.instance.outputManagementDestroyMode(modeId);
}

class OutputConfigurationHead {
  final int configurationHeadId;

  const OutputConfigurationHead(this.configurationHeadId);

  Future<void> setMode(int modeId) =>
      ShellBridge.instance.outputManagementConfigurationHeadSetMode(
        configurationHeadId,
        modeId,
      );

  Future<void> setCustomMode({
    required int width,
    required int height,
    int refresh = 0,
  }) =>
      ShellBridge.instance.outputManagementConfigurationHeadSetCustomMode(
        configurationHeadId,
        width: width,
        height: height,
        refresh: refresh,
      );

  Future<void> setPosition(int x, int y) =>
      ShellBridge.instance.outputManagementConfigurationHeadSetPosition(
        configurationHeadId,
        x,
        y,
      );

  Future<void> setTransform(int transform) =>
      ShellBridge.instance.outputManagementConfigurationHeadSetTransform(
        configurationHeadId,
        transform,
      );

  Future<void> setScale(double scale) =>
      ShellBridge.instance.outputManagementConfigurationHeadSetScale(
        configurationHeadId,
        scale,
      );

  Future<void> setAdaptiveSync(int state) =>
      ShellBridge.instance.outputManagementConfigurationHeadSetAdaptiveSync(
        configurationHeadId,
        state,
      );
}

class OutputConfiguration {
  final int configurationId;
  final int serial;

  const OutputConfiguration({
    required this.configurationId,
    required this.serial,
  });

  Future<OutputConfigurationHead?> enableHead(int headId) async {
    final id = await ShellBridge.instance.outputManagementEnableHead(
      configurationId,
      headId,
    );
    if (id == 0) return null;
    return OutputConfigurationHead(id);
  }

  Future<void> disableHead(int headId) =>
      ShellBridge.instance.outputManagementDisableHead(
        configurationId,
        headId,
      );

  Future<void> apply() =>
      ShellBridge.instance.outputManagementConfigurationApply(
        configurationId,
      );

  Future<void> test() => ShellBridge.instance.outputManagementConfigurationTest(
        configurationId,
      );

  Future<void> destroy() =>
      ShellBridge.instance.outputManagementConfigurationDestroy(
        configurationId,
      );

  Stream<void> get onSucceeded => ShellBridge.instance
      .onEventNamed('outputManagementConfiguration.succeeded')
      .where((event) =>
          (event.data?['configurationId'] as num?)?.toInt() == configurationId)
      .map((_) {});

  Stream<void> get onFailed => ShellBridge.instance
      .onEventNamed('outputManagementConfiguration.failed')
      .where((event) =>
          (event.data?['configurationId'] as num?)?.toInt() == configurationId)
      .map((_) {});

  Stream<void> get onCancelled => ShellBridge.instance
      .onEventNamed('outputManagementConfiguration.cancelled')
      .where((event) =>
          (event.data?['configurationId'] as num?)?.toInt() == configurationId)
      .map((_) {});
}

class OutputManagementDone {
  final int serial;
  final List<OutputHead> heads;

  const OutputManagementDone({required this.serial, required this.heads});
}

class OutputManager {
  static final OutputManager instance = OutputManager._();

  final List<StreamSubscription<dynamic>> _subscriptions = [];

  void _track(StreamSubscription<dynamic> subscription) {
    _subscriptions.add(subscription);
  }

  final Map<int, OutputHead> _heads = {};
  final Map<int, OutputMode> _modes = {};
  final StreamController<int> _headAddedController =
      StreamController<int>.broadcast();
  final StreamController<int> _headFinishedController =
      StreamController<int>.broadcast();
  final StreamController<int> _modeFinishedController =
      StreamController<int>.broadcast();
  final StreamController<OutputManagementDone> _doneController =
      StreamController<OutputManagementDone>.broadcast();
  final StreamController<List<OutputHead>> _headsChangedController =
      StreamController<List<OutputHead>>.broadcast();
  final Map<String, StreamController<Map<String, dynamic>>>
      _headEventControllers = {
    for (final name in _headEventNames)
      name: StreamController<Map<String, dynamic>>.broadcast(),
  };
  final Map<String, StreamController<Map<String, dynamic>>>
      _modeEventControllers = {
    for (final name in _modeEventNames)
      name: StreamController<Map<String, dynamic>>.broadcast(),
  };
  final StreamController<Map<String, dynamic>>
      _configurationSucceededController =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<Map<String, dynamic>> _configurationFailedController =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<Map<String, dynamic>>
      _configurationCancelledController =
      StreamController<Map<String, dynamic>>.broadcast();

  static const List<String> _headEventNames = [
    'name',
    'description',
    'physicalSize',
    'mode',
    'enabled',
    'currentMode',
    'position',
    'transform',
    'scale',
    'make',
    'model',
    'serialNumber',
    'adaptiveSync',
  ];
  static const List<String> _modeEventNames = [
    'size',
    'refresh',
    'preferred',
  ];
  final StreamController<void> _finishedController =
      StreamController<void>.broadcast();

  bool _supported = false;
  int _version = 0;
  int? _serial;
  bool _finished = false;
  bool _initialized = false;

  OutputManager._() {
    _track(ShellBridge.instance
        .onEventNamed('outputManagement.head')
        .listen((event) {
      final headId = (event.data?['headId'] as num?)?.toInt() ?? 0;
      _heads.putIfAbsent(headId, () => OutputHead(headId: headId));
      _headAddedController.add(headId);
      _headsChangedController.add(heads);
    }));

    _track(ShellBridge.instance
        .onEventNamed('outputManagement.done')
        .listen((event) {
      final data = event.data ?? const <String, dynamic>{};
      final serial = (data['serial'] as num?)?.toInt() ?? 0;
      final raw = data['heads'] as List? ?? const [];
      _serial = serial;
      _heads
        ..clear()
        ..addEntries(raw
            .whereType<Map>()
            .map(OutputHead.fromMap)
            .map((head) => MapEntry(head.headId, head)));
      final done = OutputManagementDone(serial: serial, heads: heads);
      _doneController.add(done);
      _headsChangedController.add(heads);
    }));

    _track(ShellBridge.instance
        .onEventNamed('outputManagementHead.finished')
        .listen((event) {
      final headId = (event.data?['headId'] as num?)?.toInt() ?? 0;
      _heads.remove(headId);
      _headFinishedController.add(headId);
      _headsChangedController.add(heads);
    }));

    _track(ShellBridge.instance
        .onEventNamed('outputManagementMode.finished')
        .listen((event) {
      final modeId = (event.data?['modeId'] as num?)?.toInt() ?? 0;
      _modes.remove(modeId);
      _modeFinishedController.add(modeId);
    }));

    _track(ShellBridge.instance
        .onEventNamed('outputManagement.finished')
        .listen((_) {
      _finished = true;
      _heads.clear();
      _modes.clear();
      _headsChangedController.add(heads);
      _finishedController.add(null);
    }));

    _track(ShellBridge.instance
        .onEventNamed('outputManagementConfiguration.succeeded')
        .listen((event) {
      _configurationSucceededController
          .add(Map<String, dynamic>.from(event.data ?? const {}));
    }));
    _track(ShellBridge.instance
        .onEventNamed('outputManagementConfiguration.failed')
        .listen((event) {
      _configurationFailedController
          .add(Map<String, dynamic>.from(event.data ?? const {}));
    }));
    _track(ShellBridge.instance
        .onEventNamed('outputManagementConfiguration.cancelled')
        .listen((event) {
      _configurationCancelledController
          .add(Map<String, dynamic>.from(event.data ?? const {}));
    }));

    _listenHeadFields();
    _listenModeFields();
    unawaited(refresh());
  }

  void _listenHeadFields() {
    const names = _headEventNames;
    for (final name in names) {
      _track(ShellBridge.instance
          .onEventNamed('outputManagementHead.$name')
          .listen((event) {
        final data = event.data ?? const <String, dynamic>{};
        final headId = (data['headId'] as num?)?.toInt() ?? 0;
        final current = _heads[headId];
        if (current == null) return;
        _heads[headId] = _applyHeadField(current, name, data);
        _headsChangedController.add(heads);
        _headEventControllers[name]?.add(Map<String, dynamic>.from(data));
      }));
    }
  }

  OutputHead _applyHeadField(
    OutputHead head,
    String name,
    Map<String, dynamic> data,
  ) {
    switch (name) {
      case 'name':
        return _copyHead(head, name: data['name'] as String?);
      case 'description':
        return _copyHead(head, description: data['description'] as String?);
      case 'physicalSize':
        return _copyHead(
          head,
          physicalWidth: (data['width'] as num?)?.toInt(),
          physicalHeight: (data['height'] as num?)?.toInt(),
        );
      case 'mode':
        final modeId = (data['modeId'] as num?)?.toInt();
        final mode = OutputMode(
          modeId: modeId ?? 0,
          headId: head.headId,
        );
        if (modeId != null) {
          _modes.putIfAbsent(modeId, () => mode);
        }
        final modes = modeId == null || head.modeIds.contains(modeId)
            ? head.modeIds
            : [...head.modeIds, modeId];
        return _copyHead(head, modeIds: modes);
      case 'enabled':
        return _copyHead(head, enabled: data['enabled'] as bool?);
      case 'currentMode':
        return _copyHead(
          head,
          currentModeId: (data['modeId'] as num?)?.toInt(),
        );
      case 'position':
        return _copyHead(
          head,
          x: (data['x'] as num?)?.toInt(),
          y: (data['y'] as num?)?.toInt(),
        );
      case 'transform':
        return _copyHead(head, transform: (data['transform'] as num?)?.toInt());
      case 'scale':
        return _copyHead(head, scale: (data['scale'] as num?)?.toDouble());
      case 'make':
        return _copyHead(head, make: data['make'] as String?);
      case 'model':
        return _copyHead(head, model: data['model'] as String?);
      case 'serialNumber':
        return _copyHead(head, serialNumber: data['serialNumber'] as String?);
      case 'adaptiveSync':
        return _copyHead(
          head,
          adaptiveSync: (data['state'] as num?)?.toInt(),
        );
      default:
        return head;
    }
  }

  OutputHead _copyHead(
    OutputHead head, {
    String? name,
    String? description,
    int? physicalWidth,
    int? physicalHeight,
    bool? enabled,
    int? currentModeId,
    int? x,
    int? y,
    int? transform,
    double? scale,
    String? make,
    String? model,
    String? serialNumber,
    int? adaptiveSync,
    List<int>? modeIds,
  }) {
    return OutputHead(
      headId: head.headId,
      name: name ?? head.name,
      description: description ?? head.description,
      physicalWidth: physicalWidth ?? head.physicalWidth,
      physicalHeight: physicalHeight ?? head.physicalHeight,
      enabled: enabled ?? head.enabled,
      currentModeId: currentModeId ?? head.currentModeId,
      x: x ?? head.x,
      y: y ?? head.y,
      transform: transform ?? head.transform,
      scale: scale ?? head.scale,
      make: make ?? head.make,
      model: model ?? head.model,
      serialNumber: serialNumber ?? head.serialNumber,
      adaptiveSync: adaptiveSync ?? head.adaptiveSync,
      modeIds: modeIds ?? head.modeIds,
    );
  }

  void _listenModeFields() {
    _track(ShellBridge.instance
        .onEventNamed('outputManagementMode.size')
        .listen((event) {
      final data = event.data ?? const <String, dynamic>{};
      final modeId = (data['modeId'] as num?)?.toInt() ?? 0;
      final current = _modes[modeId] ?? OutputMode(modeId: modeId, headId: 0);
      _modes[modeId] = OutputMode(
        modeId: modeId,
        headId: current.headId,
        width: (data['width'] as num?)?.toInt() ?? current.width,
        height: (data['height'] as num?)?.toInt() ?? current.height,
        refresh: current.refresh,
        preferred: current.preferred,
      );
      _modeEventControllers['size']?.add(Map<String, dynamic>.from(data));
    }));
    _track(ShellBridge.instance
        .onEventNamed('outputManagementMode.refresh')
        .listen((event) {
      final data = event.data ?? const <String, dynamic>{};
      final modeId = (data['modeId'] as num?)?.toInt() ?? 0;
      final current = _modes[modeId] ?? OutputMode(modeId: modeId, headId: 0);
      _modes[modeId] = OutputMode(
        modeId: modeId,
        headId: current.headId,
        width: current.width,
        height: current.height,
        refresh: (data['refresh'] as num?)?.toInt() ?? current.refresh,
        preferred: current.preferred,
      );
      _modeEventControllers['refresh']?.add(Map<String, dynamic>.from(data));
    }));
    _track(ShellBridge.instance
        .onEventNamed('outputManagementMode.preferred')
        .listen((event) {
      final modeId = (event.data?['modeId'] as num?)?.toInt() ?? 0;
      final current = _modes[modeId] ?? OutputMode(modeId: modeId, headId: 0);
      _modes[modeId] = OutputMode(
        modeId: modeId,
        headId: current.headId,
        width: current.width,
        height: current.height,
        refresh: current.refresh,
        preferred: true,
      );
      _modeEventControllers['preferred']
          ?.add(Map<String, dynamic>.from(event.data ?? const {}));
    }));
  }

  bool get supported => _supported;
  int get version => _version;
  int? get serial => _serial;
  bool get finished => _finished;
  bool get isInitialized => _initialized;
  List<OutputHead> get heads => List.unmodifiable(_heads.values);
  List<OutputMode> get modes => List.unmodifiable(_modes.values);

  Stream<int> get onHeadAdded => _headAddedController.stream;
  Stream<int> get onHeadFinished => _headFinishedController.stream;
  Stream<int> get onModeFinished => _modeFinishedController.stream;
  Stream<OutputManagementDone> get onDone => _doneController.stream;
  Stream<List<OutputHead>> get onHeadsChanged => _headsChangedController.stream;
  Stream<void> get onFinished => _finishedController.stream;
  Stream<Map<String, dynamic>> get onHeadName =>
      _headEventControllers['name']!.stream;
  Stream<Map<String, dynamic>> get onHeadDescription =>
      _headEventControllers['description']!.stream;
  Stream<Map<String, dynamic>> get onHeadPhysicalSize =>
      _headEventControllers['physicalSize']!.stream;
  Stream<Map<String, dynamic>> get onHeadMode =>
      _headEventControllers['mode']!.stream;
  Stream<Map<String, dynamic>> get onHeadEnabled =>
      _headEventControllers['enabled']!.stream;
  Stream<Map<String, dynamic>> get onHeadCurrentMode =>
      _headEventControllers['currentMode']!.stream;
  Stream<Map<String, dynamic>> get onHeadPosition =>
      _headEventControllers['position']!.stream;
  Stream<Map<String, dynamic>> get onHeadTransform =>
      _headEventControllers['transform']!.stream;
  Stream<Map<String, dynamic>> get onHeadScale =>
      _headEventControllers['scale']!.stream;
  Stream<Map<String, dynamic>> get onHeadMake =>
      _headEventControllers['make']!.stream;
  Stream<Map<String, dynamic>> get onHeadModel =>
      _headEventControllers['model']!.stream;
  Stream<Map<String, dynamic>> get onHeadSerialNumber =>
      _headEventControllers['serialNumber']!.stream;
  Stream<Map<String, dynamic>> get onHeadAdaptiveSync =>
      _headEventControllers['adaptiveSync']!.stream;
  Stream<Map<String, dynamic>> get onModeSize =>
      _modeEventControllers['size']!.stream;
  Stream<Map<String, dynamic>> get onModeRefresh =>
      _modeEventControllers['refresh']!.stream;
  Stream<Map<String, dynamic>> get onModePreferred =>
      _modeEventControllers['preferred']!.stream;
  Stream<Map<String, dynamic>> get onConfigurationSucceeded =>
      _configurationSucceededController.stream;
  Stream<Map<String, dynamic>> get onConfigurationFailed =>
      _configurationFailedController.stream;
  Stream<Map<String, dynamic>> get onConfigurationCancelled =>
      _configurationCancelledController.stream;

  Future<void> refresh() async {
    final info = await ShellBridge.instance.outputManagementGetInfo();
    _supported = info['supported'] as bool? ?? false;
    _version = (info['version'] as num?)?.toInt() ?? 0;
    _serial = (info['serial'] as num?)?.toInt();
    _finished = info['finished'] as bool? ?? false;
    final rawHeads = info['heads'] as List? ?? const [];
    final rawModes = info['modes'] as List? ?? const [];
    _heads
      ..clear()
      ..addEntries(rawHeads
          .whereType<Map>()
          .map(OutputHead.fromMap)
          .map((head) => MapEntry(head.headId, head)));
    _modes
      ..clear()
      ..addEntries(rawModes
          .whereType<Map>()
          .map(OutputMode.fromMap)
          .map((mode) => MapEntry(mode.modeId, mode)));
    _initialized = true;
    _headsChangedController.add(heads);
  }

  Future<OutputConfiguration?> createConfiguration({int? serial}) async {
    if (!_initialized) {
      await refresh();
    }
    if (!_supported) return null;
    final effectiveSerial = serial ?? _serial;
    if (effectiveSerial == null) return null;
    final id = await ShellBridge.instance
        .outputManagementCreateConfiguration(effectiveSerial);
    if (id == 0) return null;
    return OutputConfiguration(
      configurationId: id,
      serial: effectiveSerial,
    );
  }

  Future<void> stop() async {
    await ShellBridge.instance.outputManagementStop();
  }

  Future<void> dispose() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    await _headAddedController.close();
    await _headFinishedController.close();
    await _modeFinishedController.close();
    await _doneController.close();
    await _headsChangedController.close();
    await _configurationSucceededController.close();
    await _configurationFailedController.close();
    await _configurationCancelledController.close();
    await _finishedController.close();
  }
}
