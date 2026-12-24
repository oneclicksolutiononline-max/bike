import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import '../l10n/tongue.dart';

/// Help after a crash. Android does all of it during a trip (CrashHelp.kt),
/// also with My Bike closed; here it is told whom to call and in which words.
class CrashHelp {
  static const phone = MethodChannel('com.mybike.my_bike/help');

  static Future<Map<String, dynamic>> state() async {
    try {
      return await phone.invokeMapMethod<String, dynamic>('state') ?? const {};
    } catch (_) {
      return const {};
    }
  }

  /// Null forgets everything, for signing out.
  static Future<void> set(
      {required bool on,
      required String? key,
      required String server,
      required List people}) async {
    String said(String english) => tr(english).replaceAll('\u2060', '');
    try {
      await phone.invokeMethod('set', {
        'on': on && key != null,
        'key': key,
        'base': server,
        'phone': people
            .map((p) => (p as Map)['phone'])
            .whereType<String>()
            .firstOrNull,
        'words': {
          'title': said('Help after a crash'),
          'ask': said('Are you all right?'),
          'in': said('Help is called in {} seconds'),
          'who': said('Then your family is called and gets the place.'),
          'only': said('Only a test. Nobody is called.'),
          'telling': said('Telling your family'),
          'told': said('Your family has been told'),
          'stay': said('Tap here if you are fine.'),
          'tested': said('It works'),
          'testedD': said(
              'After a real crash your family would have been called now.'),
          'fine': said('I am fine'),
          'now': said('Call for help now'),
          '112': said('Call 112'),
          'close': said('Close'),
        },
      });
    } catch (_) {}
  }

  static Future<void> forget() async {
    try {
      await phone.invokeMethod('set', null);
    } catch (_) {}
  }

  static Future<void> tryIt() => phone.invokeMethod('try');
  static Future<void> allowScreen() => phone.invokeMethod('allowScreen');

  /// Whether My Bike may call; asked for once.
  static Future<bool> mayCall() async {
    try {
      return await Permission.phone.request().isGranted;
    } catch (_) {
      return false;
    }
  }

  static Future<void> mayNotify() async {
    try {
      await Permission.notification.request();
    } catch (_) {}
  }
}
