import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:path_provider/path_provider.dart';
import '../api_client.dart';
import '../utils.dart';

/// Says in the person's words why a backup cannot be used.
class BackupProblem implements Exception {
  final String message;
  const BackupProblem(this.message);
  @override
  String toString() => message;
}

typedef BackupInfo = ({int version, DateTime? made, int photos, bool locked});

/// One file with every record, and the photos if wanted, locked with a
/// password that only the person knows.
///
/// The file is a line of text about itself, then parts: length, nonce, sealed
/// bytes. Every part is tied to its place, and the last one says how many
/// there are, so a changed, reordered or cut file is noticed.
class BackupService {
  static const _magic = 'MYBIKE-BACKUP';
  static const version = 3;
  static const _rounds = 210000;
  static final _cipher = AesGcm.with256bits();

  static Future<SecretKey> _keyOf(
      String password, List<int> salt, int rounds) async {
    final bytes = await Isolate.run(() async => (await Pbkdf2(
                macAlgorithm: Hmac.sha256(), iterations: rounds, bits: 256)
            .deriveKeyFromPassword(password: password, nonce: salt))
        .extractBytes());
    return SecretKey(bytes);
  }

  static Future<void> _put(
      IOSink out, SecretKey key, int place, String name, List<int> data) async {
    final head = utf8.encode(name);
    final plain = BytesBuilder(copy: false)
      ..add((ByteData(4)..setUint32(0, head.length)).buffer.asUint8List())
      ..add(head)
      ..add(data);
    final bytes = plain.takeBytes(), raw = await key.extractBytes();
    // Large photos must not hold up the screen.
    final sealed = await Isolate.run(() async => (await _cipher.encrypt(bytes,
            secretKey: SecretKey(raw), aad: utf8.encode('$place')))
        .concatenation());
    out
      ..add((ByteData(4)..setUint32(0, sealed.length)).buffer.asUint8List())
      ..add(sealed);
  }

  /// [records] as the server gives them; [photo] reads one by its key.
  static Future<File> write(File file, Map<String, dynamic> records,
      {required String password,
      List<String> photos = const [],
      Future<Uint8List> Function(String key)? photo,
      void Function(int done, int all)? onProgress,
      int rounds = _rounds}) async {
    final salt = List<int>.of(
        (await _cipher.newSecretKey().then((k) => k.extractBytes())).take(16));
    final key = await _keyOf(password, salt, rounds);
    final out = file.openWrite();
    try {
      out.writeln(_magic);
      out.writeln(jsonEncode({
        'version': version,
        'made': DateTime.now().toUtc().toIso8601String(),
        'photos': photos.length,
        'kdf': 'pbkdf2-sha256',
        'rounds': rounds,
        'salt': base64Encode(salt),
      }));
      var place = 0;
      await _put(
          out, key, place++, 'records', utf8.encode(jsonEncode(records)));
      for (final k in photos) {
        final Uint8List bytes;
        try {
          bytes = await photo!(k);
        } on HttpException {
          // The server does not have it either.
          continue;
        }
        await _put(out, key, place++, 'photo:$k', bytes);
        await out.flush();
        onProgress?.call(place - 1, photos.length);
      }
      await _put(out, key, place, 'end:$place', const []);
      await out.flush();
    } finally {
      await out.close();
    }
    return file;
  }

  static Future<(BackupInfo, Map<String, dynamic>, int)> _head(File f) async {
    final start =
        await f.openRead(0, 2048).fold<List<int>>([], (a, b) => a..addAll(b));
    final first = start.indexOf(10), second = start.indexOf(10, first + 1);
    if (first < 0 ||
        utf8.decode(start.sublist(0, first), allowMalformed: true) != _magic ||
        second < 0) {
      if (start.isNotEmpty && start.first == 0x7B) {
        // What versions before 3.8 exported.
        return (
          (version: 2, made: null, photos: 0, locked: false),
          const <String, dynamic>{},
          0
        );
      }
      throw const BackupProblem('This is not a My Bike backup.');
    }
    final h = jsonDecode(utf8.decode(start.sublist(first + 1, second)))
        as Map<String, dynamic>;
    if ((h['version'] as num) > version) {
      throw const BackupProblem(
          'This backup is from a newer My Bike. Update the app first.');
    }
    return (
      (
        version: (h['version'] as num).toInt(),
        made: DateTime.tryParse('${h['made']}')?.toLocal(),
        photos: (h['photos'] as num?)?.toInt() ?? 0,
        locked: true
      ),
      h,
      second + 1
    );
  }

  static Future<BackupInfo> look(File file) async => (await _head(file)).$1;

