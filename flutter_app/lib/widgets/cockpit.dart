import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme.dart';

const _tabular = [FontFeature.tabularFigures()];

/// Round instrument with tick marks and a needle. Shows fuel while parked and
/// speed while riding.
class CockpitGauge extends StatelessWidget {
  /// 0 to 1, or null when the reading is not known.
  final double? value;

  /// Evenly spaced from the start to the end of the scale.
  final List<String> labels;

  /// Part of the scale, from the start, drawn as reserve.
  final double reserve;
  final String semanticLabel;
  final Widget child;

  const CockpitGauge({
    super.key,
    required this.value,
    required this.labels,
    this.reserve = 0,
    required this.semanticLabel,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      label: semanticLabel,
      excludeSemantics: true,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 344),
          child: AspectRatio(
            aspectRatio: 1.2,
            child: LayoutBuilder(
              builder: (context, box) => TweenAnimationBuilder<double>(
                tween: Tween(end: (value ?? 0).clamp(0.0, 1.0)),
                duration: const Duration(milliseconds: 700),
                curve: Curves.easeOutCubic,
                builder: (_, v, child) => CustomPaint(
                  painter: _GaugePainter(
                    value: value == null ? null : v,
                    labels: labels,
                    reserve: reserve,
                    p: p,
                  ),
                  child: child,
                ),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                      box.maxWidth * 0.25,
                      box.maxWidth * 0.27,
                      box.maxWidth * 0.25,
                      box.maxWidth * 0.07),
                  child: FittedBox(fit: BoxFit.scaleDown, child: child),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GaugePainter extends CustomPainter {
  final double? value;
  final List<String> labels;
  final double reserve;
  final BikePalette p;
  _GaugePainter(
      {required this.value,
      required this.labels,
      required this.reserve,
      required this.p});

  static const _start = math.pi * 0.80;
  static const _sweep = math.pi * 1.40;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 344;
    final o = Offset(size.width / 2, size.width / 2);
    final r = size.width / 2 - 5 * k;
    Offset at(double t, double radius) {
      final a = _start + _sweep * t;
      return o + Offset(math.cos(a), math.sin(a)) * radius;
    }

    final band = Rect.fromCircle(center: o, radius: r - 8 * k);
    void arc(double to, Color color) => canvas.drawArc(
        band,
        _start,
        _sweep * to,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 16 * k
          ..color = color);

    arc(1, p.track);
    final v = value;
    if (v != null) {
      arc(v, p.text);
      if (reserve > 0) arc(math.min(reserve, v), BikeColors.reserve);
    }

    final step = 10 * (labels.length - 1) ~/ 1;
    for (int i = 0; i <= step; i++) {
      final t = i / step;
      final major = i % 10 == 0;
      if (step > 40 && i.isOdd) continue;
      canvas.drawLine(
          at(t, r - 26 * k),
          at(t, r - (major ? 42 : 33) * k),
          Paint()
            ..strokeWidth = (major ? 3 : 1.5) * k
            ..color = p.text.withValues(alpha: v != null && t <= v ? .7 : .24));
    }
    for (int i = 0; i < labels.length; i++) {
      final low = i == 0 && reserve > 0;
      final tp = TextPainter(
        text: TextSpan(
            text: labels[i],
            style: TextStyle(
                fontFamily: BikeTheme.fontFamily,
                fontSize: 15 * k,
                fontWeight: FontWeight.w600,
                color: low ? p.danger : p.muted)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
          canvas,
          at(i / (labels.length - 1), r - 58 * k) -
              Offset(tp.width / 2, tp.height / 2));
    }
    if (v != null) {
      canvas.drawLine(
          at(v, r - 48 * k),
          at(v, r + 4 * k),
          Paint()
            ..strokeWidth = 5 * k
            ..strokeCap = StrokeCap.round
            ..color = BikeColors.primary);
    }
  }

  @override
  bool shouldRepaint(_GaugePainter old) =>
      old.value != value || old.p.isDark != p.isDark || old.labels != labels;
}

/// Mechanical odometer. The last drum is tenths of a kilometre.
class OdometerDrums extends StatelessWidget {
  final num meters;
  final int minDigits;
  const OdometerDrums({super.key, required this.meters, this.minDigits = 5});

  @override
  Widget build(BuildContext context) {
    final tenths = (meters / 100).floor();
    final digits = '$tenths'.padLeft(minDigits + 1, '0').split('');
    return Semantics(
      label: '${(tenths / 10).toStringAsFixed(1)} kilometres',
      excludeSemantics: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (int i = 0; i < digits.length; i++)
              _drum(digits[i], last: i == digits.length - 1),
            const SizedBox(width: 4),
            Text('km',
                style: TextStyle(fontSize: 14, color: context.palette.muted)),
          ],
        ),
      ),
    );
  }

  Widget _drum(String d, {required bool last}) => Container(
        width: 27,
        height: 38,
        alignment: Alignment.center,
        margin: EdgeInsets.only(left: last ? 3 : 0, right: 3),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: last
                ? const [
                    Color(0xFFB03A10),
                    Color(0xFFE34E17),
                    Color(0xFFB03A10)
                  ]
                : const [
                    Color(0xFF17191C),
                    Color(0xFF35383E),
                    Color(0xFF17191C)
                  ],
          ),
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(d,
            textScaler: TextScaler.noScaling,
            style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w600,
                color: Colors.white,
                fontFeatures: _tabular)),
      );
}

