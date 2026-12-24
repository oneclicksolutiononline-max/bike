import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_bike/widgets/ios_ui.dart';
import 'support/app.dart';
import 'support/fakes.dart';

/// Where every card under "Next for your bike" is.
List<Rect> _cards(WidgetTester t) => [
      for (final text in ['Mark as done', 'Add new one'])
        for (final e in find.text(text).evaluate())
          t.getRect(find
              .ancestor(
                  of: find.byElementPredicate((x) => x == e),
                  matching: find.byType(Panel))
              .first)
    ];

void main() {
  setUp(mockPlugins);

  for (final (name, size, letters) in [
    ('a phone', const Size(393, 852), 1.0),
    ('a small phone with large letters', const Size(320, 640), 1.6),
    ('a tablet', const Size(900, 1200), 1.0),
  ]) {
    testWidgets('all that is due is in sight on $name, however much it is',
        (t) async {
      t.view.physicalSize = size * 2;
      t.view.devicePixelRatio = 2;
      t.platformDispatcher.textScaleFactorTestValue = letters;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearAllTestValues);
      for (var more = 0; more < 4; more++) {
        final app = TestApp();
        app.api.moreDue
            .addAll([for (var i = 1; i <= more; i++) FakeApi.dueOf(i)]);
        await app.signIn();
        await t.pumpWidget(app.widget);
        await t.pumpAndSettle();
        await t.scrollUntilVisible(find.text('Next for your bike'), 200,
            scrollable: find.byType(Scrollable).hitTestable().first);
        await t.pumpAndSettle();
        final cards = _cards(t);
        expect(cards.length, 2 + more);
        for (final (i, c) in cards.indexed) {
          expect(c.left, greaterThanOrEqualTo(0));
          expect(c.right, lessThanOrEqualTo(size.width));
          for (final other in cards.skip(i + 1)) {
            expect(c.overlaps(other), isFalse);
            // Side by side they are the same.
            if (c.top == other.top) expect(c.height, other.height);
          }
        }
        // Beside each other on a usual phone, one below the other when the
        // letters need the room.
        if (more == 0) {
          expect(cards[0].top == cards[1].top, letters == 1);
        }
        await t.pumpWidget(const SizedBox());
        app.gps.dispose();
      }
    });
  }
}
