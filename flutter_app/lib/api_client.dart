import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'data/answer_cache.dart';
import 'data/local_db.dart';
import 'services/secure_session.dart';

/// Shared Cloudflare Workers backend client with Android Keystore-backed session
/// and owner-scoped offline SQLite cache.
class BikeApi {
  static const String _home =
      'https://bike-api.oneclicksolution-online.workers.dev';

  final String baseUrl;
  BikeApi({String server = _home}) : baseUrl = server;

  String? _cookie;
  bool isOffline = false;
  DateTime? lastSyncAt;

  // ---------- What the phone already has ----------
  @visibleForTesting
  final cache = AnswerCache();
  final Map<String, Future<ApiResult>> _flying = {};

  /// Rises when someone signs in or out. Whatever was asked before belongs to
  /// another session and is dropped.
  int _session = 0;
  DateTime? _checkedAt;

  /// The server tells about a change the moment it happens, for as long as
  /// the live connection is up; without one, right after a check.
  bool get _wouldKnow =>
      _live != null ||
      (_checkedAt != null &&
          DateTime.now().difference(_checkedAt!).inSeconds < 5);

  void _forget() {
    _session++;
    _flying.clear();
    _checkedAt = null;
    cache.clear();
    final ws = _live;
    _live = null;
    unawaited(ws?.close());
  }

  /// The records are other ones now; the session goes on.
  void forgetAnswers() {
    _flying.clear();
    _checkedAt = null;
    cache.clear();
  }

  /// Own changes are known from their answer, before anyone else is told.
  void _noteOwn(Map<String, String> headers) {
    final news = headers['x-news'];
    if (news == null) return;
    final n = News.fromJson(jsonDecode(news));
    if (n != null) cache.hear(n);
  }

  /// Rise when the admin changed what this person may do, and when there are
  /// new numbers for the admin's pages.
  final plansChanged = ValueNotifier(0), adminNews = ValueNotifier(0);
  void _alsoTell(News n) {
    if (n.changed?.contains('-|plan|') ?? true) plansChanged.value++;
    if (n.changed?.contains('-|admin|') ?? false) adminNews.value++;
  }

  /// Asks which records changed since the last time, not for the records.
  /// Used when there is no live connection. Returns null when it cannot be
  /// reached, otherwise whether anything changed.
  Future<bool?> check() async {
    final session = _session;
    final r = await _read('/api/sync?since=${cache.rev ?? ''}'
        '&version=${cache.version ?? ''}');
    if (session != _session || !r.ok) return null;
    final n = News.fromJson(r.data);
    if (n == null) return null;
    _checkedAt = DateTime.now();
    final news = cache.hear(n).news;
    if (news) _alsoTell(n);
    return news;
  }

  // ---------- Live connection ----------
  WebSocket? _live;
  bool _opening = false;
  Timer? _again;
  int _tries = 0;
  VoidCallback? _onChange;

  /// Called when the live connection is up again.
  VoidCallback? onBack;
  bool get isLive => _live != null;

  /// Keeps one live connection and calls [onChange] when records change
  /// anywhere, until [disconnect].
  void connect(VoidCallback onChange) {
    _onChange = onChange;
    _again?.cancel();
    _tries = 0;
    if (_live == null) unawaited(_open());
  }

  void disconnect() {
    _onChange = null;
    _again?.cancel();
    final ws = _live;
    _live = null;
    unawaited(ws?.close());
  }

  Future<void> _open() async {
    if (_opening || _onChange == null || !hasSession) return;
    _opening = true;
    final session = _session;
    WebSocket? ws;
    try {
      final url = '${baseUrl.replaceFirst('http', 'ws')}/api/live?v=2'
          '&since=${cache.rev ?? ''}&version=${cache.version ?? ''}';
      ws = await WebSocket.connect(url, headers: {'Cookie': _cookie!})
          .timeout(const Duration(seconds: 12));
    } catch (_) {
      // Tried again below.
    } finally {
      _opening = false;
    }
    if (_onChange == null || session != _session) {
      unawaited(ws?.close());
      // A new session began meanwhile and still needs its own.
      if (_onChange != null) unawaited(_open());
      return;
    }
    if (ws == null) return _lost(null);
    // A connection that went silent is noticed within two of these.
    ws.pingInterval = const Duration(seconds: 20);
    ws.listen((m) => _hear(ws!, m),
        onDone: () => _lost(ws), onError: (Object _) => _lost(ws));
  }

