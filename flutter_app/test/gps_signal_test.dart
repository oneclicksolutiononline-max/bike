import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:my_bike/services/gps_tracker.dart';
import 'package:my_bike/services/gps_warmup.dart';
import 'support/app.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<GpsTracker> start() async {
    mockPlugins();
    final gps = GpsTracker();
    await gps.startRide(
        targetBikeId: 'b', purpose: 'personal', mode: 'gps_only');
    return gps;
  }

  Future<void> feed(GpsTracker gps, int atMs, double accuracy,
      {double speed = 8}) async {
    pendingFixes = [
      {
        'ride_id': gps.localRideId,
        'time_ms': atMs,
        'mono_ms': atMs,
        'lat': 18.5 + atMs % 1000000 * 1e-8,
        'lng': 73.8,
        'accuracy': accuracy,
        'speed': speed,
      }
    ];
    await gps.catchUp();
  }

  test('a phone in a pocket has a good signal, and one poor fix is no alarm',
      () async {
    final gps = await start();
    expect(gps.gpsQuality, 'acquiring');
    final t = DateTime.now().millisecondsSinceEpoch;
    await feed(gps, t, 60);
    expect(gps.gpsQuality, 'acquiring', reason: 'still finding satellites');
    await feed(gps, t + 1000, 22);
    expect(gps.gpsQuality, 'good');
    await feed(gps, t + 2000, 60);
    expect(gps.gpsQuality, 'good');
    await feed(gps, t + 15000, 60);
    expect(gps.gpsQuality, 'weak');
    expect(gps.lastSpeedMps, isNull);
    await feed(gps, t + 16000, 12, speed: 0);
    expect(gps.gpsQuality, 'good');
    expect(gps.lastSpeedMps, 0, reason: 'standing still reads as 0');
    await gps.stopAndFinalize();
    gps.dispose();
  });

  /// Fixes as the service hands them over: seconds, metres north, clock.
  Future<void> ride(GpsTracker gps, List<(int, double, int)> fixes) async {
    final t = DateTime.now().millisecondsSinceEpoch;
    pendingFixes = [
      for (final (sec, m, clock) in fixes)
        {
          'ride_id': gps.localRideId,
          'time_ms': t + sec * 1000 + clock,
          'mono_ms': 9000000 + sec * 1000,
          'lat': 18.5 + m / 110540,
          'lng': 73.8,
          'accuracy': 6.0,
          'speed': 12.0,
        }
    ];
    await gps.catchUp();
  }

  test('a hole on the way is known by both ends and its length counts',
      () async {
    final gps = await start();
    await ride(gps, [(0, 0, 0), (5, 60, 0), (95, 1260, 0), (100, 1320, 0)]);
    expect(gps.distanceM, closeTo(1328, 3));
    expect((gps.segments.length, gps.holes.length, gps.gapCount), (2, 1, 1));
    expect(gps.holes.single.first, gps.segments.first.last);
    expect(gps.holes.single.last, gps.segments.last.first);
    final sent = (await gps.stopAndFinalize())!;
    expect((sent['holes_counted'], sent['gps_distance_m']),
        (true, gps.distanceM.round()));
    expect('${sent['track_polyline']}'.split(' ').length, 2);
    gps.dispose();
  });

  test('a phone whose clock is ahead loses no fix', () async {
    final gps = await start();
    // One position with the phone's own time, then the satellites' again.
    await ride(gps, [
      (0, 0, 0),
      (1, 12, 90000),
      for (var s = 2; s <= 60; s++) (s, s * 12, 0)
    ]);
    expect(gps.distanceM, closeTo(720, 5));
    expect(gps.holes, isEmpty);
    // The same log once more adds nothing.
    await gps.catchUp();
    expect(gps.distanceM, closeTo(720, 5));
    await gps.stopAndFinalize();
    gps.dispose();
  });

  test('approximate location is named, not called weak', () async {
    approximateOnly = true;
    addTearDown(() => approximateOnly = false);
    final gps = await start();
    await feed(gps, DateTime.now().millisecondsSinceEpoch, 900);
    expect(gps.gpsQuality, 'approximate');
    await gps.stopAndFinalize();
    gps.dispose();
  });

  test('the place found while the app was open starts the trip at once',
      () async {
    mockPlugins();
    addTearDown(() => GpsWarmup.position.value = null);
    Position at(double accuracy, int secondsAgo) => Position(
        latitude: 18.5,
        longitude: 73.8,
        timestamp: DateTime.now().subtract(Duration(seconds: secondsAgo)),
        accuracy: accuracy,
        altitude: 0,
        altitudeAccuracy: 0,
        heading: 0,
        headingAccuracy: 0,
        speed: 0,
        speedAccuracy: 0);
    GpsWarmup.position.value = at(8, 40);
    expect(GpsWarmup.fresh, isNull, reason: 'too old');
    GpsWarmup.position.value = at(90, 1);
    expect(GpsWarmup.fresh, isNull, reason: 'not exact');
    GpsWarmup.position.value = at(9, 1);
    final gps = await start();
    expect(gps.gpsQuality, 'good');
    expect(gps.lastLat, 18.5);
    // The service's own fixes follow on from it.
    await feed(gps, DateTime.now().millisecondsSinceEpoch + 2000, 7);
    expect(gps.gapCount, 0);
    expect(gps.gpsQuality, 'good');
    await gps.stopAndFinalize();
    gps.dispose();
  });
}
