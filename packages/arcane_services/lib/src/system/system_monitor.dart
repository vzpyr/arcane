import 'dart:async';
import 'dart:io';

import 'file_system_stats.dart';
import 'system_models.dart';

class SystemMonitor {
  CpuUsage? _lastCpu;
  List<NetworkInterfaceStats>? _lastNetwork;
  DateTime? _lastNetworkTimestamp;

  Future<SystemSnapshot> snapshot() async {
    final timestamp = DateTime.now();
    final cpuSample = await _readCpu();
    final cpu = _lastCpu == null
        ? cpuSample
        : CpuUsage.difference(_lastCpu!, cpuSample);
    _lastCpu = cpuSample;
    final memory = await this.memory();
    final load = await loadAverage();
    final uptimeValue = await uptime();
    final temperatureValues = await temperatures();
    final networkValue = await network();
    return SystemSnapshot(
      timestamp: timestamp,
      cpu: cpu,
      memory: memory,
      load: load,
      uptime: uptimeValue,
      temperatures: temperatureValues,
      network: networkValue,
    );
  }

  Stream<SystemSnapshot> watch({
    Duration interval = const Duration(seconds: 1),
  }) async* {
    while (true) {
      yield await snapshot();
      await Future<void>.delayed(interval);
    }
  }

  Future<CpuUsage> cpuUsage({
    Duration sampleWindow = const Duration(milliseconds: 100),
  }) async {
    final first = await _readCpu();
    await Future<void>.delayed(sampleWindow);
    final second = await _readCpu();
    return CpuUsage.difference(first, second);
  }

  Future<CpuUsage> _readCpu() async {
    List<String> lines;
    try {
      lines = await File('/proc/stat').readAsLines();
    } on FileSystemException {
      return CpuUsage(
        overall: (const CpuUsage.zero()).overall,
        cores: const [],
      );
    }
    CpuCoreUsage? overall;
    final cores = <CpuCoreUsage>[];
    for (final line in lines) {
      if (!line.startsWith('cpu')) continue;
      final parts = line.split(RegExp(r'\s+'));
      final name = parts.first;
      final values = parts
          .skip(1)
          .map(int.tryParse)
          .whereType<int>()
          .toList(growable: false);
      final core = CpuCoreUsage.fromValues(name, values);
      if (name == 'cpu') {
        overall = core;
      } else {
        cores.add(core);
      }
    }
    return CpuUsage(
      overall: overall ?? (const CpuUsage.zero()).overall,
      cores: List.unmodifiable(cores),
    );
  }

  Future<MemoryStats> memory() async {
    final raw = <String, int>{};
    List<String> lines;
    try {
      lines = await File('/proc/meminfo').readAsLines();
    } on FileSystemException {
      return const MemoryStats(
        total: 0,
        free: 0,
        available: 0,
        buffers: 0,
        cached: 0,
        swapTotal: 0,
        swapFree: 0,
        active: 0,
        inactive: 0,
        dirty: 0,
        writeback: 0,
        shmem: 0,
        slab: 0,
        sReclaimable: 0,
        sUnreclaim: 0,
        pageTables: 0,
        kernelStack: 0,
        committedAs: 0,
        commitLimit: 0,
        hugePagesTotal: 0,
        hugePagesFree: 0,
        hugePagesSize: 0,
        raw: {},
      );
    }
    for (final line in lines) {
      final separator = line.indexOf(':');
      if (separator < 0) continue;
      final key = line.substring(0, separator);
      final parts = line.substring(separator + 1).trim().split(RegExp(r'\s+'));
      if (parts.isEmpty) continue;
      final number = int.tryParse(parts.first) ?? 0;
      final unit = parts.length > 1 ? parts[1] : '';
      raw[key] = unit == 'kB' ? number * 1024 : number;
    }
    int value(String key) => raw[key] ?? 0;
    return MemoryStats(
      total: value('MemTotal'),
      free: value('MemFree'),
      available: value('MemAvailable'),
      buffers: value('Buffers'),
      cached: value('Cached'),
      swapTotal: value('SwapTotal'),
      swapFree: value('SwapFree'),
      active: value('Active'),
      inactive: value('Inactive'),
      dirty: value('Dirty'),
      writeback: value('Writeback'),
      shmem: value('Shmem'),
      slab: value('Slab'),
      sReclaimable: value('SReclaimable'),
      sUnreclaim: value('SUnreclaim'),
      pageTables: value('PageTables'),
      kernelStack: value('KernelStack'),
      committedAs: value('Committed_AS'),
      commitLimit: value('CommitLimit'),
      hugePagesTotal: value('HugePages_Total'),
      hugePagesFree: value('HugePages_Free'),
      hugePagesSize: value('Hugepagesize'),
      raw: Map.unmodifiable(raw),
    );
  }

