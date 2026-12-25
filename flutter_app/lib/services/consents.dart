import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../api_client.dart';
import '../data/local_db.dart';
import '../l10n/tongue.dart';
import '../screens/approval_sheet.dart';
import 'crash_help.dart';
import 'gps_warmup.dart';
import 'journeys.dart';
import 'sync_engine.dart';

/// The words of one approval.
typedef Notice = ({
  String title,
  List<({String head, String text})> parts,
  String rights,
  String complain
});

/// What the person approved, one thing at a time: asked before it is used, in
/// their language, and taken back as easily (Digital Personal Data Protection
/// Act, 2023, sections 5 and 6). Each answer is kept on the server with the
/// words that were shown (app/consents.js).
class Consents {
  /// Raised together with app/scripts/build-consents.mjs when the words change.
  static const version = '2';

  /// From which version on the words of a purpose are the ones of today. Only
  /// those whose words changed are asked again; the others started with '1'.
  static const since = {'account': 2};

  /// Whether [said] is an answer to the words of today.
  static bool today(String purpose, Object? said) {
    final n = int.tryParse('$said');
    return n != null && n >= (since[purpose] ?? 1) && n <= int.parse(version);
  }

  static const all = [
    'account',
    'location',
    'journeys',
    'photos',
    'voice',
    'ai',
    'crash'
  ];

  /// Without these there is nothing left that My Bike could do. Only they may
  /// keep it closed: what is not necessary has to stay a free choice
  /// (section 6(1) of the Act).
  static const needed = ['account', 'location'];

  static final changed = ValueNotifier(0);
  static GlobalKey<NavigatorState>? pages;
  static SyncEngine? _sync;
  static Map<String, Map> _state = {};

  /// Agreed to while there was no account yet to keep it with.
  static ({String purpose, String lang, DateTime at})? early;

  static String get _key => 'mb_consents_${LocalDb.owner}';

  static Map? of(String purpose) => _state[purpose];
  static bool has(String purpose) {
    final s = _state[purpose];
    return s?['choice'] == 'given' && today(purpose, s?['version']);
  }

  /// Not answered yet, or answered for other words.
  static bool open(String purpose) =>
      !today(purpose, _state[purpose]?['version']);

  /// Said no to what it cannot do without.
  static bool get closed => needed.any(refused);

  /// Agreed to here, and allowed in Android too.
  static Future<bool> mayOpen() async =>
      needed.every(has) && await locationAllowed();

  static Future<bool> locationAllowed() async {
    try {
      final p = await Geolocator.checkPermission();
      return p == LocationPermission.whileInUse ||
          p == LocationPermission.always;
    } on MissingPluginException {
      return true;
    }
  }

  static bool refused(String purpose) => !open(purpose) && !has(purpose);

  @visibleForTesting
  static void pretend(Iterable<String> given) => _state = {
        for (final p in given)
          p: {
            'choice': 'given',
            'version': version,
            'at': '2026-12-24T09:00:00Z'
          }
      };

  /// First what this phone knows, then what the server knows: whoever changes
  /// the phone is not asked everything again.
  static Future<void> load(BikeApi api, SyncEngine sync) async {
    _sync = sync;
    _state = {};
    final prefs = await SharedPreferences.getInstance();
    try {
      _take(jsonDecode(prefs.getString(_key) ?? '{}'));
    } catch (_) {}
    if (early case final e?) {
      early = null;
      await _say(e.purpose, 'given', lang: e.lang, at: e.at);
    }
    final ask = refresh(api);
    // Only someone who seems to have agreed to nothing has to wait for it.
    if (!has('account')) await ask;
  }

  static void _take(Object? said) {
    if (said is! Map) return;
    for (final MapEntry(:key, :value) in said.entries) {
      if (value is! Map) continue;
      final have = DateTime.tryParse('${_state[key]?['at']}');
      final at = DateTime.tryParse('${value['at']}');
      if (have == null || (at != null && at.isAfter(have))) {
        _state['$key'] = value;
      }
    }
    changed.value++;
  }

