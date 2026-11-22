import 'dart:async';

import 'package:dbus/dbus.dart';

import '../core/arcane_bus.dart';
import '../core/dbus_values.dart';
import 'bluetooth_adapter.dart';
import 'bluetooth_device.dart';

class BluetoothService {
  BluetoothService({ArcaneBus? bus}) : _bus = bus ?? ArcaneBus();

  static const busName = 'org.bluez';

  final ArcaneBus _bus;
  late final DBusRemoteObjectManager _manager = DBusRemoteObjectManager(
    _bus.system,
    name: busName,
    path: const DBusObjectPath.unchecked('/'),
  );
  final Map<String, BluetoothAdapter> _adapters = {};
  final Map<String, BluetoothDevice> _devices = {};
  final StreamController<List<BluetoothAdapter>> _adaptersController =
      StreamController<List<BluetoothAdapter>>.broadcast();
  final StreamController<List<BluetoothDevice>> _devicesController =
      StreamController<List<BluetoothDevice>>.broadcast();
  final StreamController<BluetoothAdapter> _adapterAddedController =
      StreamController<BluetoothAdapter>.broadcast();
  final StreamController<BluetoothAdapter> _adapterRemovedController =
      StreamController<BluetoothAdapter>.broadcast();
  final StreamController<BluetoothDevice> _deviceAddedController =
      StreamController<BluetoothDevice>.broadcast();
  final StreamController<BluetoothDevice> _deviceRemovedController =
      StreamController<BluetoothDevice>.broadcast();

  StreamSubscription<DBusSignal>? _managerSubscription;
  StreamSubscription<bool>? _nameSubscription;
  bool _started = false;
  bool _available = false;

  DBusClient get client => _bus.system;

  List<BluetoothAdapter> get adapters {
    final result = _adapters.values.toList();
    result.sort((a, b) => a.path.compareTo(b.path));
    return List.unmodifiable(result);
  }

  List<BluetoothDevice> get devices {
    final result = _devices.values.toList();
    result.sort((a, b) => a.path.compareTo(b.path));
    return List.unmodifiable(result);
  }

  BluetoothAdapter? get adapter {
    final all = adapters;
    for (final adapter in all) {
      if (adapter.info?.powered ?? false) return adapter;
    }
    return all.isEmpty ? null : all.first;
  }

  Stream<List<BluetoothAdapter>> get onAdaptersChanged =>
      _adaptersController.stream;

  Stream<List<BluetoothDevice>> get onDevicesChanged =>
      _devicesController.stream;

  Stream<BluetoothAdapter> get onAdapterAdded => _adapterAddedController.stream;

  Stream<BluetoothAdapter> get onAdapterRemoved =>
      _adapterRemovedController.stream;

  Stream<BluetoothDevice> get onDeviceAdded => _deviceAddedController.stream;

  Stream<BluetoothDevice> get onDeviceRemoved =>
      _deviceRemovedController.stream;

