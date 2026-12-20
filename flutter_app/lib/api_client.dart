import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Shared Cloudflare Workers backend client with instant offline cache.
class BikeApi {
  static const String baseUrl = 'https://bike-api.oneclicksolution-online.workers.dev';
  static const _cookieKey = 'mb_session_cookie';
  static const _cachePrefix = 'mb_cache_';

  String? _cookie;
  bool isOffline = false;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _cookie = prefs.getString(_cookieKey);
  }

  Future<void> _saveCookie(http.Response res) async {
    final setCookie = res.headers['set-cookie'];
    if (setCookie != null && setCookie.isNotEmpty) {
      final pair = setCookie.split(';').first.trim();
      _cookie = pair;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cookieKey, pair);
    }
  }

  Future<void> clearSession() async {
    _cookie = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_cookieKey);
  }

  Map<String, String> _headers({bool jsonBody = false, String? idemKey}) {
    final h = <String, String>{};
    if (jsonBody) h['Content-Type'] = 'application/json';
    if (_cookie != null && _cookie!.isNotEmpty) h['Cookie'] = _cookie!;
    if (idemKey != null) h['X-Idempotency-Key'] = idemKey;
    return h;
  }

  Future<Map<String, dynamic>?> _readCache(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_cachePrefix$key');
    if (raw == null) return null;
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeCache(String key, Map<String, dynamic> value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_cachePrefix$key', jsonEncode(value));
  }

  String mediaUrl(String key) => '$baseUrl/api/media/${Uri.encodeComponent(key)}';
  Map<String, String> mediaHeaders() => _headers();

  Future<ApiResult> get(String path, {String? cacheKey}) async {
    try {
      final res = await http
          .get(Uri.parse('$baseUrl$path'), headers: _headers())
          .timeout(const Duration(seconds: 12));
      isOffline = false;
      final data = _decode(res.body);
      if (res.statusCode == 200 && cacheKey != null) {
        await _writeCache(cacheKey, data);
      }
      return ApiResult(res.statusCode, res.statusCode >= 200 && res.statusCode < 300, data);
    } catch (e) {
      isOffline = true;
      if (cacheKey != null) {
        final cached = await _readCache(cacheKey);
        if (cached != null) return ApiResult(200, true, cached, fromCache: true);
      }
      return ApiResult(0, false, {'ok': false, 'error': 'Offline — check internet connection.'});
    }
  }

  Future<ApiResult> send(String method, String path, {Map<String, dynamic>? body, String? idemKey}) async {
    try {
      final uri = Uri.parse('$baseUrl$path');
      final headers = _headers(jsonBody: body != null, idemKey: idemKey);
      late http.Response res;
      final encoded = body != null ? jsonEncode(body) : null;
      if (method == 'POST') {
        res = await http.post(uri, headers: headers, body: encoded).timeout(const Duration(seconds: 25));
      } else if (method == 'PUT') {
        res = await http.put(uri, headers: headers, body: encoded).timeout(const Duration(seconds: 20));
      } else {
        res = await http.delete(uri, headers: headers).timeout(const Duration(seconds: 15));
      }
      isOffline = false;
      await _saveCookie(res);
      return ApiResult(res.statusCode, res.statusCode >= 200 && res.statusCode < 300, _decode(res.body));
    } catch (e) {
      isOffline = true;
      return ApiResult(0, false, {'ok': false, 'error': 'Network error. Please retry.'});
    }
  }

  Future<String?> uploadFile(File file, String category, {String? bikeId}) async {
    final req = http.MultipartRequest('POST', Uri.parse('$baseUrl/api/media/upload'));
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
        : lower.endsWith('.png')
            ? 'image/png'
            : 'image/jpeg';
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
}
