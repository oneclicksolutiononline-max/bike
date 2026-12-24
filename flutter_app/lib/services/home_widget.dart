import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../l10n/tongue.dart';
import '../state/bike_store.dart';
import '../utils.dart';
import 'app_lock.dart';

/// My Bike on the phone's home screen. It is told what to show whenever that
/// has changed; it never asks for anything itself.
class HomeWidget {
  static const _phone = MethodChannel('com.mybike.my_bike/widget');

  /// Rises when "Start trip" was tapped on it.
  static final start = ValueNotifier(0);
  static String? _told;

  static void listen() {
    _phone.setMethodCallHandler((c) async {
      if (c.method == 'start') start.value++;
    });
  }

  /// Whether My Bike was opened by that button. True only once.
  static Future<bool> takeStart() async {
    try {
      return await _phone.invokeMethod<bool>('takeStart') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// With the app lock on, anybody can still see the home screen: then it has
  /// only its button.
  @visibleForTesting
  static Map<String, dynamic> shows(BikeStore store, {required bool locked}) {
    final range = store.rangeKm;
    final f = store.fuelAnalytics;
    final ml = f['estimated_fuel_ml'] as num?;
    final pct = f['estimated_fuel_percent'] as num?;
    final m = store.dash?['today_completed_m'] as num?;
    final open = store.bike == null || locked;
    return {
      'start': tr('Start trip'),
      if (!open) ...{
        'name': '${store.bike!['name'] ?? 'My Bike'}',
        if (range != null) ...{
          'range': '${range.round()}',
          'unit': tr('km left'),
        },
        if (ml != null) 'petrol': tr('${Fmt.litres(ml)} L in the tank'),
        if (m != null) 'today': tr('${Fmt.km(m)} km today'),
        if (range != null && pct != null) 'left': pct.round(),
      },
    };
  }

  static Future<void> tell(BikeStore store) async {
    if (store.dash == null) return;
    final what = shows(store, locked: AppLock.enabled.value);
    if ('$what' == _told) return;
    try {
      await _phone.invokeMethod('tell', what);
      _told = '$what';
    } catch (_) {}
  }

  /// For signing out.
  static Future<void> forget() async {
    _told = null;
    try {
      await _phone.invokeMethod('tell', null);
    } catch (_) {}
  }

  /// False when this phone's home screen cannot be asked; it is then put there
  /// by hand.
  static Future<bool> offer() async {
    try {
      return await _phone.invokeMethod<bool>('offer') ?? false;
    } catch (_) {
      return false;
    }
  }
}
