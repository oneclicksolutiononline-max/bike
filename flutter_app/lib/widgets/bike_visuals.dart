import 'package:flutter/material.dart';
import '../theme.dart';

/// Rounded Royal-Blue brand monogram icon (matches "R" badge in header).
class BrandMonogram extends StatelessWidget {
  final String letter;
  const BrandMonogram({super.key, this.letter = 'R'});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: BikeColors.primary,
        borderRadius: BorderRadius.circular(10),
      ),
      alignment: Alignment.center,
      child: Text(
        letter.isEmpty ? 'R' : letter[0].toUpperCase(),
        style: const TextStyle(
          color: Colors.white,
          fontSize: 19,
          fontWeight: FontWeight.w900,
          fontStyle: FontStyle.italic,
          height: 1.0,
        ),
      ),
    );
  }
}

/// 12-segment horizontal pill fuel gauge matching the Home card reference.
class SegmentedFuelBar extends StatelessWidget {
  final double? percent; // 0..100
  final int segments;
  const SegmentedFuelBar({super.key, required this.percent, this.segments = 12});

  @override
  Widget build(BuildContext context) {
    final p = (percent ?? 0).clamp(0, 100);
    final filledCount = percent == null ? 0 : ((p / 100.0) * segments).round().clamp(0, segments);
    final isLow = percent != null && percent! <= 20;
    final fillColor = isLow ? BikeColors.danger : BikeColors.primary;
    final emptyColor = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF23324D)
        : const Color(0xFFDCE7FB);

