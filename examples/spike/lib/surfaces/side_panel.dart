import 'package:flutter/material.dart';
import '../state/shell_state.dart';
import '../theme/shell_theme.dart';
import '../widgets/animated_meters.dart';
import '../widgets/glass_card.dart';

class SidePanelSurface extends StatefulWidget {
  const SidePanelSurface({super.key});

  @override
  State<SidePanelSurface> createState() => _SidePanelSurfaceState();
}

class _SidePanelSurfaceState extends State<SidePanelSurface> {
  final TextEditingController _notesController = TextEditingController(
    text:
        '• Shellhost multi-view Wayland embedder running smoothly\n• Verified click-through and input regions\n• Single VM driving multiple native surfaces',
  );

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ShellState.instance,
      builder: (context, _) {
        final state = ShellState.instance;

        return MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ShellTheme.createTheme(),
          home: Scaffold(
            backgroundColor: Colors.transparent,
            body: Align(
              alignment: Alignment.centerRight,
              child: Container(
                width: 360,
                height: double.infinity,
                decoration: BoxDecoration(
                  color: ShellTheme.bgDark.withValues(alpha: 0.96),
                  border: Border(
                    left: BorderSide(color: ShellTheme.borderLight, width: 1.0),
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x99000000),
                      blurRadius: 32,
                      offset: Offset(-8, 0),
                    ),
                  ],
                ),
                child: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: ShellTheme.accentSecondary
                                    .withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Icon(
                                Icons.dashboard_customize,
                                size: 18,
                                color: ShellTheme.accentSecondary,
                              ),
                            ),
                            const SizedBox(width: 10),
                            const Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Command Center',
                                  style: TextStyle(
                                    color: ShellTheme.textPrimary,
                                    fontSize: 15,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  'Wayland Side Panel Overlay',
                                  style: TextStyle(
                                    color: ShellTheme.textMuted,
                                    fontSize: 10,
                                  ),
                                ),
                              ],
                            ),
                            const Spacer(),
                            IconButton(
                              icon: const Icon(Icons.close, size: 18),
                              color: ShellTheme.textMuted,
                              onPressed: state.toggleSidePanel,
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Expanded(
                          child: SingleChildScrollView(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _buildResourceGaugesCard(state),
                                const SizedBox(height: 14),
                                _buildWeatherCard(),
                                const SizedBox(height: 14),
                                _buildScratchpadCard(),
                                const SizedBox(height: 14),
                                _buildQuickLaunchCard(state),
                                const SizedBox(height: 14),
                                _buildWorldClocksCard(),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildResourceGaugesCard(ShellState state) {
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.speed, size: 14, color: ShellTheme.accent),
              const SizedBox(width: 6),
              const Text(
                'Live System Metrics',
                style: TextStyle(
                  color: ShellTheme.textPrimary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _buildGaugeItem(
                label: 'CPU',
                value: state.cpuUsage,
                color: ShellTheme.accent,
                display: '${state.cpuUsage.toInt()}%',
              ),
              _buildGaugeItem(
                label: 'RAM',
                value: (state.memoryUsedGb / state.memoryTotalGb) * 100,
                color: ShellTheme.accentSecondary,
                display: '${state.memoryUsedGb.toStringAsFixed(1)}G',
              ),
              _buildGaugeItem(
                label: 'GPU',
                value: state.gpuUsage,
                color: ShellTheme.accentMint,
                display: '${state.gpuUsage.toInt()}%',
              ),
              _buildGaugeItem(
                label: 'BAT',
                value: state.batteryLevel.toDouble(),
                color: ShellTheme.accentPeach,
                display: '${state.batteryLevel}%',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildGaugeItem({
    required String label,
    required double value,
    required Color color,
    required String display,
  }) {
    return Column(
      children: [
        CircularGauge(
          value: value,
          size: 52,
          strokeWidth: 5,
          progressColor: color,
          centerChild: Text(
            display,
            style: const TextStyle(
              color: ShellTheme.textPrimary,
              fontSize: 10,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: const TextStyle(
            color: ShellTheme.textMuted,
            fontSize: 10,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  Widget _buildWeatherCard() {
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.cloud_queue,
                  size: 15, color: ShellTheme.accentYellow),
              const SizedBox(width: 6),
              const Text(
                'San Francisco, CA',
                style: TextStyle(
                  color: ShellTheme.textPrimary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: ShellTheme.accentYellow.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  'Partly Cloudy',
                  style:
                      TextStyle(color: ShellTheme.accentYellow, fontSize: 10),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const Text(
                '21°',
                style: TextStyle(
                  color: ShellTheme.textPrimary,
                  fontSize: 32,
                  fontWeight: FontWeight.w300,
                ),
              ),
              const SizedBox(width: 14),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
                  Text('H: 24°  L: 14°',
                      style: TextStyle(
                          color: ShellTheme.textSecondary, fontSize: 11)),
                  SizedBox(height: 2),
                  Text('Humidity: 58% • Wind: 8 mph',
                      style:
                          TextStyle(color: ShellTheme.textMuted, fontSize: 10)),
                ],
              ),
            ],
          ),
          Divider(height: 16, color: ShellTheme.border),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildForecastDay('Thu', Icons.wb_sunny_outlined, '22°',
                  ShellTheme.accentYellow),
              _buildForecastDay(
                  'Fri', Icons.cloud_outlined, '19°', ShellTheme.textSecondary),
              _buildForecastDay('Sat', Icons.thunderstorm_outlined, '17°',
                  ShellTheme.accentSecondary),
              _buildForecastDay('Sun', Icons.wb_cloudy_outlined, '20°',
                  ShellTheme.accentCyan),
              _buildForecastDay('Mon', Icons.wb_sunny_outlined, '23°',
                  ShellTheme.accentYellow),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildForecastDay(
      String day, IconData icon, String temp, Color iconColor) {
    return Column(
      children: [
        Text(day,
            style: const TextStyle(color: ShellTheme.textMuted, fontSize: 10)),
        const SizedBox(height: 4),
        Icon(icon, size: 16, color: iconColor),
        const SizedBox(height: 4),
        Text(temp,
            style: const TextStyle(
                color: ShellTheme.textPrimary,
                fontSize: 11,
                fontWeight: FontWeight.w500)),
      ],
    );
  }

  Widget _buildScratchpadCard() {
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: const [
              Icon(Icons.edit_note, size: 15, color: ShellTheme.accentMint),
              SizedBox(width: 6),
              Text(
                'Interactive Scratchpad',
                style: TextStyle(
                  color: ShellTheme.textPrimary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Spacer(),
              Text(
                'xkbcommon test',
                style: TextStyle(color: ShellTheme.textMuted, fontSize: 10),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _notesController,
            maxLines: 4,
            style: const TextStyle(
                color: ShellTheme.textPrimary, fontSize: 11, height: 1.4),
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: ShellTheme.bgSurface,
              border: OutlineInputBorder(
                borderRadius: ShellTheme.radiusSm,
                borderSide: BorderSide(color: ShellTheme.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: ShellTheme.radiusSm,
                borderSide: BorderSide(color: ShellTheme.border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: ShellTheme.radiusSm,
                borderSide: const BorderSide(color: ShellTheme.accentMint),
              ),
              contentPadding: const EdgeInsets.all(10),
              hintText: 'Type notes here...',
              hintStyle:
                  const TextStyle(color: ShellTheme.textMuted, fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickLaunchCard(ShellState state) {
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Quick Actions',
            style: TextStyle(
              color: ShellTheme.textPrimary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildActionTile(
                  Icons.terminal, 'Terminal', ShellTheme.accent, () {}),
              _buildActionTile(
                  Icons.code, 'Editor', ShellTheme.accentSecondary, () {}),
              _buildActionTile(Icons.travel_explore, 'Browser',
                  ShellTheme.accentPeach, () {}),
              _buildActionTile(Icons.settings, 'Settings',
                  ShellTheme.accentPink, state.toggleSettings),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildActionTile(
      IconData icon, String label, Color color, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 68,
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: ShellTheme.bgSurface,
          borderRadius: ShellTheme.radiusSm,
          border: Border.all(color: ShellTheme.border, width: 0.8),
        ),
        child: Column(
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(height: 4),
            Text(
              label,
              style: const TextStyle(
                color: ShellTheme.textSecondary,
                fontSize: 10,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWorldClocksCard() {
    final nowUtc = DateTime.now().toUtc();
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'World Clock',
            style: TextStyle(
              color: ShellTheme.textPrimary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          _buildClockRow('London (UTC)', nowUtc),
          const SizedBox(height: 6),
          _buildClockRow('Tokyo (UTC+9)', nowUtc.add(const Duration(hours: 9))),
          const SizedBox(height: 6),
          _buildClockRow(
              'New York (UTC-5)', nowUtc.subtract(const Duration(hours: 5))),
        ],
      ),
    );
  }

  Widget _buildClockRow(String city, DateTime time) {
    final h = time.hour.toString().padLeft(2, '0');
    final m = time.minute.toString().padLeft(2, '0');
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(city,
            style:
                const TextStyle(color: ShellTheme.textSecondary, fontSize: 11)),
        Text(
          '$h:$m',
          style: const TextStyle(
            color: ShellTheme.textPrimary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
