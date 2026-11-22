import 'package:dbus/dbus.dart';

import '../core/dbus_values.dart';
import 'upower_service.dart';

enum UPowerDeviceType {
  unknown,
  linePower,
  battery,
  ups,
  monitor,
  mouse,
  keyboard,
  pda,
  phone,
  mediaPlayer,
  tablet,
  computer,
  gamingInput,
  pen,
  touchpad,
  modem,
  network,
  headset,
  speakers,
  headphones,
  video,
  other,
  bluetooth,
  wearable,
  printer,
  scanner,
  camera,
}

UPowerDeviceType upowerDeviceTypeFromValue(int? value) {
  return switch (value) {
    1 => UPowerDeviceType.linePower,
    2 => UPowerDeviceType.battery,
    3 => UPowerDeviceType.ups,
    4 => UPowerDeviceType.monitor,
    5 => UPowerDeviceType.mouse,
    6 => UPowerDeviceType.keyboard,
    7 => UPowerDeviceType.pda,
    8 => UPowerDeviceType.phone,
    9 => UPowerDeviceType.mediaPlayer,
    10 => UPowerDeviceType.tablet,
    11 => UPowerDeviceType.computer,
    12 => UPowerDeviceType.gamingInput,
    13 => UPowerDeviceType.pen,
    14 => UPowerDeviceType.touchpad,
    15 => UPowerDeviceType.modem,
    16 => UPowerDeviceType.network,
    17 => UPowerDeviceType.headset,
    18 => UPowerDeviceType.speakers,
    19 => UPowerDeviceType.headphones,
    20 => UPowerDeviceType.video,
    21 => UPowerDeviceType.other,
    22 => UPowerDeviceType.bluetooth,
    23 => UPowerDeviceType.wearable,
    24 => UPowerDeviceType.printer,
    25 => UPowerDeviceType.scanner,
    26 => UPowerDeviceType.camera,
    _ => UPowerDeviceType.unknown,
  };
}

enum UPowerState {
  unknown,
  charging,
  discharging,
  empty,
  fullyCharged,
  pendingCharge,
  pendingDischarge,
}

UPowerState upowerStateFromValue(int? value) {
  return switch (value) {
    1 => UPowerState.charging,
    2 => UPowerState.discharging,
    3 => UPowerState.empty,
    4 => UPowerState.fullyCharged,
    5 => UPowerState.pendingCharge,
    6 => UPowerState.pendingDischarge,
    _ => UPowerState.unknown,
  };
}

enum UPowerBatteryLevel {
  unknown,
  none,
  low,
  critical,
  normal,
  high,
  full,
}

UPowerBatteryLevel upowerBatteryLevelFromValue(int? value) {
  return switch (value) {
    1 => UPowerBatteryLevel.none,
    2 => UPowerBatteryLevel.low,
    3 => UPowerBatteryLevel.critical,
    4 => UPowerBatteryLevel.normal,
    5 => UPowerBatteryLevel.high,
    6 => UPowerBatteryLevel.full,
    _ => UPowerBatteryLevel.unknown,
  };
}

enum UPowerWarningLevel {
  unknown,
  none,
  discharging,
  low,
  critical,
  action,
}

UPowerWarningLevel upowerWarningLevelFromValue(int? value) {
  return switch (value) {
    1 => UPowerWarningLevel.none,
    2 => UPowerWarningLevel.discharging,
    3 => UPowerWarningLevel.low,
    4 => UPowerWarningLevel.critical,
    5 => UPowerWarningLevel.action,
    _ => UPowerWarningLevel.unknown,
  };
}

enum UPowerTechnology {
  unknown,
  lithiumIon,
  lithiumPolymer,
  lithiumIronPhosphate,
  leadAcid,
  nickelCadmium,
  nickelMetalHydride,
}

UPowerTechnology upowerTechnologyFromValue(int? value) {
  return switch (value) {
    1 => UPowerTechnology.lithiumIon,
    2 => UPowerTechnology.lithiumPolymer,
    3 => UPowerTechnology.lithiumIronPhosphate,
    4 => UPowerTechnology.leadAcid,
    5 => UPowerTechnology.nickelCadmium,
    6 => UPowerTechnology.nickelMetalHydride,
    _ => UPowerTechnology.unknown,
  };
}

