import 'dart:io';

class SystemInfo {
  final Map<String, String> osRelease;
  final String kernelVersion;
  final String hostname;
  final String chassisType;
  final String vendor;
  final String model;
  final String serial;
  final String cpuModel;
  final String cpuVendor;
  final int cpuCores;
  final int memoryTotalBytes;
  final Duration uptime;

  const SystemInfo({
    required this.osRelease,
    required this.kernelVersion,
    required this.hostname,
    required this.chassisType,
    required this.vendor,
    required this.model,
    required this.serial,
    required this.cpuModel,
    required this.cpuVendor,
    required this.cpuCores,
    required this.memoryTotalBytes,
    required this.uptime,
  });

  String get osName => osRelease['NAME'] ?? '';

  String get osPrettyName => osRelease['PRETTY_NAME'] ?? osName;

  String get osId => osRelease['ID'] ?? '';

  String get osVersion => osRelease['VERSION'] ?? '';

  String get osVersionId => osRelease['VERSION_ID'] ?? '';

  String get osHomeUrl => osRelease['HOME_URL'] ?? '';

  bool get isLaptop {
    return const {
      'laptop',
      'notebook',
      'portable',
      'sub-notebook',
      'convertible',
      'tablet'
    }.contains(chassisType);
  }
}

class SystemInfoService {
  SystemInfoService({String osReleasePath = '/etc/os-release'})
      : _osReleasePath = osReleasePath;

  final String _osReleasePath;
  SystemInfo? _cached;

  SystemInfo? get cached => _cached;

  Future<SystemInfo> read() async {
    final osRelease = await _parseKeyValue(_osReleasePath);
    final cpu = await _parseCpuInfo();
    final memory = await _parseMemoryTotal();
    final info = SystemInfo(
      osRelease: osRelease,
      kernelVersion: await _read('/proc/sys/kernel/osrelease'),
      hostname:
          await _readFirst(['/etc/hostname', '/proc/sys/kernel/hostname']),
      chassisType: chassisTypeName(
        int.tryParse(await _read('/sys/class/dmi/id/chassis_type')),
      ),
      vendor: await _read('/sys/class/dmi/id/sys_vendor'),
      model: await _readFirst([
        '/sys/class/dmi/id/product_name',
        '/sys/class/dmi/id/product_version',
      ]),
      serial: await _read('/sys/class/dmi/id/product_serial'),
      cpuModel: cpu.$1,
      cpuVendor: cpu.$2,
      cpuCores: cpu.$3,
      memoryTotalBytes: memory,
      uptime: await _parseUptime(),
    );
    _cached = info;
    return info;
  }

  Future<void> refresh() async {
    await read();
  }

  Future<Map<String, String>> _parseKeyValue(String path) async {
    final content = await _readRaw(path);
    final values = <String, String>{};
    for (final line in content.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
      final separator = trimmed.indexOf('=');
      if (separator <= 0) continue;
      final key = trimmed.substring(0, separator).trim();
      var value = trimmed.substring(separator + 1).trim();
      if (value.length >= 2 &&
          ((value.startsWith('"') && value.endsWith('"')) ||
              (value.startsWith("'") && value.endsWith("'")))) {
        value = value.substring(1, value.length - 1);
      }
      values[key] = value;
    }
    return values;
  }

  Future<(String, String, int)> _parseCpuInfo() async {
    final content = await _readRaw('/proc/cpuinfo');
    var model = '';
    var vendor = '';
    var cores = 0;
    for (final line in content.split('\n')) {
      final separator = line.indexOf(':');
      if (separator <= 0) continue;
      final key = line.substring(0, separator).trim();
      final value = line.substring(separator + 1).trim();
      if (key == 'processor') cores++;
      if (key == 'model name' && model.isEmpty) model = value;
      if (key == 'vendor_id' && vendor.isEmpty) vendor = value;
      if (key == 'Hardware' && model.isEmpty) model = value;
    }
    return (model, vendor, cores);
  }

  Future<int> _parseMemoryTotal() async {
    final content = await _readRaw('/proc/meminfo');
    for (final line in content.split('\n')) {
      if (!line.startsWith('MemTotal:')) continue;
      final parts = line.split(RegExp(r'\s+'));
      final kilobytes = parts.length > 1 ? int.tryParse(parts[1]) : null;
      return (kilobytes ?? 0) * 1024;
    }
    return 0;
  }

  Future<Duration> _parseUptime() async {
    final content = await _read('/proc/uptime');
    final seconds = double.tryParse(content.split(' ').first) ?? 0;
    return Duration(milliseconds: (seconds * 1000).round());
  }

  Future<String> _readFirst(List<String> paths) async {
    for (final path in paths) {
      final value = await _read(path);
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  Future<String> _read(String path) async {
    final value = await _readRaw(path);
    return value.trim();
  }

  Future<String> _readRaw(String path) async {
    try {
      return await File(path).readAsString();
    } on FileSystemException {
      return '';
    }
  }
}

String chassisTypeName(int? type) {
  return switch (type) {
    1 => 'other',
    2 => 'unknown',
    3 => 'desktop',
    4 => 'low-profile desktop',
    5 => 'pizza box',
    6 => 'mini tower',
    7 => 'tower',
    8 => 'portable',
    9 => 'laptop',
    10 => 'notebook',
    11 => 'handheld',
    12 => 'docking station',
    13 => 'all-in-one',
    14 => 'sub-notebook',
    15 => 'space-saving',
    16 => 'lunch box',
    17 => 'main server chassis',
    18 => 'expansion chassis',
    19 => 'sub-chassis',
    20 => 'bus expansion chassis',
    21 => 'peripheral chassis',
    22 => 'storage chassis',
    23 => 'rack mount chassis',
    24 => 'sealed-case pc',
    30 => 'tablet',
    31 => 'convertible',
    32 => 'detachable',
    35 => 'mini pc',
    36 => 'stick pc',
    _ => '',
  };
}
