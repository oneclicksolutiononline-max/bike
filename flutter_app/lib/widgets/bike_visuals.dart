import 'package:flutter/material.dart' hide Text;
import '../theme.dart';
import 'words.dart';
import '../l10n/tongue.dart';
import '../layout.dart';

/// 12-segment horizontal pill fuel gauge matching the Home card reference.
class SegmentedFuelBar extends StatelessWidget {
  final double? percent; // 0..100
  final int segments;
  const SegmentedFuelBar(
      {super.key, required this.percent, this.segments = 12});

  @override
  Widget build(BuildContext context) {
    final p = (percent ?? 0).clamp(0, 100);
    final filledCount = percent == null
        ? 0
        : ((p / 100.0) * segments).round().clamp(0, segments);
    final isLow = percent != null && percent! <= 20;
    final fillColor = isLow ? context.palette.danger : BikeColors.activeGreen;
    final emptyColor = context.palette.fill;

    return Row(
      children: List.generate(segments, (i) {
        final filled = i < filledCount;
        return Expanded(
          child: Container(
            height: 8,
            margin: EdgeInsets.only(right: i == segments - 1 ? 0 : 4),
            decoration: BoxDecoration(
              color: filled ? fillColor : emptyColor,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        );
      }),
    );
  }
}

/// Bar chart of kilometres. The tallest bar is highlighted.
class DistanceChart extends StatelessWidget {
  final List<double> values;
  final List<String> labels;
  const DistanceChart({super.key, required this.values, required this.labels});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final maxVal = values.fold<double>(0, (a, b) => b > a ? b : a);
    final peak = values.indexOf(maxVal);
    return SizedBox(
      height: 128 + MediaQuery.textScalerOf(context).scale(12) * 2.65,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (int i = 0; i < values.length; i++)
            Expanded(
              child: Semantics(
                label: tr('${labels[i]}: ${values[i].round()} km'),
                excludeSemantics: true,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    FittedBox(
                      child: Text(values[i].round().toString(),
                          style: TextStyle(
                              fontSize: Type.caption,
                              height: 1.3,
                              fontWeight: FontWeight.w600,
                              color:
                                  i == peak && maxVal > 0 ? p.accent : p.muted,
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ])),
                    ),
                    const SizedBox(height: 6),
                    TweenAnimationBuilder<double>(
                      tween: Tween(end: maxVal <= 0 ? 0 : values[i] / maxVal),
                      duration: const Duration(milliseconds: 450),
                      curve: Curves.easeOutCubic,
                      builder: (_, v, __) => Container(
                        height: 4 + 104 * v,
                        margin: EdgeInsets.symmetric(
                            horizontal: values.length > 7 ? 3 : 9),
                        decoration: BoxDecoration(
                          color: i == peak && maxVal > 0
                              ? p.accent
                              : p.text.withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    FittedBox(
                      child: Text(labels[i],
                          style: TextStyle(
                              fontSize: Type.caption,
                              height: 1.3,
                              color: p.muted)),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class StatusBadge extends StatelessWidget {
  final String label;
  final Color color;
  final Color? bg;
  final IconData? icon;
  const StatusBadge(
      {super.key,
      required this.label,
      required this.color,
      this.bg,
      this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg ?? color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11, color: color),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: TextStyle(
                fontSize: Type.tiny, fontWeight: FontWeight.w700, color: color),
          ),
        ],
      ),
    );
  }
}

Color severityColor(BuildContext context, String sev) {
  final p = context.palette;
  switch (sev) {
    case 'error':
    case 'overdue':
    case 'expired':
      return p.danger;
    case 'warning':
    case 'due':
    case 'urgent':
    case 'soon':
      return p.warning;
    case 'ok':
    case 'completed':
    case 'success':
      return p.success;
    default:
      return p.accent;
  }
}

/// Crisp vector commuter motorcycle illustration for the Home Hero Card.
/// Replaced automatically whenever the owner uploads their real bike photo.
class BikeHeroArtwork extends StatelessWidget {
  final double width;
  final double height;
  const BikeHeroArtwork({super.key, this.width = 148, this.height = 104});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: CustomPaint(painter: _BikeArtPainter()),
    );
  }
}

class _BikeArtPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 160;
    final sy = size.height / 112;
    canvas.save();
    canvas.scale(sx, sy);

    // Soft studio ground shadow
    canvas.drawOval(
      const Rect.fromLTWH(16, 92, 130, 12),
      Paint()..color = const Color(0xFF0F172A).withValues(alpha: 0.14),
    );

    final tire = Paint()..color = const Color(0xFF151C28);
    final rim = Paint()
      ..color = const Color(0xFFCBD5E1)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6;
    final spoke = Paint()
      ..color = const Color(0xFF64748B)
      ..strokeWidth = 1.6;
    final darkMetal = Paint()..color = const Color(0xFF1E293B);
    final alloy = Paint()..color = const Color(0xFF94A3B8);
    final bodyBlue = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF1E3A8A), Color(0xFF0B1733)],
      ).createShader(const Rect.fromLTWH(40, 26, 95, 45));
    final chrome = Paint()
      ..color = const Color(0xFFE2E8F0)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round;

    // Rear & Front wheels
    const rear = Offset(122, 74);
    const front = Offset(38, 76);
    for (final c in [front, rear]) {
      canvas.drawCircle(c, 22, tire);
      canvas.drawCircle(c, 15, Paint()..color = const Color(0xFF283447));
      canvas.drawCircle(c, 14, rim);
      canvas.drawCircle(c, 4.5, alloy);
      for (int i = 0; i < 6; i++) {
        final dx = [14.0, 7.0, -7.0, -14.0, -7.0, 7.0][i];
        final dy = [0.0, 12.0, 12.0, 0.0, -12.0, -12.0][i];
        canvas.drawLine(c, Offset(c.dx + dx, c.dy + dy), spoke);
      }
    }

    // Swingarm & Exhaust
    canvas.drawLine(
        const Offset(86, 70),
        rear,
        Paint()
          ..color = const Color(0xFF475569)
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round);
    final exhaust = Path()
      ..moveTo(76, 74)
      ..lineTo(138, 66)
      ..lineTo(140, 73)
      ..lineTo(80, 79)
      ..close();
    canvas.drawPath(exhaust, Paint()..color = const Color(0xFF334155));
    canvas.drawLine(
        const Offset(88, 73), const Offset(136, 68), chrome..strokeWidth = 2.0);

    // Engine block
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            const Rect.fromLTWH(64, 54, 30, 24), const Radius.circular(6)),
        darkMetal);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            const Rect.fromLTWH(70, 60, 18, 12), const Radius.circular(3)),
        alloy);

    // Front forks
    canvas.drawLine(
        const Offset(54, 29),
        front,
        Paint()
          ..color = const Color(0xFFCBD5E1)
          ..strokeWidth = 4.2
          ..strokeCap = StrokeCap.round);
    canvas.drawLine(
        const Offset(57, 30),
        Offset(front.dx + 4, front.dy),
        Paint()
          ..color = const Color(0xFF64748B)
          ..strokeWidth = 2.2);

    // Front fender
    final fender = Path()
      ..moveTo(18, 63)
      ..quadraticBezierTo(34, 48, 56, 60)
      ..quadraticBezierTo(40, 56, 22, 66)
      ..close();
    canvas.drawPath(fender, bodyBlue);

    // Tank + Side fairing + Tail cowl
    final tank = Path()
      ..moveTo(54, 36)
      ..quadraticBezierTo(72, 24, 92, 34)
      ..quadraticBezierTo(84, 52, 62, 52)
      ..quadraticBezierTo(52, 46, 54, 36)
      ..close();
    canvas.drawPath(tank, bodyBlue);
    // Tank highlight stripe
    canvas.drawLine(
        const Offset(60, 36),
        const Offset(86, 36),
        Paint()
          ..color = const Color(0xFF93C5FD)
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round);

    // Seat
    final seat = Path()
      ..moveTo(85, 36)
      ..quadraticBezierTo(106, 34, 134, 29)
      ..lineTo(132, 38)
      ..quadraticBezierTo(108, 43, 86, 44)
      ..close();
    canvas.drawPath(seat, Paint()..color = const Color(0xFF111827));

    // Side panel & tail grab rail
    final tail = Path()
      ..moveTo(84, 43)
      ..lineTo(138, 34)
      ..lineTo(144, 40)
      ..lineTo(94, 54)
      ..close();
    canvas.drawPath(tail, bodyBlue);
    canvas.drawLine(const Offset(130, 31), const Offset(146, 28),
        chrome..strokeWidth = 2.6);

    // Headlight cowl & lens
    final cowl = Path()
      ..moveTo(35, 29)
      ..lineTo(56, 22)
      ..lineTo(59, 40)
      ..lineTo(40, 44)
      ..close();
    canvas.drawPath(cowl, bodyBlue);
    canvas.drawOval(const Rect.fromLTWH(34, 30, 8, 13),
        Paint()..color = const Color(0xFFE0F2FE));

    // Handlebar & Mirror
    canvas.drawLine(
        const Offset(53, 25),
        const Offset(63, 18),
        Paint()
          ..color = const Color(0xFF0F172A)
          ..strokeWidth = 3.2
          ..strokeCap = StrokeCap.round);
    canvas.drawLine(
        const Offset(61, 19),
        const Offset(66, 9),
        Paint()
          ..color = const Color(0xFF334155)
          ..strokeWidth = 2.0);
    canvas.drawOval(const Rect.fromLTWH(61, 5, 11, 7),
        Paint()..color = const Color(0xFF0F172A));

    // Red tail lamp hint
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            const Rect.fromLTWH(139, 34, 6, 5), const Radius.circular(2)),
        Paint()..color = const Color(0xFFEF4444));

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