  void _hear(WebSocket ws, Object? message) {
    if (_onChange == null || (_live != null && _live != ws)) return;
    News? n;
    try {
      n = News.fromJson(jsonDecode('$message'));
    } catch (_) {}
    if (n == null) return;
    // The first message says everything that was missed.
    final back = _live == null;
    _live = ws;
    _tries = 0;
    final heard = cache.hear(n);
    if (heard.news) _alsoTell(n);
    if (heard.gap) unawaited(check().then((_) => _onChange?.call()));
    if (heard.news) {
      _onChange?.call();
    } else if (back) {
      onBack?.call();
    }
  }

  void _lost(WebSocket? ws) {
    if (ws != null && _live != null && _live != ws) return;
    _live = null;
    if (_onChange == null) return;
    // Signed out everywhere: the next read says so.
    if (ws?.closeCode == 4001) return _onChange!();
    _again?.cancel();
    // 2 s, 4 s … about a minute, spread so phones do not come all at once.
    final wait = 1000 << (++_tries).clamp(1, 6);
    _again = Timer(
        Duration(milliseconds: wait + Random().nextInt(wait ~/ 2)), _open);
  }

  /// Shown in the list of signed-in phones.
  String _device = '';

  Future<void> init() async {
    _cookie = await SecureSession.loadCookie();
    try {
      _device = (await const MethodChannel('com.mybike.my_bike/gps')
                  .invokeMethod<String>('deviceName') ??
              '')
          .replaceAll(RegExp('[^ -~]'), '');
    } catch (_) {}
  }

  /// Gives a phone in use a new token now and then. The account stays the
  /// same, so everything that is on its way stays valid.
  Future<void> renewSession() async {
    final old = _cookie, session = _session;
    if (old == null || SecureSession.isFresh(old)) return;
    try {
      final res = await http
          .post(Uri.parse('$baseUrl/api/auth/refresh'),
              headers: _headers(jsonBody: true), body: '{}')
          .timeout(const Duration(seconds: 20));
      final pair = res.headers['set-cookie']?.split(';').first.trim();
      if (res.statusCode != 200 || pair == null || session != _session) return;
      _cookie = pair;
      await SecureSession.saveCookie(pair);
    } catch (_) {
      // The old one still works; tried again the next time.
    }
  }

  Future<void> _saveCookie(http.Response res) async {
    final setCookie = res.headers['set-cookie'];
    if (setCookie != null && setCookie.isNotEmpty) {
      final pair = setCookie.split(';').first.trim();
      // Someone signed in: nothing of an earlier session may be shown.
      if (pair != _cookie) _forget();
      _cookie = pair;
      await SecureSession.saveCookie(pair);
    }
  }

  Future<void> clearSession() async {
    disconnect();
    _forget();
    _cookie = null;
    await SecureSession.clearCookie();
  }

  @visibleForTesting
  void useSession(String cookie) => _cookie = cookie;

  bool get hasSession => _cookie != null && _cookie!.isNotEmpty;

  Map<String, String> _headers({bool jsonBody = false, String? idemKey}) {
    final h = <String, String>{'X-Sync': '2'};
    if (_device.isNotEmpty) h['X-Device'] = _device;
    if (jsonBody) h['Content-Type'] = 'application/json';
    if (_cookie != null && _cookie!.isNotEmpty) h['Cookie'] = _cookie!;
    if (idemKey != null && idemKey.isNotEmpty) h['X-Idempotency-Key'] = idemKey;
    return h;
  }

  String mediaUrl(String key) =>
      '$baseUrl/api/media/${Uri.encodeComponent(key)}';
  Map<String, String> mediaHeaders() => _headers();

  /// The bytes of a photo; see `MediaImage`, which keeps them on the phone.
  Future<Uint8List> photo(String key) async {
    final res = await http
        .get(Uri.parse(mediaUrl(key)), headers: mediaHeaders())
        .timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
    return res.bodyBytes;
  }

  /// Reads [path]. With a [cacheKey] the answer is kept on the phone and used
  /// again until something it was made from changes.
  Future<ApiResult> get(String path, {String? cacheKey}) {
    if (cacheKey == null) return _read(path);
    final have = cache[path];
    if (have != null && _wouldKnow && cache.isCurrent(have)) {
      return Future.value(ApiResult(200, true, have.data));
    }
    final known = _flying[path];
    if (known != null) return known;
    late final Future<ApiResult> asked;
    asked = _keep(path, cacheKey).whenComplete(() {
      if (identical(_flying[path], asked)) _flying.remove(path);
    });
    return _flying[path] = asked;
  }

  /// What was kept for [cacheKey] the last time, right or not.
  Future<ApiResult?> kept(String cacheKey) async {
    final old = await LocalDb.readCache(cacheKey).catchError((_) => null);
    if (old == null) return null;
    return ApiResult(200, true, Answer.fromJson(old)?.data ?? old,
        fromCache: true);
  }

