import 'package:dbus/dbus.dart';

import '../core/dbus_values.dart';
import 'network_service.dart';

enum NetworkState {
  unknown,
  asleep,
  disconnected,
  disconnecting,
  connecting,
  connectedLocal,
  connectedSite,
  connectedGlobal,
}

NetworkState networkStateFromValue(int? value) {
  return switch (value) {
    10 => NetworkState.asleep,
    20 => NetworkState.disconnected,
    30 => NetworkState.disconnecting,
    40 => NetworkState.connecting,
    50 => NetworkState.connectedLocal,
    60 => NetworkState.connectedSite,
    70 => NetworkState.connectedGlobal,
    _ => NetworkState.unknown,
  };
}

enum NetworkConnectivity { unknown, none, portal, limited, full }

NetworkConnectivity networkConnectivityFromValue(int? value) {
  return switch (value) {
    1 => NetworkConnectivity.none,
    2 => NetworkConnectivity.portal,
    3 => NetworkConnectivity.limited,
    4 => NetworkConnectivity.full,
    _ => NetworkConnectivity.unknown,
  };
}

enum NetworkMetered { unknown, yes, no, guessYes, guessNo }

NetworkMetered networkMeteredFromValue(int? value) {
  return switch (value) {
    1 => NetworkMetered.yes,
    2 => NetworkMetered.no,
    3 => NetworkMetered.guessYes,
    4 => NetworkMetered.guessNo,
    _ => NetworkMetered.unknown,
  };
}

enum NetworkDeviceType {
  unknown,
  ethernet,
  wifi,
  bluetooth,
  olpcMesh,
  wimax,
  modem,
  infiniband,
  bond,
  vlan,
  adsl,
  bridge,
  generic,
  team,
  tun,
  ipTunnel,
  macvlan,
  vxlan,
  veth,
  macsec,
  dummy,
  ppp,
  ovsInterface,
  ovsPort,
  ovsBridge,
  wpan,
  lowpan,
  wireguard,
  wifiP2p,
  vrf,
  loopback,
  hsr,
  ipvlan,
}

NetworkDeviceType networkDeviceTypeFromValue(int? value) {
  return switch (value) {
    1 => NetworkDeviceType.ethernet,
    2 => NetworkDeviceType.wifi,
    5 => NetworkDeviceType.bluetooth,
    6 => NetworkDeviceType.olpcMesh,
    7 => NetworkDeviceType.wimax,
    8 => NetworkDeviceType.modem,
    9 => NetworkDeviceType.infiniband,
    10 => NetworkDeviceType.bond,
    11 => NetworkDeviceType.vlan,
    12 => NetworkDeviceType.adsl,
    13 => NetworkDeviceType.bridge,
    14 => NetworkDeviceType.generic,
    15 => NetworkDeviceType.team,
    16 => NetworkDeviceType.tun,
    17 => NetworkDeviceType.ipTunnel,
    18 => NetworkDeviceType.macvlan,
    19 => NetworkDeviceType.vxlan,
    20 => NetworkDeviceType.veth,
    21 => NetworkDeviceType.macsec,
    22 => NetworkDeviceType.dummy,
    23 => NetworkDeviceType.ppp,
    24 => NetworkDeviceType.ovsInterface,
    25 => NetworkDeviceType.ovsPort,
    26 => NetworkDeviceType.ovsBridge,
    27 => NetworkDeviceType.wpan,
    28 => NetworkDeviceType.lowpan,
    29 => NetworkDeviceType.wireguard,
    30 => NetworkDeviceType.wifiP2p,
    31 => NetworkDeviceType.vrf,
    32 => NetworkDeviceType.loopback,
    33 => NetworkDeviceType.hsr,
    34 => NetworkDeviceType.ipvlan,
    _ => NetworkDeviceType.unknown,
  };
}

enum NetworkDeviceState {
  unknown,
  unmanaged,
  unavailable,
  disconnected,
  prepare,
  config,
  needAuth,
  ipConfig,
  ipCheck,
  secondaries,
  activated,
  deactivating,
  failed,
}

NetworkDeviceState networkDeviceStateFromValue(int? value) {
  return switch (value) {
    10 => NetworkDeviceState.unmanaged,
    20 => NetworkDeviceState.unavailable,
    30 => NetworkDeviceState.disconnected,
    40 => NetworkDeviceState.prepare,
    50 => NetworkDeviceState.config,
    60 => NetworkDeviceState.needAuth,
    70 => NetworkDeviceState.ipConfig,
    80 => NetworkDeviceState.ipCheck,
    90 => NetworkDeviceState.secondaries,
    100 => NetworkDeviceState.activated,
    110 => NetworkDeviceState.deactivating,
    120 => NetworkDeviceState.failed,
    _ => NetworkDeviceState.unknown,
  };
}

