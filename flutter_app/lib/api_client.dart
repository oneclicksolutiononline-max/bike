import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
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
  /// The server numbers every change of this person's records. The tag holds
  /// that number, the date in India and the server version; an answer is
  /// right as long as its tag is the newest one.
  String? _tag;
  final Map<String, ({String tag, Map<String, dynamic> data})> _kept = {};
  final Map<String, Future<ApiResult>> _flying = {};

  static String _today() => DateTime.now()
      .toUtc()
      .add(const Duration(hours: 5, minutes: 30))
      .toIso8601String()
      .substring(0, 10);

  /// Returns true when [tag] is newer than what was known.
  bool _note(String? tag) {
    if (tag == null || tag == _tag) return false;
    final a = _tag?.split('.'), b = tag.split('.');
    // An answer that was slow on its way must not turn the clock back.
    if (a != null &&
        a.last == b.last &&
        (int.tryParse(b.first) ?? 0) < (int.tryParse(a.first) ?? 0)) {
      return false;
    }
    _tag = tag;
    return true;
  }

  /// Whether the newest tag is surely the newest: the server says so the
  /// moment something changes, for as long as the live connection is up.
  bool get _sure =>
      _live != null && _tag != null && _tag!.split('.')[1] == _today();

  void _forget() {
    _kept.clear();
    _tag = null;
  }

  // ---------- Live connection ----------
  WebSocket? _live;
  Timer? _again;
  int _tries = 0;
  VoidCallback? _onChange;
  bool get isLive => _live != null;

  /// Calls [onChange] when records change anywhere, until [disconnect].
  void connect(VoidCallback onChange) {
    _onChange = onChange;
    _again?.cancel();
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
    if (_onChange == null || !hasSession) return;
    try {
      final ws = await WebSocket.connect(
          '${baseUrl.replaceFirst('http', 'ws')}/api/live',
          headers: {'Cookie': _cookie!}).timeout(const Duration(seconds: 12));
      if (_onChange == null || _live != null) {
        unawaited(ws.close());
        return;
      }
      ws.pingInterval = const Duration(seconds: 40);
      ws.listen((m) {
        _tries = 0;
        _live = ws;
        if (_note('$m')) _onChange?.call();
      }, onDone: () => _lost(ws), onError: (Object _) => _lost(ws));
    } catch (_) {
      _lost(null);
    }
  }

  void _lost(WebSocket? ws) {
    if (ws != null && _live != null && _live != ws) return;
    _live = null;
    if (_onChange == null) return;
    _again?.cancel();
    _tries++;
    _again = Timer(Duration(seconds: (2 << _tries.clamp(0, 5))), _open);
  }

  Future<void> init() async {
    _cookie = await SecureSession.loadCookie();
  }

  Future<void> _saveCookie(http.Response res) async {
    final setCookie = res.headers['set-cookie'];
    if (setCookie != null && setCookie.isNotEmpty) {
      final pair = setCookie.split(';').first.trim();
      if (_cookie == null) _forget();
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
    final h = <String, String>{};
    if (jsonBody) h['Content-Type'] = 'application/json';
    if (_cookie != null && _cookie!.isNotEmpty) h['Cookie'] = _cookie!;
    if (idemKey != null && idemKey.isNotEmpty) h['X-Idempotency-Key'] = idemKey;
    return h;
  }

  String mediaUrl(String key) =>
      '$baseUrl/api/media/${Uri.encodeComponent(key)}';
  Map<String, String> mediaHeaders() => _headers();

  /// Reads [path]. With a [cacheKey] the answer is kept on the phone and used
  /// again until the server says that something changed.
  Future<ApiResult> get(String path, {String? cacheKey}) {
    if (cacheKey == null) return _read(path, null);
    return _flying[path] ??= _read(path, cacheKey).whenComplete(() {
      // Not returned: whenComplete would wait for it, and it is this very read.
      _flying.remove(path);
    });
  }

  /// What was kept for [cacheKey] the last time, right or not.
  Future<ApiResult?> kept(String cacheKey) async {
    final old = await LocalDb.readCache(cacheKey).catchError((_) => null);
    return old == null
        ? null
        : ApiResult(
            200,
            true,
            old
              ..remove(_tagField)
              ..remove(_pathField),
            fromCache: true);
  }

  static const _tagField = '_tag', _pathField = '_path';

  Future<ApiResult> _read(String path, String? cacheKey) async {
    var have = _kept[path];
    if (have == null && cacheKey != null) {
      final old = await LocalDb.readCache(cacheKey).catchError((_) => null);
      if (old != null && old[_tagField] is String && old[_pathField] == path) {
        have = (
          tag: old[_tagField] as String,
          data: old
            ..remove(_tagField)
            ..remove(_pathField)
        );
      }
    }
    if (have != null && _sure && have.tag == _tag) {
      return ApiResult(200, true, have.data);
    }
    try {
      final res = await http.get(Uri.parse('$baseUrl$path'), headers: {
        ..._headers(),
        if (have != null) 'If-None-Match': have.tag,
      }).timeout(const Duration(seconds: 12));
      isOffline = false;
      final tag = res.headers['etag'];
      _note(tag);
      if (res.statusCode == 304 && have != null) {
        lastSyncAt = DateTime.now();
        _kept[path] = have;
        return ApiResult(200, true, have.data);
      }
      final data = _decode(res.body);
      if (res.statusCode == 200) {
        lastSyncAt = DateTime.now();
        if (tag != null) _kept[path] = (tag: tag, data: data);
        if (cacheKey != null) {
          // Saving must neither delay nor fail the answer.
          unawaited(LocalDb.writeCache(cacheKey, {
            ...data,
            if (tag != null) ...{_tagField: tag, _pathField: path},
          }).catchError((_) {}));
        }
      }
      return ApiResult(
          res.statusCode, res.statusCode >= 200 && res.statusCode < 300, data);
    } catch (_) {
      isOffline = true;
      if (cacheKey != null) {
        final old = await kept(cacheKey);
        if (old != null) return old;
      }
      return ApiResult(0, false, {
        'ok': false,
        'offline': true,
        'error': 'Offline — check internet connection.'
      });
    }
  }

  Future<ApiResult> send(String method, String path,
      {Map<String, dynamic>? body, String? idemKey}) async {
    try {
      final uri = Uri.parse('$baseUrl$path');
      final headers = _headers(jsonBody: body != null, idemKey: idemKey);
      late http.Response res;
      final encoded = body != null ? jsonEncode(body) : null;
      if (method == 'POST') {
        res = await http
            .post(uri, headers: headers, body: encoded)
            .timeout(const Duration(seconds: 25));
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
      await _saveCookie(res);
      _note(res.headers['x-data-tag']);
      if (res.statusCode >= 200 && res.statusCode < 300)
        lastSyncAt = DateTime.now();
      return ApiResult(res.statusCode,
          res.statusCode >= 200 && res.statusCode < 300, _decode(res.body));
    } catch (_) {
      isOffline = true;
      return ApiResult(0, false, {
        'ok': false,
        'offline': true,
        'error': 'Network unavailable. Saved safely on phone.'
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
      await _saveCookie(res);
      _note(res.headers['x-data-tag']);
      return ApiResult(res.statusCode,
          res.statusCode >= 200 && res.statusCode < 300, _decode(res.body));
    } catch (_) {
      isOffline = true;
      return ApiResult(0, false, {
        'ok': false,
        'offline': true,
        'error': 'Network unavailable. Retry later.'
      });
    }
  }

  Future<String?> uploadFile(File file, String category,
      {String? bikeId}) async {
    final req =
        http.MultipartRequest('POST', Uri.parse('$baseUrl/api/media/upload'));
    req.headers.addAll(_headers());
    req.fields['category'] = category;
    if (bikeId != null) req.fields['bike_id'] = bikeId;
    req.files.add(await http.MultipartFile.fromPath('file', file.path));
    final streamed = await req.send().timeout(const Duration(seconds: 30));
    final res = await http.Response.fromStream(streamed);
    final data = _decode(res.body);
    if (res.statusCode >= 200 && res.statusCode < 300) {
      _note(res.headers['x-data-tag']);
      return data['key'] as String?;
    }
    throw Exception(data['error'] ?? 'Upload failed');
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
  ApiResult(this.status, this.ok, this.data, {this.fromCache = false});
  String get error => (data['error'] ?? 'Something went wrong').toString();
  bool get needsAuth => status == 401 && data['needs_auth'] == true;
  bool get isOffline => status == 0 || data['offline'] == true;
  bool get isConflict => status == 409 && data['conflict'] == true;
}
