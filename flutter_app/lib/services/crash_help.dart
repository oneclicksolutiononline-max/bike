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
      required List people,
      String name = ''}) async {
    String said(String english) => tr(english).replaceAll('\u2060', '');
    final phones = [
      for (final p in people)
        if ((p as Map)['phone'] case final String n) n
    ];
    final who = name.trim().isEmpty ? 'My Bike' : own(name.trim());
    try {
      await phone.invokeMethod('set', {
        'on': on && key != null,
        'key': key,
        'base': server,
        'phone': phones.firstOrNull,
        'phones': phones,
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
          'smsCrash': said(
              '$who may have had an accident and does not answer. Call now or go there.'),
          'smsFine': said('$who is fine. No help is needed.'),
          'smsTest': said(
              'Test from My Bike. After an accident of $who you get the place this way.'),
        },
      });
    } catch (_) {}
  }

  static Future<void> forget() async {
    try {
      await phone.invokeMethod('set', null);
    } catch (_) {}
  }

  /// Whether My Bike may send messages; asked for once.
  static Future<bool> maySms() async {
    try {
      return await Permission.sms.request().isGranted;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openSettings() async {
    try {
      await openAppSettings();
    } catch (_) {}
  }

  /// Sends the test message to everyone with a number; how many went out.
  static Future<({int sent, int failed})> trySms() async {
    await phone.invokeMethod('trySms');
    var s = await state();
    for (var i = 0; i < 40 && s['sms_busy'] == true; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      s = await state();
    }
    final still = s['sms_busy'] == true ? 1 : 0;
    return (
      sent: (s['sms_ok'] as int?) ?? 0,
      failed: ((s['sms_failed'] as int?) ?? 0) + still
    );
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
