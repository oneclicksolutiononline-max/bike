import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme.dart';

/// Cockpit-style animated arc fuel gauge (exclusive to Native App).
class FuelArcGauge extends StatelessWidget {
  final double? percent; // 0..100, null = unknown
  final String fuelText;
  final String rangeText;

  const FuelArcGauge({
    super.key,
    required this.percent,
    required this.fuelText,
    required this.rangeText,
  });

  @override
  Widget build(BuildContext context) {
    final p = (percent ?? 0).clamp(0, 100) / 100.0;
    final Color activeColor = percent == null
        ? Colors.white30
        : percent! <= 20
            ? const Color(0xFFFF5E6C)
            : percent! <= 40
                ? const Color(0xFFFFB020)
                : const Color(0xFF2FE0A6);

    return SizedBox(
      width: 148,
      height: 112,
      child: Stack(
        alignment: Alignment.center,
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: p),
            duration: const Duration(milliseconds: 650),
            curve: Curves.easeOutCubic,
            builder: (_, val, __) => CustomPaint(
              size: const Size(148, 112),
              painter: _ArcPainter(progress: val, color: activeColor),
            ),
          ),
          Positioned(
            bottom: 14,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  percent == null ? '—' : '${percent!.round()}%',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    height: 1.0,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  fuelText,
                  style: const TextStyle(color: Colors.white70, fontSize: 11.5, fontWeight: FontWeight.w600),
                ),
                if (rangeText.isNotEmpty)
                  Text(
                    rangeText,
                    style: TextStyle(color: activeColor, fontSize: 11, fontWeight: FontWeight.w600),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ArcPainter extends CustomPainter {
  final double progress;
  final Color color;
  _ArcPainter({required this.progress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height - 26);
    const radius = 58.0;
    const startAngle = math.pi * 0.85;
    const sweepAngle = math.pi * 1.30;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final track = Paint()
      ..color = Colors.white.withValues(alpha: 0.14)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 11
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, startAngle, sweepAngle, false, track);

    if (progress > 0) {
      final fill = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 11
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(rect, startAngle, sweepAngle * progress, false, fill);
    }

    // Tick marks for cockpit feel
    final tickPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.28)
      ..strokeWidth = 1.4;
    for (int i = 0; i <= 4; i++) {
      final a = startAngle + (sweepAngle * i / 4);
      final p1 = Offset(center.dx + (radius - 13) * math.cos(a), center.dy + (radius - 13) * math.sin(a));
      final p2 = Offset(center.dx + (radius - 8) * math.cos(a), center.dy + (radius - 8) * math.sin(a));
      canvas.drawLine(p1, p2, tickPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _ArcPainter old) => old.progress != progress || old.color != color;
}

class StatusBadge extends StatelessWidget {
  final String label;
  final Color color;
  final IconData? icon;
  const StatusBadge({super.key, required this.label, required this.color, this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: color),
          ),
        ],
      ),
    );
  }
}

Color severityColor(String sev) {
  switch (sev) {
    case 'error':
    case 'overdue':
      return BikeColors.danger;
    case 'warning':
    case 'due':
    case 'urgent':
    case 'soon':
      return BikeColors.warning;
    case 'ok':
    case 'completed':
    case 'success':
      return BikeColors.success;
    default:
      return BikeColors.primary;
  }
}