  Future<ApiResult> _keep(String path, String cacheKey) async {
    final session = _session, owner = LocalDb.owner;
    var have = cache[path];
    if (have == null) {
      final old = await LocalDb.readCache(cacheKey, ownerId: owner)
          .catchError((_) => null);
      if (session != _session) return ApiResult.dropped();
      if (old?['path'] == path) have = Answer.fromJson(old!);
      if (have != null) {
        cache.put(path, have);
        // Nothing changed while the app was closed.
        if (_wouldKnow && cache.isCurrent(have)) {
          return ApiResult(200, true, have.data);
        }
      }
    }
    for (var tries = 0;; tries++) {
      final r = await _read(path, have: have);
      if (session != _session) return ApiResult.dropped();
      final now = r.answer;
      if (now == null) {
        // Answers that are different each time are only kept for offline use.
        if (r.ok) _save(cacheKey, r.data, owner);
        // Out of reach: what is on the phone, marked as such.
        return r.isOffline ? await kept(cacheKey) ?? r : r;
      }
      final use = cache.put(path, now);
      // Something changed while the answer was on its way.
      if (tries < 2 && cache.isOutdated(use)) {
        have = use;
        continue;
      }
      if (!identical(use.data, have?.data) || tries > 0) {
        _save(cacheKey, {...use.toJson(), 'path': path}, owner);
      }
      return ApiResult(200, true, use.data);
    }
  }

  /// Saving must neither delay nor fail the answer.
  void _save(String key, Map<String, dynamic> data, String owner) => unawaited(
      LocalDb.writeCache(key, data, ownerId: owner).catchError((_) {}));

  Future<ApiResult> _read(String path, {Answer? have}) async {
    try {
      final res = await http.get(Uri.parse('$baseUrl$path'), headers: {
        ..._headers(),
        if (have != null) 'If-None-Match': have.tag,
      }).timeout(const Duration(seconds: 12));
      isOffline = false;
      final h = res.headers;
      final tag = h['etag'], rev = int.tryParse(h['x-rev'] ?? '');
      final deps = h['x-deps']?.split(' ');
      final whole = tag != null && rev != null && deps != null;
      if (res.statusCode == 304 && have != null) {
        lastSyncAt = DateTime.now();
        return ApiResult(200, true, have.data,
            answer:
                whole ? Answer(tag, rev, deps, have.data, have.size) : have);
      }
      var data = _decode(res.body);
      final ok = res.statusCode >= 200 && res.statusCode < 300;
      if (!ok) return ApiResult(res.statusCode, false, data);
      lastSyncAt = DateTime.now();
      var size = res.body.length;
      if (h['x-change-of'] != null) {
        if (have == null || h['x-change-of'] != have.tag)
          return await _read(path);
        try {
          data = applyChange(have.data, data)! as Map<String, dynamic>;
          size += have.size;
        } catch (_) {
          return await _read(path);
        }
      }
      return ApiResult(res.statusCode, true, data,
          answer: whole ? Answer(tag, rev, deps, data, size) : null);
    } catch (_) {
      isOffline = true;
      return ApiResult(0, false, {
        'ok': false,
        'offline': true,
        'error': 'Offline — check internet connection.'
      });
    }
  }

  Future<ApiResult> send(String method, String path,
      {Map<String, dynamic>? body,
      String? idemKey,
      Duration timeout = const Duration(seconds: 25)}) async {
    final session = _session;
    try {
      final uri = Uri.parse('$baseUrl$path');
      final headers = _headers(jsonBody: body != null, idemKey: idemKey);
      late http.Response res;
      final encoded = body != null ? jsonEncode(body) : null;
      if (method == 'POST') {
        res = await http
            .post(uri, headers: headers, body: encoded)
            .timeout(timeout);
      } else if (method == 'PUT') {
        res = await http
            .put(uri, headers: headers, body: encoded)
            .timeout(const Duration(seconds: 20));
      } else {
        res = await http
            .delete(uri, headers: headers)
            .timeout(const Duration(seconds: 15));
      }
      isOffline = false;
      if (session != _session) return ApiResult.dropped();
      await _saveCookie(res);
      _noteOwn(res.headers);
      if (res.statusCode >= 200 && res.statusCode < 300)
        lastSyncAt = DateTime.now();
      return ApiResult(res.statusCode,
          res.statusCode >= 200 && res.statusCode < 300, _decode(res.body));
    } catch (_) {
      isOffline = true;
      return ApiResult(0, false, {
        'ok': false,
        'offline': true,
        'error': 'No internet connection. Try again.'
      });
    }
  }

