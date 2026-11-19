import 'dart:math';
import 'package:flutter/material.dart';
import '../theme/shell_theme.dart';

class SparklineChart extends StatelessWidget {
  final List<double> data;
  final double minVal;
  final double maxVal;
  final Color? lineColor;
  final Color? fillColor;

  const SparklineChart({
    super.key,
    required this.data,
    this.minVal = 0.0,
    this.maxVal = 100.0,
    this.lineColor,
    this.fillColor,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveLineColor = lineColor ?? ShellTheme.accent;
    final effectiveFillColor = fillColor ?? effectiveLineColor.withValues(alpha: 0.2);

    return CustomPaint(
      painter: _SparklinePainter(
        data: data,
        minVal: minVal,
        maxVal: maxVal,
        lineColor: effectiveLineColor,
        fillColor: effectiveFillColor,
      ),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  final List<double> data;
  final double minVal;
  final double maxVal;
  final Color lineColor;
  final Color fillColor;

  _SparklinePainter({
    required this.data,
    required this.minVal,
    required this.maxVal,
    required this.lineColor,
    required this.fillColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (data.length < 2) return;

    final path = Path();
    final fillPath = Path();

    final stepX = size.width / (data.length - 1);
    final range = (maxVal - minVal).clamp(1.0, double.infinity);

    double getY(double val) {
      final norm = ((val - minVal) / range).clamp(0.0, 1.0);
      return size.height - (norm * size.height);
    }

    final points = <Offset>[];
    for (int i = 0; i < data.length; i++) {
      points.add(Offset(i * stepX, getY(data[i])));
    }

    path.moveTo(points.first.dx, points.first.dy);
    fillPath.moveTo(points.first.dx, size.height);
    fillPath.lineTo(points.first.dx, points.first.dy);

    for (int i = 0; i < points.length - 1; i++) {
      final p0 = points[i];
      final p1 = points[i + 1];
      final ctrlX = (p0.dx + p1.dx) / 2;
      path.cubicTo(ctrlX, p0.dy, ctrlX, p1.dy, p1.dx, p1.dy);
      fillPath.cubicTo(ctrlX, p0.dy, ctrlX, p1.dy, p1.dx, p1.dy);
    }

    fillPath.lineTo(size.width, size.height);
    fillPath.close();

    // Draw Fill with vertical gradient
    final fillPaint = Paint()
      ..shader = LinearGradient(
        colors: [fillColor, fillColor.withValues(alpha: 0.0)],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height))
      ..style = PaintingStyle.fill;
    canvas.drawPath(fillPath, fillPaint);

    // Draw Stroke
    final strokePaint = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, strokePaint);
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter oldDelegate) => true;
}

class CircularGauge extends StatelessWidget {
  final double value; // 0..100
  final double size;
  final double strokeWidth;
  final Color? trackColor;
  final Color? progressColor;
  final Widget? centerChild;

  const CircularGauge({
    super.key,
    required this.value,
    this.size = 64,
    this.strokeWidth = 6,
    this.trackColor,
    this.progressColor,
    this.centerChild,
  });

  @override
  Widget build(BuildContext context) {
    final effTrackColor = trackColor ?? ShellTheme.bgCardHover;
    final effProgressColor = progressColor ?? ShellTheme.accent;

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size(size, size),
            painter: _CircularGaugePainter(
              progress: (value / 100.0).clamp(0.0, 1.0),
              strokeWidth: strokeWidth,
              trackColor: effTrackColor,
              progressColor: effProgressColor,
            ),
          ),
          if (centerChild != null) centerChild!,
        ],
      ),
    );
  }
}

class _CircularGaugePainter extends CustomPainter {
  final double progress;
  final double strokeWidth;
  final Color trackColor;
  final Color progressColor;

  _CircularGaugePainter({
    required this.progress,
    required this.strokeWidth,
    required this.trackColor,
    required this.progressColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (min(size.width, size.height) - strokeWidth) / 2;

    // Track
    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, radius, trackPaint);

    // Progress Arc
    final progressPaint = Paint()
      ..color = progressColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    final sweepAngle = 2 * pi * progress;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -pi / 2,
      sweepAngle,
      false,
      progressPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _CircularGaugePainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.progressColor != progressColor;
}

class AudioVisualizer extends StatefulWidget {
  final bool isPlaying;
  final Color? color;
  final int barCount;
  final double height;

  const AudioVisualizer({
    super.key,
    required this.isPlaying,
    this.color,
    this.barCount = 4,
    this.height = 14,
  });

  @override
  State<AudioVisualizer> createState() => _AudioVisualizerState();
}

class _AudioVisualizerState extends State<AudioVisualizer>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    )..repeat(reverse: true);
  }

  @override
  void didUpdateWidget(AudioVisualizer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying && !_controller.isAnimating) {
      _controller.repeat(reverse: true);
    } else if (!widget.isPlaying && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: List.generate(widget.barCount, (index) {
            final phase = (index * 0.3);
            final val = widget.isPlaying
                ? (sin((_controller.value * 2 * pi) + phase).abs() * 0.75 + 0.25)
                : 0.3;
            return Container(
              width: 3,
              height: widget.height * val,
              margin: const EdgeInsets.symmetric(horizontal: 1),
              decoration: BoxDecoration(
                color: widget.color ?? ShellTheme.accent,
                borderRadius: BorderRadius.circular(2),
              ),
            );
          }),
        );
      },
    );
  }
}

class PillBadge extends StatelessWidget {
  final IconData? icon;
  final String label;
  final Color? color;
  final Color? textColor;
  final VoidCallback? onTap;

  const PillBadge({
    super.key,
    this.icon,
    required this.label,
    this.color,
    this.textColor,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveColor = color ?? ShellTheme.bgCard;
    final effectiveTextColor = textColor ?? ShellTheme.textPrimary;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: effectiveColor,
          borderRadius: ShellTheme.radiusPill,
          border: Border.all(color: ShellTheme.border, width: 0.8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 12, color: effectiveTextColor),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: TextStyle(
                color: effectiveTextColor,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
