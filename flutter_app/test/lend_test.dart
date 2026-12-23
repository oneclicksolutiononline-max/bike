import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_bike/l10n/tongue.dart';
import 'package:my_bike/screens/lend.dart';
import 'package:my_bike/widgets/ride_map.dart';
import 'support/app.dart';
import 'support/fakes.dart';

const _share = MethodChannel('dev.fluttercommunity.plus/share');

Future<TestApp> _open(WidgetTester t, FakeApi api,
    {Size size = const Size(393, 852)}) async {
  t.view.physicalSize = size * 3;
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  final app = TestApp(api);
  await app.signIn();
  await t.pumpWidget(app.widget);
  await t.pump(const Duration(seconds: 1));
  await t.pump(const Duration(seconds: 1));
  return app;
}

/// Ravi has the bike and is on the way.
FakeApi _lent({String signal = 'ok', int hole = 0}) {
  final now = DateTime.now().toUtc();
  String ago(int s) => now.subtract(Duration(seconds: s)).toIso8601String();
  final share = {
    'id': 'share_1',
    'status': 'riding',
    'rider_name': 'Ravi',
    'ride_id': 'srv_9',
    'signal': signal,
    'started_at': ago(780),
  };
  return FakeApi()
    ..openRide = {
      'id': 'srv_9',
      'bike_id': 'bike_1',
      'status': 'open',
      'rider_name': 'Ravi',
      'start_at': ago(780),
    }
    ..share = share
    ..lentNow = {
      'ok': true,
      'whole': true,
      'after': 2,
      'now': now.toIso8601String(),
      'points': [
        [18.500, 73.80, 0],
        [18.505, 73.80, 0],
        [18.520, 73.81, 1],
        [18.525, 73.81, 1],
      ],
      'share': {
        ...share,
        'seen_at': ago(4),
        'distance_m': 5400,
        'hole_m': hole,
        'moving_sec': 700,
        'here': [now.millisecondsSinceEpoch, 18.525, 73.81, 10.0, 6],
      },
    };
}

