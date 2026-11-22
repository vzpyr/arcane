class CpuCoreUsage {
  final String name;
  final int user;
  final int nice;
  final int system;
  final int idle;
  final int iowait;
  final int irq;
  final int softirq;
  final int steal;
  final int guest;
  final int guestNice;
  final int total;
  final int used;
  final double usage;

  const CpuCoreUsage({
    required this.name,
    required this.user,
    required this.nice,
    required this.system,
    required this.idle,
    required this.iowait,
    required this.irq,
    required this.softirq,
    required this.steal,
    required this.guest,
    required this.guestNice,
    required this.total,
    required this.used,
    required this.usage,
  });

  factory CpuCoreUsage.fromValues(String name, List<int> values) {
    while (values.length < 10) {
      values = [...values, 0];
    }
    final user = values[0];
    final nice = values[1];
    final system = values[2];
    final idle = values[3];
    final iowait = values[4];
    final irq = values[5];
    final softirq = values[6];
    final steal = values[7];
    final guest = values[8];
    final guestNice = values[9];
    final total = user +
        nice +
        system +
        idle +
        iowait +
        irq +
        softirq +
        steal +
        guest +
        guestNice;
    final used = total - idle - iowait;
    return CpuCoreUsage(
      name: name,
      user: user,
      nice: nice,
      system: system,
      idle: idle,
      iowait: iowait,
      irq: irq,
      softirq: softirq,
      steal: steal,
      guest: guest,
      guestNice: guestNice,
      total: total,
      used: used,
      usage: total == 0 ? 0 : used / total,
    );
  }

  factory CpuCoreUsage.difference(CpuCoreUsage previous, CpuCoreUsage current) {
    final user = current.user - previous.user;
    final nice = current.nice - previous.nice;
    final system = current.system - previous.system;
    final idle = current.idle - previous.idle;
    final iowait = current.iowait - previous.iowait;
    final irq = current.irq - previous.irq;
    final softirq = current.softirq - previous.softirq;
    final steal = current.steal - previous.steal;
    final guest = current.guest - previous.guest;
    final guestNice = current.guestNice - previous.guestNice;
    final total = user +
        nice +
        system +
        idle +
        iowait +
        irq +
        softirq +
        steal +
        guest +
        guestNice;
    final used = total - idle - iowait;
    return CpuCoreUsage(
      name: current.name,
      user: user,
      nice: nice,
      system: system,
      idle: idle,
      iowait: iowait,
      irq: irq,
      softirq: softirq,
      steal: steal,
      guest: guest,
      guestNice: guestNice,
      total: total,
      used: used,
      usage: total == 0 ? 0 : used / total,
    );
  }
}

class CpuUsage {
  final CpuCoreUsage overall;
  final List<CpuCoreUsage> cores;

  const CpuUsage({required this.overall, required this.cores});

  const CpuUsage.zero()
      : overall = const CpuCoreUsage(
          name: 'cpu',
          user: 0,
          nice: 0,
          system: 0,
          idle: 0,
          iowait: 0,
          irq: 0,
          softirq: 0,
          steal: 0,
          guest: 0,
          guestNice: 0,
          total: 0,
          used: 0,
          usage: 0,
        ),
        cores = const [];

  double get usage => overall.usage;

  double get usagePercent => overall.usage * 100;

  factory CpuUsage.difference(CpuUsage previous, CpuUsage current) {
    final cores = <CpuCoreUsage>[];
    for (final core in current.cores) {
      for (final oldCore in previous.cores) {
        if (oldCore.name == core.name) {
          cores.add(CpuCoreUsage.difference(oldCore, core));
          break;
        }
      }
    }
    return CpuUsage(
      overall: CpuCoreUsage.difference(previous.overall, current.overall),
      cores: List.unmodifiable(cores),
    );
  }
}

class MemoryStats {
  final int total;
  final int free;
  final int available;
  final int buffers;
  final int cached;
  final int swapTotal;
  final int swapFree;
  final int active;
  final int inactive;
  final int dirty;
  final int writeback;
  final int shmem;
  final int slab;
  final int sReclaimable;
  final int sUnreclaim;
  final int pageTables;
  final int kernelStack;
  final int committedAs;
  final int commitLimit;
  final int hugePagesTotal;
  final int hugePagesFree;
  final int hugePagesSize;
  final Map<String, int> raw;

