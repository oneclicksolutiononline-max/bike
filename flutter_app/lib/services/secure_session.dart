import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Keeps the session in the Android Keystore's storage and nowhere else. When
/// that does not work the session lasts until the app is closed.
class SecureSession {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );
  static const _cookieKey = 'mb_secure_cookie';

  /// Where versions before 3.8 put it when the Keystore failed.
  static const _plainKey = 'mb_session_cookie';

  static Future<String?> loadCookie() async {
    final plain = await _takePlain();
    String? saved;
    try {
      saved = await _storage.read(key: _cookieKey);
    } catch (_) {
      // Cannot be opened any more, for example after a restored phone backup.
      await clearCookie();
    }
    if (saved == null && plain != null) {
      await saveCookie(plain);
      saved = plain;
    }
    if (saved == null || saved.isEmpty) return null;
    if (hasEnded(saved)) {
      await clearCookie();
      return null;
    }
    return saved;
  }

  /// Moves it out of the plain settings for good.
  static Future<String?> _takePlain() async {
    final prefs = await SharedPreferences.getInstance();
    final plain = prefs.getString(_plainKey);
    if (plain != null) await prefs.remove(_plainKey);
    return plain == null || plain.isEmpty ? null : plain;
  }

  static Future<bool> saveCookie(String cookie) async {
    try {
      await _storage.write(key: _cookieKey, value: cookie);
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> clearCookie() async {
    try {
      await _storage.delete(key: _cookieKey);
    } catch (_) {
      try {
        await _storage.deleteAll();
      } catch (_) {}
    }
  }

  static Map<String, dynamic>? _claims(String cookie) {
    try {
      final token = Uri.decodeComponent(cookie.split('=').skip(1).join('='));
      return jsonDecode(utf8.decode(
              base64Url.decode(base64Url.normalize(token.split('.').first))))
          as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  static int get _now => DateTime.now().millisecondsSinceEpoch ~/ 1000;

  /// Its time is over, which the phone can tell without the server.
  static bool hasEnded(String cookie) {
    final until = _claims(cookie)?['exp'];
    return until is num && until < _now;
  }

  /// Made for this phone within the last days.
  static bool isFresh(String cookie) {
    final c = _claims(cookie);
    final made = c?['iat'];
    return c?['sid'] != null && made is num && _now - made < 3 * 86400;
  }
}
