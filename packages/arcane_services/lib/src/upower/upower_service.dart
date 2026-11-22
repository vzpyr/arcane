import 'dart:async';

import 'package:dbus/dbus.dart';

import '../core/arcane_bus.dart';
import '../core/arcane_exceptions.dart';
import '../core/dbus_values.dart';
import 'upower_models.dart';

class UPowerService {
  UPowerService({ArcaneBus? bus}) : _bus = bus ?? ArcaneBus();

  static const busName = 'org.freedesktop.UPower';
  static const interfaceName = 'org.freedesktop.UPower';
  static const deviceInterfaceName = 'org.freedesktop.UPower.Device';
  static const _managerPath =
      DBusObjectPath.unchecked('/org/freedesktop/UPower');

  final ArcaneBus _bus;
  final StreamController<UPowerSnapshot> _snapshotController =
      StreamController<UPowerSnapshot>.broadcast();
  final StreamController<List<UPowerDevice>> _devicesController =
      StreamController<List<UPowerDevice>>.broadcast();
  final StreamController<UPowerDevice?> _displayDeviceController =
      StreamController<UPowerDevice?>.broadcast();
  final StreamController<UPowerDevice> _deviceAddedController =
      StreamController<UPowerDevice>.broadcast();
  final StreamController<UPowerDevice> _deviceRemovedController =
      StreamController<UPowerDevice>.broadcast();

  late final DBusRemoteObject _manager = DBusRemoteObject(
    _bus.system,
    name: busName,
    path: _managerPath,
  );

  StreamSubscription<DBusPropertiesChangedSignal>? _propertiesSubscription;
  StreamSubscription<DBusSignal>? _signalsSubscription;
  StreamSubscription<bool>? _nameSubscription;
  UPowerSnapshot _snapshot = const UPowerSnapshot.empty();
  bool _started = false;
  bool _available = false;
  bool _refreshing = false;
  bool _pendingRefresh = false;

  UPowerSnapshot get snapshot => _snapshot;

  UPowerManagerInfo? get info => _snapshot.info;

  List<UPowerDevice> get devices => _snapshot.devices;

  UPowerDevice? get displayDevice => _snapshot.displayDevice;

  List<UPowerDevice> get keyboardBacklights => _snapshot.keyboardBacklights;

  UPowerDevice? get battery => _snapshot.battery;

  bool get onBattery => _snapshot.info?.onBattery ?? false;

  bool get lidClosed => _snapshot.info?.lidIsClosed ?? false;

  bool get lidPresent => _snapshot.info?.lidIsPresent ?? false;

  String? get criticalAction => _snapshot.info?.criticalAction;

  Stream<UPowerSnapshot> get onChanged => _snapshotController.stream;

  Stream<List<UPowerDevice>> get onDevicesChanged => _devicesController.stream;

  Stream<UPowerDevice?> get onDisplayDeviceChanged =>
      _displayDeviceController.stream;

  Stream<UPowerDevice> get onDeviceAdded => _deviceAddedController.stream;

  Stream<UPowerDevice> get onDeviceRemoved => _deviceRemovedController.stream;

