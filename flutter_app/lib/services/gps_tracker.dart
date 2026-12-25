import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:uuid/uuid.dart';
import '../core/calc.dart';
import '../data/local_db.dart';
import 'gps_warmup.dart';
import '../l10n/tongue.dart';
import 'sync_engine.dart';

/// Where the trip goes, with Google's token for the chosen way if there is one.
typedef Destination = ({String label, double lat, double lng, String token});

enum RideTrackState {
  idle,
  acquiring,
  recording,
  paused,
  interrupted,
  finishing,
  closed
}

/// Stateful GPS ride recorder integrated with Android's RideLocationService foreground service.
/// - Never starts on login, boot, update, movement, or route planning.
/// - Persists every accepted fix to private local SQLite immediately.
/// - Breaks segments on pause/resume, interruptions, and midnight boundary.
class GpsTracker extends ChangeNotifier {
  static const _method = MethodChannel('com.mybike.my_bike/gps');
  static const _events = EventChannel('com.mybike.my_bike/gps_events');
  static const _uuid = Uuid();

  final GpsFixFilter _filter = GpsFixFilter();
  StreamSubscription? _sub;
  Timer? _clockTimer;

  RideTrackState state = RideTrackState.idle;
  String? localRideId;
  String? serverRideId;
  String? bikeId;
  String ridePurpose = 'personal';
  String distanceMode = 'gps_only';
  String? startDateYmd;
  DateTime? startWallAt;
  DateTime? _pauseStartedAt;
  int pausedAccumMs = 0;
  int segmentIndex = 0;
  int _seq = 0;

  /// Fixes are taken in one at a time, in order. [_seenMs] is the newest one.
  Future<void> _queue = Future.value();
  int _seenMs = 0;

  /// Set when the rider pressed End on the notification.
  final endRequested = ValueNotifier(false);

  double? lastLat;
  double? lastLng;
  double? lastAccuracyM;
  double? lastSpeedMps;
  double lastBearing = 0;
  DateTime? lastFixAt;
  // good | weak | acquiring | approximate | denied
  String gpsQuality = 'acquiring';

  /// Last fix exact enough to be recorded. A single poor one is not a weak signal.
  DateTime? _lastUsableAt;
  static const _weakAfter = Duration(seconds: 10);
  bool locationDenied = false;
  bool serviceOff = false;

  final List<List<({double lat, double lng})>> segments = [];

  /// Where the phone had no position while riding, from one end to the other.
  final List<List<({double lat, double lng})>> holes = [];
  int _seenMono = 0;
  final List<TripPoint> _points = [];
  TripStats get stats => TripStats.of(_points);

  /// The way chosen before the start, as an encoded line. Kept on the phone.
  String plannedLine = '';
  Destination? destination;

  /// A stop on the way there. Only while the app runs.
  Destination? stop;

  void stopFirst(Destination? at) {
    stop = at;
    notifyListeners();
  }

  /// Changes where the trip goes, or ends the directions with null.
  Future<void> headFor(Destination? to) async {
    destination = to;
    stop = null;
    notifyListeners();
    if (localRideId != null) {
      await LocalDb.updateLocalRide(localRideId!,
          {'destination_lat': to?.lat, 'destination_lng': to?.lng});
    }
  }

  List<Map<String, dynamic>> stops = [];

  double get distanceM => _filter.totalDistanceM;
  int get gapCount => _filter.gapCount;
  int get movingSec => (_filter.movingMs / 1000).round();
  int get idleSec => (_filter.idleMs / 1000).round();
  int get pausedSec => (pausedAccumMs / 1000).round();
  int get elapsedSec {
    if (startWallAt == null) return 0;
    return DateTime.now().difference(startWallAt!).inSeconds.clamp(0, 1 << 30);
  }

  /// The words of the trip's own notification, which Android draws.
  void _sendWords() => _method.invokeMethod('words', {
        for (final w in const [
          'Recording ride',
          'Ride paused',
          'Pause',
          'Resume',
          'End'
        ])
          w: tr(w)
      }).catchError((_) {});

