import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import '../api_client.dart';
import '../data/local_db.dart';
import '../data/photo_store.dart';

/// A vehicle without what stood behind it. [ratio] is its width to its height.
typedef Cut = ({File file, double ratio});

/// The person's own vehicle in the studio of Home. The background is taken off
/// on this phone (CutOut.kt), the photo itself stays as it is, and nothing is
/// shown before the person has seen and accepted it.
class Studio {
  static const phone = MethodChannel('com.mybike.my_bike/studio');
  static final changed = ValueNotifier(0);
  static final _known = <String, Cut?>{};

  static String _id(String key) => '${LocalDb.owner} $key';

  /// In the person's own folder of photos, so that it goes with them when they
  /// sign out.
  static Future<Directory> _room() async {
    final person = sha1.convert(utf8.encode(LocalDb.owner)).toString();
    return Directory(
        '${(await getApplicationSupportDirectory()).path}/photos/$person/studio');
  }

  static String _name(String key) => sha1.convert(utf8.encode(key)).toString();

  /// What is accepted for this photo; null also while it is being looked up.
  static Cut? of(String? key) {
    if (key == null) return null;
    final id = _id(key);
    if (!_known.containsKey(id)) {
      _known[id] = null;
      _look(key).then((c) {
        if (c == null) return;
        _known[id] = c;
        changed.value++;
      }).ignore();
    }
    final c = _known[id];
    // Signing out takes the person's pictures off the phone.
    if (c != null && !c.file.existsSync()) return _known[id] = null;
    return c;
  }

  static Future<Cut?> _look(String key) async {
    final room = await _room();
    if (!await room.exists()) return null;
    final begin = '${_name(key)}_';
    await for (final f in room.list()) {
      final name = f.path.split('/').last;
      if (f is! File || !name.startsWith(begin)) continue;
      final size = RegExp(r'_(\d+)x(\d+)\.webp$').firstMatch(name);
      if (size == null) continue;
      return (
        file: f,
        ratio: int.parse(size[1]!) / int.parse(size[2]!).clamp(1, 1 << 30)
      );
    }
    return null;
  }

  /// Takes the background off. [why] says what went wrong: "none" when no
  /// vehicle was found, "module" when Google Play services could not help.
  static Future<({Cut? cut, String why})> make(BikeApi api, String key) async {
    try {
      final room = await _room();
      await room.create(recursive: true);
      var photo = await PhotoStore.find(LocalDb.owner, key);
      if (photo == null) {
        photo = File('${room.path}/photo');
        await photo.writeAsBytes(await api.photo(key), flush: true);
      }
      final draft = File('${room.path}/draft.webp');
      final r = await phone.invokeMapMethod<String, dynamic>(
          'cut', {'from': photo.path, 'to': draft.path});
      if (r?['ok'] != true) return (cut: null, why: '${r?['why']}');
      final w = r!['width'] as int, h = r['height'] as int;
      // The same name with another picture in it would show the old one.
      await FileImage(draft).evict();
      return (cut: (file: draft, ratio: w / h), why: '$w x $h');
    } catch (_) {
      return (cut: null, why: 'error');
    }
  }

  static Future<void> use(String key, Cut draft, String size) async {
    await leave(key, tell: false);
    final to = File(
        '${(await _room()).path}/${_name(key)}_${size.replaceAll(' ', '')}.webp');
    await draft.file.copy(to.path);
    _known[_id(key)] = (file: to, ratio: draft.ratio);
    changed.value++;
  }

  /// The photo is shown again as it was taken.
  static Future<void> leave(String key, {bool tell = true}) async {
    final old = await _look(key);
    if (old != null) {
      await FileImage(old.file).evict();
      await old.file.delete();
    }
    _known[_id(key)] = null;
    if (tell) changed.value++;
  }

  @visibleForTesting
  static void pretend(String key, Cut? cut) {
    _known[_id(key)] = cut;
    changed.value++;
  }
}
