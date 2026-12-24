import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_bike/api_client.dart';
import 'package:my_bike/data/local_db.dart';
import 'package:my_bike/data/photo_store.dart';
import 'package:my_bike/screens/month_story.dart';
import 'package:my_bike/screens/studio_screen.dart';
import 'package:my_bike/screens/trip_picture.dart';
import 'package:my_bike/services/studio.dart';
import 'package:my_bike/state/bike_store.dart';
import 'package:my_bike/theme.dart';
import 'package:my_bike/widgets/bike_hero.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'support/app.dart';

Map _month(num m, num petrol, Map<int, num> days,
        {num trips = 14, Map? work, String month = '2026-11'}) =>
    {
      'summary': {
        'total_distance_m': m,
        'est_fuel_used_paise': petrol,
        'total_rides': trips
      },
      if (work != null) 'work': work,
      'daily': [
        for (final e in days.entries)
          {
            'date': '$month-${'${e.key}'.padLeft(2, '0')}',
            'distance_m': e.value
          }
      ],
    };

final _story = MonthStory.of(
    '2026-11',
    _month(412000, 92000, {3: 60000, 14: 210000, 22: 142000},
        work: {'received_paise': 500000, 'real_paise': 381000}),
    _month(380000, 122000, {5: 380000}, month: '2026-10'))!;

void _phone(WidgetTester t) {
  t.view.physicalSize = const Size(1179, 2556);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
}

Future<void> _show(WidgetTester t, Widget page) async {
  _phone(t);
  await t.pumpWidget(MaterialApp(theme: BikeTheme.light(), home: page));
  await t.pumpAndSettle();
}

