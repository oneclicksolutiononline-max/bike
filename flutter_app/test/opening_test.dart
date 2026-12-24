import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_bike/main.dart';
import 'package:my_bike/screens/login_screen.dart';
import 'package:my_bike/theme.dart';
import 'package:my_bike/widgets/opening.dart';
import 'package:my_bike/widgets/town.dart';
import 'support/app.dart';
import 'support/fakes.dart';

void main() {
  setUp(mockPlugins);

  void phone(WidgetTester t, [Size size = const Size(390, 844)]) {
    t.view.physicalSize = size * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
  }

  /// Runs until [done], and says how many seconds that took.
  Future<double> until(WidgetTester t, bool Function() done,
      {double most = 12}) async {
    var ms = 0;
    while (!done()) {
      await t.pump(const Duration(milliseconds: 20));
      ms += 20;
      expect(ms / 1000, lessThan(most));
    }
    return ms / 1000;
  }

  Future<Opening> layer(WidgetTester t) async {
    phone(t);
    final clock = Opening();
    addTearDown(clock.dispose);
    await t.pumpWidget(MaterialApp(
        home: OpeningLayer(
            clock: clock,
            child: const Scaffold(body: Center(child: Text('Home'))))));
    clock.begin();
    await t.pump();
    return clock;
  }

  testWidgets('whoever is signed in is in the app after three seconds',
      (t) async {
    final clock = await layer(t);
    expect(find.byType(TownView), findsOneWidget);
    clock.through();
    final s = await until(t, () => !clock.above.value);
    expect(s, inInclusiveRange(2.6, 3.2));
    await t.pump();
    expect(find.byType(TownView), findsNothing);
    // Nothing runs on, and nothing starts it again.
    clock.through();
    await t.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
  });

  testWidgets('until it is known who is there the wheel turns on', (t) async {
    final clock = await layer(t);
    await t.pump(const Duration(milliseconds: 20));
    for (var i = 0; i < 200; i++) {
      await t.pump(const Duration(milliseconds: 20));
    }
    expect(clock.now, lessThan(Ride.short.ride));
    expect(clock.held, greaterThan(2.5));
    clock.through();
    await until(t, () => !clock.above.value, most: 2.6);
    await t.pumpAndSettle();
  });

  testWidgets('a tap goes straight into the app', (t) async {
    final clock = await layer(t);
    clock.through();
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.byType(TownView));
    await t.pumpAndSettle();
    expect(find.byType(TownView), findsNothing);
  });

  testWidgets('without movement there is no opening', (t) async {
    phone(t);
    final clock = Opening()..begin(still: true);
    addTearDown(clock.dispose);
    await t.pumpWidget(MaterialApp(
        home: OpeningLayer(clock: clock, child: const Text('Home'))));
    expect(find.byType(TownView), findsNothing);
    clock.through();
    await t.pumpAndSettle();
    clock.signIn();
    expect(clock.lit.value, isTrue);
    await t.pumpAndSettle();
  });

  testWidgets('the whole ride ends at the form, and signing in opens the pin',
      (t) async {
    phone(t);
    final clock = Opening();
    addTearDown(clock.dispose);
    var home = false;
    late StateSetter set;
    await t.pumpWidget(StatefulBuilder(builder: (_, s) {
      set = s;
      return MaterialApp(
          theme: BikeTheme.dark(),
          builder: (_, child) => OpeningLayer(clock: clock, child: child!),
          home: home
              ? const Scaffold(body: Text('Home'))
              : LoginScreen(api: FakeApi(), town: clock, onSignedIn: (_) {}));
    }));
    clock
      ..begin()
      ..signIn();
    await t.pump();
    expect(find.text('Continue with Google').hitTestable(), findsNothing);
    expect(find.text('Skip'), findsOneWidget);
    final s = await until(t, () => clock.lit.value);
    expect(s, inInclusiveRange(5.3, 5.8));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Continue with Google').hitTestable(), findsOneWidget);
    expect(find.text('Skip'), findsNothing);

    clock.through();
    set(() => home = true);
    await t.pump();
    expect(find.byType(TownView), findsOneWidget);
    await until(t, () => !clock.above.value, most: 1);
    await t.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);

    // Signed out again: the form at once.
    clock.signIn();
    set(() => home = false);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Continue with Google').hitTestable(), findsOneWidget);
    clock.drop();
    await t.pumpAndSettle();
  });

  testWidgets('Skip shows the form', (t) async {
    phone(t);
    final clock = Opening();
    addTearDown(clock.dispose);
    await t.pumpWidget(MaterialApp(
        home: LoginScreen(api: FakeApi(), town: clock, onSignedIn: (_) {})));
    clock
      ..begin()
      ..signIn();
    await t.pump(const Duration(milliseconds: 100));
    await t.tap(find.text('Skip'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Continue with Google').hitTestable(), findsOneWidget);
    clock.drop();
    await t.pumpAndSettle();
  });

  testWidgets('the app starts with it', (t) async {
    phone(t);
    await t.pumpWidget(const MyBikeNativeApp());
    expect(find.byType(TownView), findsOneWidget);
    await t.pump(const Duration(milliseconds: 100));
    await t.pumpWidget(const SizedBox());
  });

  for (final (size, scale) in const [
    (Size(320, 568), 1.0),
    (Size(360, 640), 1.6),
    (Size(390, 844), 1.0),
    (Size(844, 390), 1.0),
    (Size(800, 1280), 1.3),
    (Size(1280, 800), 1.0),
  ]) {
    testWidgets('the form can be reached at $size, text $scale', (t) async {
      phone(t, size);
      await t.pumpWidget(MaterialApp(
          theme: BikeTheme.dark(),
          builder: (c, child) => MediaQuery(
              data: MediaQuery.of(c)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!),
          home: LoginScreen(api: FakeApi(), onSignedIn: (_) {})));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await t.ensureVisible(find.text('Continue with Google'));
      await t.pumpAndSettle();
      expect(find.text('Continue with Google').hitTestable(), findsOneWidget);
    });
  }
}
