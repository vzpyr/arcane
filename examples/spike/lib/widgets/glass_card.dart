import 'package:flutter/material.dart';
import '../theme/shell_theme.dart';

class GlassCard extends StatefulWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final BorderRadius? borderRadius;
  final VoidCallback? onTap;
  final Color? borderColor;
  final Color? backgroundColor;
  final bool isInteractive;

  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(12),
    this.borderRadius,
    this.onTap,
    this.borderColor,
    this.backgroundColor,
    this.isInteractive = false,
  });

  @override
  State<GlassCard> createState() => _GlassCardState();
}

class _GlassCardState extends State<GlassCard> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final effectiveBorderRadius = widget.borderRadius ?? ShellTheme.radiusMd;
    final isClickable = widget.onTap != null || widget.isInteractive;

    return MouseRegion(
      onEnter: (_) {
        if (isClickable) setState(() => _isHovered = true);
      },
      onExit: (_) {
        if (isClickable) setState(() => _isHovered = false);
      },
      cursor: isClickable ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: ShellTheme.animFast,
          curve: Curves.easeOut,
          padding: widget.padding,
          decoration: BoxDecoration(
            color: widget.backgroundColor ??
                (_isHovered ? ShellTheme.bgCardHover : ShellTheme.bgCard),
            borderRadius: effectiveBorderRadius,
            border: Border.all(
              color: _isHovered
                  ? (widget.borderColor ?? ShellTheme.accent)
                  : (widget.borderColor ?? ShellTheme.border),
              width: 1.0,
            ),
            boxShadow:
                _isHovered ? ShellTheme.glowShadow : ShellTheme.softShadow,
          ),
          child: widget.child,
        ),
      ),
    );
  }
}
