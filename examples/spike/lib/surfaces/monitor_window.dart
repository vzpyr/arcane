import 'package:flutter/material.dart';
import '../state/shell_state.dart';
import '../theme/shell_theme.dart';
import '../widgets/animated_meters.dart';
import '../widgets/glass_card.dart';
import '../widgets/window_frame.dart';

class MonitorWindowSurface extends StatefulWidget {
  const MonitorWindowSurface({super.key});

  @override
  State<MonitorWindowSurface> createState() => _MonitorWindowSurfaceState();
}

class _MonitorWindowSurfaceState extends State<MonitorWindowSurface> {
  String _filterQuery = '';

  final List<_ProcessEntry> _processes = [
    _ProcessEntry(1042, 'shellhost', 'Wayland Host', 4.2, 128, 'Running',
        ShellTheme.accent),
    _ProcessEntry(1043, 'flutter_engine', 'Flutter Embedder', 8.5, 210,
        'Running', ShellTheme.accentSecondary),
    _ProcessEntry(892, 'wayland-compositor', 'Compositor', 3.1, 94, 'Running',
        ShellTheme.accentMint),
    _ProcessEntry(1120, 'pipewire', 'Audio Server', 0.8, 48, 'Running',
        ShellTheme.accentYellow),
    _ProcessEntry(1350, 'alacritty', 'Terminal', 1.2, 62, 'Sleeping',
        ShellTheme.accentPeach),
    _ProcessEntry(1488, 'firefox', 'Web Browser', 12.4, 840, 'Running',
        ShellTheme.accentCyan),
    _ProcessEntry(
        1602, 'code', 'VS Code', 6.8, 512, 'Running', ShellTheme.accentPink),
  ];

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ShellState.instance,
      builder: (context, _) {
        final state = ShellState.instance;

        final filteredProcesses = _processes.where((p) {
          if (_filterQuery.isEmpty) return true;
          return p.name.toLowerCase().contains(_filterQuery.toLowerCase()) ||
              p.type.toLowerCase().contains(_filterQuery.toLowerCase());
        }).toList();

        return MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ShellTheme.createTheme(),
          home: Scaffold(
            backgroundColor: Colors.transparent,
            body: WindowFrame(
              title: 'System Diagnostics & Monitor',
              icon: Icons.monitor_heart,
              subtitle: 'Live Multi-View Diagnostics',
              onClose: state.toggleMonitor,
              child: Padding(
                padding: const EdgeInsets.all(18.0),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: GlassCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(Icons.memory,
                                        size: 14, color: ShellTheme.accent),
                                    const SizedBox(width: 6),
                                    const Text('CPU Utilization',
                                        style: TextStyle(
                                            color: ShellTheme.textSecondary,
                                            fontSize: 11)),
                                    const Spacer(),
                                    Text('${state.cpuUsage.toInt()}%',
                                        style: TextStyle(
                                            color: ShellTheme.accent,
                                            fontSize: 13,
                                            fontWeight: FontWeight.bold)),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                SizedBox(
                                  height: 38,
                                  child: SparklineChart(
                                    data: state.cpuHistory,
                                    lineColor: ShellTheme.accent,
                                    fillColor: ShellTheme.accent
                                        .withValues(alpha: 0.25),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: GlassCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(Icons.storage,
                                        size: 14,
                                        color: ShellTheme.accentSecondary),
                                    const SizedBox(width: 6),
                                    const Text('Memory Allocated',
                                        style: TextStyle(
                                            color: ShellTheme.textSecondary,
                                            fontSize: 11)),
                                    const Spacer(),
                                    Text(
                                      '${state.memoryUsedGb.toStringAsFixed(1)} / ${state.memoryTotalGb.toInt()} GB',
                                      style: TextStyle(
                                          color: ShellTheme.accentSecondary,
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(4),
                                  child: LinearProgressIndicator(
                                    value: state.memoryUsedGb /
                                        state.memoryTotalGb,
                                    backgroundColor: ShellTheme.bgSurface,
                                    valueColor: AlwaysStoppedAnimation(
                                        ShellTheme.accentSecondary),
                                    minHeight: 8,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                const Text('Cached: 3.2 GB • Free: 5.4 GB',
                                    style: TextStyle(
                                        color: ShellTheme.textMuted,
                                        fontSize: 10)),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: GlassCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Icon(Icons.videogame_asset,
                                        size: 14, color: ShellTheme.accentMint),
                                    const SizedBox(width: 6),
                                    const Text('GPU & Thermals',
                                        style: TextStyle(
                                            color: ShellTheme.textSecondary,
                                            fontSize: 11)),
                                    const Spacer(),
                                    Text('${state.gpuUsage.toInt()}%',
                                        style: const TextStyle(
                                            color: ShellTheme.accentMint,
                                            fontSize: 13,
                                            fontWeight: FontWeight.bold)),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    Text('Core: ${state.gpuTempC.toInt()}°C',
                                        style: const TextStyle(
                                            color: ShellTheme.textPrimary,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w500)),
                                    const Spacer(),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: ShellTheme.accentMint
                                            .withValues(alpha: 0.15),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: const Text('Optimal',
                                          style: TextStyle(
                                              color: ShellTheme.accentMint,
                                              fontSize: 9)),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                const Text('Driver: Mesa 24.2.1 • Vulkan 1.3',
                                    style: TextStyle(
                                        color: ShellTheme.textMuted,
                                        fontSize: 10)),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: GlassCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Icon(Icons.swap_vert,
                                        size: 14,
                                        color: ShellTheme.accentPeach),
                                    const SizedBox(width: 6),
                                    const Text('Network I/O',
                                        style: TextStyle(
                                            color: ShellTheme.textSecondary,
                                            fontSize: 11)),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                        '↓ ${(state.netRxKbps / 1000).toStringAsFixed(1)} MB/s',
                                        style: const TextStyle(
                                            color: ShellTheme.accentMint,
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold)),
                                    Text(
                                        '↑ ${(state.netTxKbps / 1000).toStringAsFixed(1)} MB/s',
                                        style: const TextStyle(
                                            color: ShellTheme.accentPeach,
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold)),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text('Active Interface: wlan0 (802.11ax)',
                                    style: const TextStyle(
                                        color: ShellTheme.textMuted,
                                        fontSize: 10)),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        const Text(
                          'Processes & Surfaces',
                          style: TextStyle(
                            color: ShellTheme.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const Spacer(),
                        SizedBox(
                          width: 220,
                          height: 32,
                          child: TextField(
                            onChanged: (v) => setState(() => _filterQuery = v),
                            style: const TextStyle(
                                color: ShellTheme.textPrimary, fontSize: 11),
                            decoration: InputDecoration(
                              isDense: true,
                              filled: true,
                              fillColor: ShellTheme.bgSurface,
                              prefixIcon: const Icon(Icons.search,
                                  size: 14, color: ShellTheme.textMuted),
                              hintText: 'Filter processes...',
                              hintStyle: const TextStyle(
                                  color: ShellTheme.textMuted, fontSize: 11),
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 8),
                              border: OutlineInputBorder(
                                borderRadius: ShellTheme.radiusSm,
                                borderSide:
                                    BorderSide(color: ShellTheme.border),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: Container(
                        decoration: BoxDecoration(
                          color: ShellTheme.bgSurface,
                          borderRadius: ShellTheme.radiusMd,
                          border:
                              Border.all(color: ShellTheme.border, width: 1.0),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          children: [
                            Container(
                              height: 32,
                              color: ShellTheme.bgCard,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 14),
                              child: Row(
                                children: const [
                                  SizedBox(
                                      width: 60,
                                      child: Text('PID',
                                          style: TextStyle(
                                              color: ShellTheme.textMuted,
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold))),
                                  Expanded(
                                      flex: 3,
                                      child: Text('NAME',
                                          style: TextStyle(
                                              color: ShellTheme.textMuted,
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold))),
                                  Expanded(
                                      flex: 2,
                                      child: Text('TYPE',
                                          style: TextStyle(
                                              color: ShellTheme.textMuted,
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold))),
                                  SizedBox(
                                      width: 80,
                                      child: Text('CPU %',
                                          style: TextStyle(
                                              color: ShellTheme.textMuted,
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold))),
                                  SizedBox(
                                      width: 90,
                                      child: Text('MEM (MB)',
                                          style: TextStyle(
                                              color: ShellTheme.textMuted,
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold))),
                                  SizedBox(
                                      width: 80,
                                      child: Text('STATUS',
                                          style: TextStyle(
                                              color: ShellTheme.textMuted,
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold))),
                                ],
                              ),
                            ),
                            Divider(height: 1, color: ShellTheme.border),
                            Expanded(
                              child: ListView.separated(
                                itemCount: filteredProcesses.length,
                                separatorBuilder: (_, __) => Divider(
                                    height: 1, color: ShellTheme.border),
                                itemBuilder: (context, index) {
                                  final p = filteredProcesses[index];
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 14, vertical: 8),
                                    child: Row(
                                      children: [
                                        SizedBox(
                                          width: 60,
                                          child: Text('${p.pid}',
                                              style: const TextStyle(
                                                  color: ShellTheme.textMuted,
                                                  fontSize: 11)),
                                        ),
                                        Expanded(
                                          flex: 3,
                                          child: Row(
                                            children: [
                                              Container(
                                                width: 8,
                                                height: 8,
                                                decoration: BoxDecoration(
                                                    color: p.accentColor,
                                                    shape: BoxShape.circle),
                                              ),
                                              const SizedBox(width: 8),
                                              Text(p.name,
                                                  style: const TextStyle(
                                                      color: ShellTheme
                                                          .textPrimary,
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.w600)),
                                            ],
                                          ),
                                        ),
                                        Expanded(
                                          flex: 2,
                                          child: Text(p.type,
                                              style: const TextStyle(
                                                  color:
                                                      ShellTheme.textSecondary,
                                                  fontSize: 11)),
                                        ),
                                        SizedBox(
                                          width: 80,
                                          child: Text('${p.cpuPercent}%',
                                              style: const TextStyle(
                                                  color: ShellTheme.textPrimary,
                                                  fontSize: 11)),
                                        ),
                                        SizedBox(
                                          width: 90,
                                          child: Text('${p.memMb} MB',
                                              style: const TextStyle(
                                                  color:
                                                      ShellTheme.textSecondary,
                                                  fontSize: 11)),
                                        ),
                                        SizedBox(
                                          width: 80,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: p.status == 'Running'
                                                  ? ShellTheme.accentMint
                                                      .withValues(alpha: 0.15)
                                                  : ShellTheme.bgCardHover,
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              p.status,
                                              style: TextStyle(
                                                color: p.status == 'Running'
                                                    ? ShellTheme.accentMint
                                                    : ShellTheme.textMuted,
                                                fontSize: 9,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ProcessEntry {
  final int pid;
  final String name;
  final String type;
  final double cpuPercent;
  final int memMb;
  final String status;
  final Color accentColor;

  _ProcessEntry(this.pid, this.name, this.type, this.cpuPercent, this.memMb,
      this.status, this.accentColor);
}
