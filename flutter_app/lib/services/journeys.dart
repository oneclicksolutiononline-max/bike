import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import '../core/calc.dart';
import '../l10n/tongue.dart';
import '../state/bike_store.dart';
import 'gps_tracker.dart';

typedef Spot = ({double lat, double lng});

/// How likely a journey was made with the own bike, by where it began.
enum OwnBike { likely, maybe, no }

/// Close to where the bike stood it was probably the bike; far from it surely
/// not. In between nobody can tell, and an auto can stop right beside the
/// bike, so it is always asked and never decided.
OwnBike ownBike(Spot? began, Parked? parked) {
  if (began == null || parked == null) return OwnBike.maybe;
  final m =
      BikeCalc.haversineMeters(began.lat, began.lng, parked.lat, parked.lng);
  return m <= 40
      ? OwnBike.likely
      : m <= 150
          ? OwnBike.maybe
          : OwnBike.no;
}

/// What the phone followed, made ready for the server.
Map<String, dynamic>? journeyFrom(Map raw) {
  final points = [
    for (final p in (raw['points'] as List?) ?? const [])
      if (p is List && p.length >= 4)
        (
          t: (p[0] as num).toInt(),
          lat: (p[1] as num).toDouble(),
          lng: (p[2] as num).toDouble()
        )
  ];
  if (points.length < 2) return null;
  // The phone notices a vehicle only after a while. Where one stood or walked
  // just before is the better beginning.
  final first = points.first;
  final before =
      ((raw['places'] as List?) ?? const []).whereType<Map>().where((p) {
    final t = (p['t'] as num).toInt(), gap = first.t - t;
    return gap > 0 &&
        gap < 30 * 60000 &&
        ((p['acc'] as num?) ?? 99) <= 50 &&
        BikeCalc.haversineMeters((p['lat'] as num).toDouble(),
                (p['lng'] as num).toDouble(), first.lat, first.lng) <
            1500;
  }).lastOrNull;
  final way = [
    if (before != null)
      (
        t: first.t,
        lat: (before['lat'] as num).toDouble(),
        lng: (before['lng'] as num).toDouble()
      ),
    ...points
  ];
  var m = 0.0;
  var from = way.first;
  final line = [(lat: from.lat, lng: from.lng)];
  for (final p in way.skip(1)) {
    final step = BikeCalc.haversineMeters(from.lat, from.lng, p.lat, p.lng);
    if (step < 15) continue;
    final sec = (p.t - from.t) / 1000;
    // A jump of the position is no movement. The very first step has no time.
    if (sec <= 0 ? step < 1500 : step / sec < 60) {
      m += step;
      line.add((lat: p.lat, lng: p.lng));
    }
    from = p;
  }
  if (m < 300) return null;
  String iso(int ms) =>
      DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toIso8601String();
  return {
    'client_id': 'j${raw['id']}',
    'start_at': iso(first.t),
    'end_at': iso(points.last.t),
    'start_lat': line.first.lat,
    'start_lng': line.first.lng,
    'end_lat': line.last.lat,
    'end_lng': line.last.lng,
    'distance_km': (m / 10).round() / 100,
    'moving_sec': (points.last.t - first.t) ~/ 1000,
    'track_polyline': BikeCalc.encodePolyline(line),
  };
}

/// The travel history on this phone: whether it follows, and what it has
/// followed since My Bike was open last.
class Journeys extends ChangeNotifier {
  static const _phone = MethodChannel('com.mybike.my_bike/journeys');

  /// Rises when the question was tapped in the notification.
  static final opened = ValueNotifier(0);

  bool on = false, pausedToday = false;

  /// The phone did not let it begin by itself.
  bool refused = false;

  /// Followed without internet: asked about here until the server knows them.
  final List<Map<String, dynamic>> waiting = [];

  /// Answered a moment ago, while the server's list still has them.
  final Set<String> _said = {};
  bool _busy = false;

  static void listen() => _phone.setMethodCallHandler((c) async {
        if (c.method == 'opened') opened.value++;
      });

