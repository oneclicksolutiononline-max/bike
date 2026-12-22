import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'data/local_db.dart';
import 'services/secure_session.dart';

/// Shared Cloudflare Workers backend client with Android Keystore-backed session
/// and owner-scoped offline SQLite cache.
class BikeApi {
  static const String baseUrl =
      'https://bike-api.oneclicksolution-online.workers.dev';

  String? _cookie;
  bool isOffline = false;
  DateTime? lastSyncAt;

  Future<void> init() async {
    _cookie = await SecureSession.loadCookie();
  }

  Future<void> _saveCookie(http.Response res) async {
    final setCookie = res.headers['set-cookie'];
    if (setCookie != null && setCookie.isNotEmpty) {
      final pair = setCookie.split(';').first.trim();
      _cookie = pair;
      await SecureSession.saveCookie(pair);
    }
  }

  Future<void> clearSession() async {
    _cookie = null;
    await SecureSession.clearCookie();
  }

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

  Future<ApiResult> get(String path, {String? cacheKey}) async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl$path'), headers: _headers())
          .timeout(const Duration(seconds: 12));
      isOffline = false;
      final data = _decode(res.body);
      if (res.statusCode == 200) {
        lastSyncAt = DateTime.now();
        if (cacheKey != null) {
          await LocalDb.writeCache(cacheKey, data);
        }
      }
      return ApiResult(
          res.statusCode, res.statusCode >= 200 && res.statusCode < 300, data);
    } catch (_) {
      isOffline = true;
      if (cacheKey != null) {
        final cached = await LocalDb.readCache(cacheKey);
        if (cached != null)
          return ApiResult(200, true, cached, fromCache: true);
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