  const MemoryStats({
    required this.total,
    required this.free,
    required this.available,
    required this.buffers,
    required this.cached,
    required this.swapTotal,
    required this.swapFree,
    required this.active,
    required this.inactive,
    required this.dirty,
    required this.writeback,
    required this.shmem,
    required this.slab,
    required this.sReclaimable,
    required this.sUnreclaim,
    required this.pageTables,
    required this.kernelStack,
    required this.committedAs,
    required this.commitLimit,
    required this.hugePagesTotal,
    required this.hugePagesFree,
    required this.hugePagesSize,
    required this.raw,
  });

  int get used => total - available;

  double get usedPercent => total == 0 ? 0 : used / total;

  int get swapUsed => swapTotal - swapFree;

  double get swapUsedPercent => swapTotal == 0 ? 0 : swapUsed / swapTotal;
}

class LoadAverage {
  final double one;
  final double five;
  final double fifteen;
  final int running;
  final int total;
  final int lastPid;

  const LoadAverage({
    required this.one,
    required this.five,
    required this.fifteen,
    required this.running,
    required this.total,
    required this.lastPid,
  });
}

class Uptime {
  final Duration uptime;
  final Duration idle;

  const Uptime({required this.uptime, required this.idle});
}

class TemperatureReading {
  final String name;
  final String type;
  final double celsius;
  final String path;

  const TemperatureReading({
    required this.name,
    required this.type,
    required this.celsius,
    required this.path,
  });
}

class NetworkInterfaceStats {
  final String name;
  final int rxBytes;
  final int txBytes;
  final int rxPackets;
  final int txPackets;
  final int rxErrors;
  final int txErrors;
  final int rxDropped;
  final int txDropped;
  final double rxBytesPerSecond;
  final double txBytesPerSecond;

  const NetworkInterfaceStats({
    required this.name,
    required this.rxBytes,
    required this.txBytes,
    required this.rxPackets,
    required this.txPackets,
    required this.rxErrors,
    required this.txErrors,
    required this.rxDropped,
    required this.txDropped,
    this.rxBytesPerSecond = 0,
    this.txBytesPerSecond = 0,
  });

  factory NetworkInterfaceStats.difference(
    NetworkInterfaceStats previous,
    NetworkInterfaceStats current,
    double seconds,
  ) {
    final rx = current.rxBytes - previous.rxBytes;
    final tx = current.txBytes - previous.txBytes;
    return NetworkInterfaceStats(
      name: current.name,
      rxBytes: current.rxBytes,
      txBytes: current.txBytes,
      rxPackets: current.rxPackets,
      txPackets: current.txPackets,
      rxErrors: current.rxErrors,
      txErrors: current.txErrors,
      rxDropped: current.rxDropped,
      txDropped: current.txDropped,
      rxBytesPerSecond: seconds <= 0 ? 0 : rx / seconds,
      txBytesPerSecond: seconds <= 0 ? 0 : tx / seconds,
    );
  }
}

class NetworkStats {
  final List<NetworkInterfaceStats> interfaces;
  final DateTime timestamp;

  const NetworkStats({required this.interfaces, required this.timestamp});

  int get rxBytes => interfaces.fold(0, (total, item) => total + item.rxBytes);

  int get txBytes => interfaces.fold(0, (total, item) => total + item.txBytes);

  double get rxBytesPerSecond =>
      interfaces.fold(0, (total, item) => total + item.rxBytesPerSecond);

  double get txBytesPerSecond =>
      interfaces.fold(0, (total, item) => total + item.txBytesPerSecond);
}

class ProcessInfo {
  final int pid;
  final String name;
  final String state;
  final int threads;
  final int vmRssBytes;
  final int vmSizeBytes;
  final Duration cpuTime;
  final int startTimeTicks;

  const ProcessInfo({
    required this.pid,
    required this.name,
    required this.state,
    required this.threads,
    required this.vmRssBytes,
    required this.vmSizeBytes,
    required this.cpuTime,
    required this.startTimeTicks,
  });
}

enum ProcessSort { memory, cpuTime, pid, name }

class FileSystemUsage {
  final String source;
  final String fsType;
  final int sizeBytes;
  final int usedBytes;
  final int availableBytes;
  final int usePercent;
  final String mountPoint;

  const FileSystemUsage({
    required this.source,
    required this.fsType,
    required this.sizeBytes,
    required this.usedBytes,
    required this.availableBytes,
    required this.usePercent,
    required this.mountPoint,
  });
}

class SystemSnapshot {
  final DateTime timestamp;
  final CpuUsage cpu;
  final MemoryStats memory;
  final LoadAverage load;
  final Uptime uptime;
  final List<TemperatureReading> temperatures;
  final NetworkStats network;

  const SystemSnapshot({
    required this.timestamp,
    required this.cpu,
    required this.memory,
    required this.load,
    required this.uptime,
    required this.temperatures,
    required this.network,
  });
}