/// Drag the knob to the end to act, so a tap in a pocket does nothing.
/// Screen readers get a normal button.
class SlideAction extends StatefulWidget {
  final String label;
  final VoidCallback onDone;
  const SlideAction({super.key, required this.label, required this.onDone});

  @override
  State<SlideAction> createState() => _SlideActionState();
}

class _SlideActionState extends State<SlideAction>
    with SingleTickerProviderStateMixin {
  static const _height = 70.0;
  static const _inset = 6.0;
  late final _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 260));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _end(DragEndDetails d) {
    if (_c.value > 0.82) {
      HapticFeedback.mediumImpact();
      widget.onDone();
    }
    _c.animateBack(0, curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: widget.label,
        onTap: widget.onDone,
        excludeSemantics: true,
        child: LayoutBuilder(builder: (context, box) {
          final travel = box.maxWidth - _height;
          return GestureDetector(
            onHorizontalDragUpdate: (d) => _c.value += d.delta.dx / travel,
            onHorizontalDragEnd: _end,
            onHorizontalDragCancel: () => _c.animateBack(0),
            child: AnimatedBuilder(
              animation: _c,
              builder: (_, __) => Container(
                height: _height,
                decoration: BoxDecoration(
                    color: BikeColors.primary,
                    borderRadius: BorderRadius.circular(_height / 2)),
                child: Stack(
                  children: [
                    Positioned.fill(
                      left: _height,
                      right: 24,
                      child: Opacity(
                        opacity: (1 - _c.value * 1.6).clamp(0.0, 1.0),
                        child: Center(
                          child: FittedBox(
                            child: Text(widget.label,
                                style: const TextStyle(
                                    fontSize: 19,
                                    letterSpacing: -0.4,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white)),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: _inset + travel * _c.value,
                      top: _inset,
                      child: Container(
                        width: _height - _inset * 2,
                        height: _height - _inset * 2,
                        decoration: const BoxDecoration(
                            color: Colors.white, shape: BoxShape.circle),
                        child: const Icon(CupertinoIcons.chevron_right_2,
                            color: BikeColors.primary, size: 26),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
      );
}

/// Opening figure of a page.
class HeroFigure extends StatelessWidget {
  final String label;
  final String value;
  final String unit;
  final String? note;
  const HeroFigure(
      {super.key,
      required this.label,
      required this.value,
      this.unit = '',
      this.note});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 15, color: p.muted)),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text.rich(
            TextSpan(children: [
              TextSpan(text: value),
              if (unit.isNotEmpty)
                TextSpan(
                    text: ' $unit',
                    style: TextStyle(
                        fontSize: 22,
                        letterSpacing: -0.4,
                        fontWeight: FontWeight.w500,
                        color: p.muted)),
            ]),
            style: const TextStyle(
                fontSize: 60,
                height: 1.15,
                letterSpacing: -2.6,
                fontWeight: FontWeight.w700,
                fontFeatures: _tabular),
          ),
        ),
        if (note != null)
          Text(note!, style: TextStyle(fontSize: 14.5, color: p.muted)),
      ],
    );
  }
}

/// Figures side by side with their captions.
class FigureRow extends StatelessWidget {
  final List<({String value, String label, Color? color})> items;
  const FigureRow(this.items, {super.key});

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final f in items)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(f.value,
                          style: TextStyle(
                              fontSize: 22,
                              letterSpacing: -0.7,
                              fontWeight: FontWeight.w700,
                              color: f.color ?? context.palette.text,
                              fontFeatures: _tabular)),
                    ),
                    const SizedBox(height: 2),
                    Text(f.label,
                        style: TextStyle(
                            fontSize: 13, color: context.palette.muted)),
                  ],
                ),
              ),
            ),
        ],
      );
}

