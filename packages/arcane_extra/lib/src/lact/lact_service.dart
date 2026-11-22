import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../core/dbus_values.dart';

class LactDevice {
  final String id;
  final String? name;
  final String deviceType;

  const LactDevice({
    required this.id,
    required this.name,
    required this.deviceType,
  });

  factory LactDevice.fromJson(Map<String, Object?> json) {
    return LactDevice(
      id: nativeString(json['id']) ?? '',
      name: nativeString(json['name']),
      deviceType: nativeString(json['device_type']) ?? 'dedicated',
    );
  }
}

class LactTemperature {
  final double? current;
  final double? max;
  final double? min;
  final double? critical;
  final bool primary;

  const LactTemperature({
    required this.current,
    required this.max,
    required this.min,
    required this.critical,
    required this.primary,
  });

  factory LactTemperature.fromJson(Map<String, Object?> json) {
    return LactTemperature(
      current: nativeDouble(json['current']),
      max: nativeDouble(json['max']),
      min: nativeDouble(json['min']),
      critical: nativeDouble(json['crit'] ?? json['critical']),
      primary: nativeBool(json['primary']) ?? true,
    );
  }
}

class LactFanStats {
  final bool controlEnabled;
  final String? controlMode;
  final double? staticSpeed;
  final int? pwmCurrent;
  final int? speedCurrent;
  final int? speedMax;
  final int? speedMin;
  final int? pwmMax;
  final int? pwmMin;
  final Map<int, double> curve;

  const LactFanStats({
    required this.controlEnabled,
    required this.controlMode,
    required this.staticSpeed,
    required this.pwmCurrent,
    required this.speedCurrent,
    required this.speedMax,
    required this.speedMin,
    required this.pwmMax,
    required this.pwmMin,
    required this.curve,
  });

  double? get percent {
    final pwm = pwmCurrent;
    return pwm == null ? null : (pwm / 255 * 100).roundToDouble();
  }

  factory LactFanStats.fromJson(Map<String, Object?> json) {
    final curve = <int, double>{};
    final rawCurve = json['curve'];
    if (rawCurve is Map) {
      for (final entry in rawCurve.entries) {
        final key = int.tryParse('${entry.key}');
        final value = nativeDouble(entry.value);
        if (key != null && value != null) curve[key] = value;
      }
    }
    return LactFanStats(
      controlEnabled: nativeBool(json['control_enabled']) ?? false,
      controlMode: nativeString(json['control_mode']),
      staticSpeed: nativeDouble(json['static_speed']),
      pwmCurrent: nativeInt(json['pwm_current']),
      speedCurrent: nativeInt(json['speed_current']),
      speedMax: nativeInt(json['speed_max']),
      speedMin: nativeInt(json['speed_min']),
      pwmMax: nativeInt(json['pwm_max']),
      pwmMin: nativeInt(json['pwm_min']),
      curve: curve,
    );
  }
}

class LactClockStats {
  final int? gpu;
  final int? targetGpu;
  final int? vram;
  final Map<String, int> sensors;

  const LactClockStats({
    required this.gpu,
    required this.targetGpu,
    required this.vram,
    required this.sensors,
  });

  factory LactClockStats.fromJson(Map<String, Object?> json) {
    final sensors = <String, int>{};
    final rawSensors = json['sensors'];
    if (rawSensors is Map) {
      for (final entry in rawSensors.entries) {
        final value = nativeInt(entry.value);
        if (value != null) sensors['${entry.key}'] = value;
      }
    }
    return LactClockStats(
      gpu: nativeInt(json['gpu_clockspeed']),
      targetGpu: nativeInt(
        json['target_gpu_clockspeed'] ?? json['current_gfxclk'],
      ),
      vram: nativeInt(json['vram_clockspeed']),
      sensors: sensors,
    );
  }
}

class LactVoltageStats {
  final int? gpu;
  final Map<String, int> sensors;

  const LactVoltageStats({required this.gpu, required this.sensors});