class UPowerDeviceInfo {
  final String path;
  final String? nativePath;
  final String? vendor;
  final String? model;
  final String? serial;
  final int? updateTime;
  final UPowerDeviceType type;
  final bool powerSupply;
  final bool hasHistory;
  final bool hasStatistics;
  final bool online;
  final double energy;
  final double energyEmpty;
  final double energyFull;
  final double energyFullDesign;
  final double energyRate;
  final double voltage;
  final int? chargeCycles;
  final double luminosity;
  final int? timeToEmpty;
  final int? timeToFull;
  final double percentage;
  final double temperature;
  final bool isPresent;
  final UPowerState state;
  final bool isRechargeable;
  final double capacity;
  final UPowerTechnology technology;
  final UPowerWarningLevel warningLevel;
  final UPowerBatteryLevel batteryLevel;
  final String? iconName;
  final int? chargeStartThreshold;
  final int? chargeEndThreshold;
  final bool chargeThresholdEnabled;
  final bool chargeThresholdSupported;
  final int? chargeThresholdSettingsSupported;

  const UPowerDeviceInfo({
    required this.path,
    this.nativePath,
    this.vendor,
    this.model,
    this.serial,
    this.updateTime,
    this.type = UPowerDeviceType.unknown,
    this.powerSupply = false,
    this.hasHistory = false,
    this.hasStatistics = false,
    this.online = false,
    this.energy = 0,
    this.energyEmpty = 0,
    this.energyFull = 0,
    this.energyFullDesign = 0,
    this.energyRate = 0,
    this.voltage = 0,
    this.chargeCycles,
    this.luminosity = 0,
    this.timeToEmpty,
    this.timeToFull,
    this.percentage = 0,
    this.temperature = 0,
    this.isPresent = false,
    this.state = UPowerState.unknown,
    this.isRechargeable = false,
    this.capacity = 0,
    this.technology = UPowerTechnology.unknown,
    this.warningLevel = UPowerWarningLevel.unknown,
    this.batteryLevel = UPowerBatteryLevel.unknown,
    this.iconName,
    this.chargeStartThreshold,
    this.chargeEndThreshold,
    this.chargeThresholdEnabled = false,
    this.chargeThresholdSupported = false,
    this.chargeThresholdSettingsSupported,
  });

  factory UPowerDeviceInfo.fromNative(
    String path,
    Map<String, Object?> values,
  ) {
    return UPowerDeviceInfo(
      path: path,
      nativePath: nativeString(values['NativePath']),
      vendor: nativeString(values['Vendor']),
      model: nativeString(values['Model']),
      serial: nativeString(values['Serial']),
      updateTime: nativeInt(values['UpdateTime']),
      type: upowerDeviceTypeFromValue(nativeInt(values['Type'])),
      powerSupply: nativeBool(values['PowerSupply']) ?? false,
      hasHistory: nativeBool(values['HasHistory']) ?? false,
      hasStatistics: nativeBool(values['HasStatistics']) ?? false,
      online: nativeBool(values['Online']) ?? false,
      energy: nativeDouble(values['Energy']) ?? 0,
      energyEmpty: nativeDouble(values['EnergyEmpty']) ?? 0,
      energyFull: nativeDouble(values['EnergyFull']) ?? 0,
      energyFullDesign: nativeDouble(values['EnergyFullDesign']) ?? 0,
      energyRate: nativeDouble(values['EnergyRate']) ?? 0,
      voltage: nativeDouble(values['Voltage']) ?? 0,
      chargeCycles: nativeInt(values['ChargeCycles']),
      luminosity: nativeDouble(values['Luminosity']) ?? 0,
      timeToEmpty: nativeInt(values['TimeToEmpty']),
      timeToFull: nativeInt(values['TimeToFull']),
      percentage: nativeDouble(values['Percentage']) ?? 0,
      temperature: nativeDouble(values['Temperature']) ?? 0,
      isPresent: nativeBool(values['IsPresent']) ?? false,
      state: upowerStateFromValue(nativeInt(values['State'])),
      isRechargeable: nativeBool(values['IsRechargeable']) ?? false,
      capacity: nativeDouble(values['Capacity']) ?? 0,
      technology: upowerTechnologyFromValue(nativeInt(values['Technology'])),
      warningLevel: upowerWarningLevelFromValue(
        nativeInt(values['WarningLevel']),
      ),
      batteryLevel: upowerBatteryLevelFromValue(
        nativeInt(values['BatteryLevel']),
      ),
      iconName: nativeString(values['IconName']),
      chargeStartThreshold: nativeInt(values['ChargeStartThreshold']),
      chargeEndThreshold: nativeInt(values['ChargeEndThreshold']),
      chargeThresholdEnabled:
          nativeBool(values['ChargeThresholdEnabled']) ?? false,
      chargeThresholdSupported:
          nativeBool(values['ChargeThresholdSupported']) ?? false,
      chargeThresholdSettingsSupported:
          nativeInt(values['ChargeThresholdSettingsSupported']),
    );
  }

