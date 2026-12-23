import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import '../l10n/tongue.dart';

/// A link to a vehicle that someone lent to the person with this phone.
typedef LentLink = ({String token, String? key, String? lang});

/// The one trip on a lent vehicle: asked here, kept going by Android itself
/// (LentService), also with the phone locked. Nobody has to be signed in, and
/// nothing here can end the trip.
class LentTrip {
  static const channel = MethodChannel('com.mybike.my_bike/lent');

  final String server;
  final http.Client _client;
  LentTrip(this.server, {http.Client? client})
      : _client = client ?? http.Client();

  /// The link that opened My Bike, once.
  static Future<LentLink?> take() async {
    try {
      final m = await channel.invokeMapMethod<String, dynamic>('take');
      final token = m?['token'] as String?;
      return token == null
          ? null
          : (
              token: token,
              key: m!['key'] as String?,
              lang: m['lang'] as String?
            );
    } catch (_) {
      return null;
    }
  }

  /// What Android has of the trip on this phone, or null.
  static Future<Map<String, dynamic>?> state() async {
    try {
      return await channel.invokeMapMethod<String, dynamic>('state');
    } catch (_) {
      return null;
    }
  }

  static Future<void> forget() async {
    try {
      await channel.invokeMethod('forget');
    } catch (_) {}
  }

  static String newKey() {
    final r = Random.secure();
    return [
      for (var i = 0; i < 16; i++)
        r.nextInt(256).toRadixString(16).padLeft(2, '0')
    ].join();
  }

  /// Status 0 means that there was no answer.
  Future<(int, Map<String, dynamic>)> look(String token, String key) =>
      _ask(() => _client.get(Uri.parse('$server/api/ride'),
          headers: {'X-Ride': token, 'X-Ride-Phone': key}));

  Future<(int, Map<String, dynamic>)> begin(
          String token, String key, String name, List<num?> fix) =>
      _ask(() => _client.post(Uri.parse('$server/api/ride/start'),
          headers: {'X-Ride': token, 'Content-Type': 'application/json'},
          body: jsonEncode({
            'key': key,
            'now': DateTime.now().millisecondsSinceEpoch,
            'app': true,
            'name': name,
            'fixes': [fix],
          })));

  Future<(int, Map<String, dynamic>)> _ask(
      Future<http.Response> Function() ask) async {
    try {
      final r = await ask().timeout(const Duration(seconds: 25));
      final d = jsonDecode(utf8.decode(r.bodyBytes));
      return (
        r.statusCode,
        d is Map<String, dynamic> ? d : <String, dynamic>{}
      );
    } catch (_) {
      return (0, <String, dynamic>{});
    }
  }

  /// Android goes on from here. The words are those of its notification.
  Future<bool> keepGoing(
      String token, String key, Map<String, dynamic> trip) async {
    final owner = '${trip['owner'] ?? tr('The owner')}';
    final started = DateTime.tryParse('${trip['started_at']}');
    final now = DateTime.tryParse('${trip['now']}');
    try {
      return await channel.invokeMethod<bool>('start', {
            'token': token,
            'key': key,
            'base': server,
            'owner': owner,
            'vehicle': '${trip['vehicle'] ?? 'My Bike'}',
            // By the clock of this phone, which can be wrong.
            'started_at': started == null || now == null
                ? null
                : DateTime.now()
                    .subtract(now.difference(started))
                    .millisecondsSinceEpoch,
            'words': {
              'title': tr('$owner can see this trip'),
              'channel': tr('Trip on a shared vehicle'),
              'offTitle': tr('Turn on location'),
              'offText': tr(
                  'This trip needs the location of your phone all the time.'),
              'overTitle': tr('The trip has ended'),
              'overText': tr('Your location is no longer sent.'),
            },
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }
}