  factory LactVoltageStats.fromJson(Map<String, Object?> json) {
    final sensors = <String, int>{};
    final rawSensors = json['sensors'];
    if (rawSensors is Map) {
      for (final entry in rawSensors.entries) {
        final value = nativeInt(entry.value);
        if (value != null) sensors['${entry.key}'] = value;
      }
    }
    return LactVoltageStats(gpu: nativeInt(json['gpu']), sensors: sensors);
  }
}

class LactVramStats {
  final int? total;
  final int? used;
  final int? gttTotalUsable;
  final int? gttUsed;

  const LactVramStats({
    required this.total,
    required this.used,
    required this.gttTotalUsable,
    required this.gttUsed,
  });

  factory LactVramStats.fromJson(Map<String, Object?> json) {
    return LactVramStats(
      total: nativeInt(json['total']),
      used: nativeInt(json['used']),
      gttTotalUsable: nativeInt(json['gtt_total_usable']),
      gttUsed: nativeInt(json['gtt_used']),
    );
  }
}

class LactPowerStats {
  final double? average;
  final double? current;
  final double? capCurrent;
  final double? capMax;
  final double? capMin;
  final double? capDefault;
  final Map<String, double> sensors;

  const LactPowerStats({
    required this.average,
    required this.current,
    required this.capCurrent,
    required this.capMax,
    required this.capMin,
    required this.capDefault,
    required this.sensors,
  });

  factory LactPowerStats.fromJson(Map<String, Object?> json) {
    final sensors = <String, double>{};
    final rawSensors = json['sensors'];
    if (rawSensors is Map) {
      for (final entry in rawSensors.entries) {
        final value = nativeDouble(entry.value);
        if (value != null) sensors['${entry.key}'] = value;
      }
    }
    return LactPowerStats(
      average: nativeDouble(json['average']),
      current: nativeDouble(json['current']),
      capCurrent: nativeDouble(json['cap_current']),
      capMax: nativeDouble(json['cap_max']),
      capMin: nativeDouble(json['cap_min']),
      capDefault: nativeDouble(json['cap_default']),
      sensors: sensors,
    );
  }
}

class LactDeviceStats {
  final LactFanStats fan;
  final LactClockStats clockspeed;
  final LactVoltageStats voltage;
  final LactVramStats vram;
  final LactPowerStats power;
  final Map<String, LactTemperature> temps;
  final int? busyPercent;
  final String? performanceLevel;
  final Map<String, Object?> raw;

  const LactDeviceStats({
    required this.fan,
    required this.clockspeed,
    required this.voltage,
    required this.vram,
    required this.power,
    required this.temps,
    required this.busyPercent,
    required this.performanceLevel,
    required this.raw,
  });

  factory LactDeviceStats.fromJson(Map<String, Object?> json) {
    final temps = <String, LactTemperature>{};
    final rawTemps = json['temps'];
    if (rawTemps is Map) {
      for (final entry in rawTemps.entries) {
        final value = entry.value;
        if (value is Map) {
          temps['${entry.key}'] = LactTemperature.fromJson(
            value.map((key, item) => MapEntry('$key', item)),
          );
        }
      }
    }
    return LactDeviceStats(
      fan: LactFanStats.fromJson(nativeStringMap(json['fan'])),
      clockspeed: LactClockStats.fromJson(
        nativeStringMap(json['clockspeed']),
      ),
      voltage: LactVoltageStats.fromJson(nativeStringMap(json['voltage'])),
      vram: LactVramStats.fromJson(nativeStringMap(json['vram'])),
      power: LactPowerStats.fromJson(nativeStringMap(json['power'])),
      temps: temps,
      busyPercent: nativeInt(json['busy_percent']),
      performanceLevel: nativeString(json['performance_level']),
      raw: json,
    );
  }
}

class LactDeviceInfo {
  final String driver;
  final String? vbiosVersion;
  final String? deviceName;
  final String? vendor;
  final String? model;
  final String? subsystemVendor;
  final String? subsystemModel;
  final Map<String, Object?> raw;

