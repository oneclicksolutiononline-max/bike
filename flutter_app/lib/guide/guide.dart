import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/rendering.dart';
import '../l10n/tongue.dart';
import '../layout.dart';
import '../theme.dart';
import '../widgets/motion.dart';
import '../widgets/words.dart';

/// A place in the app that a guide can point at.
class GuideTarget extends StatefulWidget {
  final String id;
  final Widget child;
  const GuideTarget({super.key, required this.id, required this.child});

  @override
  State<GuideTarget> createState() => _GuideTargetState();
}

class _GuideTargetState extends State<GuideTarget> {
  static final _all = <String, Set<_GuideTargetState>>{};

  @override
  void initState() {
    super.initState();
    (_all[widget.id] ??= {}).add(this);
  }

  @override
  void dispose() {
    _all[widget.id]?.remove(this);
    super.dispose();
  }

  /// The one that is really on the screen, not on a page behind another.
  static _GuideTargetState? shown(String id) {
    for (final t in _all[id] ?? const <_GuideTargetState>{}) {
      if (t.mounted &&
          TickerMode.valuesOf(t.context).enabled &&
          !_covered(t.context) &&
          t.rect != null) {
        return t;
      }
    }
    return null;
  }

  /// A page inside a tab lies on top of the tab's first page. What belongs to
  /// the frame around the tabs is only behind the guide itself.
  static bool _covered(BuildContext c) {
    final r = ModalRoute.of(c);
    return r != null &&
        !r.isCurrent &&
        r.navigator != Navigator.of(c, rootNavigator: true);
  }

