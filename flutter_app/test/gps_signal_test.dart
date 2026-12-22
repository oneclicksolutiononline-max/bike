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