  bool get isBattery => type == UPowerDeviceType.battery;

  bool get isCharging => state == UPowerState.charging;

  bool get isDischarging => state == UPowerState.discharging;

  Duration? get timeToEmptyDuration => timeToEmpty == null || timeToEmpty! <= 0
      ? null
      : Duration(seconds: timeToEmpty!);

  Duration? get timeToFullDuration => timeToFull == null || timeToFull! <= 0
      ? null
      : Duration(seconds: timeToFull!);
}

class UPowerDevice {
  final UPowerService _service;
  final UPowerDeviceInfo info;

  const UPowerDevice.internal(this._service, this.info);

  String get path => info.path;

  String get objectPath => info.path;

  DBusRemoteObject get rawObject => _service.remoteFor(info.path);

  Future<void> refresh() => _service.refresh();

  Future<List<UPowerHistoryPoint>> getHistory({
    String type = 'charge',
    int timespan = 0,
    int resolution = 0,
  }) {
    return _service.getHistory(
      path,
      type: type,
      timespan: timespan,
      resolution: resolution,
    );
  }

  Future<List<UPowerStatisticPoint>> getStatistics(String type) {
    return _service.getStatistics(path, type);
  }

  Future<void> enableChargeThreshold(bool enabled) {
    return _service.enableChargeThreshold(path, enabled);
  }
}

class UPowerHistoryPoint {
  final Duration time;
  final double value;
  final UPowerState state;

  const UPowerHistoryPoint({
    required this.time,
    required this.value,
    required this.state,
  });
}

class UPowerStatisticPoint {
  final double value;
  final double time;

  const UPowerStatisticPoint({required this.value, required this.time});
}

class UPowerManagerInfo {
  final String? daemonVersion;
  final bool lidIsClosed;
  final bool lidIsPresent;
  final bool onBattery;
  final String? criticalAction;

  const UPowerManagerInfo({
    this.daemonVersion,
    this.lidIsClosed = false,
    this.lidIsPresent = false,
    this.onBattery = false,
    this.criticalAction,
  });

  factory UPowerManagerInfo.fromNative(
    Map<String, Object?> values, {
    String? criticalAction,
  }) {
    return UPowerManagerInfo(
      daemonVersion: nativeString(values['DaemonVersion']),
      lidIsClosed: nativeBool(values['LidIsClosed']) ?? false,
      lidIsPresent: nativeBool(values['LidIsPresent']) ?? false,
      onBattery: nativeBool(values['OnBattery']) ?? false,
      criticalAction: criticalAction,
    );
  }
}

class UPowerSnapshot {
  final UPowerManagerInfo? info;
  final List<UPowerDevice> devices;
  final UPowerDevice? displayDevice;
  final List<UPowerDevice> keyboardBacklights;

  const UPowerSnapshot({
    required this.info,
    required this.devices,
    required this.displayDevice,
    required this.keyboardBacklights,
  });

  const UPowerSnapshot.empty()
      : info = null,
        devices = const [],
        displayDevice = null,
        keyboardBacklights = const [];

  UPowerDevice? get battery {
    for (final device in devices) {
      if (device.info.isBattery && device.info.isPresent) return device;
    }
    return null;
  }
}
