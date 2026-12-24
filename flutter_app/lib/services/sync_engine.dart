import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import '../api_client.dart';
import '../data/local_db.dart';
import '../data/photo_store.dart';
import 'vault.dart';

/// A photo that still has to be uploaded. In the entry it stands as `file:id`
/// until the server has given it a name.
class PendingFile {
  final String id;
  final String path;
  final String category;
  final String? bikeId;
  const PendingFile(this.id, this.path, this.category, this.bikeId);

  String get token => 'file:$id';
  Map<String, dynamic> toJson() =>
      {'id': id, 'path': path, 'category': category, 'bike_id': bikeId};
  static PendingFile fromJson(Map j) => PendingFile('${j['id']}',
      '${j['path']}', '${j['category']}', j['bike_id']?.toString());
}

/// What became of an entry.
class Outcome {
  /// The server has it.
  final bool sent;

  /// It is in this phone's database and will be sent later.
  final bool kept;
  final Map<String, dynamic> data;
  final String error;
  final int lostPhotos;
  const Outcome(
      {this.sent = false,
      this.kept = false,
      this.data = const {},
      this.error = '',
      this.lostPhotos = 0});
  bool get ok => sent || kept;
}

/// Sends every entry exactly once. An entry is first written to the phone's
/// database under one lasting id, then sent with that id until the server has
/// answered, also after the app or the phone was switched off in between.
class SyncEngine extends ChangeNotifier {
  final BikeApi api;

  /// Whose entries these are. A new engine is made for every sign-in.
  final String owner = LocalDb.owner;
  int pendingCount = 0;
  int attentionCount = 0;

  /// Petrol that was filled and is still on its way to the server.
  List<Map<String, dynamic>> waitingFuel = const [];

  /// How long a form waits for the server's word. After that the entry is
  /// safe on the phone and goes on by itself.
  static const patience = Duration(seconds: 5);

  /// Entries whose form is still open and can be corrected.
  final Set<String> _watched = {};
  bool _again = false;
  final Set<String> _busy = {};
  final Set<String> _held = {};

  SyncEngine(this.api);

  bool get isSyncing => _running != null || _photoRun != null;
  bool get _mine => LocalDb.owner == owner;

  Future<void> refreshCounts() async {
    pendingCount = await LocalDb.pendingCount(owner);
    attentionCount = await LocalDb.attentionCount(owner);
    waitingFuel = [
      if (pendingCount > 0)
        for (final m in await LocalDb.mutations(owner))
          if (m['entity_type'] == 'fuel' && m['status'] != 'needs_attention')
            await _bodyOf(m) ?? const {}
    ];
    notifyListeners();
  }

  /// The row for an entry, ready to be saved together with something else.
  static Future<Map<String, Object?>> row({
    required String id,
    required String type,
    String? entityId,
    String method = 'POST',
    required String path,
    required Map<String, dynamic> body,
    List<PendingFile> files = const [],
  }) async =>
      {
        'id': id,
        'owner_id': LocalDb.owner,
        'entity_type': type,
        'entity_id': entityId,
        'method': method,
        'path': path,
        'body_json': await Vault.seal(jsonEncode(body)),
        'files_json': files.isEmpty
            ? null
            : jsonEncode([for (final f in files) f.toJson()]),
        'idem_key': id,
        'status': 'pending',
        'attempts': 0,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      };

  /// Saves an entry on the phone and sends it. A refused one is not kept, so
  /// that it can be corrected and sent again under the same id.
  Future<Outcome> submit({
    required String id,
    required String type,
    String method = 'POST',
    required String path,
    required Map<String, dynamic> body,
    List<PendingFile> files = const [],
  }) async {
    try {
      final own = [for (final f in files) await _adopt(f)];
      await LocalDb.putMutation(await row(
          id: id,
          type: type,
          method: method,
          path: path,
          body: body,
          files: own));
    } catch (_) {
      return const Outcome(error: 'It could not be saved on this phone.');
    }
    _watched.add(id);
    final word = Completer<Outcome>();
    final enough = Timer(patience, () async {
      _watched.remove(id);
      await refreshCounts();
      if (!word.isCompleted) word.complete(const Outcome(kept: true));
    });
    unawaited(sendNow(id).then((out) async {
      enough.cancel();
      _watched.remove(id);
      await refreshCounts();
      if (!word.isCompleted) word.complete(out);
      // Its photos follow.
      if (out.sent && files.isNotEmpty) unawaited(flush());
    }, onError: (Object e, StackTrace s) {
      enough.cancel();
      _watched.remove(id);
      if (!word.isCompleted) word.completeError(e, s);
    }));
    return word.future;
  }

