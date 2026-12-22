import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:uuid/uuid.dart';
import '../core/calc.dart';
import '../data/local_db.dart';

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

  double? lastLat;
  double? lastLng;
  double? lastAccuracyM;
  double? lastSpeedMps;
  DateTime? lastFixAt;
  String gpsQuality = 'acquiring'; // good | weak | acquiring | denied
  bool locationDenied = false;
  bool serviceOff = false;

  final List<List<({double lat, double lng})>> segments = [];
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

  Future<void> initAndRecover() async {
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
      // Check if native foreground service is actually still running
      final nativeRunning = await _checkNativeRunning();
      if (nativeRunning && active['track_state'] == 'recording') {
        state = RideTrackState.recording;
        _startClock();
      } else if (active['track_state'] == 'paused') {
        state = RideTrackState.paused;
      } else {
        // Process died / rebooted -> require deliberate Resume or Finish!
        state = RideTrackState.interrupted;
        await LocalDb.updateLocalRide(
            localRideId!, {'track_state': 'interrupted'});
      }
      notifyListeners();
    }
  }

  Future<bool> _checkNativeRunning() async {
    try {
      final res = await _method.invokeMapMethod<String, dynamic>('status');
      return res?['running'] == true;
    } catch (_) {
      return false;
    }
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
    notifyListeners();
    return (granted: ok, permanentlyDenied: false, serviceEnabled: true);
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
    String? existingServerId,
    bool startGpsService = true,
  }) async {
    // Prevent duplicate recording on the same phone
    if (state == RideTrackState.recording ||
        state == RideTrackState.acquiring ||
        state == RideTrackState.paused) {
      return localRideId!;
    }

    final id = 'lride_${_uuid.v4()}';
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
    lastLat = null;
    lastLng = null;
    lastAccuracyM = null;
    lastSpeedMps = null;
    lastFixAt = null;
    segments.clear();
    segments.add([]);
    stops = [];
    _filter.breakSegment();
    _filter.restoreTotals(
        distanceM: 0, gaps: 0, movingMillis: 0, idleMillis: 0);

    final record = {
      'local_id': id,
      'server_id': existingServerId,
      'bike_id': targetBikeId,
      'owner_id': 'owner',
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
    await LocalDb.upsertLocalRide(record);

    if (mode != 'odo_only' && startGpsService) {
      final perm = await requestForegroundLocation();
      if (perm.granted) {
        state = RideTrackState.acquiring;
        gpsQuality = 'acquiring';
        try {
          await _method.invokeMethod('start', {
            'ride_id': id,
            'distance_m': 0,
            'elapsed_sec': 0,
          });
          state = RideTrackState.recording;
          await LocalDb.updateLocalRide(id, {'track_state': 'recording'});
        } catch (_) {
          // Foreground service unavailable (e.g. unit test) -> keep ride open in manual fallback mode
          state = RideTrackState.recording;
        }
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
    await _persistSummary();
    try {
      await _method.invokeMethod('start', {
        'ride_id': localRideId,
        'distance_m': distanceM.round(),
        'elapsed_sec': elapsedSec,
      });
    } catch (_) {
      try {
        await _method.invokeMethod('resume');
      } catch (_) {}
    }
    _startClock();
    notifyListeners();
  }

  /// Immediately stops Android location requests & foreground service, even offline.
  Future<void> stopAndFinalize({int? endOdoM, String? endPlace}) async {
    _clockTimer?.cancel();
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
    if (localRideId != null) {
      await LocalDb.updateLocalRide(localRideId!, {
        'track_state': 'closed',
        'end_odo_m': endOdoM,
        'end_place': endPlace,
        'end_at': now.toUtc().toIso8601String(),
        'gps_distance_m': distanceM,
        'moving_ms': _filter.movingMs,
        'idle_ms': _filter.idleMs,
        'paused_ms': pausedAccumMs,
        'gap_count': _filter.gapCount,
        'updated_at': now.toUtc().toIso8601String(),
      });
    }
    state = RideTrackState.closed;
    notifyListeners();
  }

  void clearClosed() {
    localRideId = null;
    serverRideId = null;
    bikeId = null;
    state = RideTrackState.idle;
    segments.clear();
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
          state != RideTrackState.closed &&
          state != RideTrackState.idle) {
        await stopAndFinalize();
      }
      return;
    }
    if (type == 'permission_denied') {
      locationDenied = true;
      gpsQuality = 'denied';
      notifyListeners();
      return;
    }
    if (type == 'fix' &&
        state == RideTrackState.recording &&
        localRideId != null) {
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
      gpsQuality = acc <= 15 ? 'good' : (acc <= 35 ? 'weak' : 'weak');

      if (res.outcome == GpsFilterOutcome.accepted ||
          res.outcome == GpsFilterOutcome.gapStarted) {
        lastLat = lat;
        lastLng = lng;
        lastAccuracyM = acc;
        lastSpeedMps = spd;
        lastFixAt = DateTime.fromMillisecondsSinceEpoch(timeMs);
        if (segments.isEmpty) segments.add([]);
        if (res.isNewGap) {
          segments.add([]);
          segmentIndex += 1;
        }
        segments.last.add((lat: lat, lng: lng));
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
          'is_gap_after': 0,
        });
        await _persistSummary();
      }
      notifyListeners();
    }
  }

  Future<void> _reloadPoints() async {
    segments.clear();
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
      segments.last.add((lat: lat, lng: lng));
      lastLat = lat;
      lastLng = lng;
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
    _clockTimer?.cancel();
    _sub?.cancel();
    super.dispose();
  }
}
