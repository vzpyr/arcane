import 'package:flutter/material.dart';
import '../state/shell_state.dart';
import '../theme/shell_theme.dart';
import '../widgets/glass_card.dart';

class QuickSettingsPopup extends StatelessWidget {
  final VoidCallback onClose;

  const QuickSettingsPopup({super.key, required this.onClose});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ShellState.instance,
      builder: (context, _) {
        final state = ShellState.instance;

        return Material(
          type: MaterialType.transparency,
          child: Container(
            width: 340,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: ShellTheme.bgDark.withValues(alpha: 0.95),
              borderRadius: ShellTheme.radiusLg,
              border: Border.all(color: ShellTheme.borderLight, width: 1.2),
              boxShadow: const [
                BoxShadow(
                  color: Color(0xAA000000),
                  blurRadius: 24,
                  offset: Offset(0, 8),
                ),
                BoxShadow(
                  color: Color(0x2289B4FA),
                  blurRadius: 16,
                  offset: Offset(0, 0),
                ),
              ],
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.tune, size: 16, color: ShellTheme.accent),
                      const SizedBox(width: 8),
                      const Text(
                        'Control Center',
                        style: TextStyle(
                          color: ShellTheme.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: const Icon(Icons.close, size: 16),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        color: ShellTheme.textMuted,
                        onPressed: onClose,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: _buildToggleTile(
                          icon: Icons.wifi,
                          title: 'Wi-Fi',
                          subtitle:
                              state.isWifiEnabled ? state.wifiSsid : 'Disabled',
                          isActive: state.isWifiEnabled,
                          activeColor: ShellTheme.accent,
                          onTap: state.toggleWifi,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _buildToggleTile(
                          icon: Icons.bluetooth,
                          title: 'Bluetooth',
                          subtitle: state.isBluetoothEnabled
                              ? state.bluetoothDevice
                              : 'Off',
                          isActive: state.isBluetoothEnabled,
                          activeColor: ShellTheme.accentSecondary,
                          onTap: state.toggleBluetooth,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _buildToggleTile(
                          icon: Icons.do_not_disturb_on,
                          title: 'Do Not Disturb',
                          subtitle: state.isDndEnabled ? 'Active' : 'Off',
                          isActive: state.isDndEnabled,
                          activeColor: ShellTheme.accentPeach,
                          onTap: state.toggleDnd,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _buildToggleTile(
                          icon: Icons.nightlight_round,
                          title: 'Night Light',
                          subtitle: state.isNightLightEnabled
                              ? '${state.nightLightWarmth.toInt()}%'
                              : 'Off',
                          isActive: state.isNightLightEnabled,
                          activeColor: ShellTheme.accentYellow,
                          onTap: state.toggleNightLight,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _buildSliderRow(
                    icon: Icons.brightness_6,
                    label: 'Display',
                    value: state.brightness,
                    onChanged: state.setBrightness,
                    color: ShellTheme.accentYellow,
                  ),
                  const SizedBox(height: 12),
                  _buildSliderRow(
                    icon: state.volume > 0 ? Icons.volume_up : Icons.volume_off,
                    label: 'Volume',
                    value: state.volume,
                    onChanged: state.setVolume,
                    color: ShellTheme.accent,
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: ShellTheme.bgSurface,
                      borderRadius: ShellTheme.radiusMd,
                      border: Border.all(color: ShellTheme.border, width: 0.8),
                    ),
                    child: Row(
                      children: [
                        _buildProfilePill(
                          label: 'Power Saver',
                          icon: Icons.eco,
                          isSelected: state.powerProfile == 'Power Saver',
                          color: ShellTheme.accentMint,
                          onTap: () => state.setPowerProfile('Power Saver'),
                        ),
                        _buildProfilePill(
                          label: 'Balanced',
                          icon: Icons.balance,
                          isSelected: state.powerProfile == 'Balanced',
                          color: ShellTheme.accent,
                          onTap: () => state.setPowerProfile('Balanced'),
                        ),
                        _buildProfilePill(
                          label: 'Performance',
                          icon: Icons.bolt,
                          isSelected: state.powerProfile == 'Performance',
                          color: ShellTheme.accentPink,
                          onTap: () => state.setPowerProfile('Performance'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _buildPowerButton(Icons.lock_outline, 'Lock', () {}),
                      _buildPowerButton(Icons.bedtime_outlined, 'Sleep', () {}),
                      _buildPowerButton(Icons.restart_alt, 'Restart', () {}),
                      _buildPowerButton(
                          Icons.power_settings_new, 'Shut Down', () {},
                          isDanger: true),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildToggleTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool isActive,
    required Color activeColor,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: ShellTheme.animFast,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: isActive
              ? activeColor.withValues(alpha: 0.15)
              : ShellTheme.bgSurface,
          borderRadius: ShellTheme.radiusMd,
          border: Border.all(
            color: isActive
                ? activeColor.withValues(alpha: 0.6)
                : ShellTheme.border,
            width: 1.0,
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: isActive ? activeColor : ShellTheme.bgCard,
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: 14,
                color: isActive ? ShellTheme.bgDark : ShellTheme.textMuted,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isActive
                          ? ShellTheme.textPrimary
                          : ShellTheme.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isActive ? activeColor : ShellTheme.textMuted,
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSliderRow({
    required IconData icon,
    required String label,
    required double value,
    required ValueChanged<double> onChanged,
    required Color color,
  }) {
    return Row(
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: SliderTheme(
            data: SliderThemeData(
              trackHeight: 6,
              activeTrackColor: color,
              inactiveTrackColor: ShellTheme.bgSurface,
              thumbColor: color,
              overlayColor: color.withValues(alpha: 0.2),
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              trackShape: const RoundedRectSliderTrackShape(),
            ),
            child: Slider(
              value: value,
              min: 0,
              max: 100,
              onChanged: onChanged,
            ),
          ),
        ),
        const SizedBox(width: 6),
        SizedBox(
          width: 32,
          child: Text(
            '${value.toInt()}%',
            style: const TextStyle(
              color: ShellTheme.textMuted,
              fontSize: 11,
              fontWeight: FontWeight.w500,
            ),
            textAlign: TextAlign.right,
          ),
        ),
      ],
    );
  }

  Widget _buildProfilePill({
    required String label,
    required IconData icon,
    required bool isSelected,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: ShellTheme.animFast,
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(
            color:
                isSelected ? color.withValues(alpha: 0.2) : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isSelected ? color : Colors.transparent,
              width: 1,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 12,
                color: isSelected ? color : ShellTheme.textMuted,
              ),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  color: isSelected
                      ? ShellTheme.textPrimary
                      : ShellTheme.textMuted,
                  fontSize: 10,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPowerButton(
    IconData icon,
    String tooltip,
    VoidCallback onTap, {
    bool isDanger = false,
  }) {
    return Tooltip(
      message: tooltip,
      child: GlassCard(
        padding: const EdgeInsets.all(8),
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        borderColor: isDanger
            ? ShellTheme.accentRed.withValues(alpha: 0.3)
            : ShellTheme.border,
        child: Icon(
          icon,
          size: 16,
          color: isDanger ? ShellTheme.accentRed : ShellTheme.textSecondary,
        ),
      ),
    );
  }
}