/// One tick per day of a month; the tallest day is marked.
class DayStrip extends StatelessWidget {
  final List<double> values;
  final String semanticLabel;
  const DayStrip(
      {super.key, required this.values, required this.semanticLabel});

  @override
  Widget build(BuildContext context) => Semantics(
        label: semanticLabel,
        child: Column(
          children: [
            SizedBox(
              height: 72,
              width: double.infinity,
              child: CustomPaint(
                  painter: _DayStripPainter(values, context.palette)),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final d in [1, 10, 20, values.length])
                  Text('$d',
                      style: TextStyle(
                          fontSize: 12,
                          color: context.palette.muted,
                          fontFeatures: _tabular)),
              ],
            ),
          ],
        ),
      );
}

class _DayStripPainter extends CustomPainter {
  final List<double> values;
  final BikePalette p;
  _DayStripPainter(this.values, this.p);

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final top = values.reduce(math.max);
    final slot = size.width / values.length;
    final peak = values.indexOf(top);
    for (int i = 0; i < values.length; i++) {
      final h = top <= 0 ? 4.0 : math.max(4.0, size.height * values[i] / top);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(i * slot + slot * .2, size.height - h, slot * .6, h),
            const Radius.circular(2)),
        Paint()
          ..color = values[i] <= 0
              ? p.track
              : i == peak
                  ? BikeColors.primary
                  : p.text,
      );
    }
  }

  @override
  bool shouldRepaint(_DayStripPainter old) =>
      old.values != values || old.p.isDark != p.isDark;
}

/// How much of a due period is left, as a thin scale.
class LifeBar extends StatelessWidget {
  final double fraction;
  final Color color;
  const LifeBar({super.key, required this.fraction, required this.color});

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: LinearProgressIndicator(
          minHeight: 4,
          value: fraction.clamp(0.02, 1.0),
          color: color,
          backgroundColor: context.palette.track,
        ),
      );
}

/// Parts of a whole, to scale.
class SplitBar extends StatelessWidget {
  final List<(num, Color)> parts;
  const SplitBar(this.parts, {super.key});

  @override
  Widget build(BuildContext context) {
    final shown = parts.where((x) => x.$1 > 0).toList();
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: Row(children: [
        for (final (i, (n, c)) in shown.indexed) ...[
          if (i > 0) const SizedBox(width: 3),
          Expanded(
              flex: n.round().clamp(1, 1 << 30),
              child: Container(height: 12, color: c)),
        ],
      ]),
    );
  }
}
