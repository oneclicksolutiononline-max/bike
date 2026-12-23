import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart' hide Text;

/// The town My Bike opens with, and the ride through it, drawn live. The
/// website draws the same one: app/public/w/city.js. What is changed here is
/// changed there.
class Ride {
  /// Seconds: when the pin opens on the town, when the bike stands at its pin,
  /// when the form may come, when all is in place, and when the pin opens on
  /// the app.
  final double ride, stop, lit, end, out;

  /// How far along its way the bike is when it is first seen.
  final double from;
  const Ride(
      {required this.ride,
      required this.stop,
      this.lit = 99,
      this.end = 99,
      this.out = 99,
      this.from = 0});

  /// The whole ride with the name, for whoever has to sign in.
  static const full = Ride(ride: 1.42, stop: 4.3, lit: 5.5, end: 6.95);

  /// The short one, for whoever is signed in.
  static const short = Ride(ride: 1.05, stop: 2.2, out: 2.36, from: .62);

  /// So long the pin takes to open.
  static const opens = .62;
}

const _ink = Color(0xFF1D2227),
    _go = Color(0xFFF26B2E),
    townOrange = Color(0xFFEF7A47),
    _land = Color(0xFFE8E5DE),
    _wall = Color(0xFFCBC6BB),
    _road = Color(0xFFFDFCFA),
    _edge = Color(0xFFD9D5CC),
    _water = Color(0xFFC3D8DE),
    _park = Color(0xFFCFDCC4),
    _tree = Color(0xFFB7CAA9);
const _roof = [Color(0xFFDCD8CF), Color(0xFFD7D2C8), Color(0xFFE0DDD5)];
const _tau = math.pi * 2;

double _part(double t, double a, double b) =>
    ((t - a) / (b - a)).clamp(0.0, 1.0);
double _mix(double a, double b, double k) => a + (b - a) * k;
double _soft(double x) => x * x * x * (x * (6 * x - 15) + 10);
double _out(double x) => 1 - math.pow(1 - x, 4).toDouble();
double _spring(double x, double w, double d) => x <= 0
    ? 0
    : 1 - math.exp(-d * x) * (math.cos(w * x) + d / w * math.sin(w * x));
Paint _fill(Color c) => Paint()..color = c;
Paint _line(Color c, double w, [StrokeCap cap = StrokeCap.butt]) => Paint()
  ..style = PaintingStyle.stroke
  ..strokeWidth = w
  ..strokeCap = cap
  ..strokeJoin = StrokeJoin.round
  ..color = c;

/// One block between four streets.
class _Block {
  final Offset at;
  final roofs = [Path(), Path(), Path()];
  final all = Path(), lanes = Path();
  Path? park, trees;
  _Block(this.at);
}

/// The pin on the screen.
typedef Pin = ({Offset at, double r});

class Town {
  Town._() {
    _x = _lines(128, 74, 9);
    _y = _lines(104, 62, 11);
    _plan();
    _build();
    _vehicles();
  }
  static Town? _one;
  factory Town() => _one ??= Town._();

  // ---------- A grid that has grown crooked ----------
  int _seed = 11;
  double _rnd() => (_seed = _seed * 16807 % 2147483647) / 2147483647;
  late final List<double> _x, _y;
  final _blocks = <_Block>[];
  final _streets = {17.0: Path(), 27.0: Path()};
  final _dashes = Path(), _river = Path();

  static Offset _bend(double x, double y) => Offset(
      x + 46 * math.sin(y / 330 + .6) + 17 * math.sin(y / 131 + x / 420),
      y + 38 * math.sin(x / 360 - .4) + 14 * math.sin(x / 149 + y / 390));
  static double _wide(int i) => i % 3 == 0 ? 27 : 17;
  static double _riverAt(double x) =>
      -540 + 105 * math.sin(x / 410 + 1.1) + 34 * math.sin(x / 170);

  List<double> _lines(double gap, double room, int n) {
    final a = [0.0];
    for (var i = 1; i <= n; i++) {
      a.add(a.last + gap + _rnd() * room);
      a.insert(0, a.first - gap - _rnd() * room);
    }
    return a;
  }

  static void _four(Path p, double a, double b, double e, double f) =>
      p.addPolygon([_bend(a, b), _bend(e, b), _bend(e, f), _bend(a, f)], true);

