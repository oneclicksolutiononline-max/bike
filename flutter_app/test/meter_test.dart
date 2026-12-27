import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_bike/api_client.dart';
import 'package:my_bike/l10n/tongue.dart';
import 'package:my_bike/screens/meter.dart';
import 'package:my_bike/services/meter.dart';
import 'package:my_bike/utils.dart';
import 'package:my_bike/widgets/shell_actions.dart';
import 'support/app.dart';
import 'support/fakes.dart';

Future<TestApp> _open(WidgetTester t, FakeApi api) async {
  t.view.physicalSize = const Size(1179, 2556);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  final app = TestApp(api);
  await app.signIn();
  await t.pumpWidget(app.widget);
  await t.pumpAndSettle();
  return app;
}

Future<void> _close(WidgetTester t, TestApp app) async {
  await t.pump(const Duration(seconds: 5));
  await t.pumpWidget(const SizedBox());
  app.gps.dispose();
}

Future<void> _tap(WidgetTester t, Finder f) async {
  // Clear of the bar at the bottom.
  await Scrollable.ensureVisible(t.element(f), alignment: .4);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

/// Presses save and waits until the entry went through the phone's database.
Future<void> _save(WidgetTester t, FakeApi api, String button) async {
  api.bodies.remove('/api/meter');
  await t.tap(find.text(button));
  for (var i = 0; i < 80 && api.bodies['/api/meter'] == null; i++) {
    await t.pump(const Duration(milliseconds: 50));
    await t
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
  }
  await t
      .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
  await t.pumpAndSettle();
}

Map<String, dynamic> _r(String kind, int day, int odo) =>
    {'id': '$kind$day', 'kind': kind, 'date': ymd(day), 'odo_m': odo * 1000};

void main() {
  setUp(mockPlugins);

  test('the number in a photo is the one near where the meter should stand',
      () {
    expect(Meter.fromText('45 km/h\n12:45\nTRIP A 128.4\nODO 45074', 45032000),
        45074);
    expect(Meter.fromText('ODO 45,074 km', 45032000), 45074);
    expect(Meter.fromText('ODO 95074', 45032000), isNull, reason: 'misread');
    expect(Meter.fromText('ODO 45074 TRIP 128.4', null), 45074);
    expect(Meter.fromText('45074 46000', null), isNull, reason: 'which one?');
    expect(Meter.fromText('', null), isNull);
    expect(Meter.text(45074000), '45074');
    expect(Meter.text(45074300), '45074.3');
  });

  test('morning, evening and the hours after midnight', () {
    final day = DateTime(2026, 12, 26);
    DateTime at(int h, [int d = 0]) =>
        DateTime(day.year, day.month, day.day + d, h);
    final start = {'kind': 'start', 'date': '2026-12-26', 'odo_m': 1};
    final none = {
      'used': true,
      'last': {'kind': 'close', 'date': '2026-12-25'}
    };
    expect(Meter.nextOf({'used': false}, at(20)), 'start');
    expect(Meter.nextOf(none, at(8)), 'start');
    expect(Meter.nextOf(none, at(19)), 'close', reason: 'no start today');
    expect(Meter.nextOf({'used': true, 'start': start, 'last': start}, at(9)),
        'close');
    expect(Meter.due(none, at(8)), isTrue);
    expect(Meter.due({'used': true, 'start': start}, at(12)), isFalse);
    expect(Meter.due({'used': true, 'start': start}, at(18)), isTrue);
    expect(Meter.due({'used': true, 'close': start}, at(18)), isFalse);
    expect(Meter.due({'used': false}, at(8)), isFalse);
    final late = {'used': true, 'last': start};
    expect(Meter.nextOf(late, at(1, 1)), 'close');
    expect(Meter.dayOf(late, 'close', at(1, 1)), '2026-12-26');
    expect(Meter.dayOf(late, 'close', at(6, 1)), '2026-12-27');
    expect(Meter.dayOf(late, 'start', at(1, 1)), '2026-12-27');
  });

  test('the evening reminds until the day is closed, and not for ever', () {
    final now = DateTime(2026, 12, 26, 20);
    Map m(String last, {bool closed = false}) => {
          'used': true,
          'last': {'date': last},
          if (closed) 'close': {'date': last}
        };
    final r = Meter.reminders(m('2026-12-26'), Meter.nine, now);
    expect(r.first.at, DateTime(2026, 12, 26, 21));
    expect(r.length, 7);
    expect(
        Meter.reminders(m('2026-12-26', closed: true), Meter.nine, now)
            .first
            .at,
        DateTime(2026, 12, 27, 21));
    expect(Meter.reminders(m('2026-12-26'), 19 * 60, now).first.at,
        DateTime(2026, 12, 27, 19));
    expect(Meter.reminders(m('2026-12-10'), Meter.nine, now), isEmpty);
    expect(Meter.reminders(m('2026-12-26'), null, now), isEmpty);
    expect(Meter.reminders({'used': false}, Meter.nine, now), isEmpty);
  });

  testWidgets('the first reading is offered, and a no is remembered',
      (t) async {
    final api = FakeApi()..meter = {'used': false, 'offer': true};
    var app = await _open(t, api);
    await _tap(t, find.text('Enter reading'));
    expect(find.textContaining('only says where the meter stands'),
        findsOneWidget);
    expect(
        t
            .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Save reading'))
            .onPressed,
        isNull);
    await t.enterText(find.byKey(const ValueKey('meter_km')), '45000');
    await t.pump();
    await _save(t, api, 'Save reading');
    final b = api.bodies['/api/meter'] as Map;
    expect(
        [b['kind'], b['odo_km'], b['date']], ['start', 45000, Fmt.todayYmd()]);
    await _tap(t, find.text('Not now'));
    expect(find.text('Does your meter work?'), findsNothing);
    await _close(t, app);
    app = await _open(t, api);
    expect(find.text('Does your meter work?'), findsNothing);
    await _close(t, app);
  });

  testWidgets('nobody without a meter is bothered', (t) async {
    final app =
        await _open(t, FakeApi()..meter = {'used': false, 'offer': false});
    expect(find.text('Does your meter work?'), findsNothing);
    await _close(t, app);
  });

  testWidgets('a wrong number is asked about before it is sent', (t) async {
    final start = _r('start', 0, 45000);
    final api = FakeApi()
      ..meter = {'used': true, 'start': start, 'last': start};
    final app = await _open(t, api);
    await _tap(t, find.byKey(const ValueKey('meter_open')));
    final field = find.byKey(const ValueKey('meter_km'));
    await t.enterText(field, '44990');
    await t.pump();
    await t.tap(find.text('Save reading'));
    await t.pumpAndSettle();
    expect(api.bodies['/api/meter'], isNull);
    expect(find.text('The meter was changed'), findsOneWidget);
    await t.enterText(field, '54010');
    await t.pumpAndSettle();
    expect(find.text('The meter was changed'), findsNothing);
    await t.tap(find.text('Save reading'));
    await t.pumpAndSettle();
    expect(find.text('Count from this number'), findsOneWidget);
    await _save(t, api, 'It is right, I rode that far');
    final b = api.bodies['/api/meter'] as Map;
    expect([b['kind'], b['odo_km'], b['sure'], b['from_here']],
        ['close', 54010, true, null]);
    await _close(t, app);
  });

  testWidgets('closing says what is in no trip, and one tap adds it',
      (t) async {
    final start = _r('start', 0, 45000);
    final api = FakeApi()
      ..meter = {'used': true, 'start': start, 'last': start};
    api.replies['/api/meter'] = ApiResult(201, true, {
      'ok': true,
      'reading': {
        'id': 'm9',
        'kind': 'close',
        'odo_m': 45042000,
        'meter_m': 42000,
        'trips_m': 35000,
        'missing_m': 7000,
        'over_m': 0,
        'waiting_m': 0
      }
    });
    api.replies['/api/meter/m9/missing'] =
        ApiResult(201, true, {'ok': true, 'distance_m': 7000});
    final app = await _open(t, api);
    await _tap(t, find.byKey(const ValueKey('meter_open')));
    await t.enterText(find.byKey(const ValueKey('meter_km')), '45042');
    await t.pumpAndSettle();
    expect(
        find.text('42.0 km since the last reading, 45000 km'), findsOneWidget);
    await _save(t, api, 'Save reading');
    await t.tap(find.text('Add 7.0 km as a trip'));
    await t.pumpAndSettle();
    expect(api.writes, contains('POST /api/meter/m9/missing'));
    expect(find.byKey(const ValueKey('meter_km')), findsNothing);
    expect(find.text('Later'), findsNothing, reason: 'the sheet is closed');
    await _close(t, app);
  });

  testWidgets('without internet the reading is kept and Home knows it',
      (t) async {
    final last = _r('close', -1, 45000);
    final api = FakeApi()..meter = {'used': true, 'last': last};
    final app = await _open(t, api);
    await _tap(t, find.byIcon(CupertinoIcons.gauge).first);
    expect(find.text('Meter book'), findsWidgets);
    await t.tap(find.byWidgetPredicate(
        (w) => w is HeadButton && w.label == 'Meter reading'));
    await t.pumpAndSettle();
    api.offline = true;
    await _tap(t, find.text('Start reading'));
    expect(find.widgetWithText(TextField, '45035'), findsOneWidget,
        reason: 'filled in');
    await _save(t, api, 'Save reading');
    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.text('Started at 45035 km'), findsOneWidget);
    await _close(t, app);
  });

  testWidgets('the book: every day, and a reading put right', (t) async {
    final api = FakeApi()..closeTheDay();
    final app = await _open(t, api);
    expect(find.text('42.0 km today'), findsOneWidget);
    await _tap(t, find.byKey(const ValueKey('meter_book')));
    expect(find.text('45074 km'), findsOneWidget);
    expect(find.text('Counted from here'), findsOneWidget);
    await _tap(t, find.text('45074 km'));
    expect(find.text('Delete this reading'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('meter_km')), '45070');
    await t.pumpAndSettle();
    await _save(t, api, 'Save reading');
    final b = api.bodies['/api/meter'] as Map;
    expect([b['kind'], b['odo_km'], b['date']], ['close', 45070, ymd(0)]);
    await t.dragUntilVisible(find.byType(CupertinoSwitch),
        find.byType(Scrollable).hitTestable().first, const Offset(0, -200));
    await _tap(t, find.byType(CupertinoSwitch).last);
    expect(await Meter.remindAt(), isNull);
    expect(t.takeException(), isNull);
    await _close(t, app);
  });

  for (final lang in ['en', 'mr', 'ur']) {
    testWidgets('nothing is cut on a small phone with large letters, $lang',
        (t) async {
      await t.runAsync(() => Tongue.choose(lang));
      addTearDown(() => Tongue.choose('en'));
      t.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final last = _r('close', -1, 45000);
      for (final m in <Map<String, dynamic>?>[
        {'used': false, 'offer': true},
        {'used': true, 'last': last},
        null
      ]) {
        final api = FakeApi();
        m == null ? api.closeTheDay() : api.meter = m;
        final app = await _open(t, api);
        t.view.physicalSize = const Size(960, 1920);
        await t.pumpAndSettle();
        final card = find.byType(MeterCard);
        await t.dragUntilVisible(card,
            find.byType(Scrollable).hitTestable().first, const Offset(0, -150));
        await Scrollable.ensureVisible(t.element(card), alignment: .4);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull, reason: '$m');
        if (m == null) {
          await _tap(t, find.byKey(const ValueKey('meter_book')));
          expect(t.takeException(), isNull, reason: 'the book');
        }
        await _close(t, app);
      }
    });
  }
}