  bool get isAvailable => _available;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    _available = await _bus.hasSystemName(busName);
    _nameSubscription = _bus.watchSystemName(busName, (present) {
      _available = present;
      if (present) {
        unawaited(refresh());
      } else {
        unawaited(_clear());
      }
    });
    _managerSubscription = _manager.signals.listen(_handleManagerSignal);
    if (_available) await refresh();
  }

  Future<void> _clear() async {
    for (final adapter in _adapters.values.toList()) {
      await adapter.dispose();
    }
    for (final device in _devices.values.toList()) {
      await device.dispose();
    }
    _adapters.clear();
    _devices.clear();
    emitAdapters();
    emitDevices();
  }

  Future<void> refresh() async {
    Map<DBusObjectPath, Map<String, Map<String, DBusValue>>> objects;
    try {
      objects = await _manager.getManagedObjects();
    } on DBusMethodResponseException {
      objects = const {};
    }
    final adapterPaths = <String>{};
    final devicePaths = <String>{};
    final batteryValues = <String, int?>{};
    for (final entry in objects.entries) {
      final path = entry.key.value;
      final interfaces = entry.value;
      if (interfaces.containsKey(BluetoothAdapter.interfaceName)) {
        adapterPaths.add(path);
      }
      if (interfaces.containsKey(BluetoothDevice.interfaceName)) {
        devicePaths.add(path);
      }
      final battery = interfaces[BluetoothDevice.batteryInterfaceName];
      if (battery != null) {
        batteryValues[path] = intValue(battery['Percentage']);
      }
    }
    for (final path in adapterPaths) {
      if (!_adapters.containsKey(path)) {
        await _addAdapter(path);
      }
    }
    for (final path in devicePaths) {
      if (!_devices.containsKey(path)) {
        await _addDevice(path);
      }
    }
    for (final path in _adapters.keys.toList()) {
      if (!adapterPaths.contains(path)) {
        await _removeAdapter(path);
      }
    }
    for (final path in _devices.keys.toList()) {
      if (!devicePaths.contains(path)) {
        await _removeDevice(path);
      }
    }
    for (final entry in batteryValues.entries) {
      _devices[entry.key]?.setBatteryPercentage(entry.value);
    }
    emitAdapters();
    emitDevices();
  }

  void _handleManagerSignal(DBusSignal signal) {
    if (signal is DBusObjectManagerInterfacesAddedSignal) {
      final path = signal.changedPath.value;
      final interfaces = signal.interfacesAndProperties;
      if (interfaces.containsKey(BluetoothAdapter.interfaceName)) {
        unawaited(_addAdapter(path));
      }
      if (interfaces.containsKey(BluetoothDevice.interfaceName)) {
        unawaited(_addDevice(path));
      }
      final battery = interfaces[BluetoothDevice.batteryInterfaceName];
      if (battery != null) {
        _devices[path]?.setBatteryPercentage(intValue(battery['Percentage']));
        emitDevices();
      }
    } else if (signal is DBusObjectManagerInterfacesRemovedSignal) {
      final path = signal.changedPath.value;
      if (signal.interfaces.contains(BluetoothAdapter.interfaceName)) {
        unawaited(_removeAdapter(path));
      }
      if (signal.interfaces.contains(BluetoothDevice.interfaceName)) {
        unawaited(_removeDevice(path));
      }
      if (signal.interfaces.contains(BluetoothDevice.batteryInterfaceName)) {
        _devices[path]?.setBatteryPercentage(null);
        emitDevices();
      }
    }
  }

  Future<void> _addAdapter(String path) async {
    if (_adapters.containsKey(path)) return;
    final adapter = BluetoothAdapter.internal(this, path);
    try {
      await adapter.start();
    } on DBusMethodResponseException {
      await adapter.dispose();
      return;
    }
    if (_adapters.containsKey(path)) {
      await adapter.dispose();
      return;
    }
    _adapters[path] = adapter;
    _adapterAddedController.add(adapter);
    emitAdapters();
  }

  Future<void> _removeAdapter(String path) async {
    final adapter = _adapters.remove(path);
    if (adapter == null) return;
    await adapter.dispose();
    _adapterRemovedController.add(adapter);
    emitAdapters();
  }

  Future<void> _addDevice(String path) async {
    if (_devices.containsKey(path)) return;
    final device = BluetoothDevice.internal(this, path);
    try {
      await device.start();
    } on DBusMethodResponseException {
      await device.dispose();
      return;
    }
    if (_devices.containsKey(path)) {
      await device.dispose();
      return;
    }
    _devices[path] = device;
    _deviceAddedController.add(device);
    emitDevices();
  }

  Future<void> _removeDevice(String path) async {
    final device = _devices.remove(path);
    if (device == null) return;
    await device.dispose();
    _deviceRemovedController.add(device);
    emitDevices();
  }

  void emitAdapters() {
    if (!_adaptersController.isClosed) {
      _adaptersController.add(adapters);
    }
  }

  void emitDevices() {
    if (!_devicesController.isClosed) {
      _devicesController.add(devices);
    }
  }

  Future<void> stop() async {
    if (!_started) return;
    _started = false;
    await _nameSubscription?.cancel();
    _nameSubscription = null;
    await _managerSubscription?.cancel();
    _managerSubscription = null;
    await _clear();
  }

  Future<void> dispose() async {
    await stop();
    await _adaptersController.close();
    await _devicesController.close();
    await _adapterAddedController.close();
    await _adapterRemovedController.close();
    await _deviceAddedController.close();
    await _deviceRemovedController.close();
  }
}
