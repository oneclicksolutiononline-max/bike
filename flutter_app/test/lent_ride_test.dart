import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_bike/l10n/tongue.dart';
import 'package:my_bike/screens/lent_ride.dart';
import 'package:my_bike/services/lent_link.dart';
import 'package:my_bike/theme.dart';
import 'support/app.dart';

const _token = 'Ab3_-Ab3_-Ab3_-Ab3_-Ab';

/// Android's half and the server, as whoever has the vehicle meets them.
class _World {
  Map<String, dynamic>? phone;
  Map<String, dynamic> trip = {
    'ok': true,
    'status': 'waiting',
    'owner': 'Meera',
    'vehicle': 'Splendor',
    'number': 'MH12AB1234',
    'rider_name': null,
    'busy': false,
  };
  int status = 200;
  final asked = <http.Request>[];
  Map? given;
  bool forgotten = false;

  late final trips =
      LentTrip('https://bike.test', client: MockClient((r) async {
    asked.add(r);
    if (status == 0) throw http.ClientException('no internet');
    if (status == 200 && r.url.path.endsWith('/end')) {
      trip = {...trip, 'status': 'waiting', 'mine': false};
      (trip['person'] as Map)['month_m'] = 12340;
    }
    if (status == 200 && r.url.path.endsWith('/fuel')) {
      (trip['person'] as Map)['balance_paise'] = 20000;
    }
    if (status == 200 && r.url.path.endsWith('/start')) {
      trip = {
        ...trip,
        'status': 'riding',
        'mine': true,
        'started_at': '2026-12-23T10:00:00Z',
        'now': '2026-12-23T10:00:00Z',
        'distance_m': 0,
      };
    }
    return http.Response.bytes(
        utf8.encode(jsonEncode(status == 200 ? trip : {'ok': false})), status);
  }));

  void ready(WidgetTester t) => t.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(LentTrip.channel, (c) async {
        switch (c.method) {
          case 'state':
            return phone;
          case 'start':
            given = c.arguments as Map;
            phone = {
              'token': given!['token'],
              'key': given!['key'],
              'owner': given!['owner'],
              'vehicle': given!['vehicle'],
              'started_at': given!['started_at'],
              'over': null,
              'running': true,
              'online': true,
              'off': false,
              'distance_m': 0,
              'speed': 0.0,
              'last_fix_ms': 500,
              'waiting': 0,
            };
            return true;
          case 'ended':
          case 'forget':
            forgotten = true;
            phone = null;
        }
        return null;
      });
}