  Future<LoadAverage> loadAverage() async {
    String text;
    try {
      text = await File('/proc/loadavg').readAsString();
    } on FileSystemException {
      return const LoadAverage(
        one: 0,
        five: 0,
        fifteen: 0,
        running: 0,
        total: 0,
        lastPid: 0,
      );
    }
    final parts = text.trim().split(RegExp(r'\s+'));
    final processes = parts.length > 3 ? parts[3].split('/') : const <String>[];
    return LoadAverage(
      one: double.tryParse(parts.isNotEmpty ? parts[0] : '') ?? 0,
      five: double.tryParse(parts.length > 1 ? parts[1] : '') ?? 0,
      fifteen: double.tryParse(parts.length > 2 ? parts[2] : '') ?? 0,
      running: int.tryParse(processes.isNotEmpty ? processes[0] : '') ?? 0,
      total: int.tryParse(processes.length > 1 ? processes[1] : '') ?? 0,
      lastPid: int.tryParse(parts.length > 4 ? parts[4] : '') ?? 0,
    );
  }

  Future<Uptime> uptime() async {
    String text;
    try {
      text = await File('/proc/uptime').readAsString();
    } on FileSystemException {
      return const Uptime(uptime: Duration.zero, idle: Duration.zero);
    }
    final parts = text.trim().split(RegExp(r'\s+'));
    final seconds = double.tryParse(parts.isNotEmpty ? parts[0] : '') ?? 0;
    final idle = double.tryParse(parts.length > 1 ? parts[1] : '') ?? 0;
    return Uptime(
      uptime: Duration(microseconds: (seconds * 1000000).round()),
      idle: Duration(microseconds: (idle * 1000000).round()),
    );
  }

  Future<List<TemperatureReading>> temperatures() async {
    final readings = <TemperatureReading>[];
    final thermal = Directory('/sys/class/thermal');
    if (await thermal.exists()) {
      try {
        await for (final entity in thermal.list(followLinks: true)) {
          if (entity is! Directory) continue;
          final name = entity.path.split('/').last;
          if (!name.startsWith('thermal_zone')) continue;
          final type = await _readString('${entity.path}/type') ?? name;
          final raw = await _readInt('${entity.path}/temp');
          if (raw == null) continue;
          readings.add(
            TemperatureReading(
              name: type,
              type: 'thermal',
              celsius: raw / 1000,
              path: entity.path,
            ),
          );
        }
      } catch (_) {}
    }
    final hwmon = Directory('/sys/class/hwmon');
    if (await hwmon.exists()) {
      try {
        await for (final entity in hwmon.list(followLinks: true)) {
          if (entity is! Directory) continue;
          final chip = await _readString('${entity.path}/name') ?? 'hwmon';
          final files = await entity
              .list(followLinks: true)
              .where((file) => file is File)
              .cast<File>()
              .toList();
          for (final file in files) {
            final fileName = file.path.split('/').last;
            if (!RegExp(r'^temp\d+_input$').hasMatch(fileName)) continue;
            final raw = await _readInt(file.path);
            if (raw == null) continue;
            final index = fileName.substring(4, fileName.indexOf('_'));
            final label = await _readString(
              '${entity.path}/temp${index}_label',
            );
            readings.add(
              TemperatureReading(
                name: label ?? '$chip temp$index',
                type: chip,
                celsius: raw / 1000,
                path: file.path,
              ),
            );
          }
        }
      } catch (_) {}
    }
    return List.unmodifiable(readings);
  }

