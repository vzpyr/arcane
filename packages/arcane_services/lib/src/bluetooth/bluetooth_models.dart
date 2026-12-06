import 'dart:typed_data';

import '../core/dbus_values.dart';

class BluetoothAdapterInfo {
  final String path;
  final String address;
  final String addressType;
  final String? name;
  final String? alias;
  final int? adapterClass;
  final bool powered;
  final bool discoverable;
  final int discoverableTimeout;
  final bool pairable;
  final int pairableTimeout;
  final bool discovering;
  final List<String> uuids;
  final String? modalias;
  final List<String> roles;
  final String? powerState;
  final bool connectable;
  final int? version;
  final int? manufacturer;

  const BluetoothAdapterInfo({
    required this.path,
    required this.address,
    required this.addressType,
    this.name,
    this.alias,
    this.adapterClass,
    this.powered = false,
    this.discoverable = false,
    this.discoverableTimeout = 0,
    this.pairable = false,
    this.pairableTimeout = 0,
    this.discovering = false,
    this.uuids = const [],
    this.modalias,
    this.roles = const [],
    this.powerState,
    this.connectable = false,
    this.version,
    this.manufacturer,
  });

  factory BluetoothAdapterInfo.fromNative(
    String path,
    Map<String, Object?> values,
  ) {
    return BluetoothAdapterInfo(
      path: path,
      address: nativeString(values['Address']) ?? '',
      addressType: nativeString(values['AddressType']) ?? '',
      name: nativeString(values['Name']),
      alias: nativeString(values['Alias']),
      adapterClass: nativeInt(values['Class']),
      powered: nativeBool(values['Powered']) ?? false,
      discoverable: nativeBool(values['Discoverable']) ?? false,
      discoverableTimeout: nativeInt(values['DiscoverableTimeout']) ?? 0,
      pairable: nativeBool(values['Pairable']) ?? false,
      pairableTimeout: nativeInt(values['PairableTimeout']) ?? 0,
      discovering: nativeBool(values['Discovering']) ?? false,
      uuids: nativeStringList(values['UUIDs']),
      modalias: nativeString(values['Modalias']),
      roles: nativeStringList(values['Roles']),
      powerState: nativeString(values['PowerState']),
      connectable: nativeBool(values['Connectable']) ?? false,
      version: nativeInt(values['Version']),
      manufacturer: nativeInt(values['Manufacturer']),
    );
  }

  String get displayName => alias ?? name ?? address;
}

class BluetoothDeviceInfo {
  final String path;
  final String address;
  final String addressType;
  final String? name;
  final String? alias;
  final int? deviceClass;
  final String? icon;
  final bool paired;
  final bool bonded;
  final bool trusted;
  final bool blocked;
  final bool legacyPairing;
  final bool connected;
  final List<String> uuids;
  final String? modalias;
  final int? rssi;
  final int? txPower;
  final String? adapterPath;
  final bool servicesResolved;
  final bool wakeAllowed;
  final int? batteryPercentage;
  final Map<int, Uint8List> manufacturerData;
  final Map<String, Uint8List> serviceData;
  final Map<int, Uint8List> advertisingData;
  final List<int> advertisingFlags;

  const BluetoothDeviceInfo({
    required this.path,
    required this.address,
    required this.addressType,
    this.name,
    this.alias,
    this.deviceClass,
    this.icon,
    this.paired = false,
    this.bonded = false,
    this.trusted = false,
    this.blocked = false,
    this.legacyPairing = false,
    this.connected = false,
    this.uuids = const [],
    this.modalias,
    this.rssi,
    this.txPower,
    this.adapterPath,
    this.servicesResolved = false,
    this.wakeAllowed = false,
    this.batteryPercentage,
    this.manufacturerData = const {},
    this.serviceData = const {},
    this.advertisingData = const {},
    this.advertisingFlags = const [],
  });

  factory BluetoothDeviceInfo.fromNative(
    String path,
    Map<String, Object?> values, {
    int? batteryPercentage,
  }) {
    return BluetoothDeviceInfo(
      path: path,
      address: nativeString(values['Address']) ?? '',
      addressType: nativeString(values['AddressType']) ?? '',
      name: nativeString(values['Name']),
      alias: nativeString(values['Alias']),
      deviceClass: nativeInt(values['Class']),
      icon: nativeString(values['Icon']),
      paired: nativeBool(values['Paired']) ?? false,
      bonded: nativeBool(values['Bonded']) ?? false,
      trusted: nativeBool(values['Trusted']) ?? false,
      blocked: nativeBool(values['Blocked']) ?? false,
      legacyPairing: nativeBool(values['LegacyPairing']) ?? false,
      connected: nativeBool(values['Connected']) ?? false,
      uuids: nativeStringList(values['UUIDs']),
      modalias: nativeString(values['Modalias']),
      rssi: nativeInt(values['RSSI']),
      txPower: nativeInt(values['TxPower']),
      adapterPath: nativeString(values['Adapter']),
      servicesResolved: nativeBool(values['ServicesResolved']) ?? false,
      wakeAllowed: nativeBool(values['WakeAllowed']) ?? false,
      batteryPercentage: batteryPercentage,
      manufacturerData: nativeIntBytesMap(values['ManufacturerData']),
      serviceData: nativeStringBytesMap(values['ServiceData']),
      advertisingData: nativeIntBytesMap(values['AdvertisingData']),
      advertisingFlags: List.unmodifiable(
        nativeByteList(values['AdvertisingFlags']),
      ),
    );
  }

  BluetoothDeviceInfo copyWith({
    int? batteryPercentage,
    bool clearBattery = false,
  }) {
    return BluetoothDeviceInfo(
      path: path,
      address: address,
      addressType: addressType,
      name: name,
      alias: alias,
      deviceClass: deviceClass,
      icon: icon,
      paired: paired,
      bonded: bonded,
      trusted: trusted,
      blocked: blocked,
      legacyPairing: legacyPairing,
      connected: connected,
      uuids: uuids,
      modalias: modalias,
      rssi: rssi,
      txPower: txPower,
      adapterPath: adapterPath,
      servicesResolved: servicesResolved,
      wakeAllowed: wakeAllowed,
      batteryPercentage:
          clearBattery ? null : batteryPercentage ?? this.batteryPercentage,
      manufacturerData: manufacturerData,
      serviceData: serviceData,
      advertisingData: advertisingData,
      advertisingFlags: advertisingFlags,
    );
  }

  String get displayName => alias ?? name ?? address;
}

enum BluetoothAgentCapability {
  displayOnly,
  displayYesNo,
  keyboardOnly,
  keyboardDisplay,
  noInputNoOutput,
}

String bluetoothAgentCapabilityToString(BluetoothAgentCapability value) {
  return switch (value) {
    BluetoothAgentCapability.displayOnly => 'DisplayOnly',
    BluetoothAgentCapability.displayYesNo => 'DisplayYesNo',
    BluetoothAgentCapability.keyboardOnly => 'KeyboardOnly',
    BluetoothAgentCapability.keyboardDisplay => 'KeyboardDisplay',
    BluetoothAgentCapability.noInputNoOutput => 'NoInputNoOutput',
  };
}