  Rect? get rect {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// One thing to show: where it is and what it is for.
class GuideStep {
  final String target, title, text;

  /// The tab it is on; opened at its first page.
  final int? tab;

  /// Goes on when the person taps the thing itself, which opens it.
  final bool tap;
  const GuideStep(this.target, this.title, this.text,
      {this.tab, this.tap = false});
}

/// Leads through [steps], one lit place after the other. Anyone can stop at
/// any time. A place that is not there is left out.
Future<void> showGuide(BuildContext context, List<GuideStep> steps,
    {required void Function(int tab) goTo,
    required BuildContext? Function() page}) async {
  final done = Completer<void>();
  await Future.wait([
    Navigator.of(context, rootNavigator: true).push(
        _GuideRoute(steps: steps, goTo: goTo, page: page, done: done.complete)),
    done.future,
  ]);
}

class _GuideRoute extends OverlayRoute<void> {
  final List<GuideStep> steps;
  final void Function(int) goTo;
  final BuildContext? Function() page;
  final VoidCallback done;
  _GuideRoute(
      {required this.steps,
      required this.goTo,
      required this.page,
      required this.done});

  @override
  Iterable<OverlayEntry> createOverlayEntries() => [
        OverlayEntry(
            builder: (_) => _Guide(
                steps: steps,
                goTo: goTo,
                page: page,
                close: () {
                  if (isActive) navigator?.pop();
                }))
      ];

  @override
  void dispose() {
    done();
    super.dispose();
  }
}

class _Guide extends StatefulWidget {
  final List<GuideStep> steps;
  final void Function(int) goTo;
  final BuildContext? Function() page;
  final VoidCallback close;
  const _Guide(
      {required this.steps,
      required this.goTo,
      required this.page,
      required this.close});

  @override
  State<_Guide> createState() => _GuideState();
}

class _GuideState extends State<_Guide> {
  int _i = -1;
  _GuideTargetState? _at;
  Rect? _hole;

  GuideStep get step => widget.steps[_i];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(_follow);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_touched);
    WidgetsBinding.instance.addPostFrameCallback((_) => _next());
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_touched);
    super.dispose();
  }

  /// Stays with its place while a page moves or a list scrolls. Looks after
  /// each frame that is drawn anyway and asks for none itself.
  void _follow(Duration _) {
    if (!mounted) return;
    final r = _at?.mounted == true ? _at!.rect?.inflate(6) : null;
    if (r != null && r != _hole) setState(() => _hole = r);
    WidgetsBinding.instance.addPostFrameCallback(_follow);
  }

  bool _down = false;
  void _touched(PointerEvent e) {
    if (_hole == null || _i < 0 || !step.tap) return;
    if (e is PointerDownEvent) _down = _hole!.contains(e.position);
    if (e is PointerUpEvent && _down && _hole!.contains(e.position)) {
      _down = false;
      // The thing itself gets the tap first.
      Timer(const Duration(milliseconds: 80), _next);
    }
  }

  int _asked = 0;
  Future<void> _next() async {
    final mine = ++_asked;
    for (var i = _i + 1; i < widget.steps.length; i++) {
      if (!mounted || mine != _asked) return;
      final s = widget.steps[i];
      setState(() {
        _at = null;
        _hole = null;
      });
      if (s.tab != null) widget.goTo(s.tab!);
      final found = await _find(s, mine);
      if (!mounted || mine != _asked) return;
      if (found == null) continue;
      setState(() {
        _i = i;
        _at = found;
        _hole = found.rect?.inflate(6);
      });
      return;
    }
    if (mounted) widget.close();
  }

  /// Waits for the page to open and scrolls to the place on it.
  Future<_GuideTargetState?> _find(GuideStep s, int mine) async {
    await Future<void>.delayed(const Duration(milliseconds: 380));
    for (var tries = 0; tries < 40; tries++) {
      if (!mounted || mine != _asked) return null;
      final t = _GuideTargetState.shown(s.target);
      if (t != null) {
        if (Scrollable.maybeOf(t.context) != null) {
          await Scrollable.ensureVisible(t.context,
              alignment: .3,
              duration: const Duration(milliseconds: 320),
              curve: Curves.easeOutCubic);
        }
        return t.mounted ? t : null;
      }
      // Long pages make only what is near the screen.
      final list = _list();
      if (list != null &&
          list.position.pixels < list.position.maxScrollExtent) {
        list.position.jumpTo(
            (list.position.pixels + list.position.viewportDimension * .6)
                .clamp(0, list.position.maxScrollExtent));
      }
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    return null;
  }

  /// The list of the page that is open.
  ScrollableState? _list() {
    ScrollableState? found;
    void visit(Element e) {
      if (found != null) return;
      if (e is StatefulElement && e.state is ScrollableState) {
        final s = e.state as ScrollableState;
        if (s.position.axis == Axis.vertical &&
            TickerMode.valuesOf(e).enabled &&
            (ModalRoute.of(e)?.isCurrent ?? false) &&
            s.position.hasContentDimensions) {
          found = s;
          return;
        }
      }
      e.visitChildren(visit);
    }

    (widget.page() as Element?)?.visitChildren(visit);
    return found;
  }

  /// "Next" on something that opens does what a finger would do.
  void _press() {
    final h = _hole;
    if (h == null || _i < 0) return;
    if (!step.tap) {
      unawaited(_next());
      return;
    }
    final view = View.of(context).viewId;
    for (final e in [
      PointerDownEvent(viewId: view, pointer: 7000 + _i, position: h.center),
      PointerUpEvent(viewId: view, pointer: 7000 + _i, position: h.center),
    ]) {
      GestureBinding.instance.handlePointerEvent(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette, h = _hole;
    final still = stillness(context);
    return Stack(children: [
      Positioned.fill(
        child: _Shade(
          open: h != null && _i >= 0 && step.tap ? h : null,
          child: CustomPaint(painter: _Light(h, p.isDark)),
        ),
      ),
      if (h != null && step.tap && !still)
        Positioned.fromRect(
            rect: h, child: IgnorePointer(child: _Pulse(color: p.accent))),
      if (h == null)
        PositionedDirectional(
          top: MediaQuery.paddingOf(context).top + 8,
          end: 8,
          child: TextButton(
              onPressed: widget.close,
              child: const Text('Skip', style: TextStyle(color: Colors.white))),
        )
      else
        CustomSingleChildLayout(
          delegate: _Beside(h, MediaQuery.paddingOf(context)),
          child: _card(p),
        ),
    ]);
  }

  Widget _card(BikePalette p) => Semantics(
        liveRegion: true,
        container: true,
        child: Material(
          color: p.isDark ? const Color(0xFF23272C) : Colors.white,
          borderRadius: BorderRadius.circular(26),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 12, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // The buttons stay in sight, whatever the size of the letters.
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(step.title,
                            style: const TextStyle(
                                fontSize: Type.heading,
                                letterSpacing: -.5,
                                fontWeight: FontWeight.w700)),
                        const SizedBox(height: 5),
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 6),
                          child: Text(step.text,
                              style: TextStyle(
                                  fontSize: Type.label,
                                  height: 1.4,
                                  color: p.muted)),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(children: [
                  Text(own('${_i + 1} / ${widget.steps.length}'),
                      style: TextStyle(
                          fontSize: Type.small,
                          color: p.muted,
                          fontFeatures: const [FontFeature.tabularFigures()])),
                  const Spacer(),
                  if (_i < widget.steps.length - 1)
                    TextButton(
                        onPressed: widget.close,
                        child: Text('Skip', style: TextStyle(color: p.muted))),
                  const SizedBox(width: 4),
                  FilledButton(
                    style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 42),
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        shape: const StadiumBorder()),
                    onPressed: _press,
                    child: Text(step.tap
                        ? 'Open it'
                        : _i == widget.steps.length - 1
                            ? 'Done'
                            : 'Next'),
                  ),
                ]),
              ],
            ),
          ),
        ),
      );
}

