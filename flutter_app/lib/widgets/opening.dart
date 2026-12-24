import 'package:flutter/material.dart' hide Text;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'town.dart';

/// The clock of the opening. A wheel becomes the pin of My Bike and turns
/// until it is known who is there; then a bike rides through the town to it.
/// Whoever is signed in sees a short ride, and the pin opens on the app.
/// Whoever is not sees the whole one, and the town lives on above the form.
class Opening extends ChangeNotifier {
  late final Ticker _ticker = Ticker(_tick, debugLabel: 'opening');
  Duration _last = Duration.zero;
  bool _odd = false;

  /// Null until it is known who is there.
  Ride? plan;
  double now = 0, held = 0, _open = -1;

  /// Nothing is shown any more, or, for the sign-in page, nothing moves.
  bool over = true, still = false;

  /// Whether the form may be seen, and whether the town lies over the app.
  final lit = ValueNotifier(false), above = ValueNotifier(false);

  /// How far the pin has opened, from 0 to 1. Null while it is shut.
  double? get open => _open < 0 ? null : (_open / Ride.opens).clamp(0.0, 1.0);

  Opening();

  /// The town at rest, for a sign-in page that stands alone.
  Opening.atRest()
      : plan = Ride.full,
        now = Ride.full.end,
        still = true {
    lit.value = true;
  }

  void begin({bool still = false}) {
    this.still = still;
    if (still) return;
    over = false;
    above.value = true;
    _run();
  }

  /// Someone is in: the short ride, or, from the sign-in page, the pin opens.
  void through() {
    if (over && plan != Ride.full) return;
    if (still) {
      _end();
    } else if (plan == null) {
      plan = Ride.short;
    } else if (plan == Ride.full && _open < 0) {
      _open = 0;
      over = false;
      above.value = true;
      _run();
    }
  }

  /// Nobody is in: the whole ride. After signing out only its end.
  void signIn() {
    if (over) now = Ride.full.end;
    plan = Ride.full;
    _open = -1;
    over = false;
    above.value = false;
    lit.value = now >= Ride.full.lit;
    if (!still) _run();
    notifyListeners();
  }

  /// A tap goes on to the form, or straight into the app.
  void skip() {
    if (plan == Ride.short || _open >= 0) {
      _end();
    } else if (plan == Ride.full && now < Ride.full.lit) {
      now = Ride.full.end;
      lit.value = true;
      notifyListeners();
    }
  }

  /// Nobody should wait, such as with a trip running.
  void drop() => _end();

  void _run() {
    _last = Duration.zero;
    if (!_ticker.isActive) _ticker.start();
  }

  void _end() {
    if (_ticker.isActive) _ticker.stop();
    over = true;
    plan = null;
    _open = -1;
    above.value = false;
    lit.value = false;
    notifyListeners();
  }

  void _tick(Duration at) {
    // A phone that stood still for a moment goes on where it was.
    final step = ((at - _last).inMicroseconds / 1e6).clamp(0.0, .1);
    _last = at;
    if (plan == null && now + step > Ride.short.ride - .2) {
      held += step;
    } else {
      now += step;
    }
    if (_open >= 0 || (plan != null && now >= plan!.out)) {
      _open = (_open < 0 ? 0 : _open) + step;
      if (_open >= Ride.opens) return _end();
    }
    if (plan == Ride.full && now >= Ride.full.lit) lit.value = true;
    // Above the form half as many pictures are enough.
    _odd = !_odd;
    if (_odd && _open < 0 && plan == Ride.full && now > Ride.full.end) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker.dispose();
    lit.dispose();
    above.dispose();
    super.dispose();
  }
}

/// The town as it is at this moment.
class TownView extends StatelessWidget {
  final Opening clock;

  /// The pin above a sheet, else beside a panel.
  final bool tall;
  const TownView(this.clock, {super.key, this.tall = true});

  /// Whether the form lies below the town.
  static bool isTall(Size s) => s.width < 640 || s.width / s.height < 1.5;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
      child: RepaintBoundary(
          child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: clock.skip,
              child: CustomPaint(
                  painter: _TownPainter(clock, tall),
                  willChange: !clock.still,
                  size: Size.infinite))));
}

class _TownPainter extends CustomPainter {
  final Opening clock;
  final bool tall;
  _TownPainter(this.clock, this.tall) : super(repaint: clock);

  @override
  void paint(Canvas canvas, Size size) {
    final town = Town(), open = clock.open;
    if (open != null) canvas.saveLayer(Offset.zero & size, Paint());
    final pin = town.paint(canvas, size, clock.now, clock.plan ?? Ride.full,
        held: clock.held, tall: tall);
    if (open != null) {
      Town.reveal(canvas, size, pin, open);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_TownPainter old) =>
      old.clock != clock || old.tall != tall;
}

/// Lays the town over [child] until the pin has opened on it.
class OpeningLayer extends StatelessWidget {
  final Opening clock;
  final Widget child;
  const OpeningLayer({super.key, required this.clock, required this.child});

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        child,
        ValueListenableBuilder(
            valueListenable: clock.above,
            builder: (context, above, _) => above
                ? AnnotatedRegion<SystemUiOverlayStyle>(
                    value: SystemUiOverlayStyle.dark,
                    child: TownView(clock,
                        tall: TownView.isTall(MediaQuery.sizeOf(context))))
                : const SizedBox.shrink()),
      ]);
}
