import '../api_client.dart';
import '../data/local_db.dart';
import 'updater_service.dart';

class RouteOption {
  final String id;
  final String kind; // direct | via
  final int distanceM;
  final int durationSec;
  final int? staticDurationSec;
  final bool trafficAvailable;
  final String encodedPolyline;
  final String description;
  final List<String> warnings;
  final List<String> badges; // shortest | fastest

  RouteOption({
    required this.id,
    required this.kind,
    required this.distanceM,
    required this.durationSec,
    this.staticDurationSec,
    required this.trafficAvailable,
    required this.encodedPolyline,
    required this.description,
    required this.warnings,
    required this.badges,
  });

  factory RouteOption.fromJson(Map<String, dynamic> j) => RouteOption(
        id: j['id']?.toString() ?? '',
        kind: j['kind']?.toString() ?? 'direct',
        distanceM: (j['distance_m'] as num?)?.toInt() ?? 0,
        durationSec: (j['duration_sec'] as num?)?.toInt() ?? 0,
        staticDurationSec: (j['static_duration_sec'] as num?)?.toInt(),
        trafficAvailable: j['traffic_available'] == true,
        encodedPolyline: j['encoded_polyline']?.toString() ?? '',
        description: j['description']?.toString() ?? '',
        warnings:
            ((j['warnings'] as List?) ?? []).map((e) => e.toString()).toList(),
        badges:
            ((j['badges'] as List?) ?? []).map((e) => e.toString()).toList(),
      );
}

class RoutePlanResult {
  final bool ok;
  final bool needsKey;
  final String? error;
  final List<RouteOption> routes;
  final String betaWarning;
  final String attribution;
  final String? computedAt;

  RoutePlanResult({
    required this.ok,
    this.needsKey = false,
    this.error,
    this.routes = const [],
    this.betaWarning = 'Two-wheeler routing is in beta — obey road signs.',
    this.attribution = 'Google Maps / Routes API',
    this.computedAt,
  });
}

/// Client for authenticated Worker Routes API proxy (TWO_WHEELER) + saved places + external Maps navigation.
/// Never calls paid APIs per GPS fix and never archives Google route responses offline.
class MapsService {
  static Future<RoutePlanResult> computeTwoWheelerRoutes(
    BikeApi api, {
    required double originLat,
    required double originLng,
    required double destLat,
    required double destLng,
    List<({double lat, double lng})> intermediates = const [],
    String lang = 'en',
  }) async {
    final res = await api.send('POST', '/api/routes/compute', body: {
      'origin': {'lat': originLat, 'lng': originLng},
      'destination': {'lat': destLat, 'lng': destLng},
      'intermediates':
          intermediates.map((w) => {'lat': w.lat, 'lng': w.lng}).toList(),
      'lang': lang,
    });
    if (!res.ok) {
      return RoutePlanResult(
        ok: false,
        needsKey: res.data['needs_routes_key'] == true,
        error: res.error,
      );
    }
    final raw = (res.data['routes'] as List?) ?? [];
    return RoutePlanResult(
      ok: true,
      routes: raw
          .map((e) => RouteOption.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      betaWarning: res.data['beta_warning']?.toString() ??
          'Two-wheeler routing is in beta — obey road signs.',
      attribution:
          res.data['attribution']?.toString() ?? 'Google Maps / Routes API',
      computedAt: res.data['computed_at']?.toString(),
    );
  }

  static Future<Map<String, dynamic>> fetchRiderHistory(
    BikeApi api, {
    required double originLat,
    required double originLng,
    required double destLat,
    required double destLng,
  }) async {
    final res = await api.get(
      '/api/routes/history?olat=$originLat&olng=$originLng&dlat=$destLat&dlng=$destLng',
    );
    if (res.ok) return res.data;
    return {'ok': false, 'enough_history': false, 'sample_count': 0};
  }

  static Future<List<Map<String, dynamic>>> searchPlaces(
    BikeApi api, {
    required String query,
  }) async {
    final q = query.trim();
    if (q.length < 2) return [];
    final res =
        await api.get('/api/places/search?q=${Uri.encodeQueryComponent(q)}');
    if (res.ok && res.data['places'] is List) {
      return (res.data['places'] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    }
    return [];
  }

  static Future<Map<String, dynamic>?> geocodeAddress(
    BikeApi api, {
    required String address,
  }) async {
    final a = address.trim();
    if (a.length < 3) return null;
    final res =
        await api.get('/api/geocode?address=${Uri.encodeQueryComponent(a)}');
    if (res.ok && res.data['lat'] != null && res.data['lng'] != null) {
      return res.data;
    }
    return null;
  }

  static Future<List<Map<String, dynamic>>> loadSavedPlaces(BikeApi api) async {
    final res = await api.get('/api/places');
    if (res.ok && res.data['places'] is List) {
      final list = (res.data['places'] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      for (final p in list) {
        await LocalDb.upsertPlace({
          'id': p['id'],
          'owner_id': 'owner',
          'label': p['label'],
          'lat': p['lat'],
          'lng': p['lng'],
          'place_id': p['place_id'],
          'kind': p['kind'] ?? 'saved',
          'use_count': p['use_count'] ?? 1,
          'last_used_at':
              p['last_used_at'] ?? DateTime.now().toUtc().toIso8601String(),
        });
      }
      return list;
    }
    return LocalDb.listPlaces();
  }

  static Future<void> openGoogleMapsTwoWheeler({
    required double destLat,
    required double destLng,
    double? originLat,
    double? originLng,
    List<({double lat, double lng})> via = const [],
  }) async {
    final params = <String, String>{
      'api': '1',
      'destination': '$destLat,$destLng',
      'travelmode': 'two-wheeler',
    };
    if (originLat != null && originLng != null) {
      params['origin'] = '$originLat,$originLng';
    }
    if (via.isNotEmpty) {
      params['waypoints'] = via.map((w) => '${w.lat},${w.lng}').join('|');
    }
    final uri = Uri.https('www.google.com', '/maps/dir/', params);
    await UpdaterService.openExternalUrl(uri.toString());
  }
}
