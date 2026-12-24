import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import '../l10n/tongue.dart';
import '../services/share_picture.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/ios_ui.dart';
import '../widgets/ride_map.dart' show GeoPoint;
import '../widgets/words.dart';

/// A trip as a picture for others: its line without any map or street, the
/// kilometres and the time. No money, and the places only when wanted.
class TripPictureScreen extends StatefulWidget {
  final Map<String, dynamic> ride;
  final List<List<GeoPoint>> route;
  final String? bike;

  /// The recorded points, for other map apps.
  final Future<void> Function()? onGpx;
  const TripPictureScreen(
      {super.key,
      required this.ride,
      required this.route,
      this.bike,
      this.onGpx});

  @override
  State<TripPictureScreen> createState() => _TripPictureScreenState();
}

class _TripPictureScreenState extends State<TripPictureScreen> {
  final _picture = GlobalKey();
  bool _dark = false, _places = false, _busy = false;

  Future<void> _share() async {
    setState(() => _busy = true);
    try {
      await sharePicture(_picture, 'my-bike-trip');
    } catch (_) {
      if (mounted) {
        showSnack(context, 'The picture could not be made.', error: true);
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => AppPage(
        title: 'Share this trip',
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: RepaintBoundary(
              key: _picture,
              child: TripPicture(
                  ride: widget.ride,
                  route: widget.route,
                  bike: widget.bike,
                  dark: _dark,
                  places: _places),
            ),
          ),
          const SizedBox(height: 14),
          AppSegmented<bool>(
              options: const {false: 'Light', true: 'Dark'},
              value: _dark,
              onChanged: (v) => setState(() => _dark = v)),
          const SizedBox(height: 10),
          if (Fmt.route(widget.ride) != null)
            Section(children: [
              RowTile(
                  title: 'Show from where to where',
                  subtitle:
                      'Leave it off when the picture goes to many people.',
                  trailing: CupertinoSwitch(
                      value: _places,
                      onChanged: (v) => setState(() => _places = v))),
            ]),
          FilledButton.icon(
              onPressed: _busy ? null : _share,
              icon: const Icon(CupertinoIcons.share, size: 20),
              label: const Text('Share the picture')),
          if (widget.onGpx != null)
            TextButton(
                onPressed: () => unawaited(widget.onGpx!()),
                child: const Text('Share the route as a GPX file')),
        ],
      );
}

/// Drawn for 360 by 450, and as large as there is room.
class TripPicture extends StatelessWidget {
  final Map<String, dynamic> ride;
  final List<List<GeoPoint>> route;
  final String? bike;
  final bool dark, places;
  const TripPicture(
      {super.key,
      required this.ride,
      required this.route,
      this.bike,
      required this.dark,
      required this.places});

  @override
  Widget build(BuildContext context) {
    final p = BikePalette(dark);
    final m = (ride['distance_m'] as num?) ?? 0;
    final sec = (ride['elapsed_sec'] as num?)?.toInt();
    final moving = (ride['moving_sec'] as num?)?.toInt() ?? 0;
    final way = Fmt.route(ride);
    final lines = route.where((s) => s.length > 1).toList();
    return PictureFrame(
      dark: dark,
      note: Fmt.date(ride['business_date']?.toString()),
      children: [
        Expanded(
          child: lines.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child:
                      Image.asset('assets/bike/bike.webp', fit: BoxFit.contain))
              : SizedBox.expand(
                  child: CustomPaint(painter: _LinePainter(lines, p))),
        ),
        const SizedBox(height: 10),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.bottomStart,
              child: Text.rich(TextSpan(children: [
                TextSpan(
                    text: Fmt.km(m),
                    style: const TextStyle(
                        fontSize: 58,
                        height: 1,
                        letterSpacing: -2.6,
                        fontWeight: FontWeight.w800,
                        color: BikeColors.primary)),
                TextSpan(
                    text: ' km',
                    style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w600,
                        color: p.muted)),
              ])),
            ),
          ),
          const SizedBox(width: 12),
          for (final (v, l) in [
            if (sec != null && sec > 0) (Fmt.duration(sec), 'on the way'),
            if (moving > 60) ('${(m / moving * 3.6).round()}', 'km/h average'),
          ])
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 14, bottom: 5),
              child:
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(v,
                    style: TextStyle(
                        fontSize: 18,
                        letterSpacing: -.4,
                        fontWeight: FontWeight.w700,
                        color: p.text)),
                Text(l, style: TextStyle(fontSize: 11, color: p.muted)),
              ]),
            ),
        ]),
        if ((places && way != null) || bike != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
                own([if (places && way != null) way, if (bike != null) bike!]
                    .join(' · ')),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w500, color: p.text)),
          ),
      ],
    );
  }
}

