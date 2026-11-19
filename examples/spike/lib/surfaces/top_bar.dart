import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shellhost/shellhost.dart';
import '../popups/calendar_popup.dart';
import '../popups/media_popup.dart';
import '../popups/quick_settings_popup.dart';
import '../state/shell_state.dart';
import '../theme/shell_theme.dart';
import '../widgets/animated_meters.dart';

class TopBarSurface extends StatefulWidget {
  const TopBarSurface({super.key});

  @override
  State<TopBarSurface> createState() => _TopBarSurfaceState();
}

class _TopBarSurfaceState extends State<TopBarSurface> {
  final GlobalKey _quickSettingsKey = GlobalKey();
  final GlobalKey _calendarKey = GlobalKey();
  final GlobalKey _mediaKey = GlobalKey();

  late Timer _clockTimer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _clockTimer.cancel();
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
              alignment: Alignment.topCenter,
              child: InputRegion(
                child: Container(
                  height: 42,
                  margin:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: ShellTheme.bgDark.withValues(alpha: 0.92),
                    borderRadius: ShellTheme.radiusPill,
                    border:
                        Border.all(color: ShellTheme.borderLight, width: 1.0),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x66000000),
                        blurRadius: 16,
                        offset: Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      _buildLauncherPill(state),
                      const SizedBox(width: 8),
                      _buildWorkspaceBar(state),
                      const SizedBox(width: 8),
                      _buildFocusedAppBadge(state),
                      const Spacer(),
                      _buildMediaAnchor(state),
                      const SizedBox(width: 8),
                      _buildClockAnchor(state),
                      const Spacer(),
                      _buildHardwareCapsule(state),
                      const SizedBox(width: 6),
                      _buildVolumeBatteryCapsule(state),
                      const SizedBox(width: 6),
                      _buildQuickSettingsAnchor(state),
                      const SizedBox(width: 4),
                      _buildSidePanelButton(state),
                      const SizedBox(width: 4),
                      _buildSettingsButton(state),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildLauncherPill(ShellState state) {
    return GestureDetector(
      onTap: state.toggleLauncher,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: state.showLauncher
              ? ShellTheme.accent.withValues(alpha: 0.25)
              : ShellTheme.bgCard,
          borderRadius: ShellTheme.radiusPill,
          border: Border.all(
            color: state.showLauncher ? ShellTheme.accent : ShellTheme.border,
            width: 1.0,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: ShellTheme.accent,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: ShellTheme.accent,
                    blurRadius: 6,
                    spreadRadius: 1,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            const Text(
              'Apps',
              style: TextStyle(
                color: ShellTheme.textPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWorkspaceBar(ShellState state) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      decoration: BoxDecoration(
        color: ShellTheme.bgSurface,
        borderRadius: ShellTheme.radiusPill,
        border: Border.all(color: ShellTheme.border, width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(5, (index) {
          final wsNum = index + 1;
          final isActive = state.activeWorkspace == wsNum;

          return GestureDetector(
            onTap: () => state.setWorkspace(wsNum),
            child: AnimatedContainer(
              duration: ShellTheme.animFast,
              margin: const EdgeInsets.symmetric(horizontal: 2),
              padding: EdgeInsets.symmetric(
                horizontal: isActive ? 10 : 7,
                vertical: 3,
              ),
              decoration: BoxDecoration(
                color: isActive ? ShellTheme.accent : Colors.transparent,
                borderRadius: ShellTheme.radiusPill,
                boxShadow: isActive
                    ? [
                        BoxShadow(
                          color: ShellTheme.accent.withValues(alpha: 0.4),
                          blurRadius: 6,
                        ),
                      ]
                    : null,
              ),
              child: Text(
                '$wsNum',
                style: TextStyle(
                  color:
                      isActive ? ShellTheme.bgDark : ShellTheme.textSecondary,
                  fontSize: 11,
                  fontWeight: isActive ? FontWeight.bold : FontWeight.w500,
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildFocusedAppBadge(ShellState state) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: ShellTheme.bgSurface.withValues(alpha: 0.7),
        borderRadius: ShellTheme.radiusPill,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.laptop_chromebook,
              size: 13, color: ShellTheme.accentSecondary),
          const SizedBox(width: 5),
          Text(
            state.focusedApp,
            style: const TextStyle(
              color: ShellTheme.textSecondary,
              fontSize: 11,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMediaAnchor(ShellState state) {
    final isExpanded = state.activePopup == ShellPopupType.media;

    return ViewAnchor(
      view: isExpanded
          ? PopupSurface(
              anchorKey: _mediaKey,
              gravity: PopupGravity.bottom,
              anchor: PopupAnchor.bottomLeft,
              size: const Size(320, 280),
              offset: const Offset(0, 8),
              grab: true,
              onDismissed: state.closePopup,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: ShellTheme.createTheme(),
                home: Scaffold(
                  backgroundColor: Colors.transparent,
                  body: MediaPopup(onClose: state.closePopup),
                ),
              ),
            )
          : null,
      child: GestureDetector(
        key: _mediaKey,
        onTap: () => state.togglePopup(ShellPopupType.media),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: isExpanded
                ? ShellTheme.accent.withValues(alpha: 0.2)
                : ShellTheme.bgSurface,
            borderRadius: ShellTheme.radiusPill,
            border: Border.all(
              color: isExpanded ? ShellTheme.accent : ShellTheme.border,
              width: 0.8,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AudioVisualizer(
                isPlaying: state.isPlaying,
                color: state.currentTrack.accentColor,
                barCount: 4,
                height: 11,
              ),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 130),
                child: Text(
                  state.currentTrack.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: ShellTheme.textPrimary,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              GestureDetector(
                onTap: state.togglePlayPause,
                child: Icon(
                  state.isPlaying ? Icons.pause : Icons.play_arrow,
                  size: 15,
                  color: ShellTheme.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildClockAnchor(ShellState state) {
    final isExpanded = state.activePopup == ShellPopupType.calendar;

    final hours = _now.hour.toString().padLeft(2, '0');
    final minutes = _now.minute.toString().padLeft(2, '0');
    final seconds = _now.second.toString().padLeft(2, '0');
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec'
    ];
    final dateStr =
        '${days[_now.weekday - 1]}, ${months[_now.month - 1]} ${_now.day}';

    return ViewAnchor(
      view: isExpanded
          ? PopupSurface(
              anchorKey: _calendarKey,
              gravity: PopupGravity.bottom,
              anchor: PopupAnchor.bottomLeft,
              size: const Size(360, 490),
              offset: const Offset(0, 8),
              grab: true,
              onDismissed: state.closePopup,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: ShellTheme.createTheme(),
                home: Scaffold(
                  backgroundColor: Colors.transparent,
                  body: CalendarPopup(onClose: state.closePopup),
                ),
              ),
            )
          : null,
      child: GestureDetector(
        key: _calendarKey,
        onTap: () => state.togglePopup(ShellPopupType.calendar),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: isExpanded
                ? ShellTheme.accentSecondary.withValues(alpha: 0.2)
                : ShellTheme.bgSurface,
            borderRadius: ShellTheme.radiusPill,
            border: Border.all(
              color:
                  isExpanded ? ShellTheme.accentSecondary : ShellTheme.border,
              width: 0.8,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.wb_sunny_outlined,
                  size: 13, color: ShellTheme.accentYellow),
              const SizedBox(width: 5),
              const Text(
                '22°C',
                style: TextStyle(
                  color: ShellTheme.textSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 8),
              Container(width: 1, height: 10, color: ShellTheme.border),
              const SizedBox(width: 8),
              Text(
                '$dateStr  $hours:$minutes:$seconds',
                style: const TextStyle(
                  color: ShellTheme.textPrimary,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (state.notifications.isNotEmpty) ...[
                const SizedBox(width: 6),
                Container(
                  width: 6,
                  height: 6,
                  decoration: const BoxDecoration(
                    color: ShellTheme.accentPink,
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHardwareCapsule(ShellState state) {
    return GestureDetector(
      onTap: state.toggleMonitor,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: state.showMonitor
              ? ShellTheme.accentMint.withValues(alpha: 0.2)
              : ShellTheme.bgSurface,
          borderRadius: ShellTheme.radiusPill,
          border: Border.all(
            color:
                state.showMonitor ? ShellTheme.accentMint : ShellTheme.border,
            width: 0.8,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.memory, size: 13, color: ShellTheme.accentMint),
            const SizedBox(width: 4),
            Text(
              '${state.cpuUsage.toInt()}%',
              style: const TextStyle(
                color: ShellTheme.textPrimary,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 6),
            SizedBox(
              width: 24,
              height: 12,
              child: SparklineChart(
                data: state.cpuHistory.sublist(state.cpuHistory.length - 8),
                lineColor: ShellTheme.accentMint,
                fillColor: ShellTheme.accentMint.withValues(alpha: 0.2),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVolumeBatteryCapsule(ShellState state) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: ShellTheme.bgSurface,
        borderRadius: ShellTheme.radiusPill,
        border: Border.all(color: ShellTheme.border, width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            state.volume > 0 ? Icons.volume_up : Icons.volume_off,
            size: 13,
            color: ShellTheme.accent,
          ),
          const SizedBox(width: 4),
          Text(
            '${state.volume.toInt()}%',
            style:
                const TextStyle(color: ShellTheme.textSecondary, fontSize: 10),
          ),
          const SizedBox(width: 6),
          Icon(
            state.isBatteryCharging
                ? Icons.battery_charging_full
                : Icons.battery_std,
            size: 13,
            color: state.batteryLevel > 20
                ? ShellTheme.accentMint
                : ShellTheme.accentRed,
          ),
          const SizedBox(width: 3),
          Text(
            '${state.batteryLevel}%',
            style:
                const TextStyle(color: ShellTheme.textSecondary, fontSize: 10),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickSettingsAnchor(ShellState state) {
    final isExpanded = state.activePopup == ShellPopupType.quickSettings;

    return ViewAnchor(
      view: isExpanded
          ? PopupSurface(
              anchorKey: _quickSettingsKey,
              gravity: PopupGravity.bottom,
              anchor: PopupAnchor.bottomLeft,
              size: const Size(340, 430),
              offset: const Offset(-200, 8),
              grab: true,
              onDismissed: state.closePopup,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: ShellTheme.createTheme(),
                home: Scaffold(
                  backgroundColor: Colors.transparent,
                  body: QuickSettingsPopup(onClose: state.closePopup),
                ),
              ),
            )
          : null,
      child: GestureDetector(
        key: _quickSettingsKey,
        onTap: () => state.togglePopup(ShellPopupType.quickSettings),
        child: Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: isExpanded
                ? ShellTheme.accent.withValues(alpha: 0.3)
                : ShellTheme.bgSurface,
            shape: BoxShape.circle,
            border: Border.all(
              color: isExpanded ? ShellTheme.accent : ShellTheme.border,
              width: 0.8,
            ),
          ),
          child: Icon(
            Icons.tune,
            size: 14,
            color: isExpanded ? ShellTheme.accent : ShellTheme.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _buildSidePanelButton(ShellState state) {
    return GestureDetector(
      onTap: state.toggleSidePanel,
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: state.showSidePanel
              ? ShellTheme.accentSecondary.withValues(alpha: 0.3)
              : ShellTheme.bgSurface,
          shape: BoxShape.circle,
          border: Border.all(
            color: state.showSidePanel
                ? ShellTheme.accentSecondary
                : ShellTheme.border,
            width: 0.8,
          ),
        ),
        child: Icon(
          Icons.dashboard_customize_outlined,
          size: 14,
          color: state.showSidePanel
              ? ShellTheme.accentSecondary
              : ShellTheme.textSecondary,
        ),
      ),
    );
  }

  Widget _buildSettingsButton(ShellState state) {
    return GestureDetector(
      onTap: state.toggleSettings,
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: state.showSettings
              ? ShellTheme.accentPink.withValues(alpha: 0.3)
              : ShellTheme.bgSurface,
          shape: BoxShape.circle,
          border: Border.all(
            color:
                state.showSettings ? ShellTheme.accentPink : ShellTheme.border,
            width: 0.8,
          ),
        ),
        child: Icon(
          Icons.settings_outlined,
          size: 14,
          color: state.showSettings
              ? ShellTheme.accentPink
              : ShellTheme.textSecondary,
        ),
      ),
    );
  }
}