void main() {
  setUp(mockPlugins);

  group('the story of a month', () {
    test('says only what the two reports hold', () {
      expect(
          [_story.days, _story.best!.day.day, _story.best!.m], [3, 14, 210000]);
      expect([_story.saved, _story.left], [30000, 381000]);
      expect(_story.like, 'About as far as from Mumbai to Pune');
      expect(MonthStory.of('2026-11', _month(0, 0, {}), const {}), isNull,
          reason: 'nothing ridden, nothing to tell');
      final alone =
          MonthStory.of('2026-11', _month(9000, 2000, {1: 9000}), const {})!;
      expect([alone.saved, alone.left, alone.like], [null, null, null],
          reason: 'no comparison with a month that has no trips');
    });

    testWidgets('goes on and back with a tap, and closes at the end',
        (t) async {
      await _show(
          t,
          Builder(
              builder: (c) => TextButton(
                  onPressed: () => openStory(c, _story),
                  child: const Text('open'))));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      expect(find.text('In November you rode'), findsOneWidget);
      expect(find.text('14 trips on 3 days'), findsOneWidget);
      await t.tapAt(const Offset(330, 400));
      await t.pumpAndSettle();
      expect(find.text('Your biggest day'), findsOneWidget);
      await t.tapAt(const Offset(40, 400));
      await t.pumpAndSettle();
      expect(find.text('In November you rode'), findsOneWidget);
      for (final text in [
        'Your biggest day',
        '₹300 less than in October',
        'Your work left you',
        'Share the picture'
      ]) {
        await t.tap(find.text('Next'));
        await t.pumpAndSettle();
        expect(find.text(text), findsOneWidget);
        expect(t.takeException(), isNull);
      }
      // What leaves the app says nothing about money.
      expect(
          find.descendant(
              of: find.byType(StoryPicture),
              matching: find.textContaining('₹')),
          findsNothing);
      await t.tap(find.text('Done'));
      await t.pumpAndSettle();
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('is offered in the first week, and once', (t) async {
      Future<void> home(DateTime now) async {
        final app = TestApp();
        await t.runAsync(app.signIn);
        final store = BikeStore(api: app.api, sync: app.sync);
        addTearDown(store.dispose);
        await t.runAsync(store.init);
        await _show(
            t,
            Scaffold(
                body: StoryCard(key: UniqueKey(), store: store, now: now)));
        await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 60)));
        await t.pumpAndSettle();
      }

      await home(DateTime(2026, 12, 8));
      expect(find.text('Your November'), findsNothing);
      await home(DateTime(2026, 12, 2));
      expect(find.text('Your November'), findsOneWidget);
      await t.tap(find.byTooltip('Close'));
      await t.pumpAndSettle();
      expect(
          (await SharedPreferences.getInstance()).getString(StoryCard.seenKey),
          '2026-11');
      await home(DateTime(2026, 12, 3));
      expect(find.text('Your November'), findsNothing);
    });
  });

  testWidgets('a trip as a picture: places only when wanted, never money',
      (t) async {
    await _show(
        t,
        TripPictureScreen(ride: const {
          'distance_m': 31200,
          'elapsed_sec': 12540,
          'moving_sec': 3600,
          'est_fuel_cost_paise': 7000,
          'business_date': '2026-12-23',
          'start_place': 'Baner',
          'end_place': 'Wakad'
        }, route: const [
          [(lat: 18.5, lng: 73.8), (lat: 18.52, lng: 73.81)],
          [(lat: 18.53, lng: 73.81)],
        ], bike: 'Shine 125'));
    final inside = find.byType(TripPicture);
    Finder has(String x) => find.descendant(
        of: inside, matching: find.textContaining(x, findRichText: true));
    expect(has('31.2'), findsOneWidget);
    expect(has('3h 29m'), findsOneWidget);
    expect(has('Baner'), findsNothing);
    expect(has('₹'), findsNothing);
    await t.ensureVisible(find.byType(Switch).evaluate().isEmpty
        ? find.text('Show from where to where')
        : find.byType(Switch));
    await t.pumpAndSettle();
    final row = t.getRect(find.text('Show from where to where'));
    await t.tapAt(Offset(393 - 45, row.center.dy + 12));
    await t.pumpAndSettle();
    expect(has('Baner'), findsOneWidget);
    await t.ensureVisible(find.text('Dark'));
    await t.tap(find.text('Dark'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  group('the own bike in the studio', () {
    late Directory dir;
    var answer = <String, Object>{};
    setUp(() {
      dir = Directory.systemTemp.createTempSync('studio');
      final m =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      m.setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => dir.path);
      m.setMockMethodCallHandler(Studio.phone, (c) async {
        expect(File(c.arguments['from'] as String).existsSync(), isTrue);
        if (answer['ok'] == true) {
          File('assets/bike/bike.webp').copySync(c.arguments['to'] as String);
        }
        return answer;
      });
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('only what was accepted is shown, and the photo comes back', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      await PhotoStore.keep(LocalDb.owner, 'bike/a.jpg',
          File('assets/bike/bike.webp').readAsBytesSync());
      answer = {'ok': true, 'width': 1100, 'height': 550};
      final made = await Studio.make(ApiFake(), 'bike/a.jpg');
      expect([made.cut!.ratio, Studio.of('bike/a.jpg')], [2, null],
          reason: 'not before it was accepted');
      await Studio.use('bike/a.jpg', made.cut!, made.why);
      expect(Studio.of('bike/a.jpg')!.ratio, 2);
      expect(Studio.of('bike/b.jpg'), isNull, reason: 'another photo');
      Studio.of('bike/a.jpg')!.file.deleteSync();
      expect(Studio.of('bike/a.jpg'), isNull, reason: 'signed out');
      await Studio.use('bike/a.jpg', made.cut!, made.why);
      await Studio.leave('bike/a.jpg');
      expect(Studio.of('bike/a.jpg'), isNull);
      answer = {'ok': false, 'why': 'none'};
      expect((await Studio.make(ApiFake(), 'bike/a.jpg')).why, 'none');
    });

    testWidgets('says what to do when no bike is found', (t) async {
      answer = {'ok': false, 'why': 'none'};
      _phone(t);
      await t.runAsync(() => PhotoStore.keep(LocalDb.owner, 'bike/a.jpg',
          File('assets/bike/bike.webp').readAsBytesSync()));
      await t.pumpWidget(MaterialApp(
          theme: BikeTheme.light(),
          home: StudioScreen(api: ApiFake(), photo: 'bike/a.jpg')));
      for (var i = 0; i < 8; i++) {
        await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(
          find.textContaining('from the side, in good light'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('Show it on Home'), findsNothing);
    });

    testWidgets('a wide and a high one both fit the floor', (t) async {
      for (final ratio in [2.4, .6]) {
        await _show(
            t,
            Center(
                child: StudioStage(
                    cut: (file: File('assets/bike/bike.webp'), ratio: ratio),
                    figure: '233',
                    size: const Size(372, 300))));
        final box = t.getRect(find.byType(Image));
        final floor = t.getRect(find.byType(StudioStage));
        expect(box.width, lessThanOrEqualTo(floor.width), reason: '$ratio');
        expect(box.top, greaterThan(floor.top), reason: '$ratio');
        expect(box.width / box.height, closeTo(ratio, .01));
      }
    });
  });
}

class ApiFake extends BikeApi {
  @override
  Future<Uint8List> photo(String key) async => Uint8List(0);
}