  Future<void> initAndRecover() async {
    Tongue.code
      ..removeListener(_sendWords)
      ..addListener(_sendWords);
    _sub ??= _events
        .receiveBroadcastStream()
        .listen(_onNativeEvent, onError: (_) {});
    final active = await LocalDb.getActiveLocalRide();
    if (active != null && active['track_state'] != 'closed') {
      localRideId = active['local_id']?.toString();
      serverRideId = active['server_id']?.toString();
      bikeId = active['bike_id']?.toString();
      ridePurpose = active['ride_purpose']?.toString() ?? 'personal';
      distanceMode = active['distance_mode']?.toString() ?? 'gps_only';
      startDateYmd = active['business_date']?.toString();
      plannedLine = active['planned_polyline']?.toString() ?? '';
      final toLat = (active['destination_lat'] as num?)?.toDouble();
      final toLng = (active['destination_lng'] as num?)?.toDouble();
      destination = toLat == null || toLng == null
          ? null
          : (label: 'Your destination', lat: toLat, lng: toLng, token: '');
      startWallAt = DateTime.tryParse(active['start_at']?.toString() ?? '');
      segmentIndex = (active['current_segment'] as int?) ?? 0;
      pausedAccumMs = (active['paused_ms'] as int?) ?? 0;
      _filter.restoreTotals(
        distanceM: (active['gps_distance_m'] as num?)?.toDouble() ?? 0,
        gaps: (active['gap_count'] as int?) ?? 0,
        movingMillis: (active['moving_ms'] as int?) ?? 0,
        idleMillis: (active['idle_ms'] as int?) ?? 0,
      );
      await _reloadPoints();
      state = RideTrackState.recording;
      final native = await _nativeStatus();
      final nativeRunning =
          native?['running'] == true && native?['ride_id'] == localRideId;
      // The service kept writing while the app was closed.
      await catchUp();
      if (active['track_state'] == 'paused' || native?['paused'] == true) {
        state = RideTrackState.paused;
        _pauseStartedAt =
            DateTime.tryParse(active['updated_at']?.toString() ?? '');
      } else {
        if (!nativeRunning && distanceMode != 'odo_only') {
          // Android stopped the service. The app is open again, so carry on.
          await _startNative();
        }
        _startClock();
      }
      notifyListeners();
    }
  }

  Future<Map<String, dynamic>?> _nativeStatus() async {
    try {
      return await _method.invokeMapMethod<String, dynamic>('status');
    } catch (_) {
      return null;
    }
  }

