import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_bike/screens/tabs/trips_tab.dart';
import 'package:my_bike/api_client.dart';
import 'package:my_bike/data/local_db.dart';
import 'package:my_bike/guide/guide.dart';
import 'package:my_bike/guide/whats_new.dart';
import 'package:my_bike/services/gps_warmup.dart';
import 'package:my_bike/services/updater_service.dart';
import 'package:my_bike/state/bike_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'support/app.dart';
import 'support/fakes.dart';

Future<TestApp> _open(WidgetTester t, [FakeApi? api]) async {
  t.view.physicalSize = const Size(1179, 2556);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  final app = TestApp(api);
  await app.signIn();
  await t.pumpWidget(app.widget);
  await t.pumpAndSettle();
  return app;
}

Finder _tab(String label) => find.text(label).hitTestable().last;

Future<void> _tapTab(WidgetTester t, String label) async {
  // The person's page opens from the photo in the heading.
  await t.tap(label == 'Profile'
      ? find.byKey(const ValueKey('person')).hitTestable()
      : _tab(label));
  await t.pumpAndSettle();
}

Future<void> _back(WidgetTester t) async {
  await t.binding.handlePopRoute();
  await t.pumpAndSettle();
}

Future<void> _openDocuments(WidgetTester t) async {
  await t.scrollUntilVisible(find.text('Documents'), 200,
      scrollable: find.byType(Scrollable).hitTestable().first);
  // To the middle, however long the page is.
  await Scrollable.ensureVisible(t.element(find.text('Documents')),
      alignment: .5);
  await t.pumpAndSettle();
  await t.tap(find.text('Documents'));
}

/// The first alert has become more serious since.
class _Worse extends FakeApi {
  @override
  List<Map<String, dynamic>> get alerts => [
        for (final (i, a) in super.alerts.indexed)
          i == 0 ? {...a, 'severity': 'worse'} : a
      ];
}

/// The row of the trip from Baner to Hinjawadi, by where it ended.
final _trip2 = find.descendant(
    of: find.ancestor(of: find.text('Baner'), matching: find.byType(TripRow)),
    matching: find.text('Hinjawadi'));

