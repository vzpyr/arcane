import 'dart:io';

class GpuInfo {
  final String path;
  final String driver;
  final String name;
  final String pciSlot;
  final int? busyPercent;
  final double? temperatureCelsius;
  final int? memoryTotalBytes;
  final int? memoryUsedBytes;

  const GpuInfo({
    required this.path,
    required this.driver,
    required this.name,
    required this.pciSlot,
    this.busyPercent,
    this.temperatureCelsius,
    this.memoryTotalBytes,
    this.memoryUsedBytes,
  });

  double? get memoryUsedPercent {
    final total = memoryTotalBytes;
    final used = memoryUsedBytes;
    if (total == null || used == null || total <= 0) return null;
    return used / total * 100;
  }
}

class GpuMonitor {
  GpuMonitor({
    String drmPath = '/sys/class/drm',
    bool resolveNames = true,
  })  : _drmPath = drmPath,
        _resolveNames = resolveNames;

  final String _drmPath;
  final bool _resolveNames;
  final Map<String, String> _resolvedNames = {};

  Future<List<GpuInfo>> read() async {
    final result = <GpuInfo>[];
    final drm = Directory(_drmPath);
    if (!await drm.exists()) return result;
    final cards = <Directory>[];
    try {
      await for (final entity in drm.list(followLinks: true)) {
        if (entity is! Directory) continue;
        final name = entity.path.split('/').last;
        if (!RegExp(r'^card\d+$').hasMatch(name)) continue;
        if (!await Directory('${entity.path}/device').exists()) continue;
        cards.add(entity);
      }
    } on FileSystemException {
      return result;
    }
    cards.sort((a, b) => a.path.compareTo(b.path));
    for (final card in cards) {
      final info = await _readCard(card.path);
      if (info != null) result.add(await _resolveName(info));
    }
    return result;
  }

  Future<GpuInfo?> _readCard(String cardPath) async {
    final devicePath = '$cardPath/device';
    final driver = await _readLinkName('$devicePath/driver');
    final uevent = await _readKeyValues('$devicePath/uevent');
    final pciSlot = uevent['PCI_SLOT_NAME'] ?? '';
    final name = await _read('$devicePath/product_name');
    final busy = int.tryParse(await _read('$devicePath/gpu_busy_percent'));
    final memoryTotal =
        int.tryParse(await _read('$devicePath/mem_info_vram_total'));
    final memoryUsed =
        int.tryParse(await _read('$devicePath/mem_info_vram_used'));
    final temperature = await _readTemperature(devicePath);
    if (driver.isEmpty && name.isEmpty && busy == null) return null;
    return GpuInfo(
      path: cardPath,
      driver: driver,
      name: name.isNotEmpty ? name : driver,
      pciSlot: pciSlot,
      busyPercent: busy,
      temperatureCelsius: temperature,
      memoryTotalBytes: memoryTotal,
      memoryUsedBytes: memoryUsed,
    );
  }

  Future<GpuInfo> _resolveName(GpuInfo gpu) async {
    if (!_resolveNames) return gpu;
    final needsResolution =
        gpu.name.trim().isEmpty || gpu.name.trim() == gpu.driver.trim();
    if (!needsResolution) return gpu;
    var resolved = _resolvedNames[gpu.path];
    if (resolved == null) {
      resolved = await _lookupName(gpu);
      if (resolved != null && resolved.isNotEmpty) {
        _resolvedNames[gpu.path] = resolved;
      }
    }
    if (resolved == null || resolved.isEmpty) return gpu;
    return GpuInfo(
      path: gpu.path,
      driver: gpu.driver,
      name: resolved,
      pciSlot: gpu.pciSlot,
      busyPercent: gpu.busyPercent,
      temperatureCelsius: gpu.temperatureCelsius,
      memoryTotalBytes: gpu.memoryTotalBytes,
      memoryUsedBytes: gpu.memoryUsedBytes,
    );
  }

  Future<String?> _lookupName(GpuInfo gpu) async {
    final deviceDirectory = '${gpu.path}/device';
    final vendor = _normalizeHex(await _read('$deviceDirectory/vendor'));
    final device = _normalizeHex(await _read('$deviceDirectory/device'));
    final revision = _normalizeHex(await _read('$deviceDirectory/revision'));
    final subVendor = _normalizeHex(
      await _read('$deviceDirectory/subsystem_vendor'),
    );
    final subDevice = _normalizeHex(
      await _read('$deviceDirectory/subsystem_device'),
    );

    if (vendor == '1002' && device.isNotEmpty && revision.isNotEmpty) {
      final amdIds = await _readFirstFile(const [
        '/usr/share/libdrm/amdgpu.ids',
      ]);
      if (amdIds != null) {
        final match = parseAmdGpuIdsName(amdIds, device, revision);
        if (match != null) return match;
      }
    }

    if (vendor == '10de' && gpu.pciSlot.isNotEmpty) {
      final nvidiaInfo = await _readFirstFile([
        '/proc/driver/nvidia/gpus/${gpu.pciSlot}/information',
      ]);
      if (nvidiaInfo != null) {
        final match = parseNvidiaModelName(nvidiaInfo);
        if (match != null) return match;
      }
    }

    if (vendor.isNotEmpty && device.isNotEmpty) {
      final pciIds = await _readFirstFile(const [
        '/usr/share/hwdata/pci.ids',
        '/usr/share/misc/pci.ids',
      ]);
      if (pciIds != null) {
        final match = parsePciIdsName(
          pciIds,
          vendor,
          device,
          subVendor: subVendor,
          subDevice: subDevice,
        );
        if (match != null) return match;
      }
    }

    return null;
  }

