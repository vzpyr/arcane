import 'dart:async';

import 'package:dbus/dbus.dart';

import '../core/dbus_values.dart';
import 'bluetooth_device.dart';
import 'bluetooth_models.dart';
import 'bluetooth_service.dart';

class BluetoothAdapter {
  BluetoothAdapter.internal(this._service, this.path)
      : _object = DBusRemoteObject(
          _service.client,
          name: BluetoothService.busName,
          path: DBusObjectPath(path),
        );

  static const interfaceName = 'org.bluez.Adapter1';

  final BluetoothService _service;
  final String path;
  final DBusRemoteObject _object;

  String get objectPath => path;

  DBusRemoteObject get rawObject => _object;
  final StreamController<BluetoothAdapterInfo> _controller =
      StreamController<BluetoothAdapterInfo>.broadcast();

  StreamSubscription<DBusPropertiesChangedSignal>? _subscription;
  BluetoothAdapterInfo? _info;
  bool _refreshing = false;
  bool _pendingRefresh = false;
  bool _disposed = false;

  BluetoothAdapterInfo? get info => _info;

  Stream<BluetoothAdapterInfo> get onChanged => _controller.stream;

  List<BluetoothDevice> get devices => _service.devices
      .where((device) => device.info?.adapterPath == path)
      .toList();

  Future<void> start() async {
    _subscription =
        _object.propertiesChanged.listen((signal) => _scheduleRefresh());
    await refresh();
  }

  Future<void> refresh() async {
    if (_disposed) return;
    final values = nativeMap(await _object.getAllProperties(interfaceName));
    _info = BluetoothAdapterInfo.fromNative(path, values);
    if (!_controller.isClosed) {
      _controller.add(_info!);
    }
    _service.emitAdapters();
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

  Future<void> startDiscovery({Map<String, Object?>? filter}) async {
    if (filter != null) {
      await _object.callMethod(
        interfaceName,
        'SetDiscoveryFilter',
        [
          DBusDict.stringVariant(
            filter.map(
              (key, value) => MapEntry(key, dbusValueFromObject(value)),
            ),
          ),
        ],
      );
    }
    await _call('StartDiscovery');
  }

  Future<void> stopDiscovery() => _call('StopDiscovery');

  Future<void> removeDevice(BluetoothDevice device) =>
      _call('RemoveDevice', [DBusObjectPath(device.path)]);

  Future<void> setPowered(bool powered) =>
      _setProperty('Powered', DBusBoolean(powered));

  Future<void> setDiscoverable(bool discoverable) =>
      _setProperty('Discoverable', DBusBoolean(discoverable));

  Future<void> setPairable(bool pairable) =>
      _setProperty('Pairable', DBusBoolean(pairable));

  Future<void> setAlias(String alias) =>
      _setProperty('Alias', DBusString(alias));

  Future<void> setDiscoverableTimeout(int seconds) =>
      _setProperty('DiscoverableTimeout', DBusUint32(seconds));

  Future<void> setPairableTimeout(int seconds) =>
      _setProperty('PairableTimeout', DBusUint32(seconds));

  Future<void> setConnectable(bool connectable) =>
      _setProperty('Connectable', DBusBoolean(connectable));

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _subscription?.cancel();
    await _controller.close();
  }
}
