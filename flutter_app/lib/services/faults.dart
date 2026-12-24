import 'dart:async';
import 'dart:convert';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Tells My Bike what broke, in which version and on which kind of phone.
/// Whatever could name someone is taken out here first, and once more on the
/// server. It is sent without the account.
class Faults {
  static const _phone = MethodChannel('com.mybike.my_bike/updater');
  static const _names = MethodChannel('com.mybike.my_bike/gps');
  static const _waits = 'mb_faults', _off = 'mb_faults_off';
  static const _most = 10;

  /// Replaced in tests.
  static http.Client Function() newClient = http.Client.new;
  static final on = ValueNotifier(true);
  static final _new = <Map<String, dynamic>>[];
  static Future<void> _turn = Future.value();
  static String _to = '';

  /// Before the first picture is drawn.
  static void listen() {
    final before = FlutterError.onError;
    FlutterError.onError = (d) {
      before?.call(d);
      // A photo that did not load, or words that did not fit, break nothing.
      if (d.silent || d.library == 'image resource service') return;
      note(d.exception, d.stack);
    };
    PlatformDispatcher.instance.onError = (e, s) {
      note(e, s);
      return false;
    };
  }

  /// No connection is not a fault of the app.
  static bool _everyday(Object e) =>
      e is TimeoutException ||
      RegExp(r'^(Socket|Handshake|Client|Http|WebSocket|Tls|Network)\w*Exception')
          .hasMatch('${e.runtimeType}') ||
      '$e'.startsWith('A RenderFlex overflowed');

  static void note(Object error, StackTrace? stack) {
    if (!on.value || _everyday(error)) return;
    final said = scrub('${error.runtimeType}: $error');
    final trace = scrub('$stack').split('\n').take(18).join('\n');
    for (final f in _new) {
      if (f['error'] == _short(said) && f['stack'] == trace) {
        f['n'] = (f['n'] as int) + 1;
        return;
      }
    }
    if (_new.length >= _most) return;
    _new.add({'kind': 'dart', 'error': _short(said), 'stack': trace, 'n': 1});
    unawaited(_after(_keep));
  }

  static String _short(String s) => s.length > 400 ? s.substring(0, 400) : s;

  /// One after the other, so that nothing is written over.
  static Future<void> _after(Future<void> Function() work) =>
      _turn = _turn.then((_) => work()).catchError((_) {});

  /// So that it is still known after the app has closed.
  static Future<void> _keep() async {
    if (_new.isEmpty) return;
    final fresh = List.of(_new);
    _new.clear();
    final prefs = await SharedPreferences.getInstance();
    final all = [..._saved(prefs), ...await _signed(fresh)];
    await prefs.setString(_waits, jsonEncode(all.take(_most).toList()));
  }

  static List _saved(SharedPreferences prefs) {
    try {
      return jsonDecode(prefs.getString(_waits) ?? '[]') as List;
    } catch (_) {
      return const [];
    }
  }

  /// With the version it happened in, which can be another one by the time
  /// it is sent.
  static Future<List<Map<String, dynamic>>> _signed(List<Map> faults) async {
    var version = '', device = '';
    try {
      version = (await PackageInfo.fromPlatform()).version;
      device = await _names.invokeMethod<String>('deviceName') ?? '';
    } catch (_) {}
    return [
      for (final f in faults)
        {...f.cast<String, dynamic>(), 'version': version, 'device': device}
    ];
  }

  /// Once the app is open: sends what waits, also why Android closed it.
  static Future<void> start(String server) async {
    _to = server;
    final prefs = await SharedPreferences.getInstance();
    on.value = prefs.getBool(_off) != true;
    await _after(() async {
      Map? phone;
      try {
        phone = await _phone.invokeMethod<Map>('faults');
      } catch (_) {}
      final native = [
        for (final f in (phone?['faults'] as List?) ?? const [])
          if (f is Map)
            {
              'kind': '${f['kind']}',
              'error': _short(scrub('${f['error']}')),
              'stack': scrub('${f['stack']}'),
              'n': 1
            }
      ];
      if (!on.value) return;
      _new.addAll(native.take(_most));
      await _keep();
      await _send(prefs, '${phone?['android'] ?? ''}');
    });
  }

  static Future<void> _send(SharedPreferences prefs, String android) async {
    final all = _saved(prefs);
    if (all.isEmpty || _to.isEmpty) return;
    final client = newClient();
    try {
      final r = await client
          .post(Uri.parse('$_to/api/faults'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'faults': [
                  for (final f in all) {...f as Map, 'android': android}
                ]
              }))
          .timeout(const Duration(seconds: 20));
      if (r.statusCode == 200) await prefs.remove(_waits);
    } catch (_) {
      // Another time.
    } finally {
      client.close();
    }
  }

  static Future<void> choose(bool yes) async {
    on.value = yes;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_off, !yes);
    if (!yes) {
      _new.clear();
      await prefs.remove(_waits);
    }
  }

  /// Addresses, places, long numbers and what stands in quotes.
  static String scrub(String text) => text
      .replaceAll(RegExp(r'[\w.+-]+@[\w-]+\.[\w.]+'), '<email>')
      .replaceAll(
          RegExp(r'''\b(https?|content|file)://[^\s)'"]+''',
              caseSensitive: false),
          '<link>')
      .replaceAll(RegExp(r'''/(data|storage|sdcard)/[^\s:)'"]+'''), '<path>')
      .replaceAll(RegExp(r'''"[^"\n]{0,400}"|'[^'\n]{12,400}[']'''), '<text>')
      .replaceAll(RegExp(r'-?\d+\.\d{3,}'), '<n>')
      .replaceAll(RegExp(r'\b\+?\d[\d -]{6,}\d\b'), '<n>');
}