enum NetworkConnectionState {
  unknown,
  activating,
  activated,
  deactivating,
  deactivated,
}

NetworkConnectionState networkConnectionStateFromValue(int? value) {
  return switch (value) {
    1 => NetworkConnectionState.activating,
    2 => NetworkConnectionState.activated,
    3 => NetworkConnectionState.deactivating,
    4 => NetworkConnectionState.deactivated,
    _ => NetworkConnectionState.unknown,
  };
}

enum NetworkSecurity {
  open,
  wep,
  wpa,
  wpa2,
  wpa3,
  enterprise,
  unknown,
}

enum WifiSecurity { open, wpaPsk, wpa3Sae, owe, wpa2Enterprise }

class NetworkAddress {
  final String address;
  final int prefix;

  const NetworkAddress({required this.address, required this.prefix});
}

class NetworkIpConfig {
  final String path;
  final List<NetworkAddress> addresses;
  final String? gateway;
  final List<String> nameservers;
  final List<String> domains;

  const NetworkIpConfig({
    required this.path,
    this.addresses = const [],
    this.gateway,
    this.nameservers = const [],
    this.domains = const [],
  });
}

class NetworkAccessPoint {
  final NetworkService _service;
  final String path;
  final String devicePath;
  final String ssid;
  final String bssid;
  final int strength;
  final int frequency;
  final int maxBitrate;
  final int flags;
  final int wpaFlags;
  final int rsnFlags;
  final String? mode;
  final int? lastSeen;
  final NetworkSecurity security;

  const NetworkAccessPoint.internal({
    required NetworkService service,
    required this.path,
    required this.devicePath,
    required this.ssid,
    required this.bssid,
    required this.strength,
    required this.frequency,
    required this.maxBitrate,
    required this.flags,
    required this.wpaFlags,
    required this.rsnFlags,
    required this.mode,
    required this.lastSeen,
    required this.security,
  }) : _service = service;

  String get objectPath => path;

  DBusRemoteObject get rawObject => _service.remoteFor(path);

  bool get isSecure => security != NetworkSecurity.open;

  int get signalPercent => strength.clamp(0, 100);

  Future<NetworkConnection?> connect({
    String? password,
    WifiSecurity? security,
    String? identity,
    String? phase2Auth,
    NetworkDevice? device,
  }) {
    return _service.connectToAccessPoint(
      this,
      password: password,
      security: security,
      identity: identity,
      phase2Auth: phase2Auth,
      device: device,
    );
  }
}

class NetworkDevice {
  final NetworkService _service;
  final String path;
  final String interface;
  final String? ipInterface;
  final String? driver;
  final String? driverVersion;
  final String? firmwareVersion;
  final NetworkDeviceType type;
  final NetworkDeviceState state;
  final int stateReason;
  final bool managed;
  final bool autoconnect;
  final String? activeConnectionPath;
  final List<String> availableConnectionPaths;
  final NetworkIpConfig? ip4Config;
  final NetworkIpConfig? ip6Config;
  final String? wirelessHwAddress;
  final String? wirelessPermHwAddress;
  final String? wirelessMode;
  final int? wirelessBitrate;
  final String? activeAccessPointPath;
  final int? wirelessCapabilities;
  final int? lastScan;
  final List<NetworkAccessPoint> accessPoints;

  const NetworkDevice.internal({
    required NetworkService service,
    required this.path,
    required this.interface,
    required this.ipInterface,
    required this.driver,
    required this.driverVersion,
    required this.firmwareVersion,
    required this.type,
    required this.state,
    required this.stateReason,
    required this.managed,
    required this.autoconnect,
    required this.activeConnectionPath,
    required this.availableConnectionPaths,
    required this.ip4Config,
    required this.ip6Config,
    required this.wirelessHwAddress,
    required this.wirelessPermHwAddress,
    required this.wirelessMode,
    required this.wirelessBitrate,
    required this.activeAccessPointPath,
    required this.wirelessCapabilities,
    required this.lastScan,
    required this.accessPoints,
  }) : _service = service;

  String get objectPath => path;

  DBusRemoteObject get rawObject => _service.remoteFor(path);

  bool get isWifi => type == NetworkDeviceType.wifi;

  bool get isEthernet => type == NetworkDeviceType.ethernet;

  bool get isConnected => state == NetworkDeviceState.activated;

  Future<void> scan() => _service.scanWifi(device: this);

  Future<void> disconnect() => _service.disconnectDevice(this);

