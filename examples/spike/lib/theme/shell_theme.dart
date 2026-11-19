import 'package:flutter/material.dart';
import '../state/shell_state.dart';

/// Design tokens and dynamic theming system for the shellhost showcase.
class ShellTheme {
  // Brand & Accent Colors (Dynamic, driven by ShellState)
  static Color get accent => ShellState.instance.activeAccent;
  static Color get accentSecondary => ShellState.instance.activeSecondary;

  // Backgrounds & Surfaces (Dynamic, driven by selected ThemePreset)
  static Color get bgDark => ShellState.instance.currentPreset.bgDark;
  static Color get bgSurface => ShellState.instance.currentPreset.bgSurface;
  static Color get bgCard => ShellState.instance.currentPreset.bgCard;
  static Color get bgCardHover => ShellState.instance.currentPreset.bgCardHover;
  static Color get bgElevated => ShellState.instance.currentPreset.bgElevated;

  // Borders & Dividers (Dynamic)
  static Color get border => ShellState.instance.currentPreset.border;
  static Color get borderLight => ShellState.instance.currentPreset.borderLight;
  static Color get borderGlow => accent.withValues(alpha: 0.4);

  // Constant Semantic Swatches
  static const Color accentBlue = Color(0xFF89B4FA);
  static const Color accentPurple = Color(0xFFCBA6F7);
  static const Color accentPink = Color(0xFFF5C2E7);
  static const Color accentMint = Color(0xFFA6E3A1);
  static const Color accentPeach = Color(0xFFFAB387);
  static const Color accentYellow = Color(0xFFF9E2AF);
  static const Color accentRed = Color(0xFFF38BA8);
  static const Color accentCyan = Color(0xFF89DCEB);
  static const Color accentNeon = Color(0xFF00FFC2);

  // Text Colors
  static const Color textPrimary = Color(0xFFCDD6F4);
  static const Color textSecondary = Color(0xFFA6ADC8);
  static const Color textMuted = Color(0xFF6C7086);

  // Dynamic Gradients
  static LinearGradient get accentGradient => LinearGradient(
    colors: [accent, accentSecondary],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static LinearGradient get neonGradient => LinearGradient(
    colors: [accentCyan, accent],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient warmGradient = LinearGradient(
    colors: [accentPeach, accentPink],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static LinearGradient get cardGradient => LinearGradient(
    colors: [bgCard.withValues(alpha: 0.93), bgSurface.withValues(alpha: 0.87)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static LinearGradient get glassGradient => LinearGradient(
    colors: [border.withValues(alpha: 0.2), bgSurface.withValues(alpha: 0.1)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  // Shadows
  static const List<BoxShadow> softShadow = [
    BoxShadow(
      color: Color(0x66000000),
      blurRadius: 16,
      offset: Offset(0, 6),
    ),
  ];

  static List<BoxShadow> get glowShadow => [
    BoxShadow(
      color: accent.withValues(alpha: 0.25),
      blurRadius: 12,
      offset: const Offset(0, 0),
    ),
  ];

  // Common Border Radii
  static const BorderRadius radiusSm = BorderRadius.all(Radius.circular(8));
  static const BorderRadius radiusMd = BorderRadius.all(Radius.circular(12));
  static const BorderRadius radiusLg = BorderRadius.all(Radius.circular(16));
  static const BorderRadius radiusPill = BorderRadius.all(Radius.circular(999));

  // Animations
  static const Duration animFast = Duration(milliseconds: 150);
  static const Duration animNormal = Duration(milliseconds: 250);
  static const Duration animSlow = Duration(milliseconds: 400);

  static const Curve curveSmooth = Curves.easeOutCubic;
  static const Curve curveSpring = Curves.easeOutBack;

  /// Creates a unified dark ThemeData for shell surfaces matching active preset.
  static ThemeData createTheme() {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: Colors.transparent,
      colorScheme: ColorScheme.dark(
        primary: accent,
        secondary: accentSecondary,
        surface: bgSurface,
        error: accentRed,
        onPrimary: bgDark,
        onSecondary: bgDark,
        onSurface: textPrimary,
      ),
      cardTheme: CardThemeData(
        color: bgCard,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: radiusMd,
          side: BorderSide(color: border, width: 1),
        ),
      ),
      textTheme: const TextTheme(
        titleLarge: TextStyle(
          color: textPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.3,
        ),
        titleMedium: TextStyle(
          color: textPrimary,
          fontSize: 14,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
        ),
        bodyLarge: TextStyle(
          color: textPrimary,
          fontSize: 13,
          fontWeight: FontWeight.normal,
        ),
        bodyMedium: TextStyle(
          color: textSecondary,
          fontSize: 12,
          fontWeight: FontWeight.normal,
        ),
        labelSmall: TextStyle(
          color: textMuted,
          fontSize: 10,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.4,
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: bgCard,
          borderRadius: radiusSm,
          border: Border.all(color: borderLight, width: 1),
          boxShadow: softShadow,
        ),
        textStyle: const TextStyle(
          color: textPrimary,
          fontSize: 11,
          fontWeight: FontWeight.w500,
        ),
        waitDuration: const Duration(milliseconds: 300),
      ),
    );
  }
}
