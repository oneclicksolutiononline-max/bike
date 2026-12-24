import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../api_client.dart';
import '../utils.dart';
import 'backup_service.dart';

/// A backup every week by itself, in the phone's Download folder, where it
/// stays when the app is removed. It is the same locked file as one that is
/// made by hand; the password is kept in the phone's safe storage.
class AutoBackup {
  static const _phone = MethodChannel('com.mybike.my_bike/updater');
  static const _safe = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );
  static const every = Duration(days: 7);

  /// Rises when one was made or something about it changed.
  static final changed = ValueNotifier(0);
  static bool _running = false;

  static String _key(String person) => 'mb_auto_backup_$person';
  static String _at(String person) => 'mb_auto_backup_at_$person';

  /// Phones before Android 10 have no such place without a permission.
  static Future<bool> possible() async {
    try {
      return await _phone.invokeMethod<bool>('canShelve') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<({String password, bool photos})?> _set(String person) async {
    try {
      final j = jsonDecode(await _safe.read(key: _key(person)) ?? 'null');
      return j is Map
          ? (password: '${j['password']}', photos: j['photos'] == true)
          : null;
    } catch (_) {
      return null;
    }
  }

  static Future<bool> isOn(String person) async => await _set(person) != null;

  static Future<DateTime?> last(String person) async {
    final ms = (await SharedPreferences.getInstance()).getInt(_at(person));
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  static Future<void> turnOn(String person,
      {required String password, required bool photos}) async {
    await _safe.write(
        key: _key(person),
        value: jsonEncode({'password': password, 'photos': photos}));
    changed.value++;
  }

  static Future<void> turnOff(String person) async {
    await _safe.delete(key: _key(person));
    changed.value++;
  }

  /// When a week has passed. Quiet: whoever wants to know looks at the page.
  static Future<bool> ifDue(BikeApi api, String person, {DateTime? now}) async {
    final on = await _set(person);
    if (on == null) return false;
    final before = await last(person), at = now ?? DateTime.now();
    // A clock that was set back does not stop it for years.
    if (before != null && at.difference(before).abs() < every) return false;
    return make(api, person, now: at);
  }

  static Future<bool> make(BikeApi api, String person, {DateTime? now}) async {
    final on = await _set(person);
    if (on == null || _running) return false;
    _running = true;
    File? file;
    try {
      // Many photos are not fetched over a connection that costs money.
      final free = !(await _phone.invokeMethod<bool>('isMetered') ?? false);
      if (on.photos && !free) return false;
      file = await BackupService.make(api,
          password: on.password, withPhotos: on.photos, folder: 'by_itself');
      final r = await _phone.invokeMethod<Map>('shelveBackup', {
        'path': file.path,
        'name': 'my-bike-auto-${Fmt.ymd(now ?? DateTime.now())}.mybike'
      });
      if (r?['saved'] != true) return false;
      await (await SharedPreferences.getInstance())
          .setInt(_at(person), (now ?? DateTime.now()).millisecondsSinceEpoch);
      changed.value++;
      return true;
    } catch (_) {
      return false;
    } finally {
      _running = false;
      try {
        await file?.delete();
      } catch (_) {}
    }
  }
}