  Future<void> activate(
    NetworkConnection connection, {
    NetworkAccessPoint? accessPoint,
  }) {
    return _service.activateConnection(
      connection,
      device: this,
      accessPoint: accessPoint,
    );
  }

  Future<NetworkConnection?> connectTo(
    NetworkAccessPoint accessPoint, {
    String? password,
    WifiSecurity? security,
    String? identity,
    String? phase2Auth,
  }) {
    return _service.connectToAccessPoint(
      accessPoint,
      password: password,
      security: security,
      identity: identity,
      phase2Auth: phase2Auth,
      device: this,
    );
  }
}

class NetworkConnection {
  final NetworkService _service;
  final String path;
  final String id;
  final String uuid;
  final String type;
  final NetworkConnectionState state;
  final String? activeConnectionPath;
  final List<String> devices;
  final bool autoconnect;
  final String? interfaceName;
  final bool isWifi;
  final String? ssid;
  final bool isVpn;
  final String? ipv4Method;
  final String? ipv6Method;

  const NetworkConnection.internal({
    required NetworkService service,
    required this.path,
    required this.id,
    required this.uuid,
    required this.type,
    required this.state,
    required this.activeConnectionPath,
    required this.devices,
    required this.autoconnect,
    required this.interfaceName,
    required this.isWifi,
    required this.ssid,
    required this.isVpn,
    required this.ipv4Method,
    required this.ipv6Method,
  }) : _service = service;

  String get objectPath => path;

  DBusRemoteObject get rawObject => _service.remoteFor(path);

  bool get isActive => state == NetworkConnectionState.activated;

  Future<void> activate({
    NetworkDevice? device,
    NetworkAccessPoint? accessPoint,
  }) {
    return _service.activateConnection(
      this,
      device: device,
      accessPoint: accessPoint,
    );
  }

  Future<void> deactivate() => _service.deactivateConnection(this);

  Future<void> forget() => _service.forgetConnection(this);

  Future<void> setAutoconnect(bool autoconnect) =>
      _service.setConnectionAutoconnect(this, autoconnect);
}

class NetworkManagerInfo {
  final NetworkState state;
  final NetworkConnectivity connectivity;
  final bool networkingEnabled;
  final bool wirelessEnabled;
  final bool wirelessHardwareEnabled;
  final bool wwanEnabled;
  final bool wwanHardwareEnabled;
  final String? primaryConnectionPath;
  final String? activatingConnectionPath;
  final NetworkMetered metered;
  final String? version;
  final bool startup;

  const NetworkManagerInfo({
    required this.state,
    required this.connectivity,
    required this.networkingEnabled,
    required this.wirelessEnabled,
    required this.wirelessHardwareEnabled,
    required this.wwanEnabled,
    required this.wwanHardwareEnabled,
    required this.primaryConnectionPath,
    required this.activatingConnectionPath,
    required this.metered,
    required this.version,
    required this.startup,
  });

  factory NetworkManagerInfo.fromNative(Map<String, Object?> values) {
    return NetworkManagerInfo(
      state: networkStateFromValue(nativeInt(values['State'])),
      connectivity:
          networkConnectivityFromValue(nativeInt(values['Connectivity'])),
      networkingEnabled: nativeBool(values['NetworkingEnabled']) ?? false,
      wirelessEnabled: nativeBool(values['WirelessEnabled']) ?? false,
      wirelessHardwareEnabled:
          nativeBool(values['WirelessHardwareEnabled']) ?? false,
      wwanEnabled: nativeBool(values['WwanEnabled']) ?? false,
      wwanHardwareEnabled: nativeBool(values['WwanHardwareEnabled']) ?? false,
      primaryConnectionPath: nativeString(values['PrimaryConnection']),
      activatingConnectionPath: nativeString(values['ActivatingConnection']),
      metered: networkMeteredFromValue(nativeInt(values['Metered'])),
      version: nativeString(values['Version']),
      startup: nativeBool(values['Startup']) ?? false,
    );
  }

  bool get isConnected =>
      state == NetworkState.connectedLocal ||
      state == NetworkState.connectedSite ||
      state == NetworkState.connectedGlobal;
}

class NetworkSnapshot {
  final NetworkManagerInfo? info;
  final List<NetworkDevice> devices;
  final List<NetworkConnection> connections;

  const NetworkSnapshot({
    required this.info,
    required this.devices,
    required this.connections,
  });

  const NetworkSnapshot.empty()
      : info = null,
        devices = const [],
        connections = const [];

  List<NetworkAccessPoint> get accessPoints =>
      devices.expand((device) => device.accessPoints).toList(growable: false);

  NetworkDevice? get wifiDevice {
    for (final device in devices) {
      if (device.isWifi) return device;
    }
    return null;
  }
}