    return Row(
      children: List.generate(segments, (i) {
        final filled = i < filledCount;
        return Expanded(
          child: Container(
            height: 11,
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

/// Dark stylized vector route map card for Ride Active state (60fps CustomPainter, zero API keys).
class ActiveRouteMapCard extends StatelessWidget {
  final String startLabel;
  final String endLabel;
  final VoidCallback? onRecenter;

  const ActiveRouteMapCard({
    super.key,
    required this.startLabel,
    required this.endLabel,
    this.onRecenter,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: Container(
        height: 205,
        decoration: const BoxDecoration(
          color: Color(0xFF192438),
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(painter: _VectorMapPainter()),
            ),
            // Ride active pill (top-left)
            Positioned(
              left: 12,
              top: 12,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFF0E2921).withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(color: BikeColors.activeGreen.withValues(alpha: 0.35)),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.circle, size: 7, color: BikeColors.activeGreen),
                    SizedBox(width: 6),
                    Text(
                      'Ride active',
                      style: TextStyle(color: Color(0xFF6EE7B7), fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
            ),
            // Start label
            Positioned(
              left: 18,
              bottom: 54,
              child: _MapLabel(text: startLabel),
            ),
            // Destination / last stop label
            Positioned(
              right: 18,
              top: 94,
              child: _MapLabel(text: endLabel),
            ),
            // Recenter target button
            Positioned(
              right: 12,
              bottom: 12,
              child: Material(
                color: const Color(0xFF121A2A).withValues(alpha: 0.92),
                shape: CircleBorder(side: BorderSide(color: Colors.white.withValues(alpha: 0.14))),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: onRecenter,
                  child: const Padding(
                    padding: EdgeInsets.all(9),
                    child: Icon(Icons.my_location_rounded, size: 18, color: Colors.white70),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MapLabel extends StatelessWidget {
  final String text;
  const _MapLabel({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF0C121E).withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Text(
        text.length > 16 ? '${text.substring(0, 15)}…' : text,
        style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _VectorMapPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    // Subtle dark land/park blocks
    final park = Paint()..color = const Color(0xFF1E2D45);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(size.width * 0.56, 0, size.width * 0.25, size.height * 0.42), const Radius.circular(18)), park);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(size.width * 0.04, size.height * 0.55, size.width * 0.30, size.height * 0.42), const Radius.circular(16)), park);

    // Subtle river ribbon
    final river = Paint()
      ..color = const Color(0xFF12233E)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 22
      ..strokeCap = StrokeCap.round;
    final rPath = Path()
      ..moveTo(-10, size.height * 0.85)
      ..quadraticBezierTo(size.width * 0.28, size.height * 0.45, size.width * 0.48, size.height * 0.28)
      ..quadraticBezierTo(size.width * 0.72, size.height * 0.08, size.width + 10, size.height * 0.14);
    canvas.drawPath(rPath, river);

    // Subtle city road grid
    final road = Paint()
      ..color = Colors.white.withValues(alpha: 0.08)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    for (double x = 24; x < size.width; x += 58) {
      canvas.drawLine(Offset(x, 0), Offset(x + 26, size.height), road);
    }
    for (double y = 26; y < size.height; y += 44) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y - 14), road);
    }

    // Active route polyline (Home -> Stop)
    final p1 = Offset(size.width * 0.17, size.height * 0.78);
    final route = Path()
      ..moveTo(p1.dx, p1.dy)
      ..lineTo(size.width * 0.27, size.height * 0.67)
      ..lineTo(size.width * 0.25, size.height * 0.50)
      ..lineTo(size.width * 0.36, size.height * 0.42)
      ..lineTo(size.width * 0.56, size.height * 0.58)
      ..lineTo(size.width * 0.80, size.height * 0.31);
    final pEnd = Offset(size.width * 0.80, size.height * 0.31);

    final casing = Paint()
      ..color = Colors.white.withValues(alpha: 0.92)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 9
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(route, casing);

    final line = Paint()
      ..color = const Color(0xFF2563EB)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(route, line);

    // Start circle marker
    canvas.drawCircle(p1, 9, Paint()..color = Colors.white);
    canvas.drawCircle(p1, 5.5, Paint()..color = const Color(0xFF2563EB));

    // Current arrow puck marker
    canvas.drawCircle(pEnd, 14, Paint()..color = Colors.white.withValues(alpha: 0.22));
    canvas.drawCircle(pEnd, 11, Paint()..color = Colors.white);
    canvas.drawCircle(pEnd, 8.5, Paint()..color = const Color(0xFF1748C9));
    final arrow = Path()
      ..moveTo(pEnd.dx + 4, pEnd.dy - 4)
      ..lineTo(pEnd.dx - 5, pEnd.dy - 0.5)
      ..lineTo(pEnd.dx - 1, pEnd.dy + 1)
      ..lineTo(pEnd.dx + 0.5, pEnd.dy + 5)
      ..close();
    canvas.drawPath(arrow, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Clean rounded bar chart matching the Reports screen reference.
class WeeklyDistanceChart extends StatelessWidget {
  final List<double> values; // 5 buckets (1-7, 8-14, 15-21, 22-28, 29-31)
  final List<String> labels;
  const WeeklyDistanceChart({super.key, required this.values, required this.labels});

  @override
  Widget build(BuildContext context) {
    final maxVal = values.fold<double>(1.0, (a, b) => b > a ? b : a);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final peakIdx = values.indexOf(values.reduce((a, b) => a >= b ? a : b));

    return SizedBox(
      height: 158,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: List.generate(values.length, (i) {
          final v = values[i];
          final hFrac = maxVal <= 0 ? 0.0 : (v / maxVal).clamp(0.0, 1.0);
          final isPeak = v > 0 && i == peakIdx;
          return Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    v == 0 ? '0' : v.round().toString(),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: isPeak ? FontWeight.w800 : FontWeight.w600,
                      color: isPeak
                          ? (isDark ? BikeColors.darkEndRideBg : BikeColors.primary)
                          : (isDark ? BikeColors.darkMuted : BikeColors.lightMuted),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Expanded(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 450),
                        curve: Curves.easeOutCubic,
                        height: mathMax(8, hFrac * 100),
                        width: 28,
                        decoration: BoxDecoration(
                          color: isPeak
                              ? BikeColors.primary
                              : (isDark ? const Color(0xFF2B4478) : BikeColors.primaryLightBar),
                          borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    labels[i],
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: isDark ? BikeColors.darkMuted : BikeColors.lightMuted,
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }

  double mathMax(double a, double b) => a > b ? a : b;
}

class StatusBadge extends StatelessWidget {
  final String label;
  final Color color;
  final Color? bg;
  final IconData? icon;
  const StatusBadge({super.key, required this.label, required this.color, this.bg, this.icon});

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
    canvas.drawLine(const Offset(86, 70), rear, Paint()..color = const Color(0xFF475569)..strokeWidth = 5..strokeCap = StrokeCap.round);
    final exhaust = Path()
      ..moveTo(76, 74)
      ..lineTo(138, 66)
      ..lineTo(140, 73)
      ..lineTo(80, 79)
      ..close();
    canvas.drawPath(exhaust, Paint()..color = const Color(0xFF334155));
    canvas.drawLine(const Offset(88, 73), const Offset(136, 68), chrome..strokeWidth = 2.0);

    // Engine block
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(64, 54, 30, 24), const Radius.circular(6)), darkMetal);
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(70, 60, 18, 12), const Radius.circular(3)), alloy);

    // Front forks
    canvas.drawLine(const Offset(54, 29), front, Paint()..color = const Color(0xFFCBD5E1)..strokeWidth = 4.2..strokeCap = StrokeCap.round);
    canvas.drawLine(const Offset(57, 30), Offset(front.dx + 4, front.dy), Paint()..color = const Color(0xFF64748B)..strokeWidth = 2.2);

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
    canvas.drawLine(const Offset(60, 36), const Offset(86, 36), Paint()..color = const Color(0xFF93C5FD)..strokeWidth = 2.2..strokeCap = StrokeCap.round);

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
    canvas.drawLine(const Offset(130, 31), const Offset(146, 28), chrome..strokeWidth = 2.6);

    // Headlight cowl & lens
    final cowl = Path()
      ..moveTo(35, 29)
      ..lineTo(56, 22)
      ..lineTo(59, 40)
      ..lineTo(40, 44)
      ..close();
    canvas.drawPath(cowl, bodyBlue);
    canvas.drawOval(const Rect.fromLTWH(34, 30, 8, 13), Paint()..color = const Color(0xFFE0F2FE));

    // Handlebar & Mirror
    canvas.drawLine(const Offset(53, 25), const Offset(63, 18), Paint()..color = const Color(0xFF0F172A)..strokeWidth = 3.2..strokeCap = StrokeCap.round);
    canvas.drawLine(const Offset(61, 19), const Offset(66, 9), Paint()..color = const Color(0xFF334155)..strokeWidth = 2.0);
    canvas.drawOval(const Rect.fromLTWH(61, 5, 11, 7), Paint()..color = const Color(0xFF0F172A));

    // Red tail lamp hint
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(139, 34, 6, 5), const Radius.circular(2)), Paint()..color = const Color(0xFFEF4444));

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