  const LactDeviceInfo({
    required this.driver,
    required this.vbiosVersion,
    required this.deviceName,
    required this.vendor,
    required this.model,
    required this.subsystemVendor,
    required this.subsystemModel,
    required this.raw,
  });

  factory LactDeviceInfo.fromJson(Map<String, Object?> json) {
    final pciInfo = nativeStringMap(json['pci_info']);
    final devicePci = nativeStringMap(pciInfo['device_pci_info']);
    final subsystemPci = nativeStringMap(pciInfo['subsystem_pci_info']);
    final drmInfo = nativeStringMap(json['drm_info']);
    return LactDeviceInfo(
      driver: nativeString(json['driver']) ?? '',
      vbiosVersion: nativeString(json['vbios_version']),
      deviceName: nativeString(drmInfo['device_name']),
      vendor: nativeString(devicePci['vendor']),
      model: nativeString(devicePci['model']),
      subsystemVendor: nativeString(subsystemPci['vendor']),
      subsystemModel: nativeString(subsystemPci['model']),
      raw: json,
    );
  }
}

class LactClocksInfo {
  final int? maxSclk;
  final int? maxMclk;
  final int? maxVoltage;
  final Map<String, Object?> table;
  final Map<String, Object?> raw;

  const LactClocksInfo({
    required this.maxSclk,
    required this.maxMclk,
    required this.maxVoltage,
    required this.table,
    required this.raw,
  });

  factory LactClocksInfo.fromJson(Map<String, Object?> json) {
    return LactClocksInfo(
      maxSclk: nativeInt(json['max_sclk']),
      maxMclk: nativeInt(json['max_mclk']),
      maxVoltage: nativeInt(json['max_voltage']),
      table: nativeStringMap(json['table']),
      raw: json,
    );
  }
}

class LactService {
  LactService({String socketPath = '/run/lactd.sock'})
      : socketPath = socketPath;

  final String socketPath;
  final List<Completer<Object?>> _pending = [];
  final List<int> _buffer = [];

  Socket? _socket;
  StreamSubscription<List<int>>? _subscription;
  bool _started = false;
  Object? _lastError;

  bool get isAvailable => File(socketPath).existsSync();

  bool get isConnected => _socket != null;

