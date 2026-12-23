import 'package:flutter/material.dart' hide Text;
import 'package:intl/intl.dart';
import 'words.dart';
import '../l10n/tongue.dart';

/// Shared movement. Everything here stands still when the phone is set to
/// remove animations.
bool stillness(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// Rises into place once, a little after the one before it.
class Reveal extends StatefulWidget {
  final int index;
  final Widget child;
  const Reveal({super.key, this.index = 0, required this.child});

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal>
    with SingleTickerProviderStateMixin, AutomaticKeepAliveClientMixin {
  // Scrolled away and back it stays as it was, instead of arriving again.
  @override
  bool get wantKeepAlive => true;

  late final int _wait = widget.index.clamp(0, 7) * 55;
  late final _c = AnimationController(
      vsync: this, duration: Duration(milliseconds: 460 + _wait));
  late final _t = CurvedAnimation(
      parent: _c,
      curve: Interval(_wait / (460 + _wait), 1, curve: Curves.easeOutCubic));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (stillness(context)) {
      _c.value = 1;
    } else if (_c.isDismissed) {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _t.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return FadeTransition(
      opacity: _t,
      child: AnimatedBuilder(
        animation: _t,
        builder: (_, child) => Transform.translate(
            offset: Offset(0, 26 * (1 - _t.value)), child: child),
        child: widget.child,
      ),
    );
  }
}

/// A figure that counts up to its value, and on to a new one when it changes.
/// Text around the number, such as ₹, stays in place.
class CountText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final InlineSpan? suffix;
  final TextAlign? textAlign;
  final Duration duration;
  const CountText(this.text,
      {super.key,
      this.style,
      this.suffix,
      this.textAlign,
      this.duration = const Duration(milliseconds: 900)});

  static final _number = RegExp(r'\d[\d,]*(\.\d+)?');

  @override
  Widget build(BuildContext context) {
    final m = _number.firstMatch(text);
    final target =
        m == null ? null : double.tryParse(m[0]!.replaceAll(',', ''));
    Widget show(String s) =>
        Text.rich(TextSpan(text: s, children: [if (suffix != null) suffix!]),
            style: style, textAlign: textAlign);
    if (target == null || stillness(context)) return show(text);
    final decimals = m![1] == null ? 0 : m[1]!.length - 1;
    final f = NumberFormat(
        m[0]!.contains(',') || target >= 1000 ? '#,##0' : '0', 'en_IN')
      ..minimumFractionDigits = decimals
      ..maximumFractionDigits = decimals;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: target),
      duration: duration,
      curve: Curves.easeOutQuart,
      builder: (_, v, __) => show(
          v == target ? text : text.replaceRange(m.start, m.end, f.format(v))),
    );
  }
}

/// Grows from the left once, then follows its value.
class GrowBar extends StatelessWidget {
  final double fraction;
  final double height;
  final double radius;
  final Color? color;
  final Gradient? gradient;
  final Color track;
  const GrowBar(
      {super.key,
      required this.fraction,
      required this.height,
      double? radius,
      this.color,
      this.gradient,
      this.track = Colors.transparent})
      : radius = radius ?? height / 2;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Container(
          height: height,
          color: track,
          alignment: AlignmentDirectional.centerStart,
          child: TweenAnimationBuilder<double>(
            tween: Tween(
                begin: stillness(context) ? null : 0,
                end: fraction.clamp(0.0, 1.0)),
            duration: const Duration(milliseconds: 1000),
            curve: Curves.easeOutCubic,
            builder: (_, v, __) => FractionallySizedBox(
              widthFactor: v,
              heightFactor: 1,
              child: DecoratedBox(
                  decoration: BoxDecoration(
                      color: color,
                      gradient: gradient,
                      borderRadius: BorderRadius.circular(radius))),
            ),
          ),
        ),
      );
}

/// Gives a little under the finger.
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final String? label;
  const Pressable({super.key, required this.child, this.onTap, this.label});

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;
  void _set(bool v) {
    if (widget.onTap != null && _down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) => Semantics(
        button: widget.onTap != null,
        label: widget.label == null ? null : tr(widget.label!),
        excludeSemantics: widget.label != null,
        onTap: widget.label == null ? null : widget.onTap,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onTapDown: (_) => _set(true),
          onTapUp: (_) => _set(false),
          onTapCancel: () => _set(false),
          child: AnimatedScale(
              scale: _down ? 0.96 : 1,
              duration: const Duration(milliseconds: 130),
              curve: Curves.easeOut,
              child: widget.child),
        ),
      );
}
