import 'dart:math' as math;
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import '../theme.dart';
import 'motion.dart';
import 'words.dart';
import '../l10n/tongue.dart';
import '../layout.dart';

const _tabular = [FontFeature.tabularFigures()];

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
    with TickerProviderStateMixin {
  static const _height = 58.0;
  static const _inset = 4.0;
  late final _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 260));

  /// Light that passes over the slider when it appears.
  late final _shine = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1500));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!stillness(context) && _shine.isDismissed) _shine.forward();
  }

  @override
  void dispose() {
    _shine.dispose();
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
        label: tr(widget.label),
        onTap: widget.onDone,
        excludeSemantics: true,
        child: LayoutBuilder(builder: (context, box) {
          final travel = box.maxWidth - _height;
          return GestureDetector(
            onHorizontalDragUpdate: (d) => _c.value += d.delta.dx / travel,
            onHorizontalDragEnd: _end,
            onHorizontalDragCancel: () => _c.animateBack(0),
            child: AnimatedBuilder(
              animation: Listenable.merge([_c, _shine]),
              builder: (_, __) => Container(
                height: _height,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                    gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0xFFFF7A47),
                          BikeColors.primary,
                          Color(0xFFF74E12)
                        ]),
                    borderRadius: BorderRadius.circular(_height / 2)),
                child: Stack(
                  children: [
                    // Light from above on its upper edge.
                    Positioned(
                      left: 3,
                      right: 3,
                      top: 2,
                      height: _height * .46,
                      child: DecoratedBox(
                          decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(_height / 2),
                              gradient: const LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Color(0x4DFFFFFF),
                                    Color(0x00FFFFFF)
                                  ]))),
                    ),
                    if (_shine.isAnimating)
                      Positioned(
                        left: -110 + (box.maxWidth + 110) * _shine.value,
                        top: 0,
                        bottom: 0,
                        width: 110,
                        child: const DecoratedBox(
                            decoration: BoxDecoration(
                                gradient: LinearGradient(colors: [
                          Color(0x00FFFFFF),
                          Color(0x59FFFFFF),
                          Color(0x00FFFFFF),
                        ]))),
                      ),
                    Positioned.fill(
                      left: _height,
                      right: 24,
                      child: Opacity(
                        opacity: (1 - _c.value * 1.6).clamp(0.0, 1.0),
                        child: Center(
                          child: FittedBox(
                            child: Text(widget.label,
                                style: const TextStyle(
                                    fontSize: Type.section,
                                    letterSpacing: -0.4,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF1F0800))),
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
                            color: Colors.white,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                  color: Color(0x33401000),
                                  blurRadius: 8,
                                  offset: Offset(0, 2))
                            ]),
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
        Text(label, style: TextStyle(fontSize: Type.label, color: p.muted)),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: CountText(
            value,
            suffix: unit.isEmpty
                ? null
                : TextSpan(
                    text: ' $unit',
                    style: TextStyle(
                        fontSize: Type.large,
                        letterSpacing: -0.4,
                        fontWeight: FontWeight.w500,
                        color: p.muted)),
            style: const TextStyle(
                fontSize: Type.figure,
                height: 1.15,
                letterSpacing: -1.5,
                fontWeight: FontWeight.w700,
                fontFeatures: _tabular),
          ),
        ),
        if (note != null)
          Text(note!, style: TextStyle(fontSize: Type.label, color: p.muted)),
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
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: CountText(f.value,
                          style: TextStyle(
                              fontSize: Type.large,
                              letterSpacing: -0.7,
                              fontWeight: FontWeight.w700,
                              color: f.color ?? context.palette.text,
                              fontFeatures: _tabular)),
                    ),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(f.label,
                          style: TextStyle(
                              fontSize: Type.caption,
                              color: context.palette.muted)),
                    ),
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
        label: tr(semanticLabel),
        child: Column(
          children: [
            SizedBox(
              height: 72,
              width: double.infinity,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: stillness(context) ? null : 0, end: 1),
                duration: const Duration(milliseconds: 900),
                curve: Curves.easeOutCubic,
                builder: (context, v, _) => CustomPaint(
                    painter: _DayStripPainter(values, context.palette, v)),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final d in [1, 10, 20, values.length])
                  Text('$d',
                      style: TextStyle(
                          fontSize: Type.caption,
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
  final double grown;
  _DayStripPainter(this.values, this.p, this.grown);

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final top = values.reduce(math.max);
    final slot = size.width / values.length;
    final peak = values.indexOf(top);
    for (int i = 0; i < values.length; i++) {
      final h =
          top <= 0 ? 4.0 : math.max(4.0, size.height * values[i] / top * grown);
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
      old.values != values || old.grown != grown || old.p.isDark != p.isDark;
}

/// How much of a due period is left, as a thin scale.
class LifeBar extends StatelessWidget {
  final double fraction;
  final Color color;
  const LifeBar({super.key, required this.fraction, required this.color});

  @override
  Widget build(BuildContext context) => GrowBar(
      fraction: fraction.clamp(0.02, 1.0),
      height: 6,
      color: color,
      track: context.palette.track);
}

/// Parts of a whole, to scale.
class SplitBar extends StatelessWidget {
  final List<(num, Color)> parts;
  const SplitBar(this.parts, {super.key});

  @override
  Widget build(BuildContext context) {
    final shown = parts.where((x) => x.$1 > 0).toList();
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: stillness(context) ? null : 0, end: 1),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOutCubic,
      builder: (_, v, child) => ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: Align(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: v,
              child: child)),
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
