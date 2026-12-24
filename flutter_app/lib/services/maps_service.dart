import 'package:geolocator/geolocator.dart';
import '../api_client.dart';
import '../l10n/tongue.dart';
import 'consents.dart';
import 'gps_warmup.dart';
import 'updater_service.dart';

/// Somewhere to go: found on Google, saved, or learned from past trips.
class Place {
  final String label;
  final String address;
  final double lat;
  final double lng;

  /// home, work, saved, learned or found.
  final String kind;
  final int? distanceM;

  /// What past trips there took.
  final int trips;
  final bool usualNow;
  final int? usualSec;
  final int? quickestSec;
  final int? slowestSec;
  final int? usualMinute;

  /// Asked for only during a trip; null when Google does not say.
  final bool? openNow;
  final double? rating;
  final String? phone;

  const Place({
    required this.label,
    this.address = '',
    required this.lat,
    required this.lng,
    this.kind = 'found',
    this.distanceM,
    this.trips = 0,
    this.usualNow = false,
    this.usualSec,
    this.quickestSec,
    this.slowestSec,
    this.usualMinute,
    this.openNow,
    this.rating,
    this.phone,
  });

  static Place? of(Object? j, {String kind = 'found'}) {
    if (j is! Map || j['lat'] is! num || j['lng'] is! num) return null;
    int? n(String k) => (j[k] as num?)?.toInt();
    return Place(
      label: '${j['label'] ?? j['address'] ?? ''}',
      address: '${j['address'] ?? ''}',
      lat: (j['lat'] as num).toDouble(),
      lng: (j['lng'] as num).toDouble(),
      kind: '${j['kind'] ?? kind}',
      distanceM: n('distance_m'),
      trips: n('trips') ?? 0,
      usualNow: j['usual_now'] == true,
      usualSec: n('usual_sec'),
      quickestSec: n('quickest_sec'),
      slowestSec: n('slowest_sec'),
      usualMinute: n('usual_minute'),
      openNow: j['open_now'] as bool?,
      rating: (j['rating'] as num?)?.toDouble(),
      phone: j['phone'] as String?,
    );
  }
}

/// A name that begins like what is being typed. Where it is, is asked for only
/// when it is picked.
class Suggestion {
  final String id, label, address;

  /// What it is, such as station or garage; `place` when it has no picture.
  final String sort;
  final int? distanceM;
  const Suggestion(
      {required this.id,
      required this.label,
      this.address = '',
      this.sort = 'place',
      this.distanceM});

  static Suggestion? of(Object? j) =>
      j is! Map || j['place_id'] == null || '${j['label'] ?? ''}'.isEmpty
          ? null
          : Suggestion(
              id: '${j['place_id']}',
              label: '${j['label']}',
              address: '${j['address'] ?? ''}',
              sort: '${j['sort'] ?? 'place'}',
              distanceM: (j['distance_m'] as num?)?.toInt());
}

typedef PlaceResult = ({List<Place> places, String? error});

class RouteOption {
  final int distanceM;
  final int durationSec;

  /// The same way without today's traffic.
  final int? freeSec;
  final String line;
  final String description;

  /// Lets Google's guidance follow exactly this way. Not stored anywhere.
  final String token;
  final bool fastest;
  final bool shortest;
  const RouteOption(
      {required this.distanceM,
      required this.durationSec,
      this.freeSec,
      required this.line,
      this.description = '',
      this.token = '',
      this.fastest = false,
      this.shortest = false});

  factory RouteOption.of(Map j) => RouteOption(
        distanceM: (j['distance_m'] as num).toInt(),
        durationSec: (j['duration_sec'] as num).toInt(),
        freeSec: (j['static_duration_sec'] as num?)?.toInt(),
        line: '${j['encoded_polyline'] ?? ''}',
        description: '${j['description'] ?? ''}',
        token: '${j['route_token'] ?? ''}',
        fastest: (j['badges'] as List?)?.contains('fastest') ?? false,
        shortest: (j['badges'] as List?)?.contains('shortest') ?? false,
      );
}

/// Places and two-wheeler routes. Google is asked by the server, with the
/// person's own key; nothing Google answers is stored.
class MapsService {
  static List<Place> _list(ApiResult r, String kind) => [
        for (final j in (r.data['places'] as List?) ?? const [])
          if (Place.of(j, kind: kind) case final p?) p
      ];

  static String _here(Position? at) =>
      at == null ? '' : '&lat=${at.latitude}&lng=${at.longitude}';

  static Future<PlaceResult> search(BikeApi api, String q, Position? at) async {
    final r = await api.get(
        '/api/places/search?q=${Uri.encodeQueryComponent(q.trim())}${_here(at)}');
    return (places: _list(r, 'found'), error: r.ok ? null : _why(r));
  }