  bool get isAvailable => _available;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    _available = await _bus.hasSystemName(busName);
    _nameSubscription = _bus.watchSystemName(busName, (present) {
      _available = present;
      if (present) {
        _scheduleRefresh();
      } else {
        _snapshot = const UPowerSnapshot.empty();
        _emit();
      }
    });
    _propertiesSubscription = _manager.propertiesChanged.listen(
      (signal) => _scheduleRefresh(),
      onError: (Object error) {},
    );
    _signalsSubscription = DBusSignalStream(
      _bus.system,
      sender: busName,
      path: _managerPath,
      interface: interfaceName,
    ).listen(
      (signal) {
        if (signal.name == 'DeviceAdded' || signal.name == 'DeviceRemoved') {
          _scheduleRefresh();
        }
      },
      onError: (Object error) {},
    );
    if (_available) await refresh();
  }

  Future<void> refresh() async {
    try {
      final values = await _manager.getAllProperties(interfaceName);
      final criticalAction = await _readCriticalAction();
      final info = UPowerManagerInfo.fromNative(
        nativeMap(values),
        criticalAction: criticalAction,
      );
      final devicePaths = await _callObjectPaths('EnumerateDevices');
      final displayPath = await _callObjectPath('GetDisplayDevice');
      final keyboardPaths = await _callObjectPaths('EnumerateKbdBacklights');
      final devices = <UPowerDevice>[];
      for (final path in devicePaths) {
        final device = await _readDevice(path);
        if (device != null) devices.add(device);
      }
      final keyboardBacklights = <UPowerDevice>[];
      for (final path in keyboardPaths) {
        final device = await _readDevice(path);
        if (device != null) keyboardBacklights.add(device);
      }
      UPowerDevice? displayDevice;
      if (displayPath != null) {
        displayDevice = await _readDevice(displayPath);
      }
      _emitDiff(_snapshot.devices, devices);
      _snapshot = UPowerSnapshot(
        info: info,
        devices: List.unmodifiable(devices),
        displayDevice: displayDevice,
        keyboardBacklights: List.unmodifiable(keyboardBacklights),
      );
      _emit();
    } on DBusMethodResponseException {
      _snapshot = const UPowerSnapshot.empty();
      _emit();
    }
  }

  Future<UPowerDevice?> _readDevice(String path) async {
    try {
      final values = nativeMap(
        await _remote(path).getAllProperties(deviceInterfaceName),
      );
      return UPowerDevice.internal(
        this,
        UPowerDeviceInfo.fromNative(path, values),
      );
    } on DBusMethodResponseException {
      return null;
    }
  }

  Future<String?> _readCriticalAction() async {
    try {
      final reply = await _manager.callMethod(
        interfaceName,
        'GetCriticalAction',
        const [],
        replySignature: DBusSignature('s'),
      );
      return reply.returnValues.isEmpty
          ? null
          : stringValue(reply.returnValues.first);
    } on DBusMethodResponseException {
      return null;
    }
  }

  Future<List<String>> _callObjectPaths(String method) async {
    try {
      final reply = await _manager.callMethod(
        interfaceName,
        method,
        const [],
        replySignature: DBusSignature('ao'),
      );
      return reply.returnValues.isEmpty
          ? const []
          : objectPathListValue(reply.returnValues.first)
              .map((path) => path.value)
              .toList();
    } on DBusMethodResponseException {
      return const [];
    }
  }

  Future<String?> _callObjectPath(String method) async {
    try {
      final reply = await _manager.callMethod(
        interfaceName,
        method,
        const [],
        replySignature: DBusSignature('o'),
      );
      return reply.returnValues.isEmpty
          ? null
          : objectPathValue(reply.returnValues.first);
    } on DBusMethodResponseException {
      return null;
    }
  }

  Future<List<UPowerHistoryPoint>> getHistory(
    String path, {
    String type = 'charge',
    int timespan = 0,
    int resolution = 0,
  }) async {
    ensureServiceAvailable(_available, busName);
    final reply = await _remote(path).callMethod(
      deviceInterfaceName,
      'GetHistory',
      [DBusString(type), DBusUint32(timespan), DBusUint32(resolution)],
      replySignature: DBusSignature('a(udu)'),
    );
    final values = reply.returnValues.isEmpty ? null : reply.returnValues.first;
    if (values is! DBusArray) return const [];
    return values.children.whereType<DBusStruct>().map((entry) {
      final children = entry.children;
      return UPowerHistoryPoint(
        time: Duration(seconds: intValue(children[0]) ?? 0),
        value: doubleValue(children[1]) ?? 0,
        state: upowerStateFromValue(intValue(children[2])),
      );
    }).toList();
  }

  Future<List<UPowerStatisticPoint>> getStatistics(
    String path,
    String type,
  ) async {
    ensureServiceAvailable(_available, busName);
    final reply = await _remote(path).callMethod(
      deviceInterfaceName,
      'GetStatistics',
      [DBusString(type)],
      replySignature: DBusSignature('a(dd)'),
    );
    final values = reply.returnValues.isEmpty ? null : reply.returnValues.first;
    if (values is! DBusArray) return const [];
    return values.children.whereType<DBusStruct>().map((entry) {
      final children = entry.children;
      return UPowerStatisticPoint(
        value: doubleValue(children[0]) ?? 0,
        time: doubleValue(children[1]) ?? 0,
      );
    }).toList();
  }

  Future<void> enableChargeThreshold(String path, bool enabled) async {
    ensureServiceAvailable(_available, busName);
    await _remote(path).callMethod(
      deviceInterfaceName,
      'EnableChargeThreshold',
      [DBusBoolean(enabled)],
    );
    _scheduleRefresh();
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

  void _emitDiff(
    List<UPowerDevice> previous,
    List<UPowerDevice> current,
  ) {
    final previousPaths = previous.map((device) => device.path).toSet();
    final currentPaths = current.map((device) => device.path).toSet();
    for (final device in current) {
      if (!previousPaths.contains(device.path)) {
        _deviceAddedController.add(device);
      }
    }
    for (final device in previous) {
      if (!currentPaths.contains(device.path)) {
        _deviceRemovedController.add(device);
      }
    }
  }

  void _emit() {
    if (!_snapshotController.isClosed) _snapshotController.add(_snapshot);
    if (!_devicesController.isClosed) _devicesController.add(_snapshot.devices);
    if (!_displayDeviceController.isClosed) {
      _displayDeviceController.add(_snapshot.displayDevice);
    }
  }

  DBusRemoteObject remoteFor(String path) => _remote(path);

  DBusRemoteObject _remote(String path) => DBusRemoteObject(
        _bus.system,
        name: busName,
        path: DBusObjectPath(path),
      );

  Future<void> stop() async {
    if (!_started) return;
    _started = false;
    await _nameSubscription?.cancel();
    _nameSubscription = null;
    await _propertiesSubscription?.cancel();
    await _signalsSubscription?.cancel();
    _propertiesSubscription = null;
    _signalsSubscription = null;
  }

  Future<void> dispose() async {
    await stop();
    await _snapshotController.close();
    await _devicesController.close();
    await _displayDeviceController.close();
    await _deviceAddedController.close();
    await _deviceRemovedController.close();
  }
}