  /// Sends one saved entry at once.
  Future<Outcome> sendNow(String id) async {
    release(id);
    final item = await LocalDb.mutation(id);
    // Another round has just sent it.
    if (item == null) return const Outcome(sent: true);
    if (await _mustWait(item)) {
      unawaited(flush());
      return const Outcome(kept: true);
    }
    return _send(item);
  }

  /// Keeps the background from sending [id] while its form is being finished.
  void hold(String id) => _held.add(id);
  void release(String id) => _held.remove(id);

  /// Adds to an entry that has not been sent yet.
  Future<void> amend(String id, Map<String, dynamic> more) async {
    final item = await LocalDb.mutation(id);
    final body = item == null ? null : await _bodyOf(item);
    if (body == null) return;
    await LocalDb.updateMutation(id, {
      'body_json': await Vault.seal(jsonEncode({...body, ...more}))
    });
  }

  /// Everything that waits, oldest first, for the person to look at.
  Future<List<({String id, String type, String at, String? problem, Map body})>>
      waiting() async => [
            for (final m in await LocalDb.mutations(owner))
              (
                id: '${m['id']}',
                type: '${m['entity_type']}',
                at: '${m['created_at']}',
                problem: m['status'] == 'needs_attention'
                    ? '${m['last_error'] ?? ''}'
                    : null,
                body: await _bodyOf(m) ?? const {},
              )
          ];

  /// Only when the person says so.
  Future<void> discard(String id) async {
    final item = await LocalDb.mutation(id);
    if (item != null) await _done(item);
    await refreshCounts();
  }

  /// Ends when every entry that can be sent now has been. Photos are large
  /// and go by themselves after that; only with [force] they are waited for,
  /// and what was refused is tried again. With [early], when the internet is
  /// back, nothing waits for its next turn.
  Future<void> flush({bool force = false, bool early = false}) async {
    if (!_mine) return;
    if (_running != null) {
      _again = true;
      _force = _force || force;
      _early = _early || early;
      await _running;
    } else {
      _force = force;
      _early = early;
      await (_running = _flush());
    }
    if (!force) return unawaited(_sendPhotos(early));
    await _photoRun;
    await _sendPhotos(true);
  }

  Future<void>? _photoRun;
  Future<void> _sendPhotos(bool now) => _photoRun ??= () async {
        try {
          if (_mine && await LocalDb.hasPhotos(owner)) {
            await _round(now, photos: true);
            await refreshCounts();
          }
        } catch (_) {
          // Tried again with the next round.
        } finally {
          _photoRun = null;
        }
      }();

  Future<void>? _running;
  bool _force = false, _early = false;

  Future<void> _flush() async {
    notifyListeners();
    try {
      do {
        _again = false;
        final all = _force;
        final now = all || _early;
        _force = _early = false;
        if (all) await LocalDb.resetFailedMutations(owner);
        await _round(now);
      } while (_again && _mine);
    } finally {
      _running = null;
      await refreshCounts();
    }
  }

  Future<void> _round(bool force, {bool photos = false}) async {
    for (final m in await LocalDb.mutations(owner)) {
      if (!_mine) return;
      if ((m['entity_type'] == _photo) != photos) continue;
      final id = '${m['id']}';
      if (m['status'] == 'needs_attention' || _held.contains(id)) continue;
      final next = DateTime.tryParse('${m['next_retry_at']}');
      if (!force && next != null && next.isAfter(DateTime.now())) continue;
      // As it is now: an earlier one may have changed it.
      final item = await LocalDb.mutation(id);
      if (item == null || await _mustWait(item)) continue;
      final r = await _send(item);
      if (r.kept && _stopped) return;
    }
  }

  /// The server cannot be reached or does not know this person any more.
  bool _stopped = false;

  static final _localRide = RegExp(r'\{\{RIDE_ID:([^}]+)\}\}');

  /// Trips go in the order they were made: a late start would otherwise close
  /// the trip that came after it.
  Future<bool> _mustWait(Map item) async =>
      '${item['entity_type']}'.startsWith('ride_') &&
      await LocalDb.hasEarlierTrip(owner, item);

