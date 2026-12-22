import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Keeps the session in the Android Keystore.
class SecureSession {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );
  static const _cookieKey = 'mb_secure_cookie';
  static const _legacyCookieKey = 'mb_session_cookie';

  static Future<String?> loadCookie() async {
    try {
      final secured = await _storage.read(key: _cookieKey);
      if (secured != null && secured.isNotEmpty) return secured;
      // Safely migrate legacy SharedPreferences cookie once
      final prefs = await SharedPreferences.getInstance();
      final legacy = prefs.getString(_legacyCookieKey);
      if (legacy != null && legacy.isNotEmpty) {
        await _storage.write(key: _cookieKey, value: legacy);
        await prefs.remove(_legacyCookieKey);
        return legacy;
      }
      return null;
    } catch (_) {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(_legacyCookieKey);
    }
  }

  static Future<void> saveCookie(String cookie) async {
    try {
      await _storage.write(key: _cookieKey, value: cookie);
    } catch (_) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_legacyCookieKey, cookie);
    }
  }

  static Future<void> clearCookie() async {
    try {
      await _storage.delete(key: _cookieKey);
    } catch (_) {}
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_legacyCookieKey);
  }
}