  Future<NetworkStats> network() async {
    final timestamp = DateTime.now();
    List<String> lines;
    try {
      lines = await File('/proc/net/dev').readAsLines();
    } on FileSystemException {
      return NetworkStats(interfaces: const [], timestamp: timestamp);
    }
    final current = <NetworkInterfaceStats>[];
    for (final line in lines.skip(2)) {
      final separator = line.indexOf(':');
      if (separator < 0) continue;
      final name = line.substring(0, separator).trim();
      final values = line
          .substring(separator + 1)
          .trim()
          .split(RegExp(r'\s+'))
          .map(int.tryParse)
          .whereType<int>()
          .toList(growable: false);
      if (values.length < 16) continue;
      current.add(
        NetworkInterfaceStats(
          name: name,
          rxBytes: values[0],
          rxPackets: values[1],
          rxErrors: values[2],
          rxDropped: values[3],
          txBytes: values[8],
          txPackets: values[9],
          txErrors: values[10],
          txDropped: values[11],
        ),
      );
    }
    final previous = _lastNetwork;
    final previousTimestamp = _lastNetworkTimestamp;
    _lastNetwork = current;
    _lastNetworkTimestamp = timestamp;
    if (previous == null || previousTimestamp == null) {
      return NetworkStats(
        interfaces: List.unmodifiable(current),
        timestamp: timestamp,
      );
    }
    final seconds =
        timestamp.difference(previousTimestamp).inMicroseconds / 1000000;
    final result = <NetworkInterfaceStats>[];
    for (final item in current) {
      NetworkInterfaceStats? old;
      for (final candidate in previous) {
        if (candidate.name == item.name) {
          old = candidate;
          break;
        }
      }
      result.add(
        old == null
            ? item
            : NetworkInterfaceStats.difference(old, item, seconds),
      );
    }
    return NetworkStats(
      interfaces: List.unmodifiable(result),
      timestamp: timestamp,
    );
  }

  Future<List<ProcessInfo>> processes({
    int limit = 20,
    ProcessSort sort = ProcessSort.memory,
  }) async {
    final directory = Directory('/proc');
    if (!await directory.exists()) return const [];
    final result = <ProcessInfo>[];
    try {
      await for (final entity in directory.list(followLinks: false)) {
        final name = entity.path.split('/').last;
        final pid = int.tryParse(name);
        if (pid == null) continue;
        final process = await _readProcess(pid);
        if (process != null) result.add(process);
      }
    } catch (_) {
      return List.unmodifiable(result);
    }
    switch (sort) {
      case ProcessSort.memory:
        result.sort((a, b) => b.vmRssBytes.compareTo(a.vmRssBytes));
        break;
      case ProcessSort.cpuTime:
        result.sort((a, b) => b.cpuTime.compareTo(a.cpuTime));
        break;
      case ProcessSort.pid:
        result.sort((a, b) => a.pid.compareTo(b.pid));
        break;
      case ProcessSort.name:
        result.sort((a, b) => a.name.compareTo(b.name));
        break;
    }
    if (limit <= 0 || result.length <= limit) return List.unmodifiable(result);
    return List.unmodifiable(result.take(limit));
  }

  Future<ProcessInfo?> _readProcess(int pid) async {
    try {
      final stat = await File('/proc/$pid/stat').readAsString();
      final open = stat.indexOf('(');
      final close = stat.lastIndexOf(')');
      if (open < 0 || close <= open) return null;
      final name = stat.substring(open + 1, close);
      final rest = stat.substring(close + 2).split(RegExp(r'\s+'));
      if (rest.length < 22) return null;
      final state = rest[0];
      final utime = int.tryParse(rest[11]) ?? 0;
      final stime = int.tryParse(rest[12]) ?? 0;
      final threads = int.tryParse(rest[17]) ?? 0;
      final startTime = int.tryParse(rest[19]) ?? 0;
      final vmSize = int.tryParse(rest[20]) ?? 0;
      final rssPages = int.tryParse(rest[21]) ?? 0;
      return ProcessInfo(
        pid: pid,
        name: name,
        state: state,
        threads: threads,
        vmRssBytes: rssPages * 4096,
        vmSizeBytes: vmSize,
        cpuTime: Duration(
          microseconds: (utime + stime) * 1000000 ~/ 100,
        ),
        startTimeTicks: startTime,
      );
    } catch (_) {
      return null;
    }
  }

