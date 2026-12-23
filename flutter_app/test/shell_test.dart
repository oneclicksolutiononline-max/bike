import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_bike/services/gps_warmup.dart';
import 'package:my_bike/services/updater_service.dart';
import 'package:my_bike/state/bike_store.dart';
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
  await t.tap(_tab(label));
  await t.pumpAndSettle();
}

Future<void> _back(WidgetTester t) async {
  await t.binding.handlePopRoute();
  await t.pumpAndSettle();
}

Future<void> _openDocuments(WidgetTester t) async {
  await t.scrollUntilVisible(find.text('Documents'), 200,
      scrollable: find.byType(Scrollable).hitTestable().first);
  await t.drag(
      find.byType(Scrollable).hitTestable().first, const Offset(0, -150));
  await t.pumpAndSettle();
  await t.tap(find.text('Documents'));
}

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
    expect(
        find.textContaining('Baner → Hinjawadi').hitTestable(), findsOneWidget);
    expect(find.text('Trip 2').hitTestable(), findsOneWidget);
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
    expect(find.text('Slide to start trip').hitTestable(), findsOneWidget);
    expect(exits, 0);
    await _back(t);
    expect(exits, 1);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a tab keeps its page; tapping it again returns to its root',
      (t) async {
    await _open(t);
    await _tapTab(t, 'Profile');
    await _openDocuments(t);
    await t.pumpAndSettle();
    await _tapTab(t, 'Trips');
    await _tapTab(t, 'Profile');
    expect(find.text('Insurance policy').hitTestable(), findsOneWidget);
    await _tapTab(t, 'Profile');
    expect(find.text('Insurance policy').hitTestable(), findsNothing);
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
    expect(find.text('Slide to start trip').hitTestable(), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a full slide starts tracking; ending shows the numbered trip',
      (t) async {
    final app = await _open(t);
    final slider = find.text('Slide to start trip');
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
    await t.tap(find.text('End trip'));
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

    await t.enterText(find.byType(CupertinoSearchTextField), 'fuel');
    await t.pump(const Duration(milliseconds: 600));
    await t.pumpAndSettle();
    expect(app.api.requests.where((r) => r.contains('search?q=fuel')).single,
        contains('lat=18.5'));
    await t.tap(find.text('Sample Fuels'));
    await t.pumpAndSettle();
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
    expect(find.text('End trip').hitTestable(), findsOneWidget);
    expect(app.gps.destination!.label, 'Sample Fuels');
    expect(app.gps.destination!.token, 'pashan');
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
    await t.drag(find.text('Slide to start trip'), const Offset(340, 0));
    await t.pumpAndSettle();
    final id = app.gps.localRideId;
    await t.tap(find.text('End trip'));
    await t.pumpAndSettle();
    await t.tap(find.text('End trip').last);
    await t.pumpAndSettle();
    expect([for (final q in app.sync.queued) q['type']],
        ['ride_start', 'ride_close']);
    expect(app.sync.queued.last['path'], '/api/rides/{{RIDE_ID:$id}}/close');
    expect(app.sync.queued.first['body']['client_ride_id'], id);
    await t.pump(const Duration(seconds: 3));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('no trip starts without location permission', (t) async {
    locationAllowed = false;
    addTearDown(() => locationAllowed = true);
    final app = await _open(t);
    await t.drag(find.text('Slide to start trip'), const Offset(340, 0));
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
    expect(
        find.textContaining('Baner → Hinjawadi').hitTestable(), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('theme choice reaches the first page of a tab', (t) async {
    await _open(t);
    await _tapTab(t, 'Profile');
    await t.scrollUntilVisible(find.text('Appearance'), 200,
        scrollable: find.byType(Scrollable).hitTestable().first);
    await t.drag(
        find.byType(Scrollable).hitTestable().first, const Offset(0, -150));
    await t.pumpAndSettle();
    await t.tap(find.text('Appearance'));
    await t.pumpAndSettle();
    await t.tap(find.text('Dark'));
    await t.pumpAndSettle();
    expect(Theme.of(t.element(find.text('Dark'))).brightness, Brightness.dark);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('an available update shows a card and can be dismissed',
      (t) async {
    final app = await _open(t);
    app.updater.availableUpdate =
        UpdateManifest.fromJson({'versionName': '2.2.0', 'versionCode': 20200});
    app.updater.state = UpdaterState.available;
    await app.updater.setWifiOnly(true);
    await t.pumpAndSettle();
    expect(find.text('Update 2.2.0'), findsOneWidget);
    await t.tap(find.byTooltip('Later'));
    await t.pumpAndSettle();
    expect(find.text('Update 2.2.0'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
}
