import 'package:flutter/material.dart';
import 'package:shellhost/shellhost.dart';
import '../state/shell_state.dart';
import '../theme/shell_theme.dart';
import '../widgets/glass_card.dart';
import '../widgets/window_frame.dart';

class SettingsWindowSurface extends StatefulWidget {
  const SettingsWindowSurface({super.key});

  @override
  State<SettingsWindowSurface> createState() => _SettingsWindowSurfaceState();
}

class _SettingsWindowSurfaceState extends State<SettingsWindowSurface> {
  int _selectedTab = 0;

  final List<_NavCategory> _categories = const [
    _NavCategory('Appearance', Icons.palette_outlined),
    _NavCategory('Displays', Icons.desktop_windows_outlined),
    _NavCategory('Sound', Icons.volume_up_outlined),
    _NavCategory('Network', Icons.wifi_outlined),
    _NavCategory('Power', Icons.bolt_outlined),
    _NavCategory('About', Icons.info_outline),
  ];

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
            body: WindowFrame(
              title: 'System Settings',
              icon: Icons.settings,
              subtitle: 'xdg_toplevel',
              onClose: state.toggleSettings,
              child: Row(
                children: [
                  Container(
                    width: 220,
                    decoration: BoxDecoration(
                      color: ShellTheme.bgSurface,
                      border: Border(
                        right: BorderSide(color: ShellTheme.border, width: 1.0),
                      ),
                    ),
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(14.0),
                          child: Row(
                            children: [
                              Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: ShellTheme.accentGradient,
                                ),
                                child: Center(
                                  child: Icon(Icons.person,
                                      color: ShellTheme.bgDark, size: 22),
                                ),
                              ),
                              const SizedBox(width: 10),
                              const Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Alex Morgan',
                                    style: TextStyle(
                                      color: ShellTheme.textPrimary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  Text(
                                    'Superuser',
                                    style: TextStyle(
                                      color: ShellTheme.textMuted,
                                      fontSize: 10,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        Divider(height: 1, color: ShellTheme.border),
                        const SizedBox(height: 8),
                        Expanded(
                          child: ListView.builder(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            itemCount: _categories.length,
                            itemBuilder: (context, index) {
                              final cat = _categories[index];
                              final isSelected = _selectedTab == index;

                              return Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: InkWell(
                                  onTap: () =>
                                      setState(() => _selectedTab = index),
                                  borderRadius: ShellTheme.radiusSm,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 8),
                                    decoration: BoxDecoration(
                                      color: isSelected
                                          ? ShellTheme.accent
                                              .withValues(alpha: 0.15)
                                          : Colors.transparent,
                                      borderRadius: ShellTheme.radiusSm,
                                      border: isSelected
                                          ? Border.all(
                                              color: ShellTheme.accent
                                                  .withValues(alpha: 0.5),
                                              width: 1)
                                          : null,
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          cat.icon,
                                          size: 16,
                                          color: isSelected
                                              ? ShellTheme.accent
                                              : ShellTheme.textSecondary,
                                        ),
                                        const SizedBox(width: 10),
                                        Text(
                                          cat.title,
                                          style: TextStyle(
                                            color: isSelected
                                                ? ShellTheme.textPrimary
                                                : ShellTheme.textSecondary,
                                            fontSize: 12,
                                            fontWeight: isSelected
                                                ? FontWeight.w600
                                                : FontWeight.normal,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Container(
                      color: ShellTheme.bgDark,
                      padding: const EdgeInsets.all(24),
                      child: SingleChildScrollView(
                        child: _buildTabContent(state),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTabContent(ShellState state) {
    switch (_selectedTab) {
      case 0:
        return _buildAppearanceTab(state);
      case 1:
        return _buildDisplaysTab();
      case 2:
        return _buildSoundTab(state);
      case 3:
        return _buildNetworkTab(state);
      case 4:
        return _buildPowerTab(state);
      case 5:
      default:
        return _buildAboutTab();
    }
  }

  Widget _buildAppearanceTab(ShellState state) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Appearance',
          style: TextStyle(
              color: ShellTheme.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        const Text(
          'Customize theme styling, presets, accents, and night light tint',
          style: TextStyle(color: ShellTheme.textMuted, fontSize: 12),
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            const Text(
              'Theme Preset',
              style: TextStyle(
                  color: ShellTheme.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: ShellTheme.accent.withValues(alpha: 0.15),
                borderRadius: ShellTheme.radiusSm,
              ),
              child: Text(
                state.currentPreset.name,
                style: TextStyle(
                    color: ShellTheme.accent,
                    fontSize: 10,
                    fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: ShellState.presets.values.map((preset) {
                final isSelected = state.selectedPresetId == preset.id;
                final cardWidth = (constraints.maxWidth - 20) / 3;

                return SizedBox(
                  width: cardWidth.clamp(160.0, 240.0),
                  child: _buildThemeCard(
                    preset: preset,
                    isSelected: isSelected,
                    onTap: () => state.setPreset(preset.id),
                  ),
                );
              }).toList(),
            );
          },
        ),
        const SizedBox(height: 24),
        Row(
          children: [
            const Text(
              'Accent Color',
              style: TextStyle(
                  color: ShellTheme.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600),
            ),
            const SizedBox(width: 8),
            const Text(
              'Overrides brand highlight across all surfaces',
              style: TextStyle(color: ShellTheme.textMuted, fontSize: 11),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: ShellState.accentSwatches.map((color) {
            final isSelected =
                state.activeAccent.toARGB32() == color.toARGB32();
            return _buildAccentColorDot(
              color: color,
              isSelected: isSelected,
              onTap: () => state.setAccent(color),
            );
          }).toList(),
        ),
        const SizedBox(height: 24),
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.nightlight_round,
                      size: 18, color: ShellTheme.accentYellow),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Text(
                              'Night Light Warmth',
                              style: TextStyle(
                                  color: ShellTheme.textPrimary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600),
                            ),
                            if (state.isNightLightEnabled) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 1),
                                decoration: BoxDecoration(
                                  color: ShellTheme.accentYellow
                                      .withValues(alpha: 0.2),
                                  borderRadius: ShellTheme.radiusSm,
                                ),
                                child: Text(
                                  '${state.nightLightWarmth.toInt()}% Warmth',
                                  style: const TextStyle(
                                    color: ShellTheme.accentYellow,
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        const Text(
                          'Hardware color temperature (CTM gamma) via hyprsunset',
                          style: TextStyle(
                              color: ShellTheme.textMuted, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: state.isNightLightEnabled,
                    activeThumbColor: ShellTheme.accentYellow,
                    onChanged: (_) => state.toggleNightLight(),
                  ),
                ],
              ),
              if (state.isNightLightEnabled) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Icon(Icons.wb_sunny_outlined,
                        size: 14, color: ShellTheme.textMuted),
                    Expanded(
                      child: Slider(
                        value: state.nightLightWarmth,
                        min: 0,
                        max: 100,
                        activeColor: ShellTheme.accentYellow,
                        inactiveColor: ShellTheme.border,
                        onChanged: state.setNightLightWarmth,
                      ),
                    ),
                    const Icon(Icons.wb_sunny,
                        size: 16, color: ShellTheme.accentYellow),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.mouse_outlined,
                      size: 18, color: ShellTheme.accent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Text(
                              'Pointer Scroll Speed',
                              style: TextStyle(
                                  color: ShellTheme.textPrimary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 1),
                              decoration: BoxDecoration(
                                color: ShellTheme.accent.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '${state.scrollMultiplier.toStringAsFixed(1)}x',
                                style: TextStyle(
                                    color: ShellTheme.accent,
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        const Text(
                          'Adjusts wheel detent and touchpad scroll step multiplier across all surfaces',
                          style: TextStyle(
                              color: ShellTheme.textMuted, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Text('Slow',
                      style:
                          TextStyle(color: ShellTheme.textMuted, fontSize: 10)),
                  Expanded(
                    child: Slider(
                      value: state.scrollMultiplier,
                      min: 0.5,
                      max: 6.0,
                      divisions: 55,
                      activeColor: ShellTheme.accent,
                      inactiveColor: ShellTheme.border,
                      onChanged: state.setScrollMultiplier,
                    ),
                  ),
                  const Text('Fast',
                      style:
                          TextStyle(color: ShellTheme.textMuted, fontSize: 10)),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildThemeCard({
    required ThemePreset preset,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: ShellTheme.animFast,
        height: 86,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: preset.bgCard,
          borderRadius: ShellTheme.radiusMd,
          border: Border.all(
            color: isSelected ? ShellTheme.accent : preset.border,
            width: isSelected ? 2.0 : 1.0,
          ),
          boxShadow: isSelected ? ShellTheme.glowShadow : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    color: preset.defaultAccent,
                    shape: BoxShape.circle,
                    border: Border.all(color: preset.borderLight, width: 0.5),
                  ),
                ),
                const SizedBox(width: 4),
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: preset.defaultSecondary,
                    shape: BoxShape.circle,
                  ),
                ),
                const Spacer(),
                if (isSelected)
                  Icon(Icons.check_circle, size: 15, color: ShellTheme.accent),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  preset.name,
                  style: const TextStyle(
                    color: ShellTheme.textPrimary,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  preset.description,
                  style: const TextStyle(
                    color: ShellTheme.textMuted,
                    fontSize: 9,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAccentColorDot({
    required Color color,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: ShellTheme.animFast,
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(
            color: isSelected ? Colors.white : Colors.transparent,
            width: 2.5,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: color.withValues(alpha: 0.6),
                    blurRadius: 10,
                    spreadRadius: 1,
                  ),
                ]
              : null,
        ),
        child: isSelected
            ? const Center(
                child: Icon(Icons.check, size: 14, color: Colors.white),
              )
            : null,
      ),
    );
  }

  Widget _buildDisplaysTab() {
    return Builder(
      builder: (context) {
        final outputs = ShellOutputs.of(context);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Displays & Monitors',
                style: TextStyle(
                    color: ShellTheme.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text(
                'Discovered ${outputs.length} active Wayland outputs via wl_output',
                style:
                    const TextStyle(color: ShellTheme.textMuted, fontSize: 12)),
            const SizedBox(height: 20),
            if (outputs.isEmpty)
              const GlassCard(
                child: Center(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('No Wayland outputs detected',
                        style: TextStyle(color: ShellTheme.textMuted)),
                  ),
                ),
              )
            else
              ...outputs.map((out) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: GlassCard(
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: ShellTheme.accent.withValues(alpha: 0.15),
                            borderRadius: ShellTheme.radiusMd,
                          ),
                          child: Icon(Icons.monitor,
                              size: 28, color: ShellTheme.accent),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    out.name.isNotEmpty
                                        ? out.name
                                        : 'Output ${out.id}',
                                    style: const TextStyle(
                                        color: ShellTheme.textPrimary,
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: ShellTheme.accentMint
                                          .withValues(alpha: 0.2),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: const Text('Primary',
                                        style: TextStyle(
                                            color: ShellTheme.accentMint,
                                            fontSize: 9,
                                            fontWeight: FontWeight.bold)),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Resolution: ${out.logicalSize.width.toInt()} × ${out.logicalSize.height.toInt()} • Scale: ${out.scale}x',
                                style: const TextStyle(
                                    color: ShellTheme.textSecondary,
                                    fontSize: 11),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
          ],
        );
      },
    );
  }

  Widget _buildSoundTab(ShellState state) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Sound & Audio',
            style: TextStyle(
                color: ShellTheme.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        const Text('Manage audio output levels and devices',
            style: TextStyle(color: ShellTheme.textMuted, fontSize: 12)),
        const SizedBox(height: 20),
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Master Volume',
                  style: TextStyle(
                      color: ShellTheme.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600)),
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(state.volume > 0 ? Icons.volume_up : Icons.volume_off,
                      color: ShellTheme.accent, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Slider(
                      value: state.volume,
                      min: 0,
                      max: 100,
                      activeColor: ShellTheme.accent,
                      onChanged: state.setVolume,
                    ),
                  ),
                  SizedBox(
                    width: 38,
                    child: Text('${state.volume.toInt()}%',
                        style: const TextStyle(
                            color: ShellTheme.textPrimary,
                            fontSize: 12,
                            fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildNetworkTab(ShellState state) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Network & Internet',
            style: TextStyle(
                color: ShellTheme.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        const Text('Wi-Fi, Ethernet, and connectivity status',
            style: TextStyle(color: ShellTheme.textMuted, fontSize: 12)),
        const SizedBox(height: 20),
        GlassCard(
          child: Column(
            children: [
              Row(
                children: [
                  Icon(Icons.wifi, size: 20, color: ShellTheme.accent),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            state.isWifiEnabled
                                ? state.wifiSsid
                                : 'Wi-Fi Disabled',
                            style: const TextStyle(
                                color: ShellTheme.textPrimary,
                                fontSize: 13,
                                fontWeight: FontWeight.bold)),
                        const Text('Connected, 866 Mbps (5 GHz)',
                            style: TextStyle(
                                color: ShellTheme.textMuted, fontSize: 11)),
                      ],
                    ),
                  ),
                  Switch(
                    value: state.isWifiEnabled,
                    activeThumbColor: ShellTheme.accent,
                    onChanged: (_) => state.toggleWifi(),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPowerTab(ShellState state) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Power & Battery',
            style: TextStyle(
                color: ShellTheme.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        const Text('Power profiles and battery conservation',
            style: TextStyle(color: ShellTheme.textMuted, fontSize: 12)),
        const SizedBox(height: 20),
        GlassCard(
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: ShellTheme.accentMint.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.battery_charging_full,
                    size: 24, color: ShellTheme.accentMint),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Battery: ${state.batteryLevel}% (Charging)',
                        style: const TextStyle(
                            color: ShellTheme.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.bold)),
                    const Text('Estimated time until full: 24 minutes',
                        style: TextStyle(
                            color: ShellTheme.textMuted, fontSize: 11)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAboutTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('About shellhost',
            style: TextStyle(
                color: ShellTheme.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        const Text('Zero-monolith Wayland Flutter Shell Architecture',
            style: TextStyle(color: ShellTheme.textMuted, fontSize: 12)),
        const SizedBox(height: 20),
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.rocket_launch, size: 20, color: ShellTheme.accent),
                  const SizedBox(width: 10),
                  const Text('Architecture Highlights',
                      style: TextStyle(
                          color: ShellTheme.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.bold)),
                ],
              ),
              SizedBox(height: 12),
              Text(
                '• Single Flutter Engine & Single Dart VM instance driving all native Wayland surfaces simultaneously via FlutterEngineAddView / FlutterEngineRemoveView.\n'
                '• Event loop driven via calloop ping mechanism on the main thread.\n'
                '• Sanctioned Wayland protocols: zwlr_layer_shell_v1, xdg_shell, xdg_popup, xdg_positioner, wp_fractional_scale_v1, and wp_viewporter.\n'
                '• Client-side input region synchronization for click-through transparent headroom margins.\n'
                '• Zero desktop monolith: all shell logic, bars, panels, and widgets live 100% in Flutter/Dart.',
                style: TextStyle(
                    color: ShellTheme.textSecondary, fontSize: 12, height: 1.5),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _NavCategory {
  final String title;
  final IconData icon;

  const _NavCategory(this.title, this.icon);
}