  Object? get lastError => _lastError;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    if (!isAvailable) return;
    await _connect();
  }

  Future<void> _connect() async {
    try {
      final socket = await Socket.connect(
        InternetAddress(socketPath, type: InternetAddressType.unix),
        0,
      );
      _socket = socket;
      _lastError = null;
      _subscription = socket.listen(
        _handleData,
        onError: _handleError,
        onDone: _handleDone,
        cancelOnError: false,
      );
    } on Exception catch (error) {
      _lastError = error;
      _socket = null;
    }
  }

  void _handleData(List<int> data) {
    _buffer.addAll(data);
    while (true) {
      final newline = _buffer.indexOf(10);
      if (newline < 0) return;
      final line = utf8.decode(_buffer.sublist(0, newline));
      _buffer.removeRange(0, newline + 1);
      if (line.trim().isEmpty) continue;
      _handleLine(line);
    }
  }

  void _handleLine(String line) {
    Map<String, Object?> json;
    try {
      final decoded = jsonDecode(line);
      if (decoded is! Map) return;
      json = decoded.map((key, value) => MapEntry('$key', value));
    } on FormatException catch (error) {
      _failPending(LactException('Invalid lactd response: $error'));
      return;
    }
    final status = nativeString(json['status']) ?? '';
    final data = json['data'];
    if (_pending.isEmpty) return;
    final completer = _pending.removeAt(0);
    if (status == 'ok') {
      completer.complete(data);
    } else {
      completer.completeError(LactException('$data'));
    }
  }

  void _handleError(Object error, StackTrace stackTrace) {
    _lastError = error;
    _failPending(LactException('lactd socket error: $error'));
  }

  void _handleDone() {
    _socket = null;
    _failPending(LactException('lactd socket closed'));
  }

  void _failPending(LactException error) {
    while (_pending.isNotEmpty) {
      _pending.removeAt(0).completeError(error);
    }
  }

  Future<Object?> _send(String command, [Map<String, Object?>? args]) async {
    if (_socket == null) {
      if (!_started) await start();
      if (_socket == null && isAvailable) await _connect();
    }
    final socket = _socket;
    if (socket == null) {
      throw LactException('lactd is not available at "$socketPath"');
    }
    final completer = Completer<Object?>();
    _pending.add(completer);
    final payload = <String, Object?>{'command': command};
    if (args != null) payload['args'] = args;
    socket.add(utf8.encode('${jsonEncode(payload)}\n'));
    await socket.flush();
    return completer.future;
  }

  Future<void> ping() async {
    await _send('ping');
  }

  Future<Map<String, Object?>> systemInfo() async {
    final data = await _send('system_info');
    return nativeStringMap(data);
  }

  Future<List<LactDevice>> listDevices() async {
    final data = await _send('list_devices');
    if (data is! List) return const [];
    return data
        .whereType<Map>()
        .map(
          (item) => LactDevice.fromJson(
            item.map((key, value) => MapEntry('$key', value)),
          ),
        )
        .toList();
  }

  Future<LactDeviceInfo> deviceInfo(String id) async {
    final data = await _send('device_info', {'id': id});
    return LactDeviceInfo.fromJson(nativeStringMap(data));
  }

  Future<LactDeviceStats> deviceStats(String id) async {
    final data = await _send('device_stats', {'id': id});
    return LactDeviceStats.fromJson(nativeStringMap(data));
  }

  Future<LactClocksInfo> deviceClocksInfo(String id) async {
    final data = await _send('device_clocks_info', {'id': id});
    return LactClocksInfo.fromJson(nativeStringMap(data));
  }

  Future<Object?> devicePowerProfileModes(String id) =>
      _send('device_power_profile_modes', {'id': id});

  Future<Map<String, Object?>> gpuConfig(String id) async {
    final data = await _send('get_gpu_config', {'id': id});
    return nativeStringMap(data);
  }

  Future<void> setGpuConfig(String id, Map<String, Object?> config) async {
    await _send('set_gpu_config', {'id': id, 'config': config});
  }

  Future<void> confirmPendingConfig({bool confirm = true}) async {
    await _send('confirm_pending_config', {
      'command': confirm ? 'confirm' : 'revert',
    });
  }

  Future<void> setPowerCap(String id, double? cap) async {
    await _send('set_power_cap', {'id': id, 'cap': cap});
  }

  Future<void> setPerformanceLevel(String id, String level) async {
    await _send('set_performance_level', {
      'id': id,
      'performance_level': level,
    });
  }

  Future<void> setFanControl(
    String id, {
    required bool enabled,
    String? mode,
    double? staticSpeed,
    Map<int, double>? curve,
    Map<String, Object?> pmfw = const {},
    int? spindownDelayMs,
    int? changeThreshold,
  }) async {
    await _send('set_fan_control', {
      'id': id,
      'enabled': enabled,
      if (mode != null) 'mode': mode,
      if (staticSpeed != null) 'static_speed': staticSpeed,
      if (curve != null) 'curve': curve,
      'pmfw': pmfw,
      if (spindownDelayMs != null) 'spindown_delay_ms': spindownDelayMs,
      if (changeThreshold != null) 'change_threshold': changeThreshold,
    });
  }

  Future<void> setClocksValue(
    String id,
    String type,
    int? value,
  ) async {
    await _send('set_clocks_value', {
      'id': id,
      'command': {'type': type, 'value': value},
    });
  }

  Future<void> stop() async {
    _started = false;
    await _subscription?.cancel();
    _subscription = null;
    await _socket?.close();
    _socket = null;
    _buffer.clear();
    _failPending(LactException('lact client stopped'));
  }

  Future<void> dispose() => stop();
}

class LactException implements Exception {
  final String message;

  const LactException(this.message);

  @override
  String toString() => 'LactException: $message';
}
