import 'dart:math' as math;
import 'package:flutter/material.dart' hide Text;
import '../core/calc.dart';
import '../theme.dart';
import 'cockpit.dart';
import 'ios_ui.dart';
import 'motion.dart';
import 'words.dart';
import '../l10n/tongue.dart';
import '../layout.dart';

/// Average, highest and lowest speed of a trip, and the speed along the way.
class TripSpeed extends StatelessWidget {
  final double? average;
  final TripStats? stats;
  const TripSpeed({super.key, required this.average, required this.stats});

  static String _kmh(double? v) => v == null ? '—' : '${v.round()} km/h';

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = stats;
    if (average == null && s == null) return const SizedBox.shrink();
    final line = s?.profile ?? const <double>[];
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FigureRow([
          (value: _kmh(average), label: 'Average speed', color: null),
          if (s?.max != null)
            (value: _kmh(s!.max), label: 'Highest', color: p.accent),
          if (s?.slowest != null)
            (value: _kmh(s!.slowest), label: 'Slowest 500 m', color: null),
        ]),
        if (line.length > 3) ...[
          const SizedBox(height: 14),
          Semantics(
            label: tr(
                'Speed along the way, from ${line.reduce(math.min).round()} to ${line.reduce(math.max).round()} km/h'),
            child: SizedBox(
              height: 96,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: stillness(context) ? null : 0, end: 1),
                duration: const Duration(milliseconds: 1300),
                curve: Curves.easeOutCubic,
                builder: (_, v, __) => CustomPaint(
                    size: Size.infinite, painter: _SpeedPainter(line, p, v)),
              ),
            ),
          ),
          const SizedBox(height: 6),
          DefaultTextStyle.merge(
            style: TextStyle(fontSize: Type.caption, color: p.muted),
            // The line above runs from left to right in every language.
            child: const Row(textDirection: TextDirection.ltr, children: [
              Text('Start'),
              Expanded(
                child: Text('Speed along the way',
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
              ),
              Text('Finish'),
            ]),
          ),
        ],
      ]),
    );
  }
}

class _SpeedPainter extends CustomPainter {
  final List<double> values;
  final BikePalette p;

  /// How much of the way is drawn, 0 to 1.
  final double drawn;
  _SpeedPainter(this.values, this.p, this.drawn);

  @override
  void paint(Canvas canvas, Size size) {
    final top = math.max(20.0, values.reduce(math.max));
    Offset at(int i) => Offset(size.width * i / (values.length - 1),
        4 + (size.height - 4) * (1 - values[i] / top));
    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < values.length; i++) {
      final a = at(i - 1), b = at(i), mid = (a.dx + b.dx) / 2;
      path.cubicTo(mid, a.dy, mid, b.dy, b.dx, b.dy);
    }
    canvas
      ..save()
      ..clipRect(Rect.fromLTWH(0, 0, size.width * drawn, size.height))
      ..drawPath(
          Path.from(path)
            ..lineTo(size.width, size.height)
            ..lineTo(0, size.height)
            ..close(),
          Paint()
            ..shader = LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  BikeColors.primary.withValues(alpha: .34),
                  BikeColors.primary.withValues(alpha: .02)
                ]).createShader(Offset.zero & size))
      ..drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..strokeJoin = StrokeJoin.round
            ..color = BikeColors.primary)
      ..restore()
      ..drawLine(Offset(0, size.height), Offset(size.width, size.height),
          Paint()..color = p.track);
  }

  @override
  bool shouldRepaint(_SpeedPainter old) =>
      old.values != values || old.drawn != drawn || old.p.isDark != p.isDark;
}