  static Future<Map<String, dynamic>?> refresh(BikeApi api) async {
    final r = await api.get('/api/consents');
    if (!r.ok || r.fromCache) return null;
    _take(r.data['state']);
    await _keep();
    return r.data;
  }

  static Future<void> _keep() async => (await SharedPreferences.getInstance())
      .setString(_key, jsonEncode(_state));

  /// Whether [purpose] may be done: asks when it was not agreed to yet.
  static Future<bool> need(String purpose, {String? hint}) async {
    if (has(purpose)) return true;
    final context = pages?.currentContext;
    if (context == null || !context.mounted) return false;
    final yes = await askApproval(context, purpose, hint: hint);
    if (yes == null) return false;
    await _say(purpose, yes ? 'given' : 'refused');
    if (!yes) await _stop(purpose);
    return yes;
  }

  static Future<void> agree(String purpose) => _say(purpose, 'given');

  /// Taken back: what it was for stops now.
  static Future<void> takeBack(String purpose, BikeApi api) async {
    await _say(purpose, 'taken_back');
    await _stop(purpose);
    if (purpose == 'crash') {
      await api.send('PUT', '/api/help', body: {'people': const []});
    }
  }

  static Future<void> _stop(String purpose) async {
    switch (purpose) {
      case 'location':
        GpsWarmup.stop();
        // My Bike is closed now, so nothing goes on behind it either.
        await Journeys().turnOff();
      case 'journeys':
        await Journeys().turnOff();
      case 'crash':
        await CrashHelp.forget();
    }
  }

  static Future<void> _say(String purpose, String choice,
      {String? lang, DateTime? at}) async {
    final now = at ?? DateTime.now();
    _state[purpose] = {
      'choice': choice,
      'version': version,
      'at': now.toUtc().toIso8601String()
    };
    changed.value++;
    await _keep();
    final id = const Uuid().v4();
    var app = '', device = '';
    try {
      app = (await PackageInfo.fromPlatform()).version;
      device = await const MethodChannel('com.mybike.my_bike/gps')
              .invokeMethod<String>('deviceName') ??
          '';
    } catch (_) {}
    // Without internet it waits with the other entries.
    await _sync?.submit(id: id, type: 'consent', path: '/api/consents', body: {
      'version': app,
      'device': device,
      'answers': [
        {
          'id': id,
          'purpose': purpose,
          'choice': choice,
          'version': version,
          'lang': lang ?? Tongue.code.value,
          'at': now.toUtc().toIso8601String(),
        }
      ]
    });
  }

  // ---------- The words ----------
  static final _words = <String, List<String>>{};
  static Future<Notice> notice(String purpose, {String? lang}) async {
    final l = lang ?? Tongue.code.value;
    _words[l] ??= (await rootBundle.loadString('assets/legal/consent/$l.txt',
            cache: false))
        .trim()
        .split('\n');
    return ready(purpose, l)!;
  }

  /// Without waiting, once the words of [lang] have been read.
  static Notice? ready(String purpose, String lang) {
    final lines = _words[lang];
    if (lines == null) return null;
    final common = <String, String>{}, own = <String, String>{};
    var here = '';
    for (final l in lines) {
      final [mark, ...rest] = l.split(' ');
      if (mark == '@') {
        common[rest.first] = rest.skip(1).join(' ');
      } else if (mark == '#') {
        here = rest.first;
        if (here == purpose) own['title'] = rest.skip(1).join(' ');
      } else if (here == purpose) {
        own[mark] = rest.join(' ');
      }
    }
    return (
      title: own['title']!,
      parts: [
        for (final k in ['data', 'use', 'who', 'without'])
          (head: common[k]!, text: own[k]!)
      ],
      rights: common['rights']!,
      complain: common['complain']!.replaceFirst('{site}', site)
    );
  }

  static const site = 'bike-api.oneclicksolution-online.workers.dev/privacy';
}
