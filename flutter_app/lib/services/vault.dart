import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Locks what waits on this phone to be sent. The key is made here once and
/// never leaves the Android Keystore's storage.
class Vault {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );
  static const _name = 'mb_outbox_key';
  static const _mark = 'v1:';
  static final _cipher = AesGcm.with256bits();
  static Future<SecretKey?>? _key;

  static Future<SecretKey?> _load() async {
    try {
      final saved = await _storage.read(key: _name);
      if (saved != null) return SecretKey(base64Decode(saved));
      final fresh = await _cipher.newSecretKey();
      await _storage.write(
          key: _name, value: base64Encode(await fresh.extractBytes()));
      return fresh;
    } catch (_) {
      // Tried again the next time.
      _key = null;
      return null;
    }
  }

  /// Without a working Keystore the text stays as it is, inside the app's own
  /// private storage: losing someone's entry would be worse.
  static Future<String> seal(String text) async {
    final key = await (_key ??= _load());
    if (key == null) return text;
    final box = await _cipher.encrypt(utf8.encode(text), secretKey: key);
    return _mark + base64Encode(box.concatenation());
  }

  /// Null when it cannot be opened any more.
  static Future<String?> open(String text) async {
    if (!text.startsWith(_mark)) return text;
    final key = await (_key ??= _load());
    if (key == null) return null;
    try {
      final box = SecretBox.fromConcatenation(
          base64Decode(text.substring(_mark.length)),
          nonceLength: _cipher.nonceLength,
          macLength: _cipher.macAlgorithm.macLength);
      return utf8.decode(await _cipher.decrypt(box, secretKey: key));
    } catch (_) {
      return null;
    }
  }

  @visibleForTesting
  static void forgetKey() => _key = null;
}