  Future<List<FileSystemUsage>> fileSystems() async {
    List<String> lines;
    try {
      lines = await File('/proc/self/mounts').readAsLines();
    } on FileSystemException {
      return const [];
    }
    final usages = <FileSystemUsage>[];
    final seen = <String>{};
    for (final line in lines) {
      final parts = line.split(' ');
      if (parts.length < 4) continue;
      final target = _unescapeMount(parts[1]);
      if (!seen.add(target)) continue;
      usages.add(
        FileSystemUsage(
          source: _unescapeMount(parts[0]),
          fsType: parts[2],
          sizeBytes: 0,
          usedBytes: 0,
          availableBytes: 0,
          usePercent: 0,
          mountPoint: target,
        ),
      );
    }
    return List.unmodifiable(usages);
  }

  Future<List<FileSystemUsage>> diskUsage() async {
    final mounts = await fileSystems();
    if (mounts.isEmpty) return const [];

    final bySource = <String, FileSystemUsage>{};
    for (final mount in mounts) {
      if (_isPseudoFileSystem(mount)) continue;
      final stats = LibcFileSystemStats.query(mount.mountPoint);
      if (stats == null || stats.totalBytes <= 0) continue;
      final usage = FileSystemUsage(
        source: mount.source,
        fsType: mount.fsType,
        sizeBytes: stats.totalBytes,
        usedBytes: stats.usedBytes,
        availableBytes: stats.availableBytes,
        usePercent: (stats.usedBytes / stats.totalBytes * 100).round(),
        mountPoint: mount.mountPoint,
      );
      final existing = bySource[usage.source];
      if (existing == null ||
          _preferMount(usage.mountPoint, existing.mountPoint)) {
        bySource[usage.source] = usage;
      }
    }

    final disks = bySource.values.toList()
      ..sort((a, b) {
        if (a.mountPoint == '/') return -1;
        if (b.mountPoint == '/') return 1;
        return a.mountPoint.compareTo(b.mountPoint);
      });
    return List.unmodifiable(disks);
  }

  static const Set<String> _pseudoFileSystems = {
    'autofs',
    'binfmt_misc',
    'bpf',
    'cgroup',
    'cgroup2',
    'configfs',
    'debugfs',
    'devpts',
    'devtmpfs',
    'efivarfs',
    'fuse.gvfsd-fuse',
    'fuse.portal',
    'fusectl',
    'hugetlbfs',
    'mqueue',
    'nsfs',
    'overlay',
    'proc',
    'pstore',
    'ramfs',
    'rpc_pipefs',
    'securityfs',
    'selinuxfs',
    'squashfs',
    'sysfs',
    'tmpfs',
    'tracefs',
  };

  bool _isPseudoFileSystem(FileSystemUsage mount) {
    if (_pseudoFileSystems.contains(mount.fsType)) return true;
    if (mount.fsType.startsWith('fuse.') &&
        mount.fsType.endsWith('.AppImage')) {
      return true;
    }
    const prefixes = ['/proc', '/sys', '/dev', '/run'];
    for (final prefix in prefixes) {
      if (mount.mountPoint.startsWith(prefix)) return true;
    }
    return false;
  }

  bool _preferMount(String candidate, String existing) {
    if (candidate == '/') return true;
    if (existing == '/') return false;
    return candidate.length < existing.length;
  }

  String _unescapeMount(String value) {
    return value
        .replaceAll(r'\040', ' ')
        .replaceAll(r'\011', '\t')
        .replaceAll(r'\012', '\n')
        .replaceAll(r'\134', r'\');
  }

  Future<int?> _readInt(String path) async {
    final text = await _readString(path);
    return text == null ? null : int.tryParse(text.trim());
  }

  Future<String?> _readString(String path) async {
    try {
      return await File(path).readAsString();
    } catch (_) {
      return null;
    }
  }

  Future<void> dispose() async {
    _lastCpu = null;
    _lastNetwork = null;
    _lastNetworkTimestamp = null;
  }
}