/// The ground of a picture that leaves the app: name above, content below.
class PictureFrame extends StatelessWidget {
  final bool dark;
  final String note;
  final List<Widget> children;
  const PictureFrame(
      {super.key,
      required this.dark,
      required this.note,
      required this.children});

  @override
  Widget build(BuildContext context) {
    final p = BikePalette(dark);
    return MediaQuery.withNoTextScaling(
      child: AspectRatio(
        aspectRatio: 4 / 5,
        child: FittedBox(
          child: Container(
            width: 360,
            height: 450,
            padding: const EdgeInsets.fromLTRB(24, 22, 24, 22),
            decoration: BoxDecoration(
                gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: dark
                        ? const [Color(0xFF1C1E22), Color(0xFF0C0E10)]
                        : const [Colors.white, Color(0xFFF0F1F3)])),
            child: DefaultTextStyle.merge(
              style: TextStyle(color: p.text),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.asset('assets/bike/icon.webp',
                              width: 28, height: 28)),
                      const SizedBox(width: 9),
                      const Text('My Bike',
                          style: TextStyle(
                              fontSize: 16,
                              letterSpacing: -.4,
                              fontWeight: FontWeight.w700)),
                      const Spacer(),
                      Text(note,
                          style: TextStyle(fontSize: 12.5, color: p.muted)),
                    ]),
                    const SizedBox(height: 12),
                    ...children,
                  ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// The way as it was ridden, north above, on nothing.
class _LinePainter extends CustomPainter {
  final List<List<GeoPoint>> lines;
  final BikePalette p;
  _LinePainter(this.lines, this.p);

  @override
  void paint(Canvas canvas, Size size) {
    final all = lines.expand((s) => s);
    final lats = all.map((x) => x.lat), lngs = all.map((x) => x.lng);
    final south = lats.reduce(math.min), north = lats.reduce(math.max);
    final west = lngs.reduce(math.min), east = lngs.reduce(math.max);
    // A degree of longitude is shorter than one of latitude.
    final squeeze = math.cos((south + north) / 2 * math.pi / 180);
    final w = math.max((east - west) * squeeze, 1e-6);
    final h = math.max(north - south, 1e-6);
    const edge = 18.0;
    final k =
        math.min((size.width - edge * 2) / w, (size.height - edge * 2) / h);
    final dx = (size.width - w * k) / 2, dy = (size.height - h * k) / 2;
    Offset at(GeoPoint x) =>
        Offset(dx + (x.lng - west) * squeeze * k, dy + (north - x.lat) * k);

    final dot = Paint()
      ..color = p.isDark ? const Color(0xFF2A2D32) : const Color(0xFFE0E3E7);
    for (var y = 6.0; y < size.height; y += 18) {
      for (var x = 6.0; x < size.width; x += 18) {
        canvas.drawCircle(Offset(x, y), 1, dot);
      }
    }
    final ways = [
      for (final s in lines)
        () {
          final path = Path()..moveTo(at(s.first).dx, at(s.first).dy);
          for (final x in s.skip(1)) {
            path.lineTo(at(x).dx, at(x).dy);
          }
          return path;
        }()
    ];
    Paint line(double wide) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = wide
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final path in ways) {
      canvas.drawPath(
          path.shift(const Offset(0, 5)),
          line(9)
            ..color = BikeColors.primary.withValues(alpha: .28)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7));
    }
    for (final path in ways) {
      canvas.drawPath(
          path,
          line(7)
            ..shader = const LinearGradient(
                    begin: Alignment.bottomLeft,
                    end: Alignment.topRight,
                    colors: [Color(0xFFFF9A5F), Color(0xFFF23C00)])
                .createShader(Offset.zero & size));
    }
    void end(GeoPoint x, Color c) => canvas
      ..drawCircle(at(x), 8.5, Paint()..color = p.isDark ? p.bg : Colors.white)
      ..drawCircle(at(x), 5.5, Paint()..color = c);
    end(lines.first.first, p.text);
    end(lines.last.last, BikeColors.primary);
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.lines != lines || old.p.isDark != p.isDark;
}
