import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_bike/widgets/ride_map.dart';
import 'support/app.dart';

void main() {
  setUp(mockPlugins);

  testWidgets('one button for the look of the map, and nothing lies on it',
      (t) async {
    MapLookPicker.available = true;
    addTearDown(() {
      MapLookPicker.available = hasGoogleMap;
      MapLooks.chosen.value = null;
    });
    t.view.physicalSize = const Size(1179, 2556);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final app = TestApp();
    await app.signIn();
    await t.pumpWidget(app.widget);
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.textContaining('km today').last, 200,
        scrollable: find.byType(Scrollable).hitTestable().first);
    await t.pumpAndSettle();
    final map = t.getRect(find.byType(RideMap));
    final km = t.getRect(find.textContaining('km today').last);
    expect(km.top, greaterThanOrEqualTo(map.bottom));

    expect(find.text('Satellite'), findsNothing, reason: 'only in the list');
    await t.tap(find.byType(MapLookPicker));
    await t.pumpAndSettle();
    expect(find.text('3D'), findsOneWidget);
    await t.tap(find.text('Satellite'));
    await t.pumpAndSettle();
    expect(MapLooks.chosen.value, MapLook.satellite);
    expect(find.text('Satellite'), findsOneWidget);
    expect(find.text('3D'), findsNothing);
    await t.pumpWidget(const SizedBox());
    app.gps.dispose();
  });
}
