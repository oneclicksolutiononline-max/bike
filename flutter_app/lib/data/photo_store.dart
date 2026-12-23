import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter/painting.dart';
import 'package:path_provider/path_provider.dart';

/// Photos kept in the app's own folder, one folder per account.
class PhotoStore {
  static const maxFiles = 250;

  static Future<Directory> _root() async =>
      Directory('${(await getApplicationSupportDirectory()).path}/photos');

  static Future<File> _file(String owner, String key) async {
    String name(String s) => sha1.convert(utf8.encode(s)).toString();
    return File('${(await _root()).path}/${name(owner)}/${name(key)}');
  }

  static Future<File?> find(String owner, String key) async {
    final f = await _file(owner, key);
    return await f.exists() ? f : null;
  }

  static Future<void> keep(String owner, String key, Uint8List bytes) async {
    try {
      final f = await _file(owner, key);
      await f.parent.create(recursive: true);
      // Never leaves half a photo behind.
      final part = File('${f.path}.part');
      await part.writeAsBytes(bytes, flush: true);
      await part.rename(f.path);
      final all = await f.parent.list().where((e) => e is File).toList();
      if (all.length <= maxFiles) return;
      final byAge = [
        for (final e in all) (e, (await e.stat()).modified),
      ]..sort((a, b) => a.$2.compareTo(b.$2));
      for (final (e, _) in byAge.take(all.length - maxFiles)) {
        await e.delete();
      }
    } catch (_) {
      // Without space it is simply read from the internet again.
    }
  }

  /// Nothing of one person stays for the next.
  static Future<void> wipe() async {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    try {
      final dir = await _root();
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {}
  }
}
