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
  GpuMonitor({String drmPath = '/sys/class/drm'}) : _drmPath = drmPath;

  final String _drmPath;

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
      if (info != null) result.add(info);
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
}