void main() {
  setUp(mockPlugins);

  testWidgets('every tab opens and shows its data', (t) async {
    await _open(t);
    expect(find.text('370'), findsOneWidget);
    expect(find.textContaining('24,863 km run', findRichText: true),
        findsOneWidget);
    expect(find.text('Where to?'), findsOneWidget);
    await t.drag(find.byType(CustomScrollView).first, const Offset(0, -500));
    await t.pumpAndSettle();
    expect(find.text('Mark as done'), findsOneWidget);
    await _tapTab(t, 'Trips');
    expect(_trip2.hitTestable(), findsOneWidget);
    expect(find.textContaining('Trip 2').hitTestable(), findsOneWidget);
    await _tapTab(t, 'Transactions');
    expect(find.text('Spent this month'), findsOneWidget);
    await _tapTab(t, 'Reports');
    expect(find.text('Balance'), findsOneWidget);
    await _tapTab(t, 'Profile');
    expect(find.text('Asha Patil'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('the last tab is the person: details, photo, totals, bike',
      (t) async {
    final app = await _open(t);
    expect(find.text('More'), findsNothing);
    await _tapTab(t, 'Profile');
    expect(find.text('Asha Patil').hitTestable(), findsOneWidget);
    expect(find.text('212'), findsOneWidget);
    expect(find.text('4,712'), findsOneWidget);
    expect(find.bySemanticsLabel('Add photo'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Finish your profile'));
    await t.pumpAndSettle();
    expect(find.text('For an emergency', skipOffstage: false), findsWidgets);
    await _back(t);
    // With everything filled in it no longer asks.
    await app.account.set({...sampleUser, 'completion': 100, 'missing': []});
    await t.pumpAndSettle();
    expect(find.text('My details'), findsOneWidget);
    await t.scrollUntilVisible(find.text('137 km left'), 200,
        scrollable: find.byType(Scrollable).hitTestable().first);
    expect(find.text('21 days left'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('back goes page, then Home, then leaves the app', (t) async {
    var exits = 0;
    t.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (c) async {
      if (c.method == 'SystemNavigator.pop') exits++;
      return null;
    });
    await _open(t);
    await _tapTab(t, 'Profile');
    await _openDocuments(t);
    await t.pumpAndSettle();
    expect(find.text('Insurance policy').hitTestable(), findsOneWidget);

    await _back(t);
    expect(find.text('Insurance policy').hitTestable(), findsNothing);
    expect(find.text('Documents').hitTestable(), findsOneWidget);
    await _back(t);
    expect(find.text('Slide to start').hitTestable(), findsOneWidget);
    expect(exits, 0);
    await _back(t);
    expect(exits, 1);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('the petrol is set right from Home after it went to reserve',
      (t) async {
    final app = await _open(t);
    await t.tap(find.bySemanticsLabel('Petrol in the tank'));
    await t.pumpAndSettle();
    expect(find.textContaining('My Bike works out 6.70 L'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('tank_l')), '1.5');
    await t.enterText(find.byKey(const ValueKey('tank_km')), '27.6');
    await t.pumpAndSettle();
    // 27.6 km at 55.2 a litre are half a litre.
    expect(find.text('1.00 L'), findsOneWidget);
    expect(find.text('55 km'), findsOneWidget);
    expect(find.textContaining('5.7 L too high'), findsOneWidget);
    await t.ensureVisible(find.text('Set it right'));
    await t.tap(find.text('Set it right'));
    await t.pumpAndSettle();
    expect(app.api.bodies['/api/bikes/bike_1/fuel']!['litres'], 1.0);
    // The reserve of the bike is remembered, and the litres can be said too.
    await t.tap(find.bySemanticsLabel('Petrol in the tank'));
    await t.pumpAndSettle();
    expect(find.text('1.5'), findsOneWidget);
    await t.tap(find.text('I know the litres'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('tank_l')), '4');
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Set it right'));
    await t.tap(find.text('Set it right'));
    await t.pumpAndSettle();
    expect(app.api.bodies['/api/bikes/bike_1/fuel']!['litres'], 4);
    await t.pump(const Duration(seconds: 5));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('the day stays under the heading while its trips go by',
      (t) async {
    await _open(t);
    await _tapTab(t, 'Trips');
    final list = find.byType(CustomScrollView).hitTestable().first;
    // A low screen, so that there is enough to move.
    t.view.physicalSize = const Size(1179, 1300);
    await t.pumpAndSettle();
    await t.drag(list, const Offset(0, -560));
    await t.pumpAndSettle();
    final at = t.getTopLeft(find.text('Today').hitTestable());
    await t.drag(list, const Offset(0, -60));
    await t.pumpAndSettle();
    expect(at.dy, lessThan(80), reason: 'right under the heading');
    expect(t.getTopLeft(find.text('Today').hitTestable()), at);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a tab keeps its page; tapping it again returns to its root',
      (t) async {
    await _open(t);
    await _tapTab(t, 'Trips');
    await t.tap(_trip2.hitTestable());
    await t.pumpAndSettle();
    expect(find.text('Total time').hitTestable(), findsOneWidget);
    await _tapTab(t, 'Home');
    await _tapTab(t, 'Trips');
    expect(find.text('Total time').hitTestable(), findsOneWidget);
    await _tapTab(t, 'Trips');
    expect(find.text('Total time').hitTestable(), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('headings stay while the page moves, with the person in them',
      (t) async {
    await _open(t);
    final person = find.byKey(const ValueKey('person')).hitTestable();
    // Not in the bar of tabs any more.
    expect(find.text('Profile'), findsNothing);
    for (final tab in ['Home', 'Trips', 'Transactions', 'Reports']) {
      if (tab != 'Home') await _tapTab(t, tab);
      final name = find.text(tab == 'Home' ? 'Shine 125' : tab).hitTestable();
      final at = (t.getTopLeft(name.first), t.getTopLeft(person));
      await t.drag(find.byType(CustomScrollView).hitTestable().last,
          const Offset(0, -420));
      await t.pumpAndSettle();
      expect((t.getTopLeft(name.first), t.getTopLeft(person)), at, reason: tab);
    }
    // Back from the person's page is where one came from.
    await t.tap(person);
    await t.pumpAndSettle();
    expect(find.text('Asha Patil').hitTestable(), findsOneWidget);
    await _back(t);
    expect(find.text('Income').hitTestable(), findsWidgets);
    expect(find.text('Asha Patil').hitTestable(), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('back closes an open sheet before anything else', (t) async {
    await _open(t);
    await t.tap(find.bySemanticsLabel('Add'));
    await t.pumpAndSettle();
    await t.tap(find.text('Petrol'));
    await t.pumpAndSettle();
    expect(find.text('Scan bill to fill in'), findsOneWidget);
    await _back(t);
    expect(find.text('Scan bill to fill in'), findsNothing);
    expect(find.text('Slide to start').hitTestable(), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a full slide starts tracking; ending shows the numbered trip',
      (t) async {
    final app = await _open(t);
    final slider = find.text('Slide to start');
    await t.tap(slider);
    await t.pumpAndSettle();
    await t.drag(slider, const Offset(90, 0));
    await t.pumpAndSettle();
    expect(gpsCalls, isNot(contains('start')));

    await t.drag(slider, const Offset(340, 0));
    await t.pumpAndSettle();
    expect(gpsCalls, contains('start'));
    expect(app.api.writes, contains('POST /api/rides/start'));
    expect(app.api.bodies['/api/rides/start']!['at'], isNotNull);
    expect(app.gps.serverRideId, 'srv_1');
    expect(find.text('Finding GPS'), findsWidgets);
    expect(find.text('km/h'), findsOneWidget);

    // The phone was locked: the service kept these fixes for the app.
    final now = DateTime.now().millisecondsSinceEpoch;
    pendingFixes = [
      for (var i = 0; i < 60; i++)
        {
          'ride_id': app.gps.localRideId,
          'time_ms': now + i * 2000,
          'mono_ms': 1000 + i * 2000,
          'lat': 18.5 + i * 0.0002,
          'lng': 73.8,
          'accuracy': 6.0,
          'speed': 11.0,
        }
    ];
    await t.tap(find.text('End'));
    await t.pumpAndSettle();
    await t.tap(find.text('End trip').last);
    await t.pumpAndSettle();
    final sent = app.api.bodies['/api/rides/srv_1/close']!;
    expect(sent['gps_distance_m'], closeTo(1312, 30));
    expect(sent['start_place'], 'Baner');
    expect(sent['place'], 'Wakad');
    expect(sent['track_polyline'], isNotEmpty);
    expect(sent['start_lat'], closeTo(18.5, .001));
    expect((sent['stats'] as Map)['max_kmh'], closeTo(39.6, .1));
    expect(find.text('Trip 3').hitTestable(), findsWidgets);
    expect(app.gps.localRideId, isNull);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('during a trip the map stays clear, with what is near and help',
      (t) async {
    final opened = <String>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('com.mybike.my_bike/updater'), (c) async {
      if (c.method != 'openExternalUrl') return null;
      final a = c.arguments as Map;
      opened.add('${a['url']} ${a['text'] ?? ''}'.trim());
      return true;
    });
    final app = await _open(t);
    await t.drag(find.text('Slide to start'), const Offset(340, 0));
    await t.pumpAndSettle();
    final now = DateTime.now().millisecondsSinceEpoch;
    pendingFixes = [
      for (var i = 0; i < 20; i++)
        {
          'ride_id': app.gps.localRideId,
          'time_ms': now + i * 2000,
          'mono_ms': 1000 + i * 2000,
          'lat': 18.5 + i * 0.0002,
          'lng': 73.8,
          'accuracy': 6.0,
          'speed': 11.0,
          'bearing': 0.0,
        }
    ];
    await app.gps.catchUp();
    pendingFixes = [];
    await t.pumpAndSettle();

    // One line; the rest comes when it is pressed, and goes again.
    expect(find.text('Pause'), findsNothing);
    expect(find.text('Reports').hitTestable(), findsNothing);
    final low = t.getTopLeft(find.text('End'));
    expect(low.dy, greaterThan(760), reason: 'the map keeps the screen');
    await t.tap(find.byIcon(CupertinoIcons.chevron_up));
    await t.pumpAndSettle();
    expect(find.text('Reports').hitTestable(), findsOneWidget);
    await t.tap(find.text('Pause'));
    await t.pumpAndSettle();
    expect(find.text('Paused'), findsWidgets);
    await t.tap(find.text('Resume'));
    await t.pumpAndSettle();
    await t.tap(find.byIcon(CupertinoIcons.chevron_down));
    await t.pumpAndSettle();
    expect(find.text('Pause'), findsNothing);

    // Food: asked for once, though it is opened twice.
    int asked() =>
        app.api.requests.where((r) => r.contains('near=restaurant')).length;
    await t.tap(find.text('Food'));
    await t.pumpAndSettle();
    expect(app.api.requests.where((r) => r.contains('near=restaurant')).single,
        contains('more=1'));
    expect(find.text('Hotel Shreyas'), findsOneWidget);
    expect(find.text('250 m ahead'), findsOneWidget);
    expect(find.textContaining('Open now', findRichText: true), findsOneWidget);
    await t.tap(find.byTooltip('Call').first);
    await t.pumpAndSettle();
    expect(opened.single, 'tel:02012345678');
    await t.drag(find.text('Hotel Shreyas'), const Offset(-320, 0));
    await t.pumpAndSettle();
    expect(find.text('Vaishali').hitTestable(), findsOneWidget);
    expect(find.textContaining('behind you'), findsOneWidget);
    await t.tap(find.text('Food'));
    await t.pumpAndSettle();
    expect(find.text('Vaishali'), findsNothing);
    await t.tap(find.text('Food'));
    await t.pumpAndSettle();
    expect(find.text('Hotel Shreyas'), findsOneWidget);
    expect(asked(), 1);
    // Riding on, the line comes back by itself.
    await t.pump(const Duration(seconds: 46));
    await t.pumpAndSettle();
    expect(find.text('Hotel Shreyas'), findsNothing);

    await app.account.set({...sampleUser, 'emergency_phone': '98000 00000'});
    await t.pumpAndSettle();
    await t.tap(find.text('Help'));
    await t.pumpAndSettle();
    await t.tap(find.text('Call 112'));
    await t.pumpAndSettle();
    expect(opened.last, 'tel:112');
    await t.ensureVisible(find.text('Send where I am'));
    await t.tap(find.text('Send where I am'));
    await t.pumpAndSettle();
    expect(opened.last, startsWith('smsto:9800000000 I need help.'));
    expect(opened.last, contains('query=18.503800,73.800000'));
    await t.ensureVisible(find.text('Nearest hospital'));
    await t.tap(find.text('Nearest hospital'));
    await t.pumpAndSettle();
    expect(app.api.requests.last, contains('near=hospital'));
    await t.pumpWidget(const SizedBox());
    app.gps.dispose();
  });

  testWidgets('a usual place opens its ways and starts the trip there',
      (t) async {
    final app = await _open(t);
    await _tapTab(t, 'Trips');
    await t.tap(find.bySemanticsLabel('Add'));
    await t.pumpAndSettle();
    await t.dragUntilVisible(find.text('Where to?'),
        find.byType(SingleChildScrollView).last, const Offset(0, -200));
    await t.tap(find.text('Where to?'));
    await t.pumpAndSettle();
    expect(find.text('Hinjawadi?'), findsOneWidget);
    expect(find.text('You usually leave at 9:05 AM'), findsOneWidget);
    expect(find.text('Set work'), findsOneWidget);

    // Three letters are needed, and Google is asked where it is only for the
    // one that is picked, in the same session.
    await t.enterText(find.byType(CupertinoSearchTextField), 'th');
    await t.pump(const Duration(milliseconds: 600));
    expect(app.api.requests.where((r) => r.contains('suggest')), isEmpty);
    await t.enterText(find.byType(CupertinoSearchTextField), 'tha');
    await t.pump(const Duration(milliseconds: 600));
    await t.pumpAndSettle();
    final asked = app.api.requests.where((r) => r.contains('suggest?q=th'));
    expect(asked.single, contains('lat=18.5'));
    expect(find.text('Thane West'), findsWidgets);
    await t.tap(find.text('Thane Railway Station'));
    await t.pumpAndSettle();
    String session(String r) => Uri.parse(r).queryParameters['session']!;
    final pick = app.api.requests.where((r) => r.contains('places/pick'));
    expect(session(pick.single), session(asked.single));
    expect(find.text('38 min'), findsOneWidget);
    expect(find.text('7 min more because of traffic'), findsOneWidget);
    await t.tap(find.text('42 min'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Start trip'));
    await t.tap(find.text('Start trip'));
    await t.pumpAndSettle();
    expect(app.api.bodies['/api/rides/start']!['planned_distance_m'], 12900);
    expect(app.api.bodies['/api/rides/start'],
        isNot(contains('planned_polyline')));
    expect(find.text('End').hitTestable(), findsOneWidget);
    expect(app.gps.destination!.label, 'Thane Railway Station');
    expect(app.gps.destination!.token, 'pashan');
    await t.pumpWidget(const SizedBox());
    app.gps.dispose();
  });

  testWidgets('Home opens the search, the way home and the pumps near by',
      (t) async {
    final app = await _open(t);
    await t.tap(find.text('Where to?'));
    await t.pumpAndSettle();
    // The keyboard is there at once.
    expect(t.testTextInput.isVisible, isTrue);
    // Nothing begins like it: the whole of it is looked for instead.
    await t.enterText(find.byType(CupertinoSearchTextField), 'zz fuel');
    await t.pump(const Duration(milliseconds: 600));
    await t.pumpAndSettle();
    expect(
        app.api.requests.where((r) => r.contains('search?q=zz')), hasLength(1));
    expect(find.text('Sample Fuels'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();

    expect(find.bySemanticsLabel(RegExp('^Home, ')), findsWidgets);
    await t.tap(find.bySemanticsLabel('Work, Set'));
    await t.pumpAndSettle();
    expect(find.text('Where do you work?'), findsWidgets);
    await t.pageBack();
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel('Petrol, Near me'));
    await t.pumpAndSettle();
    expect(app.api.requests.last, contains('near=gas_station'));
    await t.pumpWidget(const SizedBox());
    app.gps.dispose();
  });

  testWidgets('away from the bike, Home knows where it stands and leads there',
      (t) async {
    final opened = <String>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('com.mybike.my_bike/updater'), (c) async {
      opened.add('${c.arguments}');
      return true;
    });
    // The phone is at 18.5, 73.8 (see mockPlugins).
    final app = await _open(
        t,
        FakeApi()
          ..parked = {
            'lat': 18.51,
            'lng': 73.8,
            'at': '2026-12-23T09:00:00.000Z',
            'place': 'Hinjawadi',
            'note': 'Pillar 14',
          });
    final card = find.text('Your bike is 1.1 km away');
    await Scrollable.ensureVisible(t.element(card), alignment: .5);
    await t.pumpAndSettle();
    await t.tap(card);
    await t.pumpAndSettle();
    expect(find.textContaining('Pillar 14').hitTestable(), findsWidgets);
    expect(find.text('1.1 km'), findsOneWidget);
    await t.ensureVisible(find.text('Walk there with Google Maps'));
    await t.tap(find.text('Walk there with Google Maps'));
    await t.pumpAndSettle();
    expect(Uri.decodeFull(opened.single), contains('destination=18.51,73.8'));
    expect(opened.single, contains('travelmode=walking'));

    // Another floor: kept with the place, on the server too.
    await t.ensureVisible(find.text('Remark'));
    await t.tap(find.text('Remark'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, 'Basement 2');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    final sent = app.api.bodies['/api/bikes/bike_1/parked']!;
    expect([sent['lat'], sent['note']], [18.51, 'Basement 2']);
    expect(find.textContaining('Basement 2').hitTestable(), findsWidgets);
    await t.pump(const Duration(seconds: 3));
    await t.pumpWidget(const SizedBox());
    app.gps.dispose();
  });

  testWidgets('a petrol budget and a drop in mileage are said on Home',
      (t) async {
    final app = await _open(
        t,
        FakeApi()
          ..signs = [
            {
              'id': 'mileage_1',
              'kind': 'mileage',
              'severity': 'warning',
              'bike_name': 'Shine 125',
              'now_kmpl': 45,
              'usual_kmpl': 55
            },
            {
              'id': 'budget_1',
              'kind': 'budget',
              'severity': 'error',
              'bike_name': 'Shine 125',
              'used_paise': 210000,
              'budget_paise': 200000
            },
            {'id': 'new_1', 'kind': 'something_later', 'severity': 'error'},
          ]);
    Future<void> tap(String text) async {
      await t.scrollUntilVisible(find.text(text), 200,
          scrollable: find.byType(Scrollable).hitTestable().first);
      await Scrollable.ensureVisible(t.element(find.text(text)), alignment: .5);
      await t.pumpAndSettle();
      await t.tap(find.text(text).hitTestable());
      await t.pumpAndSettle();
    }

    await t.tap(find.byTooltip('Alerts'));
    await t.pumpAndSettle();
    expect(find.text('45 km/L instead of 55'), findsOneWidget);
    expect(find.text('₹100 over ₹2,000'), findsOneWidget);
    await t.tap(find.text('Mileage is down'));
    await t.pumpAndSettle();
    expect(find.text('Air in the tyres'), findsOneWidget);
    Navigator.of(t.element(find.text('Air in the tyres'))).pop();
    await t.pumpAndSettle();
    await _back(t);

    await tap('Set a petrol budget');
    await t.tap(find.text('Save'));
    await t.pump();
    expect(app.api.bodies, isNot(contains('/api/bikes/bike_1/budget')));
    await t.enterText(find.byKey(const ValueKey('budget_rs')), '2500');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(app.api.bodies['/api/bikes/bike_1/budget'], {'rs': 2500});
    await t.pump(const Duration(seconds: 3));
    await t.pumpWidget(const SizedBox());
    app.gps.dispose();
  });

  testWidgets('Reports say what work really left and when it pays best',
      (t) async {
    await _open(t);
    await _tapTab(t, 'Reports');
    Finder on(String text) => find.text(text);
    await t.scrollUntilVisible(on('Pays best for you'), 200,
        scrollable: find.byType(Scrollable).hitTestable().first);
    expect(on('₹10,241'), findsOneWidget);
    expect(on('₹189 an hour'), findsOneWidget);
    expect(on('Evening, 4 to 9'), findsOneWidget);
    expect(on('Afternoon, 11 to 4'), findsNothing, reason: 'too few trips');
    expect(find.textContaining('On 2 days no work trip'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a forgotten trip needs only its kilometres', (t) async {
    final app = await _open(t);
    await t.tap(find.text('Forgot to start?'));
    await t.pumpAndSettle();
    await t.tap(find.text('Save trip'));
    await t.pump();
    expect(app.api.writes, isEmpty);
    await t.enterText(find.byKey(const ValueKey('forgot_km')), '12.4');
    await t.pump();
    // Worked out while it is typed, from the mileage and the price.
    expect(find.text('0.22 L'), findsOneWidget);
    expect(find.text('₹24'), findsOneWidget);
    expect(find.text('357 km'), findsOneWidget);
    await t.ensureVisible(find.text('Forgot to start'));
    await t.tap(find.text('Forgot to start'));
    app.api.replies['/api/rides/add'] = ApiResult(201, true, {
      'ok': true,
      'ride': {'id': 'r9', 'distance_m': 12400, 'est_fuel_cost_paise': 2400}
    });
    await t.ensureVisible(find.text('Save trip'));
    await t.tap(find.text('Save trip'));
    await t.pumpAndSettle();
    final sent = app.api.bodies['/api/rides/add']!;
    expect(sent['distance_km'], 12.4);
    expect(sent['note'], 'Forgot to start');
    expect(sent['bike_id'], 'bike_1');
    expect(find.text('Save trip'), findsNothing);
    await t.pump(const Duration(seconds: 3));
    await t.pumpWidget(const SizedBox());
    app.gps.dispose();
  });

  testWidgets('a usual way fills in a forgotten trip', (t) async {
    final app = await _open(t);
    app.api.usualWays = true;
    await t.tap(find.text('Forgot to start?'));
    await t.pumpAndSettle();
    expect(find.text('Last trip · Ridden 3 times'), findsOneWidget);
    expect(find.text('Home → Aundh'), findsNothing, reason: 'three are enough');
    await t.tap(find.text('Home → Work'));
    await t.pumpAndSettle();
    final km = find.byKey(const ValueKey('forgot_km'));
    String said() => t.widget<TextField>(km).controller!.text;
    expect(said(), '12.4');
    expect(find.text('0.22 L'), findsOneWidget);
    // A little further is still that way; much further is another one.
    await t.enterText(km, '13');
    await t.pump();
    app.api.replies['/api/rides/add'] = ApiResult(201, true, {
      'ok': true,
      'ride': {'id': 'r9', 'distance_m': 13000, 'est_fuel_cost_paise': 2400}
    });
    await t.ensureVisible(find.text('Save trip'));
    await t.pumpAndSettle();
    await t.tap(find.text('Save trip'));
    await t.pumpAndSettle();
    final sent = app.api.bodies['/api/rides/add']!;
    expect(sent['distance_km'], 13);
    expect(sent['same_way_as'], 'w2');
    await t.pump(const Duration(seconds: 4));
    await t.tap(find.text('Forgot to start?'));
    await t.pumpAndSettle();
    await t.tap(find.text('Home → Work'));
    await t.enterText(km, '40');
    await t.pump();
    await t.ensureVisible(find.text('Save trip'));
    await t.pumpAndSettle();
    await t.tap(find.text('Save trip'));
    await t.pumpAndSettle();
    expect(app.api.bodies['/api/rides/add']!.containsKey('same_way_as'), false);
    await t.pump(const Duration(seconds: 4));
    await t.pumpWidget(const SizedBox());
    app.gps.dispose();
  });

  testWidgets('Home speaks of location only when it is off or not allowed',
      (t) async {
    await _open(t);
    expect(find.textContaining('Location'), findsNothing);
    expect(find.textContaining('GPS'), findsNothing);
    GpsWarmup.state.value = GpsReady.switchedOff;
    await t.pumpAndSettle();
    expect(find.text('Location is off'), findsOneWidget);
    expect(find.text('Turn on'), findsOneWidget);
    GpsWarmup.state.value = GpsReady.ready;
    await t.pumpAndSettle();
    expect(find.text('Turn on'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a trip made offline is queued with its start and end',
      (t) async {
    final app = await _open(t);
    app.api.offline = true;
    await t.drag(find.text('Slide to start'), const Offset(340, 0));
    await t.pumpAndSettle();
    final id = app.gps.localRideId;
    await t.tap(find.text('End'));
    await t.pumpAndSettle();
    await t.tap(find.text('End trip').last);
    await t.pumpAndSettle();
    final waiting = await app.sync.waiting();
    expect([for (final q in waiting) q.type], ['ride_start', 'ride_close']);
    expect(waiting.first.body['client_ride_id'], id);
    expect(waiting.last.body.containsKey('start_place'), true);
    expect((await LocalDb.mutation('close_$id'))!['path'],
        '/api/rides/{{RIDE_ID:$id}}/close');
    await t.pump(const Duration(seconds: 3));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('no trip starts without location permission', (t) async {
    locationAllowed = false;
    addTearDown(() => locationAllowed = true);
    final app = await _open(t);
    await t.drag(find.text('Slide to start'), const Offset(340, 0));
    await t.pumpAndSettle();
    expect(find.text('Location is off for My Bike'), findsOneWidget);
    expect(app.api.writes, isEmpty);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('search finds screens and records from one letter, never blank',
      (t) async {
    await _open(t);
    await t.tap(find.byTooltip('Search'));
    await t.pumpAndSettle();
    expect(find.text('Suggestions'), findsOneWidget);
    await t.enterText(find.byType(EditableText), 'b');
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    expect(find.text('Your records'), findsOneWidget);
    await t.enterText(find.byType(EditableText), 'garage');
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    expect(find.text('Sample Auto Garage'), findsOneWidget);
    await t.enterText(find.byType(EditableText), 'zzqx');
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    expect(
        find.textContaining('Nothing is recorded with "zzqx"'), findsOneWidget);
    expect(find.text('Start trip'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('with a live connection only a change is read', (t) async {
    final app = await _open(t, FakeApi()..live = true);
    app.api.requests.clear();
    await t.pump(BikeStore.liveInterval * 4);
    await t.pumpAndSettle();
    expect(app.api.requests, isEmpty);
    app.api.latestOdoM = 25000000;
    app.api.push!();
    await t.pumpAndSettle();
    expect(find.textContaining('25,000 km run', findRichText: true),
        findsOneWidget);
    expect(app.api.requests.length, 1);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('server changes appear by themselves', (t) async {
    final app = await _open(t);
    app.api.latestOdoM = 25000000;
    await t.pump(BikeStore.liveInterval);
    await t.pumpAndSettle();
    expect(find.textContaining('25,000 km run', findRichText: true),
        findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('offline first start says so instead of showing empty data',
      (t) async {
    final app = await _open(t, FakeApi()..failGets = true);
    expect(find.text('Cannot load your bike'), findsOneWidget);
    await _tapTab(t, 'Trips');
    expect(find.text('Could not load this page'), findsOneWidget);
    app.api.failGets = false;
    await t.pump(BikeStore.liveInterval);
    await t.pumpAndSettle();
    expect(_trip2.hitTestable(), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('theme choice reaches the first page of a tab', (t) async {
    await _open(t);
    await _tapTab(t, 'Profile');
    await t.scrollUntilVisible(find.text('Appearance'), 200,
        scrollable: find.byType(Scrollable).hitTestable().first);
    await Scrollable.ensureVisible(t.element(find.text('Appearance')),
        alignment: .5);
    await t.pumpAndSettle();
    await t.tap(find.text('Appearance'));
    await t.pumpAndSettle();
    await t.tap(find.text('Dark'));
    await t.pumpAndSettle();
    expect(Theme.of(t.element(find.text('Dark'))).brightness, Brightness.dark);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('an update is offered with its news and goes on behind the app',
      (t) async {
    final app = await _open(t);
    app.updater.availableUpdate = UpdateManifest.fromJson({
      'versionName': '9.2.0',
      'versionCode': 90200,
      'notes': {'en': 'First news\nSecond news'}
    });
    app.updater.state = UpdaterState.available;
    await app.updater.setWifiOnly(true);
    await t.pumpAndSettle();
    expect(find.text('New update is ready'), findsOneWidget);
    expect(find.text('Second news'), findsOneWidget);
    await t.tap(find.text('Later'));
    await t.pumpAndSettle();
    expect(find.text('New update is ready'), findsNothing);
    // Not again until the app is opened anew.
    await app.updater.setWifiOnly(true);
    await t.pumpAndSettle();
    expect(find.text('New update is ready'), findsNothing);

    await t.pumpWidget(const SizedBox());
  });

  testWidgets('"Update now" starts at once and shows live how far it is',
      (t) async {
    final calls = <String>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('com.mybike.my_bike/updater'), (c) async {
      calls.add(c.method);
      return switch (c.method) {
        'canRequestInstalls' => true,
        'isMetered' => false,
        'installApk' => {'started': true},
        _ => null,
      };
    });
    final app = await _open(t);
    final u = app.updater;
    u.availableUpdate = UpdateManifest.fromJson({
      'versionName': '9.2.0',
      'versionCode': 90200,
      'sizeBytes': 61 * 1048576,
      'apkUrl':
          'https://github.com/oneclicksolutiononline-max/bike/releases/download/v9.2.0/MyBike.apk',
      'notes': {'en': 'First news'}
    });
    u.state = UpdaterState.available;
    // Somewhere to wait, so that the popup can be looked at meanwhile.
    u.newClient = () => MockClient((_) => Completer<http.Response>().future);
    await u.setWifiOnly(true);
    await t.pumpAndSettle();
    await t.runAsync(() async {
      await t.tap(find.text('Update now'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await t.pump(const Duration(milliseconds: 400));
    expect(u.wanted, isTrue);
    expect(calls, contains('isMetered'));
    expect(u.state, UpdaterState.downloading);
    // The popup stays, with the numbers as they are.
    u
      ..downloadProgress = .45
      ..downloadedBytes = 27 * 1048576;
    await u.setWifiOnly(true);
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Updating My Bike'), findsOneWidget);
    expect(find.text('45%'), findsOneWidget);
    expect(find.text('27.0 MB of 61.0 MB'), findsOneWidget);

    // Closed it goes on, and nothing lies over the pages.
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();
    expect(find.text('45%'), findsNothing);
    expect(u.state, UpdaterState.downloading);
    await _tapTab(t, 'Trips');
    expect(_trip2.hitTestable(), findsOneWidget);
    await _tapTab(t, 'Profile');
    expect(find.text('45%', skipOffstage: false), findsOneWidget);

    // The file is there: it is said before My Bike closes.
    u
      ..state = UpdaterState.readyToInstall
      ..verifiedApkPath = '/x.apk';
    await u.setWifiOnly(true);
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('Installs in'), findsOneWidget);
    expect(calls, isNot(contains('installApk')));
    for (var i = 0; i < 9; i++) {
      await t.pump(const Duration(seconds: 1));
    }
    expect(calls, contains('installApk'));
    expect(u.state, UpdaterState.installing);
    u.installing(.6);
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('60%'), findsOneWidget);
    u.cancelDownload();
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('My Bike is handed on as a link or as the app itself', (t) async {
    final shared = <String>[];
    final m = t.binding.defaultBinaryMessenger;
    m.setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'), (c) async {
      final a = c.arguments as Map;
      shared.add('${a['text'] ?? a['paths']}');
      return 'done';
    });
    m.setMockMethodCallHandler(
        const MethodChannel('com.mybike.my_bike/updater'),
        (c) async => c.method == 'ownFile' ? {'path': '/x/MyBike.apk'} : null);
    await _open(t);
    await _tapTab(t, 'Profile');
    Future<void> open() async {
      await t.scrollUntilVisible(find.text('Share My Bike'), 200,
          scrollable: find.byType(Scrollable).hitTestable().first);
      await t.drag(
          find.byType(Scrollable).hitTestable().first, const Offset(0, -120));
      await t.pumpAndSettle();
      await t.tap(find.text('Share My Bike'));
      await t.pumpAndSettle();
    }

    await open();
    await t.tap(find.text('Send the link'));
    await t.pumpAndSettle();
    expect(shared.single, endsWith('/get?l=en'));
    expect(shared.single, contains('https://'));
    await open();
    await t.tap(find.text('Send the app itself'));
    await t.pumpAndSettle();
    expect(shared.last, contains('MyBike.apk'));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('read alerts are no longer counted, more serious ones are',
      (t) async {
    final app = await _open(t);
    Finder number(String n) => find.descendant(
        of: find.byWidgetPredicate(
            (w) => w is GuideTarget && w.id == 'home_alerts'),
        matching: find.text(n));
    final all = app.api.alerts.length;
    expect(all, greaterThan(0));
    expect(number('$all'), findsOneWidget);
    await t.tap(find.byTooltip('Alerts').hitTestable());
    await t.pumpAndSettle();
    await _back(t);
    expect(number('$all'), findsNothing);
    // Also the next time My Bike is opened.
    await t.pumpWidget(const SizedBox());
    await _open(t);
    expect(number('$all'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await _open(t, _Worse());
    expect(number('1'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  group('the guide after an update', () {
    Future<TestApp> updated(WidgetTester t,
        {bool admin = false, int? before = 30800}) async {
      t.view.physicalSize = const Size(1179, 2556);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      final app = TestApp()..updater.previousVersionCode = before;
      await app.account.set({...sampleUser, 'super_admin': admin});
      await t.pumpWidget(app.widget);
      await t.pumpAndSettle();
      return app;
    }

    /// Until place [n] is lit. It waits for pages to open, so no frame may be
    /// due for a moment.
    Future<void> lit(WidgetTester t, int n) async {
      for (var i = 0;
          i < 100 && find.textContaining('$n / ').evaluate().isEmpty;
          i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.pumpAndSettle();
    }

    testWidgets('leads to every place, one after the other, and only once',
        (t) async {
      final app = await updated(t, admin: true);
      expect(find.textContaining('What is new in My Bike'), findsOneWidget);
      await t.tap(find.text('Show me where'));
      await t.pumpAndSettle();
      final steps = WhatsNew.steps(admin: true);
      for (final (i, s) in steps.indexed) {
        await lit(t, i + 1);
        expect(find.text('${i + 1} / ${steps.length}'), findsOneWidget,
            reason: s.target);
        expect(find.text(s.text), findsOneWidget);
        // The lit place is on the screen and not under the card.
        final place = t.getRect(find
            .byWidgetPredicate((w) => w is GuideTarget && w.id == s.target));
        final card = t.getRect(find
            .ancestor(of: find.text(s.text), matching: find.byType(Material))
            .first);
        expect(place.top, greaterThanOrEqualTo(0), reason: s.target);
        expect(place.bottom, lessThanOrEqualTo(852), reason: s.target);
        expect(place.overlaps(card), isFalse, reason: s.target);
        await t.tap(find.text(s.tap
            ? 'Open it'
            : i == steps.length - 1
                ? 'Done'
                : 'Next'));
        await t.pumpAndSettle();
      }
      expect(find.text('Sign out', skipOffstage: false), findsOneWidget);
      expect(find.text('Done'), findsNothing);
      await t.pumpWidget(const SizedBox());

      await t.pumpWidget(app.widget);
      await t.pumpAndSettle();
      expect(find.textContaining('What is new in My Bike'), findsNothing);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('a finger on the lit place goes on too, and it can be left',
        (t) async {
      await updated(t);
      await t.tap(find.text('Show me where'));
      await lit(t, 1);
      // Everything else is covered, wherever the card is.
      final card = t.getRect(find
          .ancestor(
              of: find.textContaining('1 / '), matching: find.byType(Material))
          .first);
      final beside = Offset(200, card.center.dy < 426 ? 640 : 200);
      expect(card.contains(beside), isFalse);
      await t.tapAt(beside);
      await t.pumpAndSettle();
      expect(find.textContaining('1 / '), findsOneWidget);
      // Up to the one that is to be tapped itself.
      final at = WhatsNew.steps(admin: false).indexWhere((s) => s.tap) + 1;
      for (var n = 2; n <= at; n++) {
        await t.tap(find.text('Next'));
        await lit(t, n);
      }
      await t.tapAt(t.getCenter(find.byWidgetPredicate(
          (w) => w is GuideTarget && w.id == 'tab_profile')));
      await lit(t, at + 1);
      expect(find.textContaining('${at + 1} / '), findsOneWidget);
      expect(find.text('Asha Patil'), findsOneWidget);
      await _back(t);
      expect(find.textContaining('${at + 1} / '), findsNothing);
      // Nothing about the admin for anyone else.
      expect(
          WhatsNew.steps(admin: false).where((s) => s.target.contains('admin')),
          isEmpty);
      // Opened again from Profile.
      await t.scrollUntilVisible(find.text('What is new'), 200,
          scrollable: find.byType(Scrollable).hitTestable().first);
      await t.drag(
          find.byType(Scrollable).hitTestable().first, const Offset(0, -150));
      await t.pumpAndSettle();
      await t.tap(find.text('What is new'));
      await lit(t, 1);
      expect(find.textContaining('1 / '), findsOneWidget);
      await t.tap(find.text('Skip'));
      await t.pumpAndSettle();
      expect(find.textContaining('1 / '), findsNothing);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('someone new is not asked, nor later', (t) async {
      await updated(t, before: null);
      expect(find.textContaining('What is new in My Bike'), findsNothing);
      expect((await SharedPreferences.getInstance()).getInt(WhatsNew.seenKey),
          WhatsNew.version);
      await t.pumpWidget(const SizedBox());
    });
  });

  testWidgets('the bike and the map open nothing, and nothing says Live',
      (t) async {
    await _open(t);
    expect(find.text('Live'), findsNothing);
    await t.tapAt(const Offset(200, 300));
    await t.pumpAndSettle();
    expect(find.text('Slide to start').hitTestable(), findsOneWidget);
    await t.scrollUntilVisible(find.textContaining('km today').first, 200,
        scrollable: find.byType(Scrollable).hitTestable().first);
    await t.pumpAndSettle();
    await t.tap(find.textContaining('km today').first, warnIfMissed: false);
    await t.pumpAndSettle();
    expect(find.textContaining('Trip 2'), findsNothing);
    // Only its arrow leads on, to the list of trips.
    await t.drag(
        find.byType(Scrollable).hitTestable().first, const Offset(0, -180));
    await t.pumpAndSettle();
    await t
        .tap(find.byIcon(CupertinoIcons.chevron_forward).hitTestable().first);
    await t.pumpAndSettle();
    expect(find.textContaining('Trip 2').hitTestable(), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('voice entry is under +, and keys show only to the owner',
      (t) async {
    final app = await _open(t);
    await t.tap(find.bySemanticsLabel('Add'));
    await t.pumpAndSettle();
    expect(find.bySemanticsLabel('Voice entry'), findsOneWidget);
    await _back(t);
    await _tapTab(t, 'Profile');
    expect(find.text('Voice entry', skipOffstage: false), findsNothing);
    final list = find.byType(Scrollable).hitTestable().first;
    await t.scrollUntilVisible(find.text('Sign out'), 200, scrollable: list);
    expect(find.text('API keys', skipOffstage: false), findsNothing);
    // The owner of My Bike has them behind Admin; anyone else has no Admin.
    expect(find.text('Admin', skipOffstage: false), findsNothing);
    await app.account.set({...sampleUser, 'super_admin': true});
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('Admin'), -200, scrollable: list);
    await t.pumpAndSettle();
    await t.tap(find.text('Admin').hitTestable());
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('API keys'), 200,
        scrollable: find.byType(Scrollable).hitTestable().first);
    expect(find.text('API keys', skipOffstage: false), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Sufi: questions only in a blank chat, entries only after Save',
      (t) async {
    final app = await _open(t);
    app.api.replies['/api/sufi/ask'] = ApiResult(200, true, {
      'chat': {'id': 'c1', 'title': 'x'},
      'message': {
        'id': 'm1',
        'role': 'assistant',
        'text': 'Shall I add it?',
        'cards': [
          {
            'title': null,
            'rows': [
              {'label': 'Engine oil', 'value': '137 km left'}
            ]
          }
        ],
        'entries': [
          {
            'id': 'e1',
            'title': 'Petrol',
            'path': '/api/fuel',
            'body': {'amount': 500},
            'saved': false,
            'rows': [
              {'label': 'Amount', 'value': '₹500'}
            ]
          },
          {
            'id': 'e2',
            'title': 'Odd',
            'path': '/api/auth/logout',
            'body': {},
            'rows': []
          }
        ],
        'buttons': [
          {'page': 'documents', 'label': 'My papers'}
        ],
        'remembered': ['Likes tea'],
      },
    });
    // On every page, next to search.
    for (final tab in ['Trips', 'Transactions', 'Reports', 'Profile', 'Home']) {
      await _tapTab(t, tab);
      expect(find.bySemanticsLabel('Ask Sufi').hitTestable(), findsOneWidget,
          reason: tab);
      expect(find.byTooltip('Search').hitTestable(), findsOneWidget,
          reason: tab);
    }
    await t.tap(find.bySemanticsLabel('Ask Sufi').hitTestable());
    await t.pumpAndSettle();
    expect(find.text('Hello Asha, I am Sufi'), findsOneWidget);
    await t.tap(find.text('Add ₹500 petrol for today'));
    await t.pumpAndSettle();
    expect(
        app.api.bodies['/api/sufi/ask']!['text'], 'Add ₹500 petrol for today');
    expect(find.text('When is my next service?'), findsNothing);
    expect(find.text('Shall I add it?'), findsOneWidget);
    expect(find.text('137 km left'), findsWidgets);
    expect(find.text('Remembered: Likes tea'), findsOneWidget);
    expect(app.api.writes, isNot(contains('POST /api/fuel')));
    await t.tap(find.text('Save').first);
    await t.pumpAndSettle();
    expect(app.api.writes, contains('POST /api/fuel'));
    expect(app.api.writes, contains('POST /api/sufi/saved'));
    expect(find.text('Saved'), findsOneWidget);
    // An address that is not an entry is never written to.
    await t.ensureVisible(find.text('Save'));
    await t.pumpAndSettle();
    await t.tap(find.text('Save'));
    await t.pump(const Duration(seconds: 1));
    expect(app.api.writes, isNot(contains('POST /api/auth/logout')));
    await t.pumpAndSettle(const Duration(seconds: 1));

    // The talk goes on in the same chat, and a new one is blank again.
    await t.enterText(find.byType(TextField), 'And now?');
    await t.tap(find.byTooltip('Send'));
    await t.pumpAndSettle();
    expect(app.api.bodies['/api/sufi/ask']!['chat_id'], 'c1');
    await t.tap(find.byTooltip('New chat'));
    await t.pumpAndSettle();
    expect(find.text('When is my next service?'), findsOneWidget);
    expect(find.text('Shall I add it?'), findsNothing);

    // Without internet the question stays and can be asked again.
    app.api.offline = true;
    await t.tap(find.text('When is my next service?'));
    await t.pumpAndSettle();
    expect(find.textContaining('No internet connection'), findsOneWidget);
    app.api.offline = false;
    await t.tap(find.text('Ask again'));
    await t.pumpAndSettle();
    expect(find.text('When is my next service?'), findsOneWidget);
    // Her button opens the page it stands for.
    await t.ensureVisible(find.text('My papers'));
    await t.pumpAndSettle();
    await t.tap(find.text('My papers'));
    await t.pumpAndSettle();
    expect(find.text('Insurance policy').hitTestable(), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