  Future<Map<String, dynamic>?> _bodyOf(Map item) async {
    final text = item['body_json'] as String?;
    if (text == null) return {};
    final open = await Vault.open(text);
    return open == null ? null : jsonDecode(open) as Map<String, dynamic>;
  }

  Future<Outcome> _send(Map<String, dynamic> item) async {
    final id = '${item['id']}';
    if (!_busy.add(id)) return const Outcome(kept: true);
    try {
      return await _sendOnce(item);
    } finally {
      _busy.remove(id);
    }
  }

  Future<Outcome> _sendOnce(Map<String, dynamic> item) async {
    _stopped = false;
    final id = '${item['id']}', type = '${item['entity_type']}';
    var path = '${item['path']}';
    final local = _localRide.firstMatch(path);
    if (local != null) {
      final ride = await LocalDb.ride(local[1]!);
      final serverId = ride?['server_id']?.toString() ?? '';
      if (serverId.isEmpty) return const Outcome(kept: true);
      path = path.replaceAll(local[0]!, serverId);
    }
    var body = await _bodyOf(item);
    if (body == null) {
      await _later(item, 'This entry cannot be read on this phone any more.',
          stop: true);
      return const Outcome(kept: true);
    }

    var lost = 0;
    final files = [
      for (final f in (jsonDecode('${item['files_json'] ?? '[]'}') as List))
        PendingFile.fromJson(f as Map)
    ];
    if (type == _photo) return _sendPhoto(item, files.single);

    // The server names a photo after its id, so the entry can go first with
    // the name in it and the photo follows. Only a report is checked for its
    // photos when it arrives.
    final later = <(PendingFile, String)>[
      if (type != 'report')
        for (final f in files)
          if (await _nameOf(f) case final String key) (f, key)
    ];
    for (final (f, key) in later) {
      await LocalDb.putMutation(await row(
          id: 'photo_${f.id}',
          type: _photo,
          path: '/api/media/upload',
          body: const {},
          files: [f]));
      // It can be looked at on this phone before it is up.
      await PhotoStore.keep(owner, key, await File(f.path).readAsBytes());
      body = _swap(body, f.token, key) as Map<String, dynamic>;
      files.remove(f);
    }
    if (later.isNotEmpty) {
      final now = {
        'body_json': await Vault.seal(jsonEncode(body)),
        'files_json': jsonEncode([for (final f in files) f.toJson()]),
      };
      await LocalDb.updateMutation(id, now);
      // The photos are not this entry's to clean up any more.
      item = {...item, ...now};
    }
    while (files.isNotEmpty) {
      final f = files.first;
      final up = await File(f.path).exists()
          ? await api.upload(File(f.path), f.category,
              bikeId: f.bikeId, uploadId: f.id)
          : ApiResult(410, false, const {});
      if (_isTemporary(up)) return _keep(item, up);
      if (!up.ok) lost++;
      body = _swap(body, f.token, up.ok ? up.data['key'] : null)
          as Map<String, dynamic>;
      files.removeAt(0);
      await LocalDb.updateMutation(id, {
        'body_json': await Vault.seal(jsonEncode(body)),
        'files_json': jsonEncode([for (final f in files) f.toJson()]),
      });
      await _drop(f);
    }

    final r = await api.send('${item['method']}', path,
        body: body, idemKey: '${item['idem_key'] ?? id}');
    if (r.ok) {
      final ride = item['entity_id']?.toString();
      if (ride != null && type.startsWith('ride_')) {
        final serverId = (r.data['ride'] as Map?)?['id']?.toString();
        await LocalDb.updateLocalRide(ride, {
          if (type == 'ride_start' && serverId != null) 'server_id': serverId,
          'sync_status': type == 'ride_close' ? 'synced' : 'open',
        });
      }
      await _done(item);
      return Outcome(sent: true, data: r.data, lostPhotos: lost);
    }
    if (_isTemporary(r)) return _keep(item, r);
    if (_watched.contains(id)) {
      await LocalDb.markMutationDone(id);
      for (final (f, _) in later) {
        await discard('photo_${f.id}');
      }
      return Outcome(error: r.error, data: r.data);
    }
    await _later(item, r.error, stop: true);
    return Outcome(kept: true, error: r.error, data: r.data);
  }

  static const _photo = 'photo';

