import 'dart:math' as math;
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import '../theme.dart';
import 'ios_ui.dart';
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

  /// The same on small pills, when there are several things to say.
  final List<String> tags;
  const HeroFigure(
      {super.key,
      required this.label,
      required this.value,
      this.unit = '',
      this.note,
      this.tags = const []});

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
        if (tags.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [for (final t in tags) Pill(t)]),
          ),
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

/// The same in the middle of equal parts with a thin line between them.
class FigureStrip extends StatelessWidget {
  final List<({String value, String label, Color? color, IconData? icon})>
      items;
  const FigureStrip(this.items, {super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (i, f) in items.indexed) ...[
          if (i > 0)
            VerticalDivider(
                width: 1,
                thickness: 1,
                indent: 4,
                endIndent: 4,
                color: p.separator),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Column(children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: CountText(f.value,
                      style: TextStyle(
                          fontSize: Type.large,
                          letterSpacing: -0.7,
                          fontWeight: FontWeight.w700,
                          // Nothing to say yet: it steps back.
                          color: f.value == '—'
                              ? p.muted.withValues(alpha: .45)
                              : f.color ?? p.text,
                          fontFeatures: _tabular)),
                ),
                const SizedBox(height: 3),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (f.icon != null) ...[
                      Icon(f.icon,
                          size: 13, color: p.muted.withValues(alpha: .8)),
                      const SizedBox(width: 4),
                    ],
                    Text(f.label,
                        style:
                            TextStyle(fontSize: Type.caption, color: p.muted)),
                  ]),
                ),
              ]),
            ),
          ),
        ],
      ]),
    );
  }
}

/// Deep orange above, soft below: the bar that counts.
const barGlow = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFFF23C00), BikeColors.primary, Color(0xFFFFB491)],
    stops: [0, .4, 1]);

/// Round steps for the lines behind a chart whose highest value is [most]:
/// two of them, the upper one at or above it.
({double step, double top}) chartScale(double most) {
  if (most <= 0) return (step: 0, top: 1);
  final half = most / 2;
  final unit = math.pow(10, (math.log(half) / math.ln10).floor()).toDouble();
  final step = [1, 2, 2.5, 5, 10]
      .map((m) => m * unit)
      .firstWhere((x) => x >= half - 1e-9, orElse: () => half);
  return (step: step, top: step * 2);
}

/// Thin dashes across a chart with what they stand for.
void paintGrid(Canvas canvas, Size size, BikePalette p, double step, double top,
    TextDirection way) {
  if (step <= 0) return;
  final line = Paint()
    ..color = p.isDark ? const Color(0xFF34383E) : const Color(0xFFD9DCE0)
    ..strokeWidth = 1;
  for (final v in [step, top]) {
    final y = size.height * (1 - v / top);
    for (var x = 0.0; x < size.width; x += 7) {
      canvas.drawLine(
          Offset(x, y), Offset(math.min(x + 3.5, size.width), y), line);
    }
    final t = TextPainter(
        text: TextSpan(
            text: tr(
                '${v == v.roundToDouble() ? v.round() : v.toStringAsFixed(1)} km'),
            style: TextStyle(
                fontFamily: BikeTheme.fontFamily,
                fontFamilyFallback: BikeTheme.fontFamilyFallback,
                fontSize: Type.tiny,
                color: p.muted)),
        textDirection: way)
      ..layout();
    t.paint(canvas,
        Offset(way == TextDirection.rtl ? size.width - t.width : 0, y + 2));
  }
}

/// One tick per day of a month; the tallest day is marked and named.
class DayStrip extends StatelessWidget {
  final List<double> values;
  final String semanticLabel;