/// Below the lit place where there is room, otherwise above it.
class _Beside extends SingleChildLayoutDelegate {
  final Rect hole;
  final EdgeInsets safe;
  _Beside(this.hole, this.safe);

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints c) {
    final below = c.maxHeight - hole.bottom - safe.bottom - 24;
    final above = hole.top - safe.top - 24;
    final most = below > above ? below : above;
    return BoxConstraints(
        maxWidth: (c.maxWidth - 28).clamp(0, 420),
        minWidth: (c.maxWidth - 28).clamp(0, 420),
        maxHeight: most.clamp(150, c.maxHeight - safe.vertical));
  }

  @override
  Offset getPositionForChild(Size size, Size child) {
    final x = (hole.center.dx - child.width / 2)
        .clamp(14.0, size.width - child.width - 14);
    final below = hole.bottom + 12;
    final fits = below + child.height <= size.height - safe.bottom - 8;
    final y = fits ? below : hole.top - 12 - child.height;
    return Offset(
        x, y.clamp(safe.top + 6, size.height - safe.bottom - child.height - 6));
  }

  @override
  bool shouldRelayout(_Beside old) => old.hole != hole || old.safe != safe;
}

/// Everything is dark except the place that is meant.
class _Light extends CustomPainter {
  final Rect? hole;
  final bool dark;
  _Light(this.hole, this.dark);

  @override
  void paint(Canvas canvas, Size size) {
    final all = Path()..addRect(Offset.zero & size);
    final h = hole;
    if (h != null) {
      all
        ..fillType = PathFillType.evenOdd
        ..addRRect(RRect.fromRectAndRadius(h, _round(h)));
    }
    canvas.drawPath(all, Paint()..color = const Color(0xC8080C10));
    if (h != null) {
      canvas.drawRRect(
          RRect.fromRectAndRadius(h, _round(h)),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5
            ..color = BikeColors.primary);
    }
  }

  static Radius _round(Rect h) =>
      Radius.circular((h.shortestSide / 2).clamp(0, 22));

  @override
  bool shouldRepaint(_Light old) => old.hole != hole || old.dark != dark;
}

/// Asks for a tap.
class _Pulse extends StatefulWidget {
  final Color color;
  const _Pulse({required this.color});
  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void initState() {
    super.initState();
    // A few times are enough to be seen.
    _run();
  }

  Future<void> _run() async {
    for (var i = 0; i < 4 && mounted; i++) {
      await _c.forward(from: 0).orCancel.catchError((Object _) {});
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, __) => Transform.scale(
          scale: 1 + .08 * _c.value,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                  width: 3,
                  color: widget.color.withValues(alpha: .7 * (1 - _c.value))),
            ),
          ),
        ),
      );
}

/// Takes every touch, except on the place that is meant to be tapped.
class _Shade extends SingleChildRenderObjectWidget {
  final Rect? open;
  const _Shade({required this.open, super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderShade(open);

  @override
  void updateRenderObject(BuildContext context, _RenderShade r) =>
      r.open = open;
}

class _RenderShade extends RenderProxyBox {
  Rect? open;
  _RenderShade(this.open);

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (open?.contains(position) ?? false) return false;
    result.add(BoxHitTestEntry(this, position));
    return true;
  }
}