  void _build() {
    for (var i = 0; i < _x.length - 1; i++) {
      for (var j = 0; j < _y.length - 1; j++) {
        final x0 = _x[i] + _wide(i) / 2 + 5,
            x1 = _x[i + 1] - _wide(i + 1) / 2 - 5,
            y0 = _y[j] + _wide(j) / 2 + 5,
            y1 = _y[j + 1] - _wide(j + 1) / 2 - 5;
        final b = _Block(_bend((x0 + x1) / 2, (y0 + y1) / 2));
        if (_rnd() < .09) {
          _four(b.park = Path(), x0, y0, x1, y1);
          final trees = b.trees = Path();
          for (var n = 0; n < 26; n++) {
            final x = _mix(x0 + 9, x1 - 9, _rnd()),
                y = _mix(y0 + 9, y1 - 9, _rnd());
            trees.addOval(
                Rect.fromCircle(center: _bend(x, y), radius: 4 + _rnd() * 5));
          }
        } else {
          _cut(b, x0, y0, x1, y1, 4);
        }
        // Only what can be seen on the way is kept.
        if (_way.any((p) => (p.$1 - b.at).distanceSquared < 1000 * 1000)) {
          _blocks.add(b);
        }
      }
    }
    void road(Path p, Offset Function(double) at) =>
        p.addPolygon([for (var k = 0; k <= 80; k++) at(k / 80)], false);
    final (xa, xb, ya, yb) = (_x.first, _x.last, _y.first, _y.last);
    for (var i = 0; i < _x.length; i++) {
      road(_streets[_wide(i)]!, (k) => _bend(_x[i], _mix(ya, yb, k)));
    }
    for (var j = 0; j < _y.length; j++) {
      road(_streets[_wide(j)]!, (k) => _bend(_mix(xa, xb, k), _y[j]));
    }
    for (final m in _streets[27.0]!.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 24) {
        final a = m.getTangentForOffset(d)!.position;
        if (_way.any((p) => (p.$1 - a).distanceSquared < 700 * 700)) {
          final b = m.getTangentForOffset(math.min(d + 11, m.length))!.position;
          _dashes
            ..moveTo(a.dx, a.dy)
            ..lineTo(b.dx, b.dy);
        }
      }
    }
    road(_river, (k) {
      final x = _mix(-1900, 1900, k);
      return Offset(x, _riverAt(x));
    });
  }

  void _cut(_Block c, double a, double b, double e, double f, int deep) {
    final w = e - a, h = f - b;
    if (deep > 0 && (w > 52 || h > 52)) {
      final k = .38 + _rnd() * .24, lane = deep > 3 ? 8.0 : 3.5;
      if (w > h) {
        final m = a + w * k;
        _cut(c, a, b, m - lane / 2, f, deep - 1);
        _cut(c, m + lane / 2, b, e, f, deep - 1);
        if (deep > 3) {
          final p = _bend(m, b - 6), q = _bend(m, f + 6);
          c.lanes
            ..moveTo(p.dx, p.dy)
            ..lineTo(q.dx, q.dy);
        }
      } else {
        final m = b + h * k;
        _cut(c, a, b, e, m - lane / 2, deep - 1);
        _cut(c, a, m + lane / 2, e, f, deep - 1);
      }
      return;
    }
    if (_rnd() < .13 || w < 9 || h < 9) return;
    final m = _bend((a + e) / 2, (b + f) / 2);
    if ((m.dy - _riverAt(m.dx)).abs() < 86) return;
    final s = _rnd() * 4, path = c.roofs[(_rnd() * 3).floor()];
    final top = b + _rnd() * 3, side = e - _rnd() * 3;
    _four(path, a + s, top, side, f - s);
    _four(c.all, a + s, b, e, f - s);
  }

  static const _names = [
    ('MG Road', 6, false),
    ('Station Road', 9, true),
    ('College Road', 12, false),
    ('Market Road', 15, true),
    ('Ring Road', 3, true),
    ('Lake Road', 18, false),
  ];

  // ---------- The way: up, to the right, up again, to the pin ----------
  final _way = <(Offset, double)>[];
  double get _length => _way.last.$2;

  void _plan() {
    final a = _x[7], b = _x[10], y1 = _y[14];
    const corner = 40.0;
    final pts = <Offset>[];
    void add(double x, double y) => pts.add(_bend(x, y));
    for (var y = _y[20]; y > y1 + corner; y -= 6) {
      add(a, y);
    }
    for (var k = 0; k <= 12; k++) {
      final g = k / 12 * math.pi / 2;
      add(a + corner - corner * math.cos(g),
          y1 + corner - corner * math.sin(g));
    }
    for (var x = a + corner; x < b - corner; x += 6) {
      add(x, y1);
    }
    for (var k = 0; k <= 12; k++) {
      final g = k / 12 * math.pi / 2;
      add(b - corner + corner * math.sin(g),
          y1 - corner + corner * math.cos(g));
    }
    for (var y = y1 - corner; y > _y[7] + 40; y -= 6) {
      add(b, y);
    }
    var far = 0.0;
    for (var i = 0; i < pts.length; i++) {
      if (i > 0) far += (pts[i] - pts[i - 1]).distance;
      _way.add((pts[i], far));
    }
  }

  static double _towards(Offset p, Offset q) =>
      math.atan2(q.dx - p.dx, p.dy - q.dy);

  /// Place and direction after [d].
  (Offset, double) _on(double d) {
    d = d.clamp(0.0, _length - .01);
    var a = 0, b = _way.length - 1;
    while (b - a > 1) {
      final m = (a + b) >> 1;
      _way[m].$2 <= d ? a = m : b = m;
    }
    final (p, dp) = _way[a];
    final (q, dq) = _way[b];
    return (Offset.lerp(p, q, (d - dp) / (dq - dp))!, _towards(p, q));
  }

  double _heading(double d) {
    var s = 0.0, c = 0.0;
    for (var i = -7; i <= 7; i++) {
      final g = _on(d + i * 13).$2;
      s += math.sin(g);
      c += math.cos(g);
    }
    return math.atan2(s, c);
  }

  /// How far along: at speed at once, and gently to a stand.
  double _gone(double t, Ride m) {
    final x = _part(t, m.ride - .3, m.stop), k = m.from > 0 ? .25 : .52;
    final s = x < k
        ? x
        : k +
            (1 - k) *
                (1 - math.pow(1 - (x - k) / (1 - k), 2.6).toDouble()) /
                2.6;
    return _mix(m.from, 1, s / (k + (1 - k) / 2.6)) * _length;
  }

  // ---------- What drives there, seen from above, drawn once ----------
  final _pics = <String, (ui.Image, Size)>{};

  void _pic(String name, double w, double h, void Function(Canvas) draw) {
    const k = 5.0;
    final r = ui.PictureRecorder();
    draw(Canvas(r)
      ..scale(k)
      ..translate(w / 2, h / 2));
    final p = r.endRecording();
    _pics[name] = (p.toImageSync((w * k).round(), (h * k).round()), Size(w, h));
    p.dispose();
  }

  static void _box(
          Canvas g, double x, double y, double w, double h, double r, Color c,
          [Shader? s]) =>
      g.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(x, y, w, h), Radius.circular(r)),
          _fill(c)..shader = s);
  static void _dot(Canvas g, double x, double y, double r, Color c) =>
      g.drawCircle(Offset(x, y), r, _fill(c));
  static Shader _across(double a, double b, List<Color> c) =>
      ui.Gradient.linear(Offset(a, 0), Offset(b, 0), c,
          [for (var i = 0; i < c.length; i++) i / (c.length - 1)]);
  static void _shade(Canvas g, double x, double y, double w, double h, double r,
          Offset by, double blur, double a) =>
      g.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(x, y, w, h).shift(by), Radius.circular(r)),
          Paint()
            ..color = const Color(0xFF1E2226).withValues(alpha: a)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur));

  void _vehicles() {
    const black = Color(0xFF17191C), glove = Color(0xFF1C1F22);
    _pic('bike', 60, 84, (g) {
      _shade(g, -7, -30, 14, 60, 7, const Offset(2.4, 3.2), 2.2, .42);
      _box(g, -7, -30, 14, 60, 7, const Color(0xFF24282D));
      _box(g, -4.4, 14, 8.8, 20, 4.2, black);
      _box(g, -3.9, -35, 7.8, 18, 3.9, black);
      for (var i = 0; i < 4; i++) {
        _box(g, -3, -33 + i * 3.4, 6, 1, .5, const Color(0xFF33373C));
        _box(g, -3.3, 21 + i * 3.2, 6.6, 1, .5, const Color(0xFF33373C));
      }
      // Exhaust, engine and fork.
      _box(
          g,
          6,
          6,
          4.2,
          21,
          2.1,
          Colors.white,
          _across(6, 10.2,
              const [Color(0xFF6B7177), Color(0xFFC3C8CC), Color(0xFF777D83)]));
      _box(g, -9, -8, 18, 15, 4, const Color(0xFF2B3035));
      _box(g, -10.5, -5, 21, 4, 2, const Color(0xFF565C62));
      final fork = _line(const Color(0xFF4B5157), 2.2, StrokeCap.round);
      g.drawLine(const Offset(-5, -14), const Offset(-4.6, -27), fork);
      g.drawLine(const Offset(5, -14), const Offset(4.6, -27), fork);
      // The tail and its light, the seat, the tank.
      _box(g, -4.7, 20, 9.4, 11, 4, const Color(0xFF3A3F45));
      _box(g, -3.2, 28.5, 6.4, 2.6, 1.3, const Color(0xFFD5372A));
      g.drawPath(
          Path()
            ..moveTo(-4.5, 24)
            ..quadraticBezierTo(-7, 12, -4.5, 3)
            ..lineTo(4.5, 3)
            ..quadraticBezierTo(7, 12, 4.5, 24)
            ..close(),
          _fill(const Color(0xFF23262A)));
      g.drawPath(
          Path()
            ..moveTo(-4, 5)
            ..cubicTo(-10, -2, -9.5, -15, 0, -16.5)
            ..cubicTo(9.5, -15, 10, -2, 4, 5)
            ..close(),
          Paint()
            ..shader = _across(-9, 9, const [
              Color(0xFFD7DBDE),
              Color(0xFFFFFFFF),
              Color(0xFFC9CED2)
            ]));
      _box(g, -1.6, -16, 3.2, 20, 1.6, _go);
      _dot(g, 0, -8, 1.9, const Color(0xFF9AA0A6));
      // Bars, mirrors and lamps.
      g.drawPath(
          Path()
            ..moveTo(-17, -12)
            ..quadraticBezierTo(-8, -19, 0, -18.5)
            ..quadraticBezierTo(8, -19, 17, -12),
          _line(const Color(0xFF2A2E33), 2.6, StrokeCap.round));
      for (final s in const [-1.0, 1.0]) {
        g.drawLine(Offset(s * 13, -15.5), Offset(s * 16, -21),
            _line(const Color(0xFF2A2E33), 1.2, StrokeCap.round));
        g.save();
        g.translate(s * 16.8, -22);
        g.rotate(s * .25);
        g.drawOval(
            Rect.fromCenter(center: Offset.zero, width: 7.2, height: 4.2),
            _fill(const Color(0xFF3D4349)));
        g.restore();
        _dot(g, s * 7.6, -21, 1.7, const Color(0xFFF0A02E));
      }
      _dot(g, 0, -22, 5.6, const Color(0xFF2A2E33));
      g.drawArc(Rect.fromCircle(center: const Offset(0, -23), radius: 4.2),
          math.pi, math.pi, true, _fill(const Color(0xFFFFF6DC)));
      // The rider.
      for (final s in const [-1.0, 1.0]) {
        g.drawLine(Offset(s * 4.5, 13), Offset(s * 10, 1),
            _line(const Color(0xFF39434E), 7.4, StrokeCap.round));
        _dot(g, s * 10.8, -3.5, 2.9, glove);
      }
      for (final s in const [-1.0, 1.0]) {
        g.drawPath(
            Path()
              ..moveTo(s * 10.5, 7)
              ..quadraticBezierTo(s * 17, 0, s * 15.5, -10),
            _line(const Color(0xFF41505C), 6.4, StrokeCap.round));
        _dot(g, s * 15.6, -12, 3.1, glove);
      }
      g.drawOval(
          Rect.fromCenter(center: const Offset(0, 9), width: 28, height: 17.6),
          Paint()
            ..shader = _across(-14, 14, const [
              Color(0xFF3B4954),
              Color(0xFF536471),
              Color(0xFF364049)
            ]));
      _box(g, -6.5, 9, 13, 7.2, 3.2, const Color(0xFF2F3A43));
      _box(g, -5, 13.2, 10, 1.3, .6, _go);
      _dot(g, .8, 2.6, 9, const Color(0x4714181C));
      g.drawCircle(
          const Offset(0, 1),
          8.5,
          Paint()
            ..shader = ui.Gradient.radial(
                const Offset(0, 1),
                9,
                const [Color(0xFFFF9A62), _go, Color(0xFFC94B14)],
                const [0, .55, 1],
                TileMode.clamp,
                null,
                const Offset(-3, -2)));
      _box(g, -1.3, -7.3, 2.6, 16.4, 1.3, const Color(0xE6FFFFFF));
      g.drawArc(
          Rect.fromCenter(
              center: const Offset(0, -5.3), width: 12.6, height: 5),
          math.pi,
          math.pi,
          true,
          _fill(const Color(0xFF15181B)));
    });

    void car(String name, int body, int dark, int roof) =>
        _pic(name, 44, 66, (g) {
          const glass = Color(0xFF3A444C),
              lamp = Color(0xFFFFF8E2),
              back = Color(0xFFC9463B);
          final d = Color(dark);
          _shade(g, -11, -23, 22, 46, 7.5, const Offset(1.6, 2.2), 1.6, .3);
          _box(g, -11, -23, 22, 46, 7.5, Colors.white,
              _across(-11, 11, [d, Color(body), d]));
          _box(g, -13, -9, 2.6, 4, 1.2, d);
          _box(g, 10.4, -9, 2.6, 4, 1.2, d);
          g.drawPath(
              Path()
                ..moveTo(-8.8, -6)
                ..quadraticBezierTo(0, -13.5, 8.8, -6)
                ..lineTo(7.2, 0)
                ..lineTo(-7.2, 0)
                ..close()
                ..moveTo(-7.2, 13)
                ..lineTo(7.2, 13)
                ..lineTo(8.4, 17.5)
                ..quadraticBezierTo(0, 20, -8.4, 17.5)
                ..close(),
              _fill(glass));
          _box(g, -8, -1, 16, 15, 3.5, Color(roof));
          for (final x in const [-9.5, 4.5]) {
            _box(g, x, -22.5, 5, 2.2, 1, lamp);
            _box(g, x, 20.6, 5, 2, 1, back);
          }
        });
    car('white', 0xFFF6F6F4, 0xFFD3D5D6, 0xFFFFFFFF);
    car('grey', 0xFF8E979E, 0xFF747D84, 0xFF9DA6AD);
    car('dark', 0xFF3B4248, 0xFF2C3237, 0xFF4A5259);
    car('blue', 0xFF6F8FA6, 0xFF5A788E, 0xFF7F9FB5);
    _pic('auto', 40, 54, (g) {
      _shade(g, -9, -14, 18, 30, 6, const Offset(1.4, 1.8), 1.4, .3);
      _box(g, -1.9, -20, 3.8, 8, 1.9, black);
      g.drawPath(
          Path()
            ..moveTo(-9.5, 15)
            ..lineTo(-9.5, -6)
            ..quadraticBezierTo(-7, -17.5, 0, -17.5)
            ..quadraticBezierTo(7, -17.5, 9.5, -6)
            ..lineTo(9.5, 15)
            ..quadraticBezierTo(0, 19, -9.5, 15)
            ..close(),
          _fill(const Color(0xFF33383C)));
      g.drawPath(
          Path()
            ..moveTo(-6.8, -8)
            ..quadraticBezierTo(0, -15.5, 6.8, -8)
            ..lineTo(6.5, -5.5)
            ..lineTo(-6.5, -5.5)
            ..close(),
          _fill(const Color(0xFF8FA3AD)));
      _box(
          g,
          -8.2,
          -5,
          16.4,
          19.5,
          4.5,
          Colors.white,
          _across(-8, 8,
              const [Color(0xFFE2AB22), Color(0xFFF7CA46), Color(0xFFDBA31B)]));
      _box(g, -8.2, 4, 16.4, 1.2, .5, const Color(0xFFCF9A17));
    });
    _pic('bus', 50, 110, (g) {
      _shade(g, -13, -44, 26, 88, 5, const Offset(1.8, 2.4), 1.8, .3);
      _box(
          g,
          -13,
          -44,
          26,
          88,
          5,
          Colors.white,
          _across(-13, 13,
              const [Color(0xFFB84A37), Color(0xFFD2614B), Color(0xFFB84A37)]));
      _box(g, -11, -42.5, 22, 6, 2.5, const Color(0xFF3A444C));
      _box(g, -9.5, -26, 19, 13, 3, const Color(0xFFDCDEDD));
      _box(g, -9.5, 12, 19, 13, 3, const Color(0xFFDCDEDD));
      _box(g, -10, -4, 20, 8, 2, const Color(0xFFC05340));
    });
  }

  /// Along a line of x or of y, its number, start, speed and kind. They keep
  /// to the left, as in India.
  static const _traffic = <(bool, int, double, double, String)>[
    (true, 14, -1100, 86, 'white'),
    (true, 14, 500, -74, 'auto'),
    (false, 9, 700, -92, 'grey'),
    (false, 9, -900, 70, 'white'),
    (true, 12, -300, 98, 'auto'),
    (true, 12, 800, -80, 'dark'),
    (false, 6, 900, -88, 'blue'),
    (false, 6, -500, 76, 'auto'),
    (true, 9, -700, 84, 'bus'),
    (true, 9, 300, -90, 'white'),
    (false, 12, 300, -84, 'auto'),
    (false, 12, -800, 92, 'dark'),
    (true, 6, -200, 78, 'grey'),
    (true, 6, 900, -86, 'auto'),
    (true, 8, 120, 66, 'auto'),
    (true, 5, -400, 72, 'blue'),
    (false, 11, -650, 74, 'white'),
    (true, 3, 200, -82, 'bus'),
    (false, 8, -300, 70, 'grey'),
    (true, 15, -200, 80, 'dark'),
    (true, 17, 300, -76, 'white'),
    (false, 3, 0, 85, 'auto'),
    (true, 7, -560, -70, 'white'),
  ];

  (Offset, double) _driver((bool, int, double, double, String) d, double t) {
    final (across, line, from, speed, _) = d;
    final a = across ? _x : _y, lo = a.first + 60, span = a.last - 60 - lo;
    final s = lo + (from + speed * t - lo) % span;
    final left = (speed > 0 ? 1 : -1) * _wide(line) * .23;
    Offset at(double v) =>
        across ? _bend(v, _y[line] - left) : _bend(_x[line] + left, v);
    final p = at(s);
    return (p, _towards(p, at(s + (speed > 0 ? 4 : -4))));
  }

  void _put(Canvas g, String name, Offset at, double a, double k,
      [double seen = 1]) {
    final (image, size) = _pics[name]!;
    g.save();
    g.translate(at.dx, at.dy);
    g.rotate(a);
    g.drawImageRect(
        image,
        Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
        Rect.fromCenter(
            center: Offset.zero,
            width: size.width * k,
            height: size.height * k),
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Colors.black.withValues(alpha: seen));
    g.restore();
  }

  // ---------- The sign of My Bike: a pin with a wheel in it ----------
  /// Round at 0,0, its point at 1.63 r.
  static Path pin(double r, [double tail = 1]) {
    final y = math.max(r * 1.63 * tail, r);
    if (y <= r * 1.02) {
      return Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: r));
    }
    final a = math.acos(r / y), e = r * .05;
    return Path()
      ..arcTo(Rect.fromCircle(center: Offset.zero, radius: r), math.pi / 2 + a,
          _tau - 2 * a, true)
      ..lineTo(e, y - e * 1.4)
      ..quadraticBezierTo(0, y, -e, y - e * 1.4)
      ..close();
  }

  static void _wheel(
      Canvas g, double r, double turn, double open, Color dark, Color light) {
    if (open <= 0) return;
    final q = r * open;
    _dot(g, 0, 0, q * .75, light);
    g.drawCircle(Offset.zero, q * .575, _line(dark, q * .165));
    final spoke = _line(dark, q * .075, StrokeCap.round);
    for (var i = 0; i < 6; i++) {
      final v = Offset.fromDirection(turn + i * _tau / 6, q);
      g.drawLine(v * .1, v * .47, spoke);
    }
    _dot(g, 0, 0, q * .125, dark);
    _dot(g, 0, 0, q * .05, light);
  }

  static void _sign(Canvas g, double r, double turn) {
    g.drawPath(
        pin(r),
        Paint()
          ..shader = ui.Gradient.linear(Offset(0, -r), Offset(0, r * 1.6),
              const [Color(0xFFFF7B3B), Color(0xFFEA5A1C)]));
    _wheel(g, r, turn, 1, _ink, Colors.white);
  }

  // ---------- Words ----------
  final _words = <(String, double, FontWeight, Color, bool), TextPainter>{};
  TextPainter _word(String s, double size, FontWeight w, Color c,
          [bool edge = false]) =>
      _words[(s, size, w, c, edge)] ??= TextPainter(
          textDirection: TextDirection.ltr,
          text: TextSpan(
              text: s,
              style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: size,
                  fontWeight: w,
                  height: 1,
                  color: edge ? null : c,
                  foreground: edge ? _line(c, 4) : null)))
        ..layout();

  // ---------- A moment ----------
  /// Draws the moment [t] of [m] and says where the pin stands. [held] is how
  /// long the wheel has waited; [tall] puts the pin above a sheet, else beside
  /// a panel.
  Pin paint(Canvas g, Size size, double t, Ride m,
      {double held = 0, bool tall = true}) {
    final w = size.width, h = size.height, c = size.center(Offset.zero);
    final unit = (math.min(w, h * .9) / 420).clamp(.85, 2.0);
    final showing = t >= m.ride + .05;
    Pin at = (at: c, r: 25);
    if (showing) {
      // The eye follows the bike with its way upwards, waits at the pin, then
      // moves aside for the form.
      final d = _gone(t, m), bike = _on(d).$1;
      final rest =
          _soft(_part(t, m.stop - .85, m.stop + (m.from > 0 ? .1 : .3)));
      final side = _soft(_part(t, m.lit - .3, m.lit + .8));
      final up = _heading(_length);
      final pinAt =
          _way.last.$1 + Offset(math.sin(up) * 74, -math.cos(up) * 74);
      final z = unit *
          _mix(_mix(1.5, 1.32, _part(t, m.ride, m.stop - 1)),
              _mix(1.55, tall ? 1.05 : 1.22, side), rest);
      final word = m.from > 0 ? 0.0 : (tall ? 62 : 74) * unit;
      final home = tall ? Offset(w * .5, h * .165) : Offset(w * .33, h * .46);
      final eye = Offset.lerp(
          Offset.lerp(c + Offset(0, h * .1), c - Offset(word, 8 * unit), rest),
          home,
          side)!;
      final pale = m.from > 0
          ? 0.0
          : .93 *
              _soft(_part(t, m.stop - .5, m.stop + .18)) *
              (1 - _soft(_part(t, m.lit - .35, m.lit + .45)));
      at = _streetsAt(g, size, t, m, unit, eye, Offset.lerp(bike, pinAt, rest)!,
          z, _heading(d + 40), pale);
      if (t < m.lit) {
        final top = Rect.fromLTWH(0, 0, w, h * .3);
        g.drawRect(
            top,
            Paint()
              ..shader = ui.Gradient.linear(Offset.zero, top.bottomLeft, [
                const Color(0xFFF0EDE7).withValues(alpha: .85 * (1 - pale)),
                const Color(0x00F0EDE7)
              ]));
      }
      _name(g, t, m, unit, at.at);
    }
    if (t < m.ride + .9) _begin(g, size, t, m, unit, held, showing);
    return at;
  }

  Pin _streetsAt(Canvas g, Size size, double t, Ride m, double unit, Offset eye,
      Offset look, double z, double turn, double pale) {
    g.drawColor(_land, BlendMode.src);
    g.save();
    g.clipRect(Offset.zero & size);
    void enter() {
      g.save();
      g.translate(eye.dx, eye.dy);
      g.scale(z);
      g.rotate(-turn);
      g.translate(-look.dx, -look.dy);
    }

    enter();
    final far = size.bottomRight(Offset.zero).distance / z / 2 +
        (eye - size.center(Offset.zero)).distance / z +
        150;
    bool near(Offset p) => (p - look).distance < far;
    final blocks = [
      for (final b in _blocks)
        if (near(b.at)) b
    ];
    g.drawPath(_river, _line(const Color(0xFFB5CED6), 148));
    g.drawPath(_river, _line(_water, 140));
    for (final b in blocks) {
      if (b.park != null) {
        g.drawPath(b.park!, _fill(_park));
        g.drawPath(b.trees!, _fill(_tree));
      }
    }
    g.save();
    g.translate(2.2, 3);
    for (final b in blocks) {
      g.drawPath(b.all, _fill(_wall));
    }
    g.restore();
    for (final b in blocks) {
      for (var i = 0; i < 3; i++) {
        g.drawPath(b.roofs[i], _fill(_roof[i]));
      }
      g.drawPath(b.lanes, _line(_road, 6));
    }
    _streets.forEach((w, p) => g.drawPath(p, _line(_edge, w + 2.4)));
    _streets.forEach((w, p) => g.drawPath(p, _line(_road, w)));
    g.drawPath(_dashes, _line(const Color(0xFFE6E2DA), 1.3));
    for (final (text, line, across) in _names) {
      for (var k = -2; k <= 2; k++) {
        final v = k * 430.0 + line * 21 - 200;
        final p = across ? _bend(v, _y[line]) : _bend(_x[line], v);
        if (!near(p)) continue;
        final q = across ? _bend(v + 4, _y[line]) : _bend(_x[line], v - 4);
        final way = (q - p).direction;
        g.save();
        g.translate(p.dx, p.dy);
        g.rotate(math.cos(way - turn) < -.05 ? way + math.pi : way);
        for (final edge in const [true, false]) {
          final s = _word(text, 10, FontWeight.w600,
              edge ? _road : const Color(0xFF98928A), edge);
          s.paint(g, Offset(-s.width / 2, -s.height / 2));
        }
        g.restore();
      }
    }
    if (pale > 0) {
      g.restore();
      g.drawColor(
          const Color(0xFFFAF8F5).withValues(alpha: pale), BlendMode.srcOver);
      enter();
    }
    for (final v in _traffic) {
      final (p, a) = _driver(v, t);
      if (near(p)) _put(g, v.$5, p, a, .62, 1 - pale);
    }
    // The way still to go.
    final d = _gone(t, m), goal = _way.last.$1;
    if (_length - d > 6) {
      final ahead = Path()
        ..addPolygon([
          for (final p in _way)
            if (p.$2 > d + 8) p.$1
        ], false);
      g.drawPath(ahead, _line(_ink.withValues(alpha: .16), 9, StrokeCap.round));
      g.drawPath(ahead, _line(_ink, 4.6, StrokeCap.round));
      _dot(g, goal.dx, goal.dy, 5.5, _ink);
    }
    g.restore();
    Offset seen(Offset p) {
      final v = p - look;
      return eye + Offset.fromDirection(v.direction - turn, v.distance * z);
    }

    final up = _on(_length - 1).$2;
    final at = seen(goal + Offset(math.sin(up) * 74, -math.cos(up) * 74));
    final pop = _spring(t - m.stop + (m.from > 0 ? .75 : .9), 11, 7);
    final r = 25 * z;
    if (pop > 0) {
      final calm = _part(t, m.lit, m.lit + .8);
      final beat = math.max(0, t - m.lit) / 2.6 % 1;
      g.save();
      g.translate(at.dx, at.dy + r * 1.63);
      if (calm > 0) {
        g.save();
        g.scale(1, .42);
        g.drawCircle(Offset.zero, r * (.3 + 1.7 * _out(beat)),
            _line(_go.withValues(alpha: .55 * (1 - beat) * calm), 2.6 * unit));
        g.restore();
      }
      g.save();
      g.scale(1, .32);
      _dot(g, 0, 0, r * .62 * pop, _ink.withValues(alpha: .2));
      g.restore();
      g.scale(pop);
      g.translate(0, -r * 1.63);
      _sign(g, r, t * 1.1);
      g.restore();
    }
    final (bike, a) = _on(d);
    _put(g, 'bike', seen(bike), a - turn,
        z * _mix(.92, .8, _part(t, m.stop - .5, m.stop)));
    g.restore();
    return (at: at, r: r);
  }

  void _name(Canvas g, double t, Ride m, double unit, Offset at) {
    final leave = 1 - _part(t, m.lit - .36, m.lit - .1);
    if (m.from > 0 || t <= m.stop - .2 || leave <= 0) return;
    const word = 'My Bike';
    var x = at.dx + 49 * unit;
    final size = 45 * unit;
    for (var i = 0; i < word.length; i++) {
      final k = _part(t, m.stop - .12 + i * .04, m.stop + .28 + i * .04);
      final s = _word(word[i], size, FontWeight.w800, _ink);
      if (k > 0) {
        final box = Rect.fromLTWH(x - (1 - _out(k)) * 20 * unit,
            at.dy - size * .5, s.width, s.height);
        final part = k * leave < 1;
        if (part) {
          g.saveLayer(box.inflate(4),
              Paint()..color = Colors.black.withValues(alpha: k * leave));
        }
        s.paint(g, box.topLeft);
        if (part) g.restore();
      }
      x += s.width - size * .035;
    }
  }

  /// A dot, a wheel, a pin, and through it the town.
  void _begin(Canvas g, Size size, double t, Ride m, double unit, double held,
      bool showing) {
    final c = size.center(Offset.zero), r = 44 * unit;
    if (showing) {
      final k = _part(t, m.ride + .05, m.ride + .72);
      final big = _mix(1, size.bottomRight(Offset.zero).distance / r * 1.25,
          math.pow(k, 3.2).toDouble());
      g.drawPath(
          Path()
            ..fillType = PathFillType.evenOdd
            ..addRect(Offset.zero & size)
            ..addPath(pin(r * big), c - Offset(0, r * big * .18 * (1 - k))),
          _fill(townOrange));
      return;
    }
    g.drawRect(Offset.zero & size, _fill(townOrange));
    final grow = _spring(t - .08, 15, 9) *
        (1 - .13 * math.sin(math.pi * _part(t, m.ride - .2, m.ride + .07)));
    if (grow <= .01) return;
    g.save();
    g.translate(c.dx, c.dy - r * .18);
    g.scale(grow);
    g.drawPath(pin(r, t < .6 ? 0 : .613 + .387 * _spring(t - .6, 17, 10)),
        _fill(_ink));
    _wheel(
        g,
        r,
        -5.6 * (1 - _out(_part(t, .28, 1.25))) +
            (math.max(0, t - .95) + held) * 1.1,
        _out(_part(t, .28, .76)),
        _ink,
        townOrange);
    g.restore();
  }

  /// The opening of the pin on what lies under it. [k] goes from 0 to 1.
  static void reveal(Canvas g, Size size, Pin p, double k) {
    final x = math.max(p.at.dx, size.width - p.at.dx),
        y = math.max(p.at.dy, size.height - p.at.dy);
    final big = p.r *
        (1 - .14 * math.sin(math.pi * _part(k, 0, .3))) *
        _mix(1, Offset(x, y).distance / p.r * 1.75,
            math.pow(_part(k, .2, 1), 2.6).toDouble());
    g.drawPath(
        pin(big).shift(p.at),
        Paint()
          ..blendMode = BlendMode.dstOut
          ..color = Colors.black.withValues(alpha: _part(k, .1, .3)));
  }
}