  Future<void> load() async {
    try {
      final s = await _phone.invokeMapMethod<String, dynamic>('state');
      final now = DateTime.now().millisecondsSinceEpoch;
      on = s?['on'] == true && s?['may'] == true;
      pausedToday = ((s?['paused_until'] as num?) ?? 0) > now;
      refused = ((s?['refused_at'] as num?) ?? 0) > now - 7 * 864e5;
      notifyListeners();
    } catch (_) {}
  }

  /// Asks for what it needs, one after the other. An empty text when it runs.
  Future<String> turnOn() async {
    if (!await Permission.locationWhenInUse.request().isGranted) {
      return 'Location is not allowed for My Bike.';
    }
    if (!await Permission.activityRecognition.request().isGranted) {
      return 'My Bike may not notice when you move.';
    }
    if (!await Permission.locationAlways.request().isGranted) {
      return 'Choose "Allow all the time" for location, otherwise nothing is followed while My Bike is closed.';
    }
    await Permission.notification.request();
    try {
      final ok = await _phone.invokeMethod<bool>('on', {
        for (final w in const [
          'Travel history',
          'Following this journey',
          'My Bike asks afterwards how you went.',
          'I am there',
          'Not today',
          'How did you go?',
          'trips. Say for each one what it was.',
        ])
          w: tr(w)
      });
      await load();
      return ok == true ? '' : 'This phone cannot notice journeys by itself.';
    } catch (_) {
      return 'This phone cannot notice journeys by itself.';
    }
  }

  Future<void> turnOff() async {
    try {
      await _phone.invokeMethod('off');
    } catch (_) {}
    await load();
  }

  Future<void> pause(bool today) async {
    try {
      await _phone.invokeMethod('pause', today);
    } catch (_) {}
    await load();
  }

  /// For signing out: the next person gets nothing of it.
  static Future<void> forget() async {
    try {
      await _phone.invokeMethod('forget');
    } catch (_) {}
  }

  /// Hands what was followed to the server, or keeps it until there is one.
  Future<void> bring(BikeStore store) async {
    if (_busy) return;
    _busy = true;
    var any = false;
    try {
      final all = await _phone.invokeListMethod<String>('finished') ?? const [];
      for (final text in all) {
        final raw = jsonDecode(text) as Map, j = journeyFrom(raw);
        if (j != null) {
          final names = await Future.wait([
            GpsTracker.placeName(j['start_lat'], j['start_lng']),
            GpsTracker.placeName(j['end_lat'], j['end_lng']),
          ]);
          final body = {
            ...j,
            'start_place': names[0],
            'end_place': names[1],
            'bike_id': store.bikeId,
          };
          final r = await store.sync.submit(
              id: '${j['client_id']}',
              type: 'journey',
              path: '/api/journeys',
              body: body);
          // Neither sent nor kept: it stays on the phone for the next time.
          if (!r.ok) break;
          if (r.kept) {
            waiting.add({
              ...body,
              'distance_m': ((j['distance_km'] as num) * 1000).round(),
            });
          }
          any = true;
        }
        await _phone.invokeMethod('taken', raw['id']);
      }
    } catch (_) {
      // Tried again when My Bike is opened next.
    } finally {
      _busy = false;
    }
    if (any) {
      notifyListeners();
      await store.refresh();
    }
  }

  static String keyOf(Map j) => '${j['client_id'] ?? j['id']}';

  /// The journeys nobody has said anything about, the newest first.
  List<Map<String, dynamic>> open(BikeStore store) {
    final sent = [
      for (final j in (store.dash?['ask'] as List?) ?? const [])
        if (j is Map) Map<String, dynamic>.from(j)
    ];
    final known = {for (final j in sent) keyOf(j)};
    return [
      for (final j in waiting)
        if (!known.contains(keyOf(j))) j,
      ...sent
    ].where((j) => !_said.contains(keyOf(j))).toList()
      ..sort((a, b) => '${b['start_at']}'.compareTo('${a['start_at']}'));
  }

  /// Takes it off the list at once. False brings it back.
  void said(Map j, {bool yes = true}) {
    yes ? _said.add(keyOf(j)) : _said.remove(keyOf(j));
    notifyListeners();
  }
}
