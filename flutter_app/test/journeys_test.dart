import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_bike/api_client.dart';
import 'package:my_bike/core/calc.dart';
import 'package:my_bike/services/journeys.dart';
import 'package:my_bike/state/bike_store.dart';
import 'support/app.dart';
import 'support/fakes.dart';

const _phone = MethodChannel('com.mybike.my_bike/journeys');

/// North from a place, a point every four seconds at nine metres a second.
Map<String, dynamic> _followed(int id,
        {int points = 150, List<Map<String, Object>> places = const []}) =>
    {
      'id': id,
      'places': places,
      'points': [
        for (var i = 0; i < points; i++)
          [id + i * 4000, 18.5 + i * 36 / 111195, 73.8, 8, 9]
      ],
    };

/// With [later] the popup is put off, and the card on Home is seen.
Future<TestApp> _open(WidgetTester t, FakeApi api, {bool later = false}) async {
  t.view.physicalSize = const Size(1179, 2556);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  final app = TestApp(api);
  await app.signIn();
  await t.pumpWidget(app.widget);
  await t.pumpAndSettle();
  if (later) {
    await t.tap(find.text('Later'));
    await t.pumpAndSettle();
  }
  return app;
}

Future<void> _close(WidgetTester t, TestApp app) async {
  await t.pump(const Duration(seconds: 5));
  await t.pumpWidget(const SizedBox());
  app.gps.dispose();
}

