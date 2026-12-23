import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:google_navigation_flutter/google_navigation_flutter.dart' as g;
import '../services/maps_service.dart';

/// What a rider may need on the way.
enum NearBy {
  petrol('Petrol', 'gas_station', 'petrol pump',
      Icons.local_gas_station_rounded, Color(0xFF1E6FD9)),
  food('Food', 'restaurant', 'restaurant', Icons.restaurant_rounded,
      Color(0xFFC96206)),
  hospital('Hospital', 'hospital', 'hospital', Icons.local_hospital_rounded,
      Color(0xFFD70015)),
  garage('Garage', 'car_repair', 'bike repair puncture', Icons.build_rounded,
      Color(0xFF5A6068)),
  police('Police', 'police', 'police station', Icons.local_police_rounded,
      Color(0xFF3A3FA8));

  final String label;

  /// Google's name for the kind, and the words to look for in Google Maps.
  final String type, words;
  final IconData icon;
  final Color color;
  const NearBy(this.label, this.type, this.words, this.icon, this.color);

  /// Shown also when the plan has no place search, then in Google Maps.
  bool get urgent => this == hospital || this == police;
}

/// The places found, as they are shown on a map.
class Pins {
  final NearBy kind;
  final List<Place> places;
  final int picked;
  final ValueChanged<int> onPick;
  const Pins(this.kind, this.places, this.picked, this.onPick);

  bool sameAs(Pins? o) =>
      o != null && identical(o.places, places) && o.picked == picked;
}

/// Where [to] is, [away] from someone at [lat], [lng] who rides towards [bearing].
String whereabouts(
    double lat, double lng, double bearing, Place to, String away) {
  double r(double d) => d * math.pi / 180;
  final dl = r(to.lng - lng);
  final y = math.sin(dl) * math.cos(r(to.lat));
  final x = math.cos(r(lat)) * math.sin(r(to.lat)) -
      math.sin(r(lat)) * math.cos(r(to.lat)) * math.cos(dl);
  final off = (math.atan2(y, x) * 180 / math.pi - bearing) % 360;
  return off < 50 || off > 310
      ? '$away ahead'
      : off < 130
          ? '$away to the right'
          : off < 230
              ? '$away behind you'
              : '$away to the left';
}

/// The drop on the map: what it is, larger for the one that is picked.
class PinPainter extends CustomPainter {
  final NearBy kind;
  const PinPainter(this.kind);

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2;
    final c = Offset(r, r);
    Path drop(double r) => Path()
      ..addOval(Rect.fromCircle(center: c, radius: r))
      ..moveTo(c.dx + r * .62, c.dy + r * .72)
      ..lineTo(c.dx, c.dy + r * 1.62)
      ..lineTo(c.dx - r * .62, c.dy + r * .72)
      ..close();
    canvas
      ..drawPath(drop(r), Paint()..color = Colors.white)
      ..drawPath(drop(r - 2), Paint()..color = kind.color);
    final t = TextPainter(
        text: TextSpan(
            text: String.fromCharCode(kind.icon.codePoint),
            style: TextStyle(
                fontFamily: kind.icon.fontFamily,
                fontSize: r * 1.1,
                color: Colors.white)),
        textDirection: TextDirection.ltr)
      ..layout();
    t.paint(canvas, c - Offset(t.width / 2, t.height / 2));
    t.dispose();
  }

  @override
  bool shouldRepaint(PinPainter old) => old.kind != kind;

  static Size size(bool picked) =>
      picked ? const Size(50, 66) : const Size(36, 48);
}

/// Keeps the drops of [Pins] on one of Google's maps.
class GooglePins {
  static final _images = <(NearBy, bool), g.ImageDescriptor>{};
  final g.GoogleMapViewController map;
  GooglePins(this.map);

  Pins? _shown;
  List<g.Marker> _markers = const [];
  Future<void> _busy = Future.value();

  static Future<g.ImageDescriptor> _image(NearBy kind, bool picked) async {
    final known = _images[(kind, picked)];
    if (known != null) return known;
    final d = ui.PlatformDispatcher.instance.views.first.devicePixelRatio;
    final size = PinPainter.size(picked);
    final rec = ui.PictureRecorder();
    PinPainter(kind).paint(Canvas(rec)..scale(d), size);
    final img = await rec
        .endRecording()
        .toImage((size.width * d).round(), (size.height * d).round());
    return _images[(kind, picked)] = await g.registerBitmapImage(
        bitmap: (await img.toByteData(format: ui.ImageByteFormat.png))!,
        imagePixelRatio: d);
  }

  /// One change after the other, so that none is drawn twice.
  Future<void> show(Pins? pins) => _busy = _busy.then((_) async {
        try {
          final before = _shown;
          _shown = pins;
          if (pins != null && pins.sameAs(before)) return;
          if (pins == null || !identical(pins.places, before?.places)) {
            final old = _markers;
            _markers = const [];
            if (old.isNotEmpty) await map.removeMarkers(old);
          }
          if (pins == null) return;
          final small = await _image(pins.kind, false),
              large = await _image(pins.kind, true);
          final options = [
            for (final (i, at) in pins.places.indexed)
              g.MarkerOptions(
                  position: g.LatLng(latitude: at.lat, longitude: at.lng),
                  icon: i == pins.picked ? large : small,
                  consumeTapEvents: true,
                  zIndex: i == pins.picked ? 9 : 3),
          ];
          _markers = (_markers.length == options.length
                  ? await map.updateMarkers([
                      for (final (i, m) in _markers.indexed)
                        m.copyWith(options: options[i])
                    ])
                  : await map.addMarkers(options))
              .nonNulls
              .toList();
        } catch (_) {
          // The map was closed meanwhile.
        }
      });

  void tapped(String id) {
    final i = _markers.indexWhere((m) => m.markerId == id);
    if (i >= 0) _shown?.onPick(i);
  }

  /// The rider and the picked place, or the closest few, in one view.
  static g.CameraUpdate view(Pins pins, double? lat, double? lng) {
    final see = [
      if (lat != null && lng != null) (lat, lng),
      if (pins.picked == 0)
        for (final p in pins.places.take(3)) (p.lat, p.lng)
      else
        (pins.places[pins.picked].lat, pins.places[pins.picked].lng),
    ];
    final lats = see.map((p) => p.$1), lngs = see.map((p) => p.$2);
    final south = lats.reduce(math.min), west = lngs.reduce(math.min);
    return g.CameraUpdate.newLatLngBounds(
        g.LatLngBounds(
            southwest: g.LatLng(latitude: south, longitude: west),
            northeast: g.LatLng(
                latitude: math.max(lats.reduce(math.max), south + .002),
                longitude: math.max(lngs.reduce(math.max), west + .002))),
        padding: 60);
  }
}
