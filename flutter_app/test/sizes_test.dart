// Every main page on every kind of screen: nothing may overflow and what a
// finger has to hit stays large enough.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_bike/l10n/tongue.dart';
import 'package:my_bike/layout.dart';
import 'package:my_bike/widgets/ios_ui.dart';
import 'support/app.dart';

const _screens = [
  (320.0, 640.0),
  (360.0, 760.0),
  (375.0, 667.0),
  (390.0, 844.0),
  (412.0, 915.0),
  (430.0, 932.0),
  (600.0, 960.0),
  (768.0, 1024.0),
  (1024.0, 1366.0),
  // Held sideways, split in two, and unfolded.
  (800.0, 360.0),
  (412.0, 420.0),
  (673.0, 841.0),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(mockPlugins);

  Future<List<String>> walk(WidgetTester t, Size size,
      {double text = 1}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    t.view.padding = const FakeViewPadding(top: 28, bottom: 16);
    t.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAllTestValues);
    final bad = <String>[];
    var at = 'start';
    final old = FlutterError.onError;
    FlutterError.onError = (d) {
      if (d.exceptionAsString().contains('overflowed')) {
        final where = RegExp(r'[a-z_]+\.dart:\d+')
            .allMatches(d.toDiagnosticsNode().toStringDeep())
            .map((m) => m[0])
            .take(4)
            .join(' ');
        bad.add('$at: ${d.exceptionAsString().split('\n').first} $where');
      }
    };
    final app = TestApp();
    try {
      await app.signIn();
      await t.pumpWidget(app.widget);
      await t.pumpAndSettle();
      Future<void> through(String name) async {
        at = name;
        // The page of the shown tab, from top to end.
        final list = find
            .byWidgetPredicate((w) => w is CustomScrollView)
            .hitTestable()
            .last;
        for (var i = 0; i < 6; i++) {
          await t.drag(list, Offset(0, -size.height * .5), warnIfMissed: false);
          await t.pumpAndSettle();
        }
      }

      await through('home');
      for (final x in ['Trips', 'Transactions', 'Reports', 'Profile']) {
        await t.tap(x == 'Profile'
            ? find.byKey(const ValueKey('person')).hitTestable()
            : find.text(tr(x)).hitTestable().last);
        await t.pumpAndSettle();
        await through(x);
      }
      at = 'add';
      await t.tap(find.bySemanticsLabel(tr('Add')));
      await t.pumpAndSettle();
    } finally {
      FlutterError.onError = old;
      await t.pumpWidget(const SizedBox());
      app.gps.dispose();
    }
    return bad;
  }

  for (final (w, h) in _screens) {
    testWidgets('fits ${w.round()} x ${h.round()}',
        (t) async => expect(await walk(t, Size(w, h)), isEmpty));
  }
  for (final text in [1.3, 2.0]) {
    testWidgets(
        'fits a small phone with letters $text times as large',
        (t) async =>
            expect(await walk(t, const Size(320, 640), text: text), isEmpty));
  }

  testWidgets('two columns only where there is room', (t) async {
    addTearDown(t.view.reset);
    t.view.devicePixelRatio = 1;
    for (final (w, h) in _screens) {
      t.view.physicalSize = Size(w, h);
      await t.pumpWidget(const MaterialApp(
          home:
              AppPage(title: 'x', lead: 1, children: [Text('a'), Text('b')])));
      await t.pumpAndSettle();
      final beside =
          t.getTopLeft(find.text('a')).dy == t.getTopLeft(find.text('b')).dy;
      expect(beside, w >= 840 || (w >= 600 && h < 480), reason: '$w x $h');
    }
    expect(Touch.button, greaterThanOrEqualTo(48));
    expect(Touch.row, greaterThanOrEqualTo(48));
  });
}