  /// What stands above the tallest day, for its place in [values].
  final String Function(int day)? peakLabel;
  const DayStrip(
      {super.key,
      required this.values,
      required this.semanticLabel,
      this.peakLabel});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final most = values.fold<double>(0, math.max);
    final peak = values.indexOf(most);
    final scale = chartScale(most);
    const height = 96.0, room = 30.0;
    return Semantics(
      label: tr(semanticLabel),
      child: Column(
        children: [
          LayoutBuilder(
            builder: (context, box) => SizedBox(
              height: height + (most > 0 ? room : 0),
              child: Stack(clipBehavior: Clip.none, children: [
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: height,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: stillness(context) ? null : 0, end: 1),
                    duration: const Duration(milliseconds: 900),
                    curve: Curves.easeOutCubic,
                    builder: (context, v, _) => CustomPaint(
                        painter: _DayStripPainter(
                            values, p, v, scale, Directionality.of(context))),
                  ),
                ),
                if (most > 0 && peakLabel != null)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: height * most / scale.top + 6,
                    // Over its bar, and never past the edge of the card.
                    child: CustomSingleChildLayout(
                      delegate: _OverBar((peak + .5) / values.length),
                      child: _PeakTag(peakLabel!(peak)),
                    ),
                  ),
              ]),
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
                        color: p.muted,
                        fontFeatures: _tabular)),
            ],
          ),
        ],
      ),
    );
  }
}

class _PeakTag extends StatelessWidget {
  final String text;
  const _PeakTag(this.text);

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
          color: p.isDark ? const Color(0xFF3A3D43) : BikeColors.darkSurface,
          borderRadius: BorderRadius.circular(99)),
      child: Text(text,
          maxLines: 1,
          textScaler: TextScaler.noScaling,
          style: const TextStyle(
              fontSize: Type.caption,
              height: 1.2,
              fontWeight: FontWeight.w600,
              color: Colors.white,
              fontFeatures: _tabular)),
    );
  }
}

/// Centres its child at a part of the width, inside of the edges.
class _OverBar extends SingleChildLayoutDelegate {
  final double at;
  const _OverBar(this.at);

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints c) => c.loosen();
  @override
  Size getSize(BoxConstraints c) => Size(c.maxWidth, 24);
  @override
  Offset getPositionForChild(Size size, Size child) => Offset(
      (size.width * at - child.width / 2)
          .clamp(0, math.max(0, size.width - child.width)),
      size.height - child.height);
  @override
  bool shouldRelayout(_OverBar old) => old.at != at;
}

class _DayStripPainter extends CustomPainter {
  final List<double> values;
  final BikePalette p;
  final double grown;
  final ({double step, double top}) scale;
  final TextDirection way;
  _DayStripPainter(this.values, this.p, this.grown, this.scale, this.way);

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    paintGrid(canvas, size, p, scale.step, scale.top, way);
    final slot = size.width / values.length;
    final peak = values.indexOf(values.reduce(math.max));
    for (int i = 0; i < values.length; i++) {
      final h =
          math.max(4.0, size.height * values[i] / scale.top * grown).toDouble();
      final r =
          Rect.fromLTWH(i * slot + slot * .18, size.height - h, slot * .64, h);
      canvas.drawRRect(
        RRect.fromRectAndRadius(r, Radius.circular(slot * .32)),
        values[i] > 0 && i == peak
            ? (Paint()..shader = barGlow.createShader(r))
            : (Paint()
              ..color = values[i] <= 0
                  ? p.track
                  : p.isDark
                      ? const Color(0xFFC9CCD2)
                      : const Color(0xFF3A3D43)),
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
    final p = context.palette;
    return Container(
      height: 8,
      decoration: BoxDecoration(
          color: p.isDark ? p.track : const Color(0xFFECEEF0),
          borderRadius: BorderRadius.circular(4)),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: stillness(context) ? null : 0, end: 1),
        duration: const Duration(milliseconds: 900),
        curve: Curves.easeOutCubic,
        builder: (_, v, child) => FractionallySizedBox(
            alignment: AlignmentDirectional.centerStart,
            widthFactor: v,
            child: child),
        child: Row(children: [
          for (final (i, (n, c)) in shown.indexed) ...[
            if (i > 0) const SizedBox(width: 3),
            Expanded(
                flex: n.round().clamp(1, 1 << 30),
                child: DecoratedBox(
                    decoration: BoxDecoration(
                        color: c, borderRadius: BorderRadius.circular(4)),
                    child: const SizedBox.expand())),
          ],
        ]),
      ),
    );
  }
}
