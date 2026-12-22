import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Android Keystore-backed session & offline unlock helper.
/// Ensures offline unlock works for an already-enrolled device WITHOUT ever
/// turning an unreachable auth endpoint into PIN setup or unlocking an unknown device.
class SecureSession {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );
  static const _cookieKey = 'mb_secure_cookie';
  static const _pinHashKey = 'mb_offline_pin_hash';
  static const _pinSaltKey = 'mb_offline_pin_salt';
  static const _enrolledKey = 'mb_device_enrolled';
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

  static Future<bool> isDeviceEnrolled() async {
    try {
      return (await _storage.read(key: _enrolledKey)) == '1';
    } catch (_) {
      return false;
    }
  }

  /// Called only after verified online PIN setup or login.
  static Future<void> saveOfflinePinVerifier(String pin) async {
    final rng = Random.secure();
    final saltBytes = List<int>.generate(16, (_) => rng.nextInt(256));
    final saltB64 = base64Encode(saltBytes);
    final hash = _computeHash(pin, saltB64);
    try {
      await _storage.write(key: _pinSaltKey, value: saltB64);
      await _storage.write(key: _pinHashKey, value: hash);
      await _storage.write(key: _enrolledKey, value: '1');
    } catch (_) {}
  }

  static Future<bool> verifyOfflinePin(String pin) async {
    try {
      final salt = await _storage.read(key: _pinSaltKey);
      final stored = await _storage.read(key: _pinHashKey);
      if (salt == null || stored == null) return false;
      final computed = _computeHash(pin, salt);
      if (computed.length != stored.length) return false;
      int diff = 0;
      for (int i = 0; i < computed.length; i++) {
        diff |= computed.codeUnitAt(i) ^ stored.codeUnitAt(i);
      }
      return diff == 0;
    } catch (_) {
      return false;
    }
  }

  static String _computeHash(String pin, String salt) {
    List<int> digest = utf8.encode('$salt::$pin');
    for (int i = 0; i < 4000; i++) {
      digest = sha256.convert(digest).bytes;
    }
    return base64Encode(digest);
  }
}