  Future<double?> _readTemperature(String devicePath) async {
    final hwmon = Directory('$devicePath/hwmon');
    if (!await hwmon.exists()) return null;
    try {
      await for (final entity in hwmon.list(followLinks: false)) {
        final value = int.tryParse(await _read('${entity.path}/temp1_input'));
        if (value != null) return value / 1000;
      }
    } on FileSystemException {
      return null;
    }
    return null;
  }

  Future<String> _readLinkName(String path) async {
    try {
      final link = await Link(path).target();
      return link.split('/').where((part) => part.isNotEmpty).last;
    } on FileSystemException {
      return '';
    }
  }

  Future<Map<String, String>> _readKeyValues(String path) async {
    final content = await _readRaw(path);
    final values = <String, String>{};
    for (final line in content.split('\n')) {
      final separator = line.indexOf('=');
      if (separator <= 0) continue;
      values[line.substring(0, separator)] = line.substring(separator + 1);
    }
    return values;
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

  Future<String?> _readFirstFile(List<String> paths) async {
    for (final path in paths) {
      try {
        return await File(path).readAsString();
      } on FileSystemException {
        continue;
      }
    }
    return null;
  }

  static String _normalizeHex(String raw) {
    final trimmed = raw.trim().toLowerCase();
    if (trimmed.isEmpty) return '';
    return trimmed.startsWith('0x') ? trimmed.substring(2) : trimmed;
  }

  static String? parseAmdGpuIdsName(
    String contents,
    String deviceHex,
    String revisionHex,
  ) {
    final targetDevice = deviceHex.toLowerCase();
    final targetRevision = revisionHex.toLowerCase();
    for (final rawLine in contents.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      final parts = line.split(',');
      if (parts.length < 3) continue;
      final device = parts[0].trim().toLowerCase();
      final revision = parts[1].trim().toLowerCase();
      if (device == targetDevice && revision == targetRevision) {
        final name = parts.sublist(2).join(',').trim();
        if (name.isNotEmpty) return name;
      }
    }
    return null;
  }

  static String? parseNvidiaModelName(String contents) {
    for (final rawLine in contents.split('\n')) {
      final separator = rawLine.indexOf(':');
      if (separator <= 0) continue;
      final key = rawLine.substring(0, separator).trim();
      if (key.toLowerCase() == 'model') {
        final value = rawLine.substring(separator + 1).trim();
        if (value.isNotEmpty) return value;
      }
    }
    return null;
  }

  static String? parsePciIdsName(
    String contents,
    String vendorHex,
    String deviceHex, {
    String subVendor = '',
    String subDevice = '',
  }) {
    final targetVendor = vendorHex.toLowerCase();
    final targetDevice = deviceHex.toLowerCase();
    final targetSub = (subVendor.isNotEmpty && subDevice.isNotEmpty)
        ? '${subVendor.toLowerCase()} ${subDevice.toLowerCase()}'
        : '';

    var inVendor = false;
    var inDevice = false;
    String? deviceName;

    for (final line in contents.split('\n')) {
      if (line.isEmpty || line.startsWith('#')) continue;
      if (!line.startsWith('\t')) {
        if (inVendor) break;
        final space = line.indexOf('  ');
        if (space > 0 &&
            line.substring(0, space).trim().toLowerCase() == targetVendor) {
          inVendor = true;
        }
        continue;
      }

      if (!inVendor) continue;

      if (!line.startsWith('\t\t')) {
        if (inDevice) break;
        final trimmed = line.substring(1);
        final space = trimmed.indexOf('  ');
        if (space > 0 &&
            trimmed.substring(0, space).trim().toLowerCase() == targetDevice) {
          inDevice = true;
          deviceName = trimmed.substring(space + 2).trim();
          if (targetSub.isEmpty) return deviceName;
        }
        continue;
      }

      if (inDevice && targetSub.isNotEmpty) {
        final trimmed = line.substring(2);
        final space = trimmed.indexOf('  ');
        if (space > 0 &&
            trimmed.substring(0, space).trim().toLowerCase() == targetSub) {
          final subName = trimmed.substring(space + 2).trim();
          if (subName.isNotEmpty) return subName;
        }
      }
    }

    return deviceName;
  }
}