void main() {
  setUp(mockPlugins);

  testWidgets('a link to the vehicle is made, sent again and taken back',
      (t) async {
    final shared = <String>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(_share,
        (c) async {
      shared.add('${(c.arguments as Map)['text']}');
      return 'done';
    });
    final app = await _open(t, FakeApi());
    await t.tap(find.bySemanticsLabel('Share vehicle'));
    await t.pumpAndSettle();
    expect(find.textContaining('Only you can end the trip'), findsOneWidget);
    await t.enterText(find.byType(TextField).last, 'Ravi');
    await t.tap(find.text('Send the link'));
    await t.pumpAndSettle();
    expect(app.api.bodies['/api/shares'],
        {'bike_id': 'bike_1', 'rider_name': 'Ravi'});
    // The page opens in the language of this phone.
    expect(shared.single, endsWith('https://bike.example/ride?l=en#abc'));
    expect(shared.single, contains('Shine 125'));
    expect(find.text('Ravi has not started yet'), findsOneWidget);
    expect(find.textContaining('The link works until'), findsOneWidget);
    // Its owner can still ride.
    expect(find.text('Slide to start'), findsOneWidget);

    // To the middle: the heading of Home stands over the top of the page.
    await Scrollable.ensureVisible(t.element(find.text('Send again')),
        alignment: .5);
    await t.pumpAndSettle();
    await t.tap(find.text('Send again'));
    await t.pumpAndSettle();
    expect(shared.length, 2);
    await t.tap(find.text('Take back'));
    await t.pumpAndSettle();
    await t.tap(find.text('Take back').last);
    await t.pumpAndSettle();
    expect(app.api.writes, contains('POST /api/shares/share_1/cancel'));
    await t.drag(find.byType(CustomScrollView).first, const Offset(0, 900));
    await t.pumpAndSettle();
    expect(find.bySemanticsLabel('Share vehicle'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('while someone has the vehicle it is live, and only here it ends',
      (t) async {
    final app = await _open(t, _lent(hole: 900));
    expect(find.byType(LentView), findsOneWidget);
    expect(find.text('Ravi has the vehicle'), findsOneWidget);
    expect(find.text('Slide to start'), findsNothing);
    expect(find.text('5.40'), findsOneWidget);
    expect(find.text('36'), findsOneWidget);
    // 6.7 L at 55.2 km a litre, without the 5.4 km of this trip.
    expect(find.text('364'), findsOneWidget);
    expect(find.textContaining('0.9 km of it was ridden without location'),
        findsOneWidget);
    final map = t.widget<RideMap>(find.byType(RideMap));
    expect([for (final s in map.segments) s.length], [2, 2]);
    // This phone records nothing and asks for no location of its own.
    expect(gpsCalls, isNot(contains('start')));

    // Asks again by itself, and only for what is new.
    app.api.lentNow = {
      ...app.api.lentNow!,
      'whole': false,
      'after': 3,
      'points': [
        [18.530, 73.81, 1]
      ],
      'share': {
        ...app.api.lentNow!['share'] as Map,
        'distance_m': 6000,
        'signal': 'off'
      },
    };
    await t.pump(LentView.every);
    await t.pump(const Duration(milliseconds: 50));
    expect(app.api.requests.last, endsWith('&share=share_1&after=2'));
    expect(find.text('6.00'), findsOneWidget);
    expect(find.text('Ravi has switched location off'), findsOneWidget);
    expect([
      for (final s in t.widget<RideMap>(find.byType(RideMap)).segments) s.length
    ], [
      2,
      3
    ]);

    // Speaking or choosing a place does not start a second trip either.
    await t.tap(find.text('End trip'));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('The link stops working'), findsOneWidget);
    await t.tap(find.text('End trip').last);
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    final sent = app.api.bodies['/api/rides/srv_9/close']!;
    expect(sent, {'start_place': 'Baner', 'place': 'Wakad'});
    expect(find.text('Trip 3').hitTestable(), findsWidgets);
    await t.scrollUntilVisible(find.text('Ridden by'), 200,
        scrollable: find.byType(Scrollable).hitTestable().first);
    expect(find.text('Ravi'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('no internet is said, and nothing sticks out on small phones',
      (t) async {
    for (final size in const [
      Size(320, 568),
      Size(740, 360),
      Size(800, 1200)
    ]) {
      final app =
          await _open(t, _lent(signal: 'closed', hole: 900), size: size);
      expect(find.text('Ravi has closed the page'), findsOneWidget);
      expect(t.getRect(find.text('End trip')).bottom, lessThan(size.height));
      app.api.failGets = true;
      await t.pump(LentView.every);
      await t.pump(const Duration(milliseconds: 50));
      expect(find.text('No internet on this phone'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    }
  });

  testWidgets(
      'the petrol left goes down while riding, and the last trip is said',
      (t) async {
    final app = await _open(t, FakeApi());
    expect(find.textContaining('left, 6.70 L'), findsOneWidget);
    expect(find.text('370 km', findRichText: true), findsNothing);
    expect(app.api.requests, isNotEmpty);
    expect(find.textContaining('The last trip took'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('it is said in the language of the app, the name as it is',
      (t) async {
    await t.runAsync(() => Tongue.choose('mr'));
    addTearDown(() => Tongue.choose('en'));
    await _open(t, _lent(signal: 'closed', hole: 900));
    expect(find.text('Ravi यांनी पान बंद केले आहे'), findsOneWidget);
    expect(find.textContaining('लोकेशनशिवाय चालवली'), findsOneWidget);
    expect(find.text('ट्रिप संपवा'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  test('the browser page speaks the languages of the app', () {
    final js = File('../app/public/ride.js').readAsStringSync();
    for (final l in ['en', 'hi', 'mr', 'ur']) {
      expect(js, contains('\n  $l: {'), reason: l);
    }
  });
}
