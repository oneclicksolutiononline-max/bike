import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

/// A town that does not exist, for the pictures of the booklet: they are made
/// without internet and show nobody's real way.
Widget drawnTile(
        BuildContext context, Widget tile, TileImage image) =>
    CustomPaint(
        size: Size.infinite,
        painter: _Town(
            image.coordinates.z, image.coordinates.x, image.coordinates.y));

class _Town extends CustomPainter {
  final int z, x, y;
  const _Town(this.z, this.x, this.y);

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..clipRect(Offset.zero & size)
      // Between two zooms a tile is shown larger or smaller.
      ..scale(size.width / 256);
    // Everything is measured in the pixels of zoom 16, from one fixed place.
    final k = math.pow(2, z - 16).toDouble();
    final n = math.pow(2, 16) * 256.0;
    final ox = (73.8 + 180) / 360 * n;
    const rad = 18.52 * math.pi / 180;
    final oy =
        (1 - math.log(math.tan(rad) + 1 / math.cos(rad)) / math.pi) / 2 * n;
    canvas
      // In one step: the canvas is not exact enough for numbers this large.
      ..translate(ox * k - x * 256.0, oy * k - y * 256.0)
      ..scale(k)
      ..rotate(-.21);
    final here = Rect.fromPoints(_local(x * 256 / k - ox, y * 256 / k - oy),
        _local((x + 1) * 256 / k - ox, (y + 1) * 256 / k - oy));
    final view = here.inflate(120 + 256 / k * .3);
    canvas.drawRect(view, Paint()..color = const Color(0xFFFFFFFF));
    const cell = 92.0, road = 13.0;
    final a = (view.left / cell).floor(), b = (view.right / cell).ceil();
    final c = (view.top / cell).floor(), d = (view.bottom / cell).ceil();
    if ((b - a) * (d - c) < 9000) {
      for (var i = a; i <= b; i++) {
        for (var j = c; j <= d; j++) {
          final h = (i * 73856093 ^ j * 19349663) & 0x7fffffff;
          final green = h % 11 == 0 || (i % 9 == 4 && j % 7 == 2);
          final block = Rect.fromLTWH(i * cell + road / 2, j * cell + road / 2,
              cell - road, cell - road);
          canvas.drawRRect(
              RRect.fromRectAndRadius(block, const Radius.circular(7)),
              Paint()
                ..color =
                    green ? const Color(0xFFCFE6C8) : const Color(0xFFF0EEE8));
          if (green || k < .5) continue;
          final house = Paint()..color = const Color(0xFFE0DCD2);
          for (var q = 0; q < 4; q++) {
            if ((h >> (q + 4)) % 5 == 0) continue;
            canvas.drawRRect(
                RRect.fromRectAndRadius(
                    Rect.fromLTWH(
                        block.left + 8 + (q % 2) * 34,
                        block.top + 8 + (q ~/ 2) * 34,
                        20 + (h >> q) % 9.0,
                        19 + (h >> (q + 2)) % 10.0),
                    const Radius.circular(3)),
                house);
          }
        }
      }
    }
    // The river, then the main roads over it.
    final river = Path()..moveTo(view.left, _river(view.left));
    for (var u = view.left; u < view.right + 30; u += 30) {
      river.lineTo(u, _river(u));
    }
    canvas.drawPath(
        river,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 74
          ..strokeCap = StrokeCap.round
          ..color = const Color(0xFFABD3E6));
    for (final (width, color) in [
      (25.0, const Color(0xFFE9C77A)),
      (20.0, const Color(0xFFFCE7B0))
    ]) {
      final paint = Paint()
        ..strokeWidth = width
        ..color = color;
      for (var i = (a / 6).floor() * 6; i <= b; i += 6) {
        canvas.drawLine(
            Offset(i * cell, view.top), Offset(i * cell, view.bottom), paint);
      }
      for (var j = (c / 7).floor() * 7; j <= d; j += 7) {
        canvas.drawLine(
            Offset(view.left, j * cell), Offset(view.right, j * cell), paint);
      }
    }
  }

  static double _river(double u) =>
      -760 + 150 * math.sin(u / 520) + 60 * math.sin(u / 190);

  static Offset _local(double u, double v) {
    const s = -.21;
    return Offset(
        u * math.cos(s) + v * math.sin(s), -u * math.sin(s) + v * math.cos(s));
  }

  @override
  bool shouldRepaint(_Town old) => false;
}
