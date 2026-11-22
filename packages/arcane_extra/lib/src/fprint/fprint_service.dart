import 'dart:async';

import 'package:dbus/dbus.dart';

import '../core/arcane_bus.dart';
import '../core/dbus_values.dart';

class FprintDevice {
  FprintDevice._({
    required ArcaneBus bus,
    required this.path,
    required this.name,
    required this.scanType,
    required this.fingerPresent,
    required this.numEnrolls,
    required this.suspend,
  }) : _bus = bus;

  static const interfaceName = 'net.reactivated.Fprint.Device';

  final ArcaneBus _bus;
  final String path;
  final String name;
  final String scanType;
  final bool fingerPresent;
  final int numEnrolls;
  final bool suspend;

  late final DBusRemoteObject _object = DBusRemoteObject(
    _bus.system,
    name: FprintService.busName,
    path: DBusObjectPath(path),
  );

  String get objectPath => path;

  DBusRemoteObject get rawObject => _object;

  Stream<bool> get onVerifyStatus => DBusSignalStream(
        _bus.system,
        sender: FprintService.busName,
        path: DBusObjectPath(path),
        interface: interfaceName,
        name: 'VerifyStatus',
      ).map((signal) => boolValue(signal.values.first) ?? false);

  Stream<bool> get onEnrollStatus => DBusSignalStream(
        _bus.system,
        sender: FprintService.busName,
        path: DBusObjectPath(path),
        interface: interfaceName,
        name: 'EnrollStatus',
      ).map((signal) => boolValue(signal.values.first) ?? false);

  Future<void> claim(String username) => _object.callMethod(
        interfaceName,
        'Claim',
        [DBusString(username)],
      );

  Future<void> release() =>
      _object.callMethod(interfaceName, 'Release', const []);

  Future<void> verifyStart({String finger = 'any'}) => _object.callMethod(
        interfaceName,
        'VerifyStart',
        [DBusString(finger)],
      );

  Future<void> verifyStop() =>
      _object.callMethod(interfaceName, 'VerifyStop', const []);

  Future<void> enrollStart(String finger) => _object.callMethod(
        interfaceName,
        'EnrollStart',
        [DBusString(finger)],
      );

  Future<void> enrollStop() =>
      _object.callMethod(interfaceName, 'EnrollStop', const []);

  Future<List<String>> listEnrolledPrints(String username) async {
    final reply = await _object.callMethod(
      interfaceName,
      'ListEnrolledPrints',
      [DBusString(username)],
    );
    if (reply.returnValues.isEmpty) return const [];
    final value = reply.returnValues.first;
    if (value is! DBusArray) return const [];
    return value.children
        .map((item) => stringValue(item) ?? '')
        .where((item) => item.isNotEmpty)
        .toList();
  }

  Future<void> deleteEnrolledPrints(
    String username,
    List<String> prints,
  ) {
    return _object.callMethod(
      interfaceName,
      'DeleteEnrolledPrints',
      [DBusString(username), DBusArray.string(prints)],
    );
  }
}

class FprintService {
  FprintService({ArcaneBus? bus}) : _bus = bus ?? ArcaneBus();

  static const busName = 'net.reactivated.Fprint';
  static const managerInterfaceName = 'net.reactivated.Fprint.Manager';
  static const _managerPath =
      DBusObjectPath.unchecked('/net/reactivated/Fprint/Manager');

  final ArcaneBus _bus;
  final StreamController<List<FprintDevice>> _devicesController =
      StreamController<List<FprintDevice>>.broadcast();

  late final DBusRemoteObject _manager = DBusRemoteObject(
    _bus.system,
    name: busName,
    path: _managerPath,
  );

  String get objectPath => _managerPath.value;

  DBusRemoteObject get rawObject => _manager;

  List<FprintDevice> _devices = const [];
  bool _started = false;

  List<FprintDevice> get devices => _devices;

  bool get hasDevices => _devices.isNotEmpty;

  Stream<List<FprintDevice>> get onChanged => _devicesController.stream;

  Future<bool> get isAvailable => _bus.hasSystemName(busName);

  Future<void> start() async {
    if (_started) return;
    _started = true;
    await refresh();
  }

  Future<void> refresh() async {
    final devices = <FprintDevice>[];
    try {
      final reply = await _manager.callMethod(
        managerInterfaceName,
        'GetDevices',
        const [],
      );
      final value =
          reply.returnValues.isEmpty ? null : reply.returnValues.first;
      if (value is DBusArray) {
        for (final path in value.mapObjectPath()) {
          final device = await _readDevice(path.value);
          if (device != null) devices.add(device);
        }
      }
    } on DBusMethodResponseException {}
    _devices = List.unmodifiable(devices);
    if (!_devicesController.isClosed) _devicesController.add(_devices);
  }

  Future<FprintDevice?> defaultDevice() async {
    try {
      final reply = await _manager.callMethod(
        managerInterfaceName,
        'GetDefaultDevice',
        const [],
      );
      final path = objectPathValue(
        reply.returnValues.isEmpty ? null : reply.returnValues.first,
      );
      if (path == null) return null;
      return await _readDevice(path);
    } on DBusMethodResponseException {
      return null;
    }
  }

  Future<FprintDevice?> _readDevice(String path) async {
    try {
      final object = DBusRemoteObject(
        _bus.system,
        name: busName,
        path: DBusObjectPath(path),
      );
      final properties =
          await object.getAllProperties(FprintDevice.interfaceName);
      return FprintDevice._(
        bus: _bus,
        path: path,
        name: stringValue(properties['Name']) ?? '',
        scanType: stringValue(properties['ScanType']) ?? '',
        fingerPresent: boolValue(properties['FingerPresent']) ?? false,
        numEnrolls: intValue(properties['NumEnrolls']) ?? 0,
        suspend: boolValue(properties['Suspend']) ?? false,
      );
    } on DBusMethodResponseException {
      return null;
    }
  }

  Future<void> stop() async {
    _started = false;
  }

  Future<void> dispose() async {
    await stop();
    await _devicesController.close();
  }
}
