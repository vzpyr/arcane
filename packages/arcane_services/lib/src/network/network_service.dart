import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:dbus/dbus.dart';

import '../core/arcane_bus.dart';
import '../core/arcane_exceptions.dart';
import '../core/dbus_values.dart';
import 'network_models.dart';

class NetworkService {
  NetworkService({ArcaneBus? bus}) : _bus = bus ?? ArcaneBus();

  static const busName = 'org.freedesktop.NetworkManager';
  static const managerInterface = 'org.freedesktop.NetworkManager';
  static const deviceInterface = 'org.freedesktop.NetworkManager.Device';
  static const wirelessInterface =
      'org.freedesktop.NetworkManager.Device.Wireless';
  static const accessPointInterface =
      'org.freedesktop.NetworkManager.AccessPoint';
  static const settingsInterface = 'org.freedesktop.NetworkManager.Settings';
  static const connectionInterface =
      'org.freedesktop.NetworkManager.Settings.Connection';
  static const activeConnectionInterface =
      'org.freedesktop.NetworkManager.Connection.Active';
  static const ip4Interface = 'org.freedesktop.NetworkManager.IP4Config';
  static const ip6Interface = 'org.freedesktop.NetworkManager.IP6Config';
  static const _managerPath =
      DBusObjectPath.unchecked('/org/freedesktop/NetworkManager');
  static const _settingsPath =
      DBusObjectPath.unchecked('/org/freedesktop/NetworkManager/Settings');

  final ArcaneBus _bus;
  final StreamController<NetworkSnapshot> _snapshotController =
      StreamController<NetworkSnapshot>.broadcast();
  final StreamController<NetworkManagerInfo?> _infoController =
      StreamController<NetworkManagerInfo?>.broadcast();
  final StreamController<List<NetworkDevice>> _devicesController =
      StreamController<List<NetworkDevice>>.broadcast();
  final StreamController<List<NetworkConnection>> _connectionsController =
      StreamController<List<NetworkConnection>>.broadcast();

  late final DBusRemoteObject _manager = DBusRemoteObject(
    _bus.system,
    name: busName,
    path: _managerPath,
  );
  late final DBusRemoteObject _settings = DBusRemoteObject(
    _bus.system,
    name: busName,
    path: _settingsPath,
  );

  StreamSubscription<DBusPropertiesChangedSignal>? _managerProperties;
  StreamSubscription<DBusSignal>? _managerSignals;
  StreamSubscription<DBusPropertiesChangedSignal>? _settingsProperties;
  StreamSubscription<DBusSignal>? _settingsSignals;
  StreamSubscription<bool>? _nameSubscription;
  NetworkSnapshot _snapshot = const NetworkSnapshot.empty();
  bool _started = false;
  bool _available = false;
  bool _refreshing = false;
  bool _pendingRefresh = false;

  NetworkSnapshot get snapshot => _snapshot;

  NetworkManagerInfo? get info => _snapshot.info;

  List<NetworkDevice> get devices => _snapshot.devices;

  List<NetworkConnection> get connections => _snapshot.connections;

  List<NetworkAccessPoint> get accessPoints => _snapshot.accessPoints;

  NetworkDevice? get wifiDevice => _snapshot.wifiDevice;

  Stream<NetworkSnapshot> get onChanged => _snapshotController.stream;

  Stream<NetworkManagerInfo?> get onInfoChanged => _infoController.stream;

  Stream<List<NetworkDevice>> get onDevicesChanged => _devicesController.stream;