  /// Names that begin like [q], the closest first. [session] is one for the
  /// typing and the pick that ends it, which Google counts together.
  static Future<({List<Suggestion> found, String? error})> suggest(
      BikeApi api, String q, Position? at, String session) async {
    final r = await api.get(
        '/api/places/suggest?q=${Uri.encodeQueryComponent(q.trim())}&session=$session&lang=${Tongue.code.value}${_here(at)}');
    return (
      found: [
        for (final j in (r.data['places'] as List?) ?? const [])
          if (Suggestion.of(j) case final s?) s
      ],
      error: r.ok ? null : _why(r)
    );
  }

  static Future<({Place? place, String? error})> pick(
      BikeApi api, Suggestion s, String session) async {
    final r = await api.get(
        '/api/places/pick?id=${Uri.encodeQueryComponent(s.id)}&session=$session&lang=${Tongue.code.value}');
    final j = r.data['place'];
    return (
      place: j is Map
          ? Place.of({
              ...j,
              'label': s.label,
              if (s.address.isNotEmpty) 'address': s.address
            })
          : null,
      error: r.ok ? null : _why(r)
    );
  }

  static Future<PlaceResult> nearby(
      BikeApi api, String type, Position at) async {
    final r = await api.get('/api/places/search?near=$type${_here(at)}');
    return (places: _list(r, 'found'), error: r.ok ? null : _why(r));
  }

  /// The same with opening hours, rating and phone number, for a trip.
  static Future<PlaceResult> onTheWay(
      BikeApi api, String type, double lat, double lng) async {
    final r =
        await api.get('/api/places/search?near=$type&more=1&lat=$lat&lng=$lng');
    return (places: _list(r, 'found'), error: r.ok ? null : _why(r));
  }

  static String _why(ApiResult r) => r.isOffline
      ? 'No internet connection.'
      : r.data['needs_places_key'] == true
          ? 'Searching needs your Google key. Add it in Profile, API keys.'
          : r.data['needs_routes_key'] == true
              ? 'Routes need your Google key. Add it in Profile, API keys.'
              : r.error;

  static Future<List<Place>> saved(BikeApi api) async =>
      _list(await api.get('/api/places', cacheKey: 'places'), 'saved');

  /// Where the rider usually goes, the best guess for this moment first.
  static Future<List<Place>> usual(BikeApi api, Position? at) async => _list(
      await api.get(
          '/api/habits?at=${Uri.encodeQueryComponent(DateTime.now().toUtc().toIso8601String())}${_here(at)}',
          cacheKey: 'habits'),
      'learned');

  static Future<({List<RouteOption> routes, String? error})> routes(
      BikeApi api, Position from, Place to) async {
    final r = await api.send('POST', '/api/routes/compute', body: {
      'origin': {'lat': from.latitude, 'lng': from.longitude},
      'destination': {'lat': to.lat, 'lng': to.lng},
    });
    return (
      routes: [
        for (final j in (r.data['routes'] as List?) ?? const [])
          RouteOption.of(j as Map)
      ],
      error: r.ok ? null : _why(r)
    );
  }

  /// Where the phone is, or null when location is off or not allowed.
  static Future<Position?> whereAmI({bool ask = false}) async {
    if (GpsWarmup.fresh case final p?) return p;
    if (!(ask ? await Consents.need('location') : Consents.has('location'))) {
      return null;
    }
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      var ok = await Geolocator.checkPermission();
      if (ok == LocationPermission.denied && ask) {
        ok = await Geolocator.requestPermission();
      }
      if (ok != LocationPermission.whileInUse &&
          ok != LocationPermission.always) {
        return null;
      }
      final last = await Geolocator.getLastKnownPosition();
      if (last != null &&
          DateTime.now().difference(last.timestamp).inMinutes < 3) {
        return last;
      }
      return await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.high,
              timeLimit: Duration(seconds: 12)));
    } catch (_) {
      return null;
    }
  }

  /// The same search in the Google Maps app, which costs nothing.
  static Future<void> searchInGoogleMaps(
          String what, double? lat, double? lng) =>
      UpdaterService.openExternalUrl(lat == null || lng == null
          ? Uri.https('www.google.com', '/maps/search/',
              {'api': '1', 'query': what}).toString()
          : 'https://www.google.com/maps/search/${Uri.encodeComponent(what)}/@$lat,$lng,14z');

  /// The way on foot, in the Google Maps app.
  static Future<void> walkTo(double lat, double lng) =>
      UpdaterService.openExternalUrl(Uri.https('www.google.com', '/maps/dir/', {
        'api': '1',
        'destination': '$lat,$lng',
        'travelmode': 'walking',
      }).toString());

  /// Turn-by-turn directions in the Google Maps app.
  static Future<void> openGoogleMaps(Place to) =>
      UpdaterService.openExternalUrl(Uri.https('www.google.com', '/maps/dir/', {
        'api': '1',
        'destination': '${to.lat},${to.lng}',
        'travelmode': 'two-wheeler',
        'dir_action': 'navigate',
      }).toString());
}