void main() {
  setUp(mockPlugins);

  const parked = Parked(lat: 18.5, lng: 73.8, at: '');
  test('where it began says how likely it was the bike, and never decides', () {
    Spot north(double m) => (lat: 18.5 + m / 111195, lng: 73.8);
    expect(ownBike(north(10), parked), OwnBike.likely);
    expect(ownBike(north(100), parked), OwnBike.maybe);
    expect(ownBike(north(400), parked), OwnBike.no);
    expect(ownBike(null, parked), OwnBike.maybe);
    expect(ownBike(north(0), null), OwnBike.maybe);
  });

  test('a way becomes a journey, from where one stood before it', () {
    const id = 1766470500000;
    final j = journeyFrom(_followed(id))!;
    expect(j['client_id'], 'j$id');
    expect(j['distance_km'], closeTo(5.36, .05));
    expect(j['start_lat'], 18.5);
    expect(BikeCalc.decodePolyline('${j['track_polyline']}').length, 150);
    // The phone noticed the vehicle 500 metres late.
    Map<String, Object> place(double lat, int ago, [num acc = 12]) => {
          'kind': 'still',
          't': id - ago * 60000,
          'lat': lat,
          'lng': 73.8,
          'acc': acc
        };
    final early = journeyFrom(_followed(id, places: [place(18.4955, 5)]))!;
    expect(early['start_lat'], 18.4955);
    expect(early['distance_km'], closeTo(5.86, .05));
    for (final useless in [
      place(18.4955, 90),
      place(18.4955, 5, 300),
      place(18.3, 5)
    ]) {
      expect(journeyFrom(_followed(id, places: [useless]))!['start_lat'], 18.5);
    }
    expect(journeyFrom(_followed(id, points: 5)), isNull);
  });

  Map<String, dynamic> asked(double lat) => {
        'id': 'jrn_9',
        'client_id': 'j9',
        'start_at': '2026-12-23T04:45:00.000Z',
        'end_at': '2026-12-23T05:10:00.000Z',
        'start_place': 'Baner',
        'end_place': 'Shivajinagar',
        'start_lat': lat,
        'start_lng': 73.8,
        'distance_m': 6200,
      };
  final stands = {'lat': 18.5, 'lng': 73.8, 'at': '2026-12-23T03:00:00.000Z'};

  testWidgets('an auto right beside the bike: one tap, then what was paid',
      (t) async {
    final app = await _open(
        t,
        FakeApi()
          ..parked = stands
          ..ask = [asked(18.5)]);
    expect(find.text('How did you go?'), findsOneWidget);
    // It could have been the bike, so that stands first; nothing is assumed.
    expect(t.getTopLeft(find.text('My bike')).dx,
        lessThan(t.getTopLeft(find.text('Auto')).dx));
    expect(app.api.writes, isEmpty);
    await t.tap(find.text('Auto'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('fare')), '80');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(app.api.bodies['/api/journeys/j9'], {'mode': 'auto', 'fare': 80});
    expect(find.text('How did you go?'), findsNothing);
    await _close(t, app);
  });

  testWidgets('far from the bike it is asked last; a refusal asks again',
      (t) async {
    final app = await _open(
        t,
        FakeApi()
          ..parked = stands
          ..ask = [asked(18.52)]);
    final bike = t.getTopLeft(find.text('My bike')),
        auto = t.getTopLeft(find.text('Auto'));
    expect(bike.dy > auto.dy || bike.dx > auto.dx, isTrue);
    app.api.replies['/api/journeys/j9'] =
        ApiResult(400, false, const {'error': 'No'});
    await t.tap(find.text('My bike'));
    await t.pumpAndSettle();
    expect(app.api.writes, isEmpty, reason: 'what for is asked first');
    await t.tap(find.text('Rapido'));
    await t.pumpAndSettle();
    expect(app.api.bodies['/api/journeys/j9'],
        {'mode': 'bike', 'bike_id': 'bike_1', 'ride_purpose': 'rapido'});
    expect(find.text('How did you go?'), findsOneWidget);
    await _close(t, app);
  });

  testWidgets('opening the app asks at once, one trip after the other',
      (t) async {
    Map<String, dynamic> one(int n, int hour, int m) => {
          ...asked(18.5),
          'id': 'jrn_$n',
          'client_id': 'k$n',
          'start_at': '2026-12-23T0$hour:00:00.000Z',
          'end_at': '2026-12-23T0$hour:20:00.000Z',
          'distance_m': m,
        };
    final api = FakeApi()
      ..parked = stands
      ..ask = [one(1, 3, 1200), one(2, 5, 2300), one(3, 7, 3400)];
    final app = await _open(t, api);
    // The newest first, with the bike, what for and own words.
    expect(find.text('Trip 1 of 3'), findsOneWidget);
    expect(find.textContaining('3.4 km'), findsOneWidget);
    await t.tap(find.text('My bike'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'To the bank');
    await t.tap(find.text('Other work'));
    await t.pumpAndSettle();
    expect(api.bodies['/api/journeys/k3'], {
      'mode': 'bike',
      'bike_id': 'bike_1',
      'ride_purpose': 'other_work',
      'note': 'To the bank'
    });

    // The next one was a bus; going back from the fare changes nothing.
    expect(find.text('Trip 2 of 3'), findsOneWidget);
    await t.tap(find.text('Bus'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Close').hitTestable());
    await t.pumpAndSettle();
    expect(find.text('Trip 2 of 3'), findsOneWidget);
    await t.tap(find.text('Bus'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('fare')), '25');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(api.bodies['/api/journeys/k2'], {'mode': 'bus', 'fare': 25});

    // One the server does not take is asked about again, not lost.
    api.replies['/api/journeys/k1'] =
        ApiResult(400, false, const {'error': 'No'});
    await t.tap(find.text('My bike'));
    await t.pumpAndSettle();
    await t.tap(find.text('Personal'));
    await t.pumpAndSettle();
    expect(find.text('Trip 3 of 3'), findsOneWidget);
    api.replies.remove('/api/journeys/k1');
    await t.tap(find.text('My bike'));
    await t.pumpAndSettle();
    await t.tap(find.text('Personal'));
    await t.pumpAndSettle();
    expect(find.text('How did you go?'), findsNothing);
    expect(find.text('Saved'), findsOneWidget);
    await _close(t, app);
  });

  testWidgets('"Later" is respected until something new comes', (t) async {
    final api = FakeApi()
      ..parked = stands
      ..ask = [asked(18.5)];
    final app = await _open(t, api, later: true);
    expect(find.text('Later'), findsNothing);
    expect(find.text('How did you go?'), findsOneWidget, reason: 'on Home');
    Future<void> back() async {
      for (final x in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed
      ]) {
        t.binding.handleAppLifecycleStateChanged(x);
      }
      await t.pumpAndSettle();
    }

    await back();
    expect(find.text('Later'), findsNothing);
    api.ask = [
      asked(18.5),
      {...asked(18.5), 'id': 'jrn_new', 'client_id': 'new'}
    ];
    await back();
    expect(find.text('Trip 1 of 2'), findsOneWidget);
    await _close(t, app);
  });

  testWidgets('several: how many there are, and each is asked about',
      (t) async {
    Map<String, dynamic> one(int n, int hour, int m) => {
          ...asked(18.5),
          'id': 'jrn_$n',
          'client_id': 'k$n',
          'start_at': '2026-12-23T0$hour:00:00.000Z',
          'end_at': '2026-12-23T0$hour:20:00.000Z',
          'distance_m': m,
        };
    final app = await _open(
        t,
        FakeApi()
          ..parked = stands
          ..ask = [one(1, 3, 1200), one(2, 5, 2300), one(3, 7, 3400)],
        later: true);
    expect(find.text('3 trips'), findsOneWidget);
    for (final km in ['1.2 km', '2.3 km', '3.4 km']) {
      expect(find.textContaining(km), findsOneWidget);
    }
    // One is open at a time. The second is chosen, and only it is settled.
    expect(find.text('My bike'), findsOneWidget);
    await t.drag(
        find.byType(Scrollable).hitTestable().first, const Offset(0, -260));
    await t.pumpAndSettle();
    await t.tap(find.textContaining('2.3 km'));
    await t.pumpAndSettle();
    expect(find.text('My bike'), findsOneWidget);
    await t.tap(find.text('My bike'));
    await t.pumpAndSettle();
    await t.tap(find.text('Personal'));
    await t.pumpAndSettle();
    expect(app.api.bodies.keys.where((k) => k.startsWith('/api/journeys')),
        ['/api/journeys/k2']);
    expect(find.text('2 trips'), findsOneWidget);
    expect(find.textContaining('2.3 km'), findsNothing);
    await _close(t, app);
  });

  testWidgets('what the phone followed while closed is brought in once',
      (t) async {
    final taken = <Object?>[];
    var there = [
      jsonEncode(_followed(1766470500000)),
      jsonEncode(_followed(1766480500000, points: 4))
    ];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(_phone,
        (c) async {
      if (c.method == 'finished') return there;
      if (c.method == 'taken') {
        taken.add(c.arguments);
        there = [];
      }
      if (c.method == 'state') return {'on': true, 'may': true};
      return true;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(_phone, null));
    final app = await _open(t, FakeApi());
    expect(app.api.writes.where((w) => w.contains('journeys')),
        ['POST /api/journeys']);
    final sent = app.api.bodies['/api/journeys']!;
    expect(sent['client_id'], 'j1766470500000');
    expect(sent['bike_id'], 'bike_1');
    expect(sent.containsKey('mode'), isFalse, reason: 'the server asks');
    expect(taken, [1766470500000, 1766480500000]);
    await _close(t, app);
  });

  testWidgets('the history shows every way, and one can be changed or deleted',
      (t) async {
    final app = await _open(t, FakeApi());
    await t.tap(find.text('Trips').hitTestable().last);
    await t.pumpAndSettle();
    await t.tap(find.text('Travel history'));
    await t.pumpAndSettle();
    expect(find.text('Off. Nothing is followed.'), findsOneWidget);
    expect(find.text('₹100'), findsOneWidget, reason: 'auto and bus');
    await t.scrollUntilVisible(find.text('Baner → Shivajinagar'), 200,
        scrollable: find.byType(Scrollable).hitTestable().first);
    await Scrollable.ensureVisible(t.element(find.text('Baner → Shivajinagar')),
        alignment: .5);
    await t.pumpAndSettle();
    await t.tap(find.text('Baner → Shivajinagar'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('fare')), '95');
    await t.ensureVisible(find.text('Save'));
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    final put = app.api.bodies['/api/journeys/j1']!;
    expect([put['mode'], put['fare']], ['auto', 95]);
    expect(put.containsKey('distance_km'), isFalse,
        reason: 'the exact distance stays');

    await t.tap(find.text('Baner → Shivajinagar'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Delete this journey'));
    await t.tap(find.text('Delete this journey'));
    await t.pumpAndSettle();
    await t.tap(find.text('Delete').last);
    await t.pumpAndSettle();
    expect(app.api.writes, contains('DELETE /api/journeys/j1'));
    await _close(t, app);
  });
}