  Stream<List<NetworkConnection>> get onConnectionsChanged =>
      _connectionsController.stream;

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
        _snapshot = const NetworkSnapshot.empty();
        _emit();
      }
    });
    _managerProperties = _manager.propertiesChanged.listen(
      (signal) => _scheduleRefresh(),
      onError: (Object error) {},
    );
    _managerSignals = DBusSignalStream(
      _bus.system,
      sender: busName,
      path: _managerPath,
      interface: managerInterface,
    ).listen(
      (signal) {
        if (signal.name == 'DeviceAdded' ||
            signal.name == 'DeviceRemoved' ||
            signal.name == 'StateChanged') {
          _scheduleRefresh();
        }
      },
      onError: (Object error) {},
    );
    _settingsProperties = _settings.propertiesChanged.listen(
      (signal) => _scheduleRefresh(),
      onError: (Object error) {},
    );
    _settingsSignals = DBusSignalStream(
      _bus.system,
      sender: busName,
      path: _settingsPath,
      interface: settingsInterface,
    ).listen(
      (signal) => _scheduleRefresh(),
      onError: (Object error) {},
    );
    if (_available) await refresh();
  }

  Future<void> refresh() async {
    final snapshot = await _readSnapshot();
    _snapshot = snapshot;
    _emit();
  }

  Future<NetworkSnapshot> _readSnapshot() async {
    try {
      final managerValues = await _manager.getAllProperties(managerInterface);
      final info = NetworkManagerInfo.fromNative(nativeMap(managerValues));
      final activeConnectionValues = <String, Map<String, DBusValue>>{};
      for (final path in objectPathListValue(
        managerValues['ActiveConnections'],
      )) {
        try {
          activeConnectionValues[path.value] =
              await _remote(path.value).getAllProperties(
            activeConnectionInterface,
          );
        } on DBusMethodResponseException {
          continue;
        }
      }
      final devices = <NetworkDevice>[];
      for (final path in objectPathListValue(managerValues['Devices'])) {
        final device = await _readDevice(path.value);
        if (device != null) devices.add(device);
      }
      final connections = await _readConnections(activeConnectionValues);
      return NetworkSnapshot(
        info: info,
        devices: List.unmodifiable(devices),
        connections: List.unmodifiable(connections),
      );
    } catch (_) {
      return const NetworkSnapshot.empty();
    }
  }

  Future<NetworkDevice?> _readDevice(String path) async {
    final object = _remote(path);
    try {
      final values = await object.getAllProperties(deviceInterface);
      final type = networkDeviceTypeFromValue(
        intValue(values['DeviceType']),
      );
      final stateReasonValue = unwrapVariant(values['StateReason']);
      final stateReason =
          stateReasonValue is DBusStruct && stateReasonValue.children.isNotEmpty
              ? intValue(stateReasonValue.children.first) ?? 0
              : 0;
      final ip4Path = objectPathValue(values['Ip4Config']);
      final ip6Path = objectPathValue(values['Ip6Config']);
      final ip4Config = ip4Path == null || ip4Path == '/'
          ? null
          : await _readIpConfig(ip4Path, ip4Interface);
      final ip6Config = ip6Path == null || ip6Path == '/'
          ? null
          : await _readIpConfig(ip6Path, ip6Interface);
      String? wirelessHwAddress;
      String? wirelessPermHwAddress;
      String? wirelessMode;
      int? wirelessBitrate;
      String? activeAccessPointPath;
      int? wirelessCapabilities;
      int? lastScan;
      final accessPoints = <NetworkAccessPoint>[];
      if (type == NetworkDeviceType.wifi) {
        try {
          final wireless = await object.getAllProperties(wirelessInterface);
          wirelessHwAddress = stringValue(wireless['HwAddress']);
          wirelessPermHwAddress = stringValue(wireless['PermHwAddress']);
          wirelessMode = stringValue(wireless['Mode']);
          wirelessBitrate = intValue(wireless['Bitrate']);
          activeAccessPointPath =
              objectPathValue(wireless['ActiveAccessPoint']);
          wirelessCapabilities = intValue(wireless['WirelessCapabilities']);
          lastScan = intValue(wireless['LastScan']);
          for (final apPath in objectPathListValue(wireless['AccessPoints'])) {
            final accessPoint = await _readAccessPoint(apPath.value, path);
            if (accessPoint != null) accessPoints.add(accessPoint);
          }
        } on DBusMethodResponseException {
          wirelessHwAddress = null;
        }
      }
      return NetworkDevice.internal(
        service: this,
        path: path,
        interface: stringValue(values['Interface']) ?? '',
        ipInterface: stringValue(values['IpInterface']),
        driver: stringValue(values['Driver']),
        driverVersion: stringValue(values['DriverVersion']),
        firmwareVersion: stringValue(values['FirmwareVersion']),
        type: type,
        state: networkDeviceStateFromValue(intValue(values['State'])),
        stateReason: stateReason,
        managed: boolValue(values['Managed']) ?? false,
        autoconnect: boolValue(values['Autoconnect']) ?? false,
        activeConnectionPath: objectPathValue(values['ActiveConnection']),
        availableConnectionPaths: objectPathListValue(
          values['AvailableConnections'],
        ).map((path) => path.value).toList(),
        ip4Config: ip4Config,
        ip6Config: ip6Config,
        wirelessHwAddress: wirelessHwAddress,
        wirelessPermHwAddress: wirelessPermHwAddress,
        wirelessMode: wirelessMode,
        wirelessBitrate: wirelessBitrate,
        activeAccessPointPath: activeAccessPointPath,
        wirelessCapabilities: wirelessCapabilities,
        lastScan: lastScan,
        accessPoints: List.unmodifiable(accessPoints),
      );
    } on DBusMethodResponseException {
      return null;
    }
  }

  Future<NetworkAccessPoint?> _readAccessPoint(
    String path,
    String devicePath,
  ) async {
    try {
      final values = await _remote(path).getAllProperties(
        accessPointInterface,
      );
      final flags = intValue(values['Flags']) ?? 0;
      final wpaFlags = intValue(values['WpaFlags']) ?? 0;
      final rsnFlags = intValue(values['RsnFlags']) ?? 0;
      return NetworkAccessPoint.internal(
        service: this,
        path: path,
        devicePath: devicePath,
        ssid: utf8.decode(
          byteListValue(values['Ssid']),
          allowMalformed: true,
        ),
        bssid: stringValue(values['HwAddress']) ?? '',
        strength: intValue(values['Strength']) ?? 0,
        frequency: intValue(values['Frequency']) ?? 0,
        maxBitrate: intValue(values['MaxBitrate']) ?? 0,
        flags: flags,
        wpaFlags: wpaFlags,
        rsnFlags: rsnFlags,
        mode: stringValue(values['Mode']),
        lastSeen: intValue(values['LastSeen']),
        security: _securityFromFlags(flags, wpaFlags, rsnFlags),
      );
    } on DBusMethodResponseException {
      return null;
    }
  }

  Future<NetworkIpConfig?> _readIpConfig(
    String path,
    String interfaceName,
  ) async {
    try {
      final values = await _remote(path).getAllProperties(interfaceName);
      final addresses = <NetworkAddress>[];
      for (final data in variantDictListValue(values['AddressData'])) {
        final address = stringValue(data['address']);
        final prefix = intValue(data['prefix']) ?? 0;
        if (address != null) {
          addresses.add(NetworkAddress(address: address, prefix: prefix));
        }
      }
      if (addresses.isEmpty) {
        for (final entry in arrayValue(values['Addresses'])) {
          final address = unwrapVariant(entry);
          if (address is DBusArray && address.children.length >= 2) {
            final raw = intValue(address.children[0]) ?? 0;
            final prefix = intValue(address.children[1]) ?? 0;
            addresses.add(
              NetworkAddress(
                address: _ipv4FromUint32(raw),
                prefix: prefix,
              ),
            );
          }
        }
      }
      final nameservers = <String>[];
      for (final data in variantDictListValue(values['NameserverData'])) {
        final address = stringValue(data['address']);
        if (address != null) nameservers.add(address);
      }
      if (nameservers.isEmpty) {
        for (final value in arrayValue(values['Nameservers'])) {
          final raw = intValue(value);
          if (raw != null) nameservers.add(_ipv4FromUint32(raw));
        }
      }
      return NetworkIpConfig(
        path: path,
        addresses: List.unmodifiable(addresses),
        gateway: stringValue(values['Gateway']),
        nameservers: List.unmodifiable(nameservers),
        domains: stringListValue(values['Domains']),
      );
    } on DBusMethodResponseException {
      return null;
    }
  }

  Future<List<NetworkConnection>> _readConnections(
    Map<String, Map<String, DBusValue>> activeConnections,
  ) async {
    try {
      final settingsValues = await _settings.getAllProperties(
        settingsInterface,
      );
      final result = <NetworkConnection>[];
      for (final path in objectPathListValue(settingsValues['Connections'])) {
        final connection = await _readConnection(
          path.value,
          activeConnections,
        );
        if (connection != null) result.add(connection);
      }
      return result;
    } on DBusMethodResponseException {
      return const [];
    }
  }

  Future<NetworkConnection?> _readConnection(
    String path,
    Map<String, Map<String, DBusValue>> activeConnections,
  ) async {
    final object = _remote(path);
    try {
      final reply = await object.callMethod(
        connectionInterface,
        'GetSettings',
        const [],
        replySignature: DBusSignature('a{sa{sv}}'),
      );
      final raw = reply.returnValues.isEmpty ? null : reply.returnValues.first;
      if (raw is! DBusDict) return null;
      final sections = <String, Map<String, DBusValue>>{};
      for (final entry in raw.children.entries) {
        sections[entry.key.asString()] = entry.value.asStringVariantDict();
      }
      final connection = sections['connection'] ?? const {};
      final wireless = sections['802-11-wireless'] ?? const {};
      final ipv4 = sections['ipv4'] ?? const {};
      final ipv6 = sections['ipv6'] ?? const {};
      String? activePath;
      var state = NetworkConnectionState.unknown;
      final activeDevicePaths = <String>[];
      for (final entry in activeConnections.entries) {
        if (objectPathValue(entry.value['Connection']) == path) {
          activePath = entry.key;
          state = networkConnectionStateFromValue(
            intValue(entry.value['State']),
          );
          activeDevicePaths.addAll(
            objectPathListValue(entry.value['Devices'])
                .map((device) => device.value),
          );
          break;
        }
      }
      final type = stringValue(connection['type']) ?? '';
      final ssidBytes = wireless['ssid'];
      return NetworkConnection.internal(
        service: this,
        path: path,
        id: stringValue(connection['id']) ?? '',
        uuid: stringValue(connection['uuid']) ?? '',
        type: type,
        state: state,
        activeConnectionPath: activePath,
        devices: List.unmodifiable(activeDevicePaths),
        autoconnect: boolValue(connection['autoconnect']) ?? true,
        interfaceName: stringValue(connection['interface-name']),
        isWifi: type == '802-11-wireless',
        ssid: ssidBytes == null
            ? null
            : utf8.decode(byteListValue(ssidBytes), allowMalformed: true),
        isVpn: type == 'vpn' || type == 'wireguard',
        ipv4Method: stringValue(ipv4['method']),
        ipv6Method: stringValue(ipv6['method']),
      );
    } on DBusMethodResponseException {
      return null;
    }
  }

  Future<void> setNetworkingEnabled(bool enabled) async {
    ensureServiceAvailable(_available, busName);
    await _manager.setProperty(
      managerInterface,
      'NetworkingEnabled',
      DBusBoolean(enabled),
    );
    _scheduleRefresh();
  }

  Future<void> setWirelessEnabled(bool enabled) async {
    ensureServiceAvailable(_available, busName);
    await _manager.setProperty(
      managerInterface,
      'WirelessEnabled',
      DBusBoolean(enabled),
    );
    _scheduleRefresh();
  }

  Future<void> setWwanEnabled(bool enabled) async {
    ensureServiceAvailable(_available, busName);
    await _manager.setProperty(
      managerInterface,
      'WwanEnabled',
      DBusBoolean(enabled),
    );
    _scheduleRefresh();
  }

  Future<void> scanWifi({NetworkDevice? device}) async {
    ensureServiceAvailable(_available, busName);
    final targets = device != null
        ? [device]
        : devices.where((candidate) => candidate.isWifi).toList();
    for (final target in targets) {
      try {
        await _remote(target.path).callMethod(
          wirelessInterface,
          'RequestScan',
          [DBusDict.stringVariant(const {})],
        );
      } on DBusMethodResponseException {
        continue;
      }
    }
    _scheduleRefresh();
  }

  Future<NetworkConnection?> addWifiConnection({
    required String ssid,
    String? password,
    WifiSecurity? security,
    String? identity,
    String? phase2Auth,
    bool hidden = false,
    String? name,
    bool autoconnect = true,
    NetworkDevice? device,
    NetworkAccessPoint? accessPoint,
  }) async {
    ensureServiceAvailable(_available, busName);
    final connection = <String, DBusValue>{
      'id': DBusString(name ?? ssid),
      'uuid': DBusString(_uuidV4()),
      'type': const DBusString('802-11-wireless'),
      'autoconnect': DBusBoolean(autoconnect),
    };
    final wireless = <String, DBusValue>{
      'ssid': DBusArray.byte(utf8.encode(ssid)),
      'mode': const DBusString('infrastructure'),
      if (hidden) 'hidden': const DBusBoolean(true),
    };
    final settings = <String, Map<String, DBusValue>>{
      'connection': connection,
      '802-11-wireless': wireless,
      'ipv4': {'method': const DBusString('auto')},
      'ipv6': {'method': const DBusString('auto')},
    };
    final resolvedSecurity = security ??
        (password == null || password.isEmpty
            ? WifiSecurity.open
            : WifiSecurity.wpaPsk);
    switch (resolvedSecurity) {
      case WifiSecurity.open:
        break;
      case WifiSecurity.wpaPsk:
        settings['802-11-wireless-security'] = {
          'key-mgmt': const DBusString('wpa-psk'),
          'psk': DBusString(password ?? ''),
        };
        break;
      case WifiSecurity.wpa3Sae:
        settings['802-11-wireless-security'] = {
          'key-mgmt': const DBusString('sae'),
          'psk': DBusString(password ?? ''),
        };
        break;
      case WifiSecurity.owe:
        settings['802-11-wireless-security'] = {
          'key-mgmt': const DBusString('owe'),
        };
        break;
      case WifiSecurity.wpa2Enterprise:
        settings['802-11-wireless-security'] = {
          'key-mgmt': const DBusString('wpa-eap'),
        };
        settings['802-1x'] = {
          'eap': DBusArray.string(const ['peap']),
          'identity': DBusString(identity ?? ''),
          'password': DBusString(password ?? ''),
          'phase2-auth': DBusString(phase2Auth ?? 'mschapv2'),
        };
        break;
    }
    final reply = await _manager.callMethod(
      managerInterface,
      'AddAndActivateConnection',
      [
        dbusSettings(settings),
        DBusObjectPath(device?.path ?? '/'),
        DBusObjectPath(accessPoint?.path ?? '/'),
      ],
      replySignature: DBusSignature('oo'),
    );
    final connectionPath = reply.returnValues.isEmpty
        ? null
        : objectPathValue(reply.returnValues.first);
    await refresh();
    if (connectionPath == null) return null;
    for (final candidate in connections) {
      if (candidate.path == connectionPath) return candidate;
    }
    return null;
  }

  Future<NetworkConnection?> connectToAccessPoint(
    NetworkAccessPoint accessPoint, {
    String? password,
    WifiSecurity? security,
    String? identity,
    String? phase2Auth,
    NetworkDevice? device,
  }) {
    var target = device;
    if (target == null) {
      for (final candidate in devices) {
        if (candidate.path == accessPoint.devicePath) {
          target = candidate;
          break;
        }
      }
    }
    final resolvedSecurity = security ??
        switch (accessPoint.security) {
          NetworkSecurity.open => WifiSecurity.open,
          NetworkSecurity.wpa3 => WifiSecurity.wpa3Sae,
          NetworkSecurity.wep => WifiSecurity.wpaPsk,
          NetworkSecurity.enterprise => WifiSecurity.wpa2Enterprise,
          _ => WifiSecurity.wpaPsk,
        };
    return addWifiConnection(
      ssid: accessPoint.ssid,
      password: password,
      security: resolvedSecurity,
      identity: identity,
      phase2Auth: phase2Auth,
      device: target,
      accessPoint: accessPoint,
    );
  }

  Future<void> activateConnection(
    NetworkConnection connection, {
    NetworkDevice? device,
    NetworkAccessPoint? accessPoint,
  }) async {
    ensureServiceAvailable(_available, busName);
    await _manager.callMethod(
      managerInterface,
      'ActivateConnection',
      [
        DBusObjectPath(connection.path),
        DBusObjectPath(device?.path ?? '/'),
        DBusObjectPath(accessPoint?.path ?? '/'),
      ],
      replySignature: DBusSignature('o'),
    );
    _scheduleRefresh();
  }

  Future<void> deactivateConnection(NetworkConnection connection) async {
    ensureServiceAvailable(_available, busName);
    final activePath = connection.activeConnectionPath;
    if (activePath == null) return;
    await _manager.callMethod(
      managerInterface,
      'DeactivateConnection',
      [DBusObjectPath(activePath)],
    );
    _scheduleRefresh();
  }

  Future<void> disconnectDevice(NetworkDevice device) async {
    ensureServiceAvailable(_available, busName);
    await _remote(device.path).callMethod(
      deviceInterface,
      'Disconnect',
      const [],
    );
    _scheduleRefresh();
  }

  Future<void> forgetConnection(NetworkConnection connection) async {
    ensureServiceAvailable(_available, busName);
    await _remote(connection.path).callMethod(
      connectionInterface,
      'Delete',
      const [],
    );
    _scheduleRefresh();
  }

  Future<void> setConnectionAutoconnect(
    NetworkConnection connection,
    bool autoconnect,
  ) async {
    ensureServiceAvailable(_available, busName);
    final object = _remote(connection.path);
    final reply = await object.callMethod(
      connectionInterface,
      'GetSettings',
      const [],
      replySignature: DBusSignature('a{sa{sv}}'),
    );
    final raw = reply.returnValues.isEmpty ? null : reply.returnValues.first;
    if (raw is! DBusDict) return;
    final sections = <String, Map<String, DBusValue>>{};
    for (final entry in raw.children.entries) {
      sections[entry.key.asString()] = entry.value.asStringVariantDict();
    }
    final connectionSection = Map<String, DBusValue>.from(
      sections['connection'] ?? const {},
    );
    connectionSection['autoconnect'] = DBusBoolean(autoconnect);
    sections['connection'] = connectionSection;
    await object.callMethod(
      connectionInterface,
      'Update',
      [dbusSettings(sections)],
    );
    _scheduleRefresh();
  }

  Future<bool> reloadConnections() async {
    ensureServiceAvailable(_available, busName);
    final reply = await _settings.callMethod(
      settingsInterface,
      'ReloadConnections',
      const [],
      replySignature: DBusSignature('b'),
    );
    _scheduleRefresh();
    return reply.returnValues.isEmpty
        ? false
        : boolValue(reply.returnValues.first) ?? false;
  }

  Future<NetworkConnectivity> checkConnectivity() async {
    ensureServiceAvailable(_available, busName);
    final reply = await _manager.callMethod(
      managerInterface,
      'CheckConnectivity',
      const [],
      replySignature: DBusSignature('u'),
    );
    return networkConnectivityFromValue(
      reply.returnValues.isEmpty ? null : intValue(reply.returnValues.first),
    );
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

  void _emit() {
    if (!_snapshotController.isClosed) _snapshotController.add(_snapshot);
    if (!_infoController.isClosed) _infoController.add(_snapshot.info);
    if (!_devicesController.isClosed) {
      _devicesController.add(_snapshot.devices);
    }
    if (!_connectionsController.isClosed) {
      _connectionsController.add(_snapshot.connections);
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
    await _managerProperties?.cancel();
    await _managerSignals?.cancel();
    await _settingsProperties?.cancel();
    await _settingsSignals?.cancel();
    _managerProperties = null;
    _managerSignals = null;
    _settingsProperties = null;
    _settingsSignals = null;
  }

  Future<void> dispose() async {
    await stop();
    await _snapshotController.close();
    await _infoController.close();
    await _devicesController.close();
    await _connectionsController.close();
  }
}

String _uuidV4() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex =
      bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

String _ipv4FromUint32(int value) {
  return '${value & 0xff}.${(value >> 8) & 0xff}.'
      '${(value >> 16) & 0xff}.${(value >> 24) & 0xff}';
}

NetworkSecurity _securityFromFlags(int flags, int wpaFlags, int rsnFlags) {
  const keyMgmtPsk = 0x100;
  const keyMgmt8021x = 0x200;
  const keyMgmtSae = 0x400;
  const pairWep40 = 0x1;
  const pairWep104 = 0x2;
  const pairTkip = 0x4;
  const pairCcmp = 0x8;
  if ((rsnFlags & keyMgmtSae) != 0) return NetworkSecurity.wpa3;
  if ((rsnFlags & keyMgmt8021x) != 0) return NetworkSecurity.enterprise;
  if ((rsnFlags & (pairTkip | pairCcmp)) != 0) return NetworkSecurity.wpa2;
  if ((wpaFlags & (pairTkip | pairCcmp)) != 0) return NetworkSecurity.wpa;
  if ((wpaFlags & (pairWep40 | pairWep104)) != 0 ||
      (rsnFlags & (pairWep40 | pairWep104)) != 0 ||
      (flags & 0x1) != 0) {
    return NetworkSecurity.wep;
  }
  if ((wpaFlags & keyMgmtPsk) != 0) return NetworkSecurity.wpa;
  return NetworkSecurity.open;
}