  Future<bool> _startNative() async {
    try {
      await _method.invokeMethod('start', {
        'ride_id': localRideId,
        'distance_m': distanceM.round(),
        'elapsed_sec': elapsedSec,
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Takes in fixes the service saved while the app was not listening.
  Future<void> catchUp() async {
    final ride = localRideId;
    if (ride == null || state != RideTrackState.recording) return;
    List<Object?>? missed;
    try {
      missed = await _method.invokeListMethod<Object?>('fixesSince', {
        'ride_id': ride,
        // A little earlier: what was seen already is left out in _takeFix.
        'after_ms': _seenMs - 10 * 60000
      });
    } catch (_) {
      return;
    }
    if (missed == null || missed.isEmpty) return;
    for (final f in missed) {
      _enqueueFix(f as Map, quiet: true);
    }
    await _queue;
    await _persistSummary();
    notifyListeners();
  }

  void _enqueueFix(Map raw, {bool quiet = false}) {
    _queue = _queue.then((_) => _takeFix(raw, quiet: quiet)).catchError((_) {});
  }

  /// Name of a place such as "Baner", or null when it cannot be found.
  static Future<String?> placeName(double lat, double lng) async {
    try {
      return await _method.invokeMethod<String>('placeName',
          {'lat': lat, 'lng': lng}).timeout(const Duration(seconds: 6));
    } catch (_) {
      return null;
    }
  }

  static Future<bool> batteryUnrestricted() async {
    try {
      return await _method.invokeMethod<bool>('batteryUnrestricted') ?? true;
    } catch (_) {
      return true;
    }
  }

  /// Whether the phone's battery saver holds the satellites back while the
  /// screen is off.
  static Future<bool> saverHoldsBack() async {
    try {
      return await _method.invokeMethod<bool>('saverHoldsBack') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openSaver() async {
    try {
      await _method.invokeMethod('openSaver');
    } catch (_) {}
  }

  static Future<void> askBatteryUnrestricted() async {
    try {
      await _method.invokeMethod('askBatteryUnrestricted');
    } catch (_) {}
  }

  Future<void> checkEndRequest() async {
    try {
      if (await _method.invokeMethod<bool>('takeEndRequest') == true &&
          localRideId != null) {
        endRequested.value = true;
      }
    } catch (_) {}
  }

  ({double lat, double lng})? get firstPoint =>
      segments.where((s) => s.isNotEmpty).firstOrNull?.first;
  ({double lat, double lng})? get lastPoint =>
      segments.where((s) => s.isNotEmpty).lastOrNull?.last;

  /// The recorded route for the server: one encoded line per segment.
  String get encodedTrack => [
        for (final seg in segments)
          if (seg.length > 1)
            BikeCalc.encodePolyline(BikeCalc.simplifyPath(seg))
      ].join(' ');

  Future<void> setServerId(String id) async {
    serverRideId = id;
    final local = localRideId;
    if (local != null) {
      await LocalDb.updateLocalRide(
          local, {'server_id': id, 'sync_status': 'open'});
    }
  }

  /// The server id, including one assigned by a background sync.
  Future<String?> resolveServerId() async {
    if (serverRideId == null && localRideId != null) {
      final row = await LocalDb.ride(localRideId!);
      serverRideId = row?['server_id']?.toString();
    }
    return serverRideId;
  }

  /// Request foreground-only location permission in context (NO always-on/background request).
  Future<({bool granted, bool permanentlyDenied, bool serviceEnabled})>
      requestForegroundLocation() async {
    final enabled = await Geolocator.isLocationServiceEnabled();
    if (!enabled) {
      serviceOff = true;
      notifyListeners();
      return (granted: false, permanentlyDenied: false, serviceEnabled: false);
    }
    serviceOff = false;
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.deniedForever) {
      locationDenied = true;
      gpsQuality = 'denied';
      notifyListeners();
      return (granted: false, permanentlyDenied: true, serviceEnabled: true);
    }
    final ok = perm == LocationPermission.whileInUse ||
        perm == LocationPermission.always;
    locationDenied = !ok;
    if (!ok) gpsQuality = 'denied';
    _approximateOnly = ok && await _isApproximate();
    if (_approximateOnly) {
      // Android then offers to change it to precise.
      await Geolocator.requestPermission();
      _approximateOnly = await _isApproximate();
    }
    notifyListeners();
    return (granted: ok, permanentlyDenied: false, serviceEnabled: true);
  }

  bool _approximateOnly = false;
  static Future<bool> _isApproximate() async {
    try {
      return await Geolocator.getLocationAccuracy() ==
          LocationAccuracyStatus.reduced;
    } catch (_) {
      return false;
    }
  }

  void _noteAccuracy(double accuracyM, DateTime at) {
    if (_approximateOnly) {
      gpsQuality = 'approximate';
    } else if (accuracyM > 0 && accuracyM <= _filter.maxAccuracyM) {
      _lastUsableAt = at;
      gpsQuality = 'good';
    } else {
      _checkSignal(at);
    }
  }

  void _checkSignal(DateTime now) {
    final last = _lastUsableAt;
    if (gpsQuality == 'good' &&
        last != null &&
        now.difference(last) > _weakAfter) {
      gpsQuality = 'weak';
      lastSpeedMps = null;
    }
  }

  Future<String> startRide({
    required String targetBikeId,
    required String purpose,
    required String mode,
    int? startOdoM,
    String? startPlace,
    String? note,
    double? destLat,
    double? destLng,
    int? plannedDistanceM,
    int? plannedDurationSec,
    String? plannedPolyline,
    String? destinationLabel,
    String wayToken = '',
    String? existingServerId,
    String? localId,
    bool startGpsService = true,
    Map<String, Object?>? announcement,
  }) async {
    // Prevent duplicate recording on the same phone
    if (state == RideTrackState.recording ||
        state == RideTrackState.acquiring ||
        state == RideTrackState.paused) {
      return localRideId!;
    }

    final id = localId ?? 'lride_${_uuid.v4()}';
    final now = DateTime.now();
    final istDate = _toIstYmd(now);
    localRideId = id;
    serverRideId = existingServerId;
    bikeId = targetBikeId;
    ridePurpose = purpose;
    distanceMode = mode;
    startDateYmd = istDate;
    startWallAt = now;
    pausedAccumMs = 0;
    _pauseStartedAt = null;
    segmentIndex = 0;
    _seq = 0;
    _seenMs = _seenMono = 0;
    lastLat = null;
    lastLng = null;
    lastAccuracyM = null;
    lastSpeedMps = null;
    lastFixAt = null;
    _lastUsableAt = null;
    holes.clear();
    segments.clear();
    _points.clear();
    segments.add([]);
    plannedLine = plannedPolyline ?? '';
    stop = null;
    destination = destLat == null || destLng == null
        ? null
        : (
            label: destinationLabel ?? 'Your destination',
            lat: destLat,
            lng: destLng,
            token: wayToken
          );
    stops = [];
    _filter.breakSegment();
    _filter.restoreTotals(
        distanceM: 0, gaps: 0, movingMillis: 0, idleMillis: 0);

    final record = {
      'local_id': id,
      'server_id': existingServerId,
      'bike_id': targetBikeId,
      'owner_id': LocalDb.owner,
      'business_date': istDate,
      'ride_purpose': purpose,
      'distance_mode': mode,
      'track_state': mode == 'odo_only' ? 'recording' : 'acquiring',
      'start_odo_m': startOdoM,
      'start_at': now.toUtc().toIso8601String(),
      'start_place': startPlace,
      'destination_lat': destLat,
      'destination_lng': destLng,
      'planned_distance_m': plannedDistanceM,
      'planned_duration_sec': plannedDurationSec,
      'planned_polyline': plannedPolyline,
      'gps_distance_m': 0.0,
      'moving_ms': 0,
      'idle_ms': 0,
      'paused_ms': 0,
      'gap_count': 0,
      'current_segment': 0,
      'stops_json': '[]',
      'note': note,
      'sync_status': existingServerId != null ? 'synced' : 'pending',
      'updated_at': now.toUtc().toIso8601String(),
    };
    await LocalDb.saveRide(id, start: record, mutation: announcement);

    if (mode != 'odo_only' && startGpsService) {
      final perm = await requestForegroundLocation();
      if (perm.granted) {
        state = RideTrackState.acquiring;
        gpsQuality = _approximateOnly ? 'approximate' : 'acquiring';
        // Recording first, so that the very first fix is not dropped.
        state = RideTrackState.recording;
        await LocalDb.updateLocalRide(id, {'track_state': 'recording'});
        // The place found while the app was open is the start of the trip.
        final known = GpsWarmup.fresh;
        if (known != null) {
          _enqueueFix({
            'ride_id': id,
            'time_ms': known.timestamp.millisecondsSinceEpoch,
            'mono_ms': 0,
            'lat': known.latitude,
            'lng': known.longitude,
            'accuracy': known.accuracy,
            'speed': known.speed,
          });
          await _queue;
        }
        await _startNative();
        GpsWarmup.stop();
      } else {
        state = RideTrackState.recording;
        gpsQuality = 'denied';
      }
    } else {
      state = RideTrackState.recording;
    }

    _startClock();
    notifyListeners();
    return id;
  }

  Future<void> pause() async {
    if (localRideId == null ||
        state == RideTrackState.paused ||
        state == RideTrackState.closed) return;
    state = RideTrackState.paused;
    _pauseStartedAt = DateTime.now();
    _filter.breakSegment();
    try {
      await _method.invokeMethod('pause');
    } catch (_) {}
    await _persistSummary();
    notifyListeners();
  }

  Future<void> resume() async {
    if (localRideId == null ||
        (state != RideTrackState.paused && state != RideTrackState.interrupted))
      return;
    if (_pauseStartedAt != null) {
      pausedAccumMs +=
          DateTime.now().difference(_pauseStartedAt!).inMilliseconds;
      _pauseStartedAt = null;
    }
    segmentIndex += 1;
    segments.add([]);
    _filter.breakSegment();
    state = RideTrackState.recording;
    if (gpsQuality == 'good' || gpsQuality == 'weak') gpsQuality = 'acquiring';
    await _persistSummary();
    await _startNative();
    _startClock();
    notifyListeners();
  }

  static String closeId(String localId) => 'close_$localId';

  /// What the server is told about the trip that just ended.
  Map<String, dynamic> _closing(DateTime end) {
    final from = firstPoint, to = lastPoint;
    return {
      'gps_distance_m': distanceM.round(),
      'distance_source': 'gps',
      'elapsed_sec': elapsedSec,
      'moving_sec': movingSec,
      'idle_sec': idleSec,
      'paused_sec': pausedSec,
      'gap_count': gapCount,
      // The straight distance across them is in gps_distance_m.
      'holes_counted': true,
      'ride_purpose': ridePurpose,
      'start_lat': from?.lat,
      'start_lng': from?.lng,
      'end_lat': to?.lat,
      'end_lng': to?.lng,
      'stats': stats.toJson(),
      'track_polyline': encodedTrack,
      'at': end.toUtc().toIso8601String(),
    };
  }

  static Future<Map<String, Object?>> _closeRow(
          String localId, String? serverId, Map<String, dynamic> body) =>
      SyncEngine.row(
          id: closeId(localId),
          type: 'ride_close',
          entityId: localId,
          path: '/api/rides/${serverId ?? '{{RIDE_ID:$localId}}'}/close',
          body: body);

  /// Trips from an app that was stopped between the end and the sending.
  static Future<int> finishInterrupted() async {
    final rides = await LocalDb.unfinishedRides();
    for (final r in rides) {
      final t = GpsTracker()
        ..localRideId = '${r['local_id']}'
        ..ridePurpose = '${r['ride_purpose'] ?? 'personal'}'
        ..startWallAt = DateTime.tryParse('${r['start_at']}')
        ..pausedAccumMs = (r['paused_ms'] as int?) ?? 0;
      t._filter.restoreTotals(
          distanceM: (r['gps_distance_m'] as num?)?.toDouble() ?? 0,
          gaps: (r['gap_count'] as int?) ?? 0,
          movingMillis: (r['moving_ms'] as int?) ?? 0,
          idleMillis: (r['idle_ms'] as int?) ?? 0);
      await t._reloadPoints();
      final end = DateTime.tryParse('${r['end_at']}') ??
          DateTime.fromMillisecondsSinceEpoch(t._seenMs);
      final body = t._closing(end)
        ..['elapsed_sec'] = t.startWallAt == null
            ? null
            : end.difference(t.startWallAt!).inSeconds;
      final id = t.localRideId!;
      await LocalDb.saveRide(id,
          mutation: await _closeRow(id, r['server_id']?.toString(), body));
      t.dispose();
    }
    return rides.length;
  }

  /// Stops recording. The finished trip and the entry that tells the server
  /// are saved together before anything else is tried, so neither a crash nor
  /// a missing connection can lose it. Returns what will be sent.
  Future<Map<String, dynamic>?> stopAndFinalize() async {
    if (state == RideTrackState.finishing || state == RideTrackState.closed) {
      return null;
    }
    _clockTimer?.cancel();
    await catchUp();
    await _queue;
    state = RideTrackState.finishing;
    notifyListeners();
    try {
      await _method.invokeMethod('stop');
    } catch (_) {}
    if (_pauseStartedAt != null) {
      pausedAccumMs +=
          DateTime.now().difference(_pauseStartedAt!).inMilliseconds;
      _pauseStartedAt = null;
    }
    _filter.breakSegment();
    final now = DateTime.now();
    final id = localRideId;
    Map<String, dynamic>? body;
    if (id != null) {
      body = _closing(now);
      await LocalDb.saveRide(id,
          patch: {
            'track_state': 'closed',
            'end_at': now.toUtc().toIso8601String(),
            'gps_distance_m': distanceM,
            'moving_ms': _filter.movingMs,
            'idle_ms': _filter.idleMs,
            'paused_ms': pausedAccumMs,
            'gap_count': _filter.gapCount,
            'updated_at': now.toUtc().toIso8601String(),
          },
          mutation: await _closeRow(id, await resolveServerId(), body));
      try {
        await _method.invokeMethod('clearFixes', {'ride_id': id});
      } catch (_) {}
    }
    state = RideTrackState.closed;
    notifyListeners();
    return body;
  }

  void clearClosed() {
    localRideId = null;
    serverRideId = null;
    bikeId = null;
    state = RideTrackState.idle;
    segments.clear();
    holes.clear();
    _points.clear();
    stops.clear();
    lastLat = null;
    lastLng = null;
    notifyListeners();
  }

  Future<void> _onNativeEvent(dynamic raw) async {
    if (raw is! Map) return;
    final type = raw['type']?.toString();
    if (type == 'state') {
      final s = raw['state']?.toString();
      if (s == 'paused' && state == RideTrackState.recording) {
        await pause();
      } else if (s == 'recording' && state == RideTrackState.paused) {
        await resume();
      } else if (s == 'stopped' &&
          state != RideTrackState.finishing &&
          state != RideTrackState.closed &&
          state != RideTrackState.idle) {
        await stopAndFinalize();
      }
      return;
    }
    if (type == 'end_requested') {
      await checkEndRequest();
      return;
    }
    if (type == 'permission_denied') {
      locationDenied = true;
      gpsQuality = 'denied';
      notifyListeners();
      return;
    }
    if (type == 'fix') _enqueueFix(raw);
  }

  Future<void> _takeFix(Map raw, {bool quiet = false}) async {
    final timeOfFix = (raw['time_ms'] as num?)?.toInt() ?? 0;
    final mono = (raw['mono_ms'] as num?)?.toInt() ?? 0;
    // Live events and the saved log overlap; each fix counts once. The clock
    // of the phone and that of the satellites can differ, so the one that
    // nobody can set decides.
    if (raw['ride_id'] != localRideId ||
        (_seenMs > 0 &&
            GpsFixFilter.msBetween(_seenMs, _seenMono, timeOfFix, mono) <= 0)) {
      return;
    }
    if (state == RideTrackState.recording && localRideId != null) {
      _seenMs = timeOfFix;
      _seenMono = mono;
      final lat = (raw['lat'] as num?)?.toDouble();
      final lng = (raw['lng'] as num?)?.toDouble();
      final acc = (raw['accuracy'] as num?)?.toDouble() ?? 999.0;
      final spd = (raw['speed'] as num?)?.toDouble();
      final brg = (raw['bearing'] as num?)?.toDouble();
      final timeMs = (raw['time_ms'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch;
      final monoMs = (raw['mono_ms'] as num?)?.toInt() ?? timeMs;
      if (lat == null || lng == null) return;

      // Split segment cleanly across Asia/Kolkata midnight boundary (never bridge phantom segment)
      final curYmd = _toIstYmd(
          DateTime.fromMillisecondsSinceEpoch(timeMs, isUtc: true).toLocal());
      if (startDateYmd != null && curYmd != startDateYmd) {
        startDateYmd = curYmd;
        segmentIndex += 1;
        segments.add([]);
        _filter.breakSegment();
      }

      final sample = GpsSample(
        lat: lat,
        lng: lng,
        accuracyM: acc,
        speedMps: spd,
        bearing: brg,
        timeMs: timeMs,
        monoMs: monoMs,
        segmentIndex: segmentIndex,
      );
      final res = _filter.ingest(sample);
      final fixAt = DateTime.fromMillisecondsSinceEpoch(timeMs);
      _noteAccuracy(acc, fixAt);
      // Also at a red light, where the position itself is not recorded again.
      if (gpsQuality == 'good') lastSpeedMps = spd;

      if (res.outcome == GpsFilterOutcome.accepted ||
          res.outcome == GpsFilterOutcome.gapStarted) {
        lastLat = lat;
        lastLng = lng;
        lastAccuracyM = acc;
        if (brg != null && (spd ?? 0) > 1.5) lastBearing = brg;
        lastFixAt = fixAt;
        if (segments.isEmpty) segments.add([]);
        if (res.isNewGap) {
          final before = lastPoint;
          if (before != null) holes.add([before, (lat: lat, lng: lng)]);
          segments.add([]);
          segmentIndex += 1;
        }
        segments.last.add((lat: lat, lng: lng));
        _points.add(TripPoint(lat, lng, spd, acc, timeMs, segmentIndex));
        _seq += 1;
        await LocalDb.insertGpsPoint({
          'local_ride_id': localRideId!,
          'segment_index': segmentIndex,
          'seq': _seq,
          'lat': lat,
          'lng': lng,
          'accuracy_m': acc,
          'speed_mps': spd,
          'bearing': brg,
          'time_ms': timeMs,
          'mono_ms': monoMs,
          // The first point after a hole; after a pause it stays 0.
          'is_gap_after': res.isNewGap ? 1 : 0,
        });
        if (!quiet) await _persistSummary();
      }
      if (!quiet) notifyListeners();
    }
  }

  Future<void> _reloadPoints() async {
    segments.clear();
    holes.clear();
    _points.clear();
    if (localRideId == null) return;
    final rows = await LocalDb.getGpsPoints(localRideId!);
    int? curSeg;
    for (final r in rows) {
      final seg = (r['segment_index'] as int?) ?? 0;
      if (curSeg == null || seg != curSeg) {
        segments.add([]);
        curSeg = seg;
      }
      final lat = (r['lat'] as num).toDouble();
      final lng = (r['lng'] as num).toDouble();
      if (r['is_gap_after'] == 1 && lastPoint != null) {
        holes.add([lastPoint!, (lat: lat, lng: lng)]);
      }
      segments.last.add((lat: lat, lng: lng));
      _points.add(TripPoint(
          lat,
          lng,
          (r['speed_mps'] as num?)?.toDouble(),
          (r['accuracy_m'] as num?)?.toDouble() ?? 99,
          (r['time_ms'] as num?)?.toInt() ?? 0,
          seg));
      lastLat = lat;
      lastLng = lng;
      _seq = (r['seq'] as int?) ?? _seq;
      _seenMs = (r['time_ms'] as int?) ?? _seenMs;
      _seenMono = (r['mono_ms'] as int?) ?? 0;
    }
    if (segments.isEmpty) segments.add([]);
  }

  Future<void> _persistSummary() async {
    if (localRideId == null) return;
    await LocalDb.updateLocalRide(localRideId!, {
      'track_state': state.name,
      'gps_distance_m': distanceM,
      'moving_ms': _filter.movingMs,
      'idle_ms': _filter.idleMs,
      'paused_ms': pausedAccumMs,
      'gap_count': _filter.gapCount,
      'current_segment': segmentIndex,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (state == RideTrackState.recording) {
        _checkSignal(DateTime.now());
        if (elapsedSec % 5 == 0) {
          _method.invokeMethod('updateNotification', {
            'distance_m': distanceM.round(),
            'elapsed_sec': elapsedSec,
            'paused': false,
          }).catchError((_) {});
        }
        notifyListeners();
      }
    });
  }

  static String _toIstYmd(DateTime dt) {
    final ist = dt.toUtc().add(const Duration(hours: 5, minutes: 30));
    return '${ist.year.toString().padLeft(4, '0')}-${ist.month.toString().padLeft(2, '0')}-${ist.day.toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    Tongue.code.removeListener(_sendWords);
    _clockTimer?.cancel();
    endRequested.dispose();
    _sub?.cancel();
    super.dispose();
  }
}
