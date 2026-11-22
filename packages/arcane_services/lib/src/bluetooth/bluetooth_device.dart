import 'dart:async';

import 'package:dbus/dbus.dart';

import '../core/dbus_values.dart';
import 'bluetooth_models.dart';
import 'bluetooth_service.dart';

class BluetoothDevice {
  BluetoothDevice.internal(this._service, this.path)
      : _object = DBusRemoteObject(
          _service.client,
          name: BluetoothService.busName,
          path: DBusObjectPath(path),
        );

  static const interfaceName = 'org.bluez.Device1';
  static const batteryInterfaceName = 'org.bluez.Battery1';

  final BluetoothService _service;
  final String path;
  final DBusRemoteObject _object;

  String get objectPath => path;

  DBusRemoteObject get rawObject => _object;
  final StreamController<BluetoothDeviceInfo> _controller =
      StreamController<BluetoothDeviceInfo>.broadcast();

  StreamSubscription<DBusPropertiesChangedSignal>? _subscription;
  BluetoothDeviceInfo? _info;
  bool _refreshing = false;
  bool _pendingRefresh = false;
  bool _disposed = false;

  BluetoothDeviceInfo? get info => _info;

  Stream<BluetoothDeviceInfo> get onChanged => _controller.stream;

  Future<void> start() async {
    _subscription =
        _object.propertiesChanged.listen((signal) => _scheduleRefresh());
    await refresh();
  }

  Future<void> refresh() async {
    if (_disposed) return;
    final values = nativeMap(await _object.getAllProperties(interfaceName));
    int? batteryPercentage;
    try {
      final battery = await _object.getProperty(
        batteryInterfaceName,
        'Percentage',
      );
      batteryPercentage = intValue(battery);
    } on DBusMethodResponseException {
      batteryPercentage = null;
    }
    _info = BluetoothDeviceInfo.fromNative(
      path,
      values,
      batteryPercentage: batteryPercentage,
    );
    if (!_controller.isClosed) {
      _controller.add(_info!);
    }
    _service.emitDevices();
  }

  void setBatteryPercentage(int? percentage) {
    final info = _info;
    if (info == null) return;
    _info = info.copyWith(
      batteryPercentage: percentage,
      clearBattery: percentage == null,
    );
    if (!_controller.isClosed) {
      _controller.add(_info!);
    }
  }

  void _scheduleRefresh() {
    if (_disposed) return;
    _pendingRefresh = true;
    if (_refreshing) return;
    _runScheduledRefresh();
  }

  Future<void> _runScheduledRefresh() async {
    _refreshing = true;
    while (_pendingRefresh && !_disposed) {
      _pendingRefresh = false;
      try {
        await refresh();
      } on DBusMethodResponseException {
        _pendingRefresh = false;
      }
    }
    _refreshing = false;
  }

  Future<void> _call(String method,
      [Iterable<DBusValue> values = const []]) async {
    await _object.callMethod(interfaceName, method, values);
    _scheduleRefresh();
  }

  Future<void> _setProperty(String name, DBusValue value) async {
    await _object.setProperty(interfaceName, name, value);
    _scheduleRefresh();
  }

  Future<void> connect() => _call('Connect');

  Future<void> disconnect() => _call('Disconnect');

  Future<void> pair() => _call('Pair');

  Future<void> cancelPairing() => _call('CancelPairing');

  Future<void> connectProfile(String uuid) =>
      _call('ConnectProfile', [DBusString(uuid)]);

  Future<void> disconnectProfile(String uuid) =>
      _call('DisconnectProfile', [DBusString(uuid)]);

  Future<void> setTrusted(bool trusted) =>
      _setProperty('Trusted', DBusBoolean(trusted));

  Future<void> setBlocked(bool blocked) =>
      _setProperty('Blocked', DBusBoolean(blocked));

  Future<void> setAlias(String alias) =>
      _setProperty('Alias', DBusString(alias));

  Future<void> setWakeAllowed(bool allowed) =>
      _setProperty('WakeAllowed', DBusBoolean(allowed));

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _subscription?.cancel();
    await _controller.close();
  }
}