  /// Reads the whole file and checks it to the end. Photos are handed to
  /// [onPhoto] one by one, so that they never fill the phone's memory.
  static Future<Map<String, dynamic>> read(File file, String password,
      {Future<void> Function(String key, Uint8List bytes)? onPhoto}) async {
    final (info, h, from) = await _head(file);
    if (!info.locked) return _records(await file.readAsBytes());
    final key = await _keyOf(password, base64Decode('${h['salt']}'),
        (h['rounds'] as num).toInt().clamp(1, 5000000));
    final raw = await key.extractBytes();
    final f = await file.open();
    try {
      await f.setPosition(from);
      final size = await f.length();
      Map<String, dynamic>? records;
      for (var place = 0;; place++) {
        final len = await f.read(4);
        final n = len.length < 4 ? 0 : ByteData.sublistView(len).getUint32(0);
        if (n < 32 || n > size) {
          throw const BackupProblem('This backup is damaged or incomplete.');
        }
        final sealed = await f.read(n);
        final List<int> plain;
        try {
          plain = await Isolate.run(() => _cipher.decrypt(
              SecretBox.fromConcatenation(sealed,
                  nonceLength: 12, macLength: 16),
              secretKey: SecretKey(raw),
              aad: utf8.encode('$place')));
        } catch (_) {
          throw BackupProblem(place == 0
              ? 'The password is not right.'
              : 'This backup is damaged or incomplete.');
        }
        final bytes = Uint8List.fromList(plain);
        final nameEnd = 4 + ByteData.sublistView(bytes).getUint32(0);
        final name = utf8.decode(bytes.sublist(4, nameEnd));
        final data = Uint8List.sublistView(bytes, nameEnd);
        if (name == 'records') {
          records = _records(data);
        } else if (name.startsWith('photo:')) {
          await onPhoto?.call(name.substring(6), data);
        } else if (name == 'end:$place' && records != null) {
          return records;
        }
      }
    } finally {
      await f.close();
    }
  }

  static Map<String, dynamic> _records(List<int> bytes) {
    try {
      final j = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      if (j['data'] is Map) return j;
    } catch (_) {}
    throw const BackupProblem('This is not a My Bike backup.');
  }

  // ---------- With the server ----------
  static Future<Directory> _folder([String name = 'backups']) async =>
      Directory('${(await getTemporaryDirectory()).path}/$name')
          .create(recursive: true);

  /// Backups are only on this phone while they are being shared.
  static Future<void> tidy() async {
    try {
      final dir = await _folder();
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {}
  }

  static Future<File> make(BikeApi api,
      {required String password,
      required bool withPhotos,
      String folder = 'backups',
      void Function(int done, int all)? onProgress}) async {
    final r = await api.get('/api/backup/export');
    if (!r.ok) throw BackupProblem(r.error);
    final photos = [
      if (withPhotos)
        for (final m in ((r.data['data'] as Map)['media_files'] as List?) ?? [])
          '${(m as Map)['key']}'
    ];
    if (folder == 'backups') await tidy();
    return write(
        File(
            '${(await _folder(folder)).path}/my-bike-${Fmt.todayYmd()}.mybike'),
        r.data,
        password: password,
        photos: photos,
        photo: api.photo,
        onProgress: onProgress);
  }

  /// What would be added, by table. Nothing is changed.
  static Future<Map<String, ({int all, int fresh})>> preview(
      BikeApi api, Map<String, dynamic> records) async {
    final r = await api.send('POST', '/api/backup/restore',
        timeout: const Duration(seconds: 90),
        body: {'data': records['data'], 'dry_run': true});
    if (!r.ok) throw BackupProblem(r.error);
    return {
      for (final e in (r.data['summary'] as Map).entries)
        '${e.key}': (
          all: ((e.value as Map)['incoming'] as num).toInt(),
          fresh: ((e.value as Map)['inserted'] as num).toInt()
        )
    };
  }

  /// Adds what is missing. Records that are already there stay as they are.
  static Future<int> restore(BikeApi api, File file, String password,
      Map<String, dynamic> records) async {
    final r = await api.send('POST', '/api/backup/restore',
        timeout: const Duration(seconds: 90), body: {'data': records['data']});
    if (!r.ok) throw BackupProblem(r.error);
    if (!(await look(file)).locked) return 0;
    final keys = [
      for (final m in ((records['data'] as Map)['media_files'] as List?) ?? [])
        '${(m as Map)['key']}'
    ];
    final missing = <String>{};
    for (var i = 0; i < keys.length; i += 1000) {
      final asked = await api.send('POST', '/api/media/missing',
          body: {'keys': keys.skip(i).take(1000).toList()});
      if (!asked.ok) throw BackupProblem(asked.error);
      missing.addAll([for (final k in asked.data['missing'] as List) '$k']);
    }
    var lost = 0;
    if (missing.isNotEmpty) {
      final dir = await _folder();
      await read(file, password, onPhoto: (key, bytes) async {
        if (!missing.contains(key)) return;
        final [category, name] = key.split('/');
        final part = await File('${dir.path}/$name').writeAsBytes(bytes);
        final up =
            await api.upload(part, category, uploadId: name.split('.').first);
        await part.delete();
        if (!up.ok) lost++;
      });
    }
    return lost;
  }
}