Future<void> _open(WidgetTester t, _World w,
    {LentLink? link = (token: _token, key: null, lang: null),
    Size size = const Size(393, 852),
    double text = 1}) async {
  t.view.physicalSize = size * 3;
  t.view.devicePixelRatio = 3;
  t.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearAllTestValues);
  w.ready(t);
  await t.pumpWidget(MaterialApp(
    theme: BikeTheme.light(),
    supportedLocales: Tongue.locales,
    localizationsDelegates: Tongue.delegates,
    home: LentRide(trip: w.trips, link: link),
  ));
  await _settle(t);
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  setUp(() {
    mockPlugins();
    locationAllowed = true;
  });

  testWidgets(
      'starts without an account; Android keeps it going; no way to end',
      (t) async {
    final w = _World();
    await _open(t, w);
    expect(find.text('Meera lends you Splendor'), findsOneWidget);
    expect(find.text('MH12AB1234'), findsOneWidget);
    await t.ensureVisible(find.byType(TextField));
    await t.enterText(find.byType(TextField), 'Ravi');
    await t.tap(find.text('Start the trip'));
    await _settle(t);
    final sent = jsonDecode(w.asked.last.body) as Map;
    expect(w.asked.last.url.path, '/api/ride/start');
    expect(w.asked.last.headers['X-Ride'], _token);
    expect(w.asked.last.headers.containsKey('Cookie'), isFalse);
    expect([sent['name'], sent['app'], (sent['fixes'] as List).single[1]],
        ['Ravi', true, 18.5]);
    expect([w.given!['token'], w.given!['key'], w.given!['base']],
        [_token, sent['key'], 'https://bike.test']);
    expect((w.given!['words'] as Map)['title'], 'Meera can see this trip');

    w.phone = {...w.phone!, 'distance_m': 12340, 'speed': 10.0};
    await t.pump(const Duration(seconds: 1));
    await _settle(t);
    expect(find.text('12.3'), findsOneWidget);
    expect(find.text('36'), findsOneWidget);
    expect(find.text('You can lock the phone'), findsOneWidget);
    for (final word in ['End', 'End trip', 'Stop', 'Pause']) {
      expect(find.text(word), findsNothing);
    }

    // Location off, no internet, and at last the owner ends it.
    w.phone = {...w.phone!, 'off': true};
    await t.pump(const Duration(seconds: 1));
    await _settle(t);
    expect(find.text('Turn on location'), findsOneWidget);
    w.phone = {...w.phone!, 'off': false, 'online': false};
    await t.pump(const Duration(seconds: 1));
    await _settle(t);
    expect(
        find.text('No internet. It is sent when it is back.'), findsOneWidget);
    w.phone = {...w.phone!, 'over': 'ended', 'running': false};
    await t.pump(const Duration(seconds: 1));
    await _settle(t);
    expect(find.text('The trip has ended'), findsOneWidget);
    expect(w.forgotten, isTrue);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a link of one\'s own: ends the trip here, and stays good',
      (t) async {
    final w = _World();
    w.trip = {
      ...w.trip,
      'person': {
        'name': 'Ravi',
        'month_m': 0,
        'month_cost_paise': 0,
        'month_petrol_paise': 0,
        'balance_paise': -4000,
        'entries': []
      }
    };
    await _open(t, w);
    expect(find.text('You owe Meera ₹40'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await t.tap(find.text('I paid for petrol'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, '200');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(w.asked.last.url.path, '/api/ride/fuel');
    expect(find.text('Meera owes you ₹200'), findsOneWidget);
    await t.tap(find.text('Start the trip'));
    await _settle(t);
    expect(find.text('You can lock the phone'), findsOneWidget);
    await t.tap(find.text('End trip'));
    await _settle(t);
    await t.tap(find.text('End trip').last);
    await _settle(t);
    expect(w.asked.last.url.path, '/api/ride/end');
    // The figures count up.
    await t.pump(const Duration(seconds: 1));
    expect(find.text('12.3 km'), findsOneWidget);
    expect(find.text('Start the trip'), findsOneWidget);
    // The owner was quicker this time.
    await t.tap(find.text('Start the trip'));
    await _settle(t);
    w.trip = {...w.trip, 'status': 'waiting', 'mine': false};
    w.phone = {...w.phone!, 'over': 'ended', 'running': false};
    await t.pump(const Duration(seconds: 1));
    await _settle(t);
    expect(find.text('Start the trip'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('no trip without location, and a clear word when it cannot start',
      (t) async {
    final w = _World();
    await _open(t, w);
    locationAllowed = false;
    await t.tap(find.text('Start the trip'));
    await _settle(t);
    expect(find.text('Location is off for My Bike'), findsOneWidget);
    expect(w.asked.where((r) => r.method == 'POST'), isEmpty);
    expect(w.given, isNull);
    await t.tap(find.text('Cancel'));
    await _settle(t);
    locationAllowed = true;
    w.status = 0;
    await t.tap(find.text('Start the trip'));
    await _settle(t);
    expect(find.text('No internet connection. Try again.'), findsOneWidget);
    w.status = 410;
    await t.tap(find.text('Start the trip'));
    await _settle(t);
    expect(find.text('This link no longer works'), findsOneWidget);
    expect(w.given, isNull);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('goes on with a trip from the browser, and after a restart',
      (t) async {
    final w = _World()
      ..trip = {
        'ok': true,
        'status': 'riding',
        'mine': true,
        'owner': 'Meera',
        'vehicle': 'Splendor',
        'started_at': '2026-12-23T10:00:00Z',
        'now': '2026-12-23T10:10:00Z',
      };
    final key = 'c' * 32;
    await _open(t, w, link: (token: _token, key: key, lang: 'mr'));
    expect(w.asked.single.headers['X-Ride-Phone'], key);
    expect(w.given!['key'], key);
    expect(
        DateTime.now().millisecondsSinceEpoch - (w.given!['started_at'] as int),
        closeTo(600000, 5000));
    expect(find.text('You can lock the phone'), findsOneWidget);
    await t.pumpWidget(const SizedBox());

    // My Bike was closed and opened again: nobody is asked anything.
    w.asked.clear();
    await _open(t, w, link: null);
    expect(find.text('Meera can see this trip'), findsOneWidget);
    expect(w.asked, isEmpty);
    // Android had to stop the service: it is started again by itself.
    w.given = null;
    w.phone = {...w.phone!, 'running': false};
    await t.pump(const Duration(seconds: 1));
    await _settle(t);
    expect(w.given!['token'], _token);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('fits on small phones with large text, in every language',
      (t) async {
    for (final l in Tongue.languages) {
      await t.runAsync(() => Tongue.choose(l.code));
      final w = _World();
      await _open(t, w, size: const Size(320, 568), text: 1.6);
      expect(t.takeException(), isNull, reason: l.code);
      await t.tap(find.text(tr('Start the trip')));
      await _settle(t);
      expect(find.text(tr('You can lock the phone')), findsOneWidget);
      expect(t.takeException(), isNull, reason: l.code);
      await t.pumpWidget(const SizedBox());
    }
    await t.runAsync(() => Tongue.choose('en'));
  });
}
