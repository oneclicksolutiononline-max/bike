import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'consents.dart';

enum GpsReady { searching, ready, notAllowed, switchedOff }

/// Finds the phone's position while the app is open and no trip is running, so
/// that a trip starts with GPS already locked. It rests in the background.
class GpsWarmup {
  static final position = ValueNotifier<Position?>(null);
  static final state = ValueNotifier(GpsReady.searching);
  static StreamSubscription<Position>? _sub;
  static StreamSubscription<ServiceStatus>? _switch;
  static bool _wanted = false;

  static const usableM = 35.0;

  /// The position if it is new and exact enough to begin a trip with.
  static Position? get fresh {
    final p = position.value;
    return p != null &&
            p.accuracy <= usableM &&
            DateTime.now().difference(p.timestamp).inSeconds.abs() < 12
        ? p
        : null;
  }

  /// With [ask] the phone may ask for permission.
  static Future<void> start({bool ask = false}) async {
    _wanted = true;
    if (!(ask ? await Consents.need('location') : Consents.has('location'))) {
      state.value = GpsReady.notAllowed;
      return;
    }
    // Location may be switched on or off while the app is open.
    _switch ??= Geolocator.getServiceStatusStream().listen((s) {
      if (!_wanted) return;
      _rest();
      s == ServiceStatus.enabled
          ? unawaited(start())
          : state.value = GpsReady.switchedOff;
    }, onError: (Object _) {});
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        state.value = GpsReady.switchedOff;
        return;
      }
      var ok = await Geolocator.checkPermission();
      if (ok == LocationPermission.denied && ask) {
        ok = await Geolocator.requestPermission();
      }
      if (ok != LocationPermission.whileInUse &&
          ok != LocationPermission.always) {
        state.value = GpsReady.notAllowed;
        return;
      }
      if (!_wanted || _sub != null) return;
      state.value = fresh == null ? GpsReady.searching : GpsReady.ready;
      _sub = Geolocator.getPositionStream(
        locationSettings: AndroidSettings(
            accuracy: LocationAccuracy.best,
            intervalDuration: const Duration(seconds: 2)),
      ).listen((p) {
        position.value = p;
        state.value =
            p.accuracy <= usableM ? GpsReady.ready : GpsReady.searching;
      }, onError: (Object _) => stop());
    } catch (_) {
      // Without a location service the trip itself says what is wrong.
    }
  }

  static void stop() {
    _wanted = false;
    _rest();
    unawaited(_switch?.cancel());
    _switch = null;
  }

  static void _rest() {
    unawaited(_sub?.cancel());
    _sub = null;
  }
}
