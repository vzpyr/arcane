import 'package:flutter/material.dart';
import 'package:shellhost/shellhost.dart';
import '../theme/shell_theme.dart';

class WindowFrame extends StatefulWidget {
  final String title;
  final IconData icon;
  final String? subtitle;
  final VoidCallback onClose;
  final VoidCallback? onMinimize;
  final VoidCallback? onMaximize;
  final Widget child;

  const WindowFrame({
    super.key,
    required this.title,
    required this.icon,
    this.subtitle,
    required this.onClose,
    this.onMinimize,
    this.onMaximize,
    required this.child,
  });

  @override
  State<WindowFrame> createState() => _WindowFrameState();
}

class _WindowFrameState extends State<WindowFrame> {
  bool _isCloseHovered = false;
  bool _isMaxHovered = false;
  bool _isMinHovered = false;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: ShellTheme.bgDark,
        borderRadius: ShellTheme.radiusLg,
        border: Border.all(color: ShellTheme.borderLight, width: 1.0),
        boxShadow: const [
          BoxShadow(
            color: Color(0x99000000),
            blurRadius: 28,
            offset: Offset(0, 10),
          ),
          BoxShadow(
            color: Color(0x2289B4FA),
            blurRadius: 16,
            offset: Offset(0, 0),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          // Client-Side Draggable Title Bar
          WindowDragArea(
            child: Container(
              height: 42,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: ShellTheme.bgSurface,
                border: Border(
                  bottom: BorderSide(color: ShellTheme.border, width: 1.0),
                ),
              ),
              child: Row(
                children: [
                  Icon(widget.icon, size: 18, color: ShellTheme.accent),
                  const SizedBox(width: 10),
                  Text(
                    widget.title,
                    style: const TextStyle(
                      color: ShellTheme.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.2,
                    ),
                  ),
                  if (widget.subtitle != null) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: ShellTheme.bgCard,
                        borderRadius: ShellTheme.radiusSm,
                        border: Border.all(color: ShellTheme.border, width: 0.5),
                      ),
                      child: Text(
                        widget.subtitle!,
                        style: const TextStyle(
                          color: ShellTheme.textMuted,
                          fontSize: 10,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                  const Spacer(),
                  // Window Action Controls
                  _buildControlButton(
                    icon: Icons.remove,
                    isHovered: _isMinHovered,
                    hoverColor: ShellTheme.accentYellow,
                    onHover: (h) => setState(() => _isMinHovered = h),
                    onTap: widget.onMinimize ?? () {},
                  ),
                  const SizedBox(width: 6),
                  _buildControlButton(
                    icon: Icons.crop_square,
                    isHovered: _isMaxHovered,
                    hoverColor: ShellTheme.accentMint,
                    onHover: (h) => setState(() => _isMaxHovered = h),
                    onTap: widget.onMaximize ?? () {},
                  ),
                  const SizedBox(width: 6),
                  _buildControlButton(
                    icon: Icons.close,
                    isHovered: _isCloseHovered,
                    hoverColor: ShellTheme.accentRed,
                    onHover: (h) => setState(() => _isCloseHovered = h),
                    onTap: widget.onClose,
                  ),
                ],
              ),
            ),
          ),
          // Content Area
          Expanded(child: widget.child),
        ],
      ),
    );
  }

  Widget _buildControlButton({
    required IconData icon,
    required bool isHovered,
    required Color hoverColor,
    required ValueChanged<bool> onHover,
    required VoidCallback onTap,
  }) {
    return MouseRegion(
      onEnter: (_) => onHover(true),
      onExit: (_) => onHover(false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: ShellTheme.animFast,
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: isHovered ? hoverColor.withValues(alpha: 0.2) : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Center(
            child: Icon(
              icon,
              size: 14,
              color: isHovered ? hoverColor : ShellTheme.textMuted,
            ),
          ),
        ),
      ),
    );
  }
}