  Future<Outcome> _sendPhoto(Map<String, dynamic> item, PendingFile f) async {
    final up = await File(f.path).exists()
        ? await api.upload(File(f.path), f.category,
            bikeId: f.bikeId, uploadId: f.id)
        : ApiResult(410, false, const {});
    if (_isTemporary(up)) return _keep(item, up);
    if (up.ok || up.status == 410) {
      await _done(item);
      return Outcome(sent: true, lostPhotos: up.ok ? 0 : 1);
    }
    await _later(item, up.error, stop: true);
    return Outcome(kept: true, error: up.error);
  }

  static final _uuid = RegExp(r'^[0-9a-f-]{36}$');

  /// The name the server will give a photo (see /api/media/upload), or null
  /// when only the server can say.
  static Future<String?> _nameOf(PendingFile f) async {
    if (!_uuid.hasMatch(f.id) || !RegExp(r'^[a-z_]+$').hasMatch(f.category)) {
      return null;
    }
    try {
      final file = await File(f.path).open();
      final List<int> b;
      try {
        b = await file.read(16);
      } finally {
        await file.close();
      }
      final text = String.fromCharCodes(b);
      final end = text.startsWith('\xff\xd8\xff')
          ? 'jpg'
          : text.startsWith('\x89PNG\r\n\x1a\n')
              ? 'png'
              : text.startsWith(RegExp('RIFF....WEBP', dotAll: true))
                  ? 'webp'
                  : text.startsWith('%PDF-')
                      ? 'pdf'
                      : null;
      return end == null ? null : '${f.category}/${f.id}.$end';
    } catch (_) {
      return null;
    }
  }

  /// Nothing is wrong with the entry itself.
  static bool _isTemporary(ApiResult r) =>
      !r.ok &&
      (r.isOffline ||
          r.status >= 500 ||
          const [401, 408, 425, 429, 499].contains(r.status));

  Future<Outcome> _keep(Map<String, dynamic> item, ApiResult r) async {
    _stopped = r.isOffline || r.status == 401 || r.status == 499;
    await _later(item, r.error, offline: r.isOffline);
    return Outcome(kept: true, error: r.error);
  }

  Future<void> _later(Map<String, dynamic> item, String error,
      {bool stop = false, bool offline = false}) async {
    final attempts = ((item['attempts'] as int?) ?? 0) + 1;
    // 15 s, 30 s … up to half an hour, spread so phones do not come together.
    // Without internet, a minute: it can be back at any time.
    final wait =
        min(offline ? 60 : 1800, 15 * pow(2, min(attempts - 1, 7)).toInt());
    final at = DateTime.now()
        .toUtc()
        .add(Duration(seconds: wait + Random().nextInt(wait ~/ 4 + 1)));
    await LocalDb.updateMutation('${item['id']}', {
      'status': stop ? 'needs_attention' : 'retry',
      'attempts': attempts,
      'last_error': error,
      'next_retry_at': at.toIso8601String(),
    });
  }

  Future<void> _done(Map<String, dynamic> item) async {
    await LocalDb.markMutationDone('${item['id']}');
    for (final f in jsonDecode('${item['files_json'] ?? '[]'}') as List) {
      await _drop(PendingFile.fromJson(f as Map));
    }
  }

  static Object? _swap(Object? v, String token, Object? key) => switch (v) {
        String s when s == token => key,
        Map m => <String, dynamic>{
            for (final e in m.entries) '${e.key}': _swap(e.value, token, key)
          },
        List l => [for (final x in l) _swap(x, token, key)],
        _ => v,
      };

  // ---------- Photos ----------
  static Future<Directory> _folder() async => Directory(
          '${(await getApplicationSupportDirectory()).path}/waiting_photos')
      .create(recursive: true);

  /// The camera's own file can be cleaned up by Android at any time.
  static Future<PendingFile> _adopt(PendingFile f) async {
    final dir = await _folder();
    if (f.path.startsWith(dir.path) || !await File(f.path).exists()) return f;
    final end = f.path.contains('.') ? f.path.split('.').last : 'jpg';
    final copy = await File(f.path).copy('${dir.path}/${f.id}.$end');
    return PendingFile(f.id, copy.path, f.category, f.bikeId);
  }

  static Future<void> _drop(PendingFile f) async {
    try {
      if (f.path.startsWith((await _folder()).path))
        await File(f.path).delete();
    } catch (_) {}
  }
}