  Future<ApiResult> sendWithExtraHeaders(
    String method,
    String path, {
    Map<String, dynamic>? body,
    required Map<String, String> extraHeaders,
    String? idemKey,
  }) async {
    final session = _session;
    try {
      final uri = Uri.parse('$baseUrl$path');
      final headers = {
        ..._headers(jsonBody: body != null, idemKey: idemKey),
        ...extraHeaders,
      };
      late http.Response res;
      final encoded = body != null ? jsonEncode(body) : null;
      if (method == 'POST') {
        res = await http
            .post(uri, headers: headers, body: encoded)
            .timeout(const Duration(seconds: 25));
      } else if (method == 'PUT') {
        res = await http
            .put(uri, headers: headers, body: encoded)
            .timeout(const Duration(seconds: 25));
      } else {
        res = await http
            .delete(uri, headers: headers)
            .timeout(const Duration(seconds: 15));
      }
      isOffline = false;
      if (session != _session) return ApiResult.dropped();
      await _saveCookie(res);
      _noteOwn(res.headers);
      return ApiResult(res.statusCode,
          res.statusCode >= 200 && res.statusCode < 300, _decode(res.body));
    } catch (_) {
      isOffline = true;
      return ApiResult(0, false, {
        'ok': false,
        'offline': true,
        'error': 'No internet connection. Try again.'
      });
    }
  }

  Future<String?> uploadFile(File file, String category,
      {String? bikeId, String? uploadId}) async {
    final r = await upload(file, category, bikeId: bikeId, uploadId: uploadId);
    if (r.ok) return r.data['key'] as String?;
    throw Exception(r.data['error'] ?? 'Upload failed');
  }

  final Map<String, Future<ApiResult>> _uploading = {};

  /// With an [uploadId] a photo sent twice is still one photo, and one that
  /// is on its way is not sent a second time beside it.
  Future<ApiResult> upload(File file, String category,
      {String? bikeId, String? uploadId}) {
    if (uploadId == null) return _upload(file, category, bikeId, null);
    return _uploading[uploadId] ??= _upload(file, category, bikeId, uploadId)
        // In braces: what remove() gives back is this very upload, and it
        // would wait for itself for ever.
        .whenComplete(() {
      _uploading.remove(uploadId);
    });
  }

  Future<ApiResult> _upload(
      File file, String category, String? bikeId, String? uploadId) async {
    final session = _session;
    try {
      final req =
          http.MultipartRequest('POST', Uri.parse('$baseUrl/api/media/upload'));
      req.headers.addAll(_headers());
      req.fields['category'] = category;
      if (bikeId != null) req.fields['bike_id'] = bikeId;
      if (uploadId != null) req.fields['upload_id'] = uploadId;
      req.files.add(await http.MultipartFile.fromPath('file', file.path));
      // Half a megabyte takes long where the network is weak.
      final streamed = await req.send().timeout(const Duration(minutes: 3));
      final res = await http.Response.fromStream(streamed)
          .timeout(const Duration(seconds: 15));
      if (session != _session) return ApiResult.dropped();
      final ok = res.statusCode >= 200 && res.statusCode < 300;
      if (ok) _noteOwn(res.headers);
      return ApiResult(res.statusCode, ok, _decode(res.body));
    } catch (_) {
      return ApiResult(0, false, {
        'ok': false,
        'offline': true,
        'error': 'No internet connection. Try again.'
      });
    }
  }

  Future<ApiResult> runCloudOcr(File file, String task) async {
    final bytes = await file.readAsBytes();
    final lower = file.path.toLowerCase();
    final mime = lower.endsWith('.pdf')
        ? 'application/pdf'
        : (lower.endsWith('.png') ? 'image/png' : 'image/jpeg');
    return send('POST', '/api/ai/ocr', body: {
      'task': task,
      'mime_type': mime,
      'data_base64': base64Encode(bytes),
    });
  }

  Map<String, dynamic> _decode(String raw) {
    try {
      final d = jsonDecode(raw);
      return d is Map<String, dynamic> ? d : {'data': d};
    } catch (_) {
      return {'ok': false, 'error': 'Invalid server response'};
    }
  }
}

class ApiResult {
  final int status;
  final bool ok;
  final Map<String, dynamic> data;
  final bool fromCache;
  final Answer? answer;
  ApiResult(this.status, this.ok, this.data,
      {this.fromCache = false, this.answer});

  /// The person signed out or in while it was on its way.
  ApiResult.dropped()
      : this(499, false, const {'ok': false, 'error': 'Signed out.'});
  String get error => (data['error'] ?? 'Something went wrong').toString();
  bool get needsAuth => status == 401 && data['needs_auth'] == true;
  bool get isOffline => status == 0 || data['offline'] == true;
  bool get isConflict => status == 409 && data['conflict'] == true;
}
