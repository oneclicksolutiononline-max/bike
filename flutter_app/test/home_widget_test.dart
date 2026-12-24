import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/app.dart';

const _phone = MethodChannel('com.mybike.my_bike/widget');

void main() {
  setUp(mockPlugins);

  testWidgets('the widget is told what Home shows, once, and starts a trip',
      (t) async {
    final told = <Map>[];
    var wanted = false;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(_phone,
        (c) async {
      if (c.method == 'tell') told.add(c.arguments as Map);
      if (c.method == 'takeStart') {
        final was = wanted;
        wanted = false;
        return was;
      }
      return true;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(_phone, null));
    t.view.physicalSize = const Size(1179, 2556);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final app = TestApp();
    await app.signIn();
    await t.pumpWidget(app.widget);
    await t.pumpAndSettle();
    expect(told.single, {
      'start': 'Start trip',
      'name': 'Shine 125',
      'range': '370',
      'unit': 'km left',
      'petrol': '6.70 L in the tank',
      'today': '42.6 km today',
      'left': told.single['left'],
    });
    expect(told.single['left'], inInclusiveRange(1, 100));

    wanted = true;
    await t.binding.defaultBinaryMessenger.handlePlatformMessage(
        _phone.name,
        const StandardMethodCodec().encodeMethodCall(const MethodCall('start')),
        (_) {});
    await t.pumpAndSettle();
    expect(app.api.writes, contains('POST /api/rides/start'));
    expect(wanted, isFalse, reason: 'it is not started a second time');
    await t.pumpWidget(const SizedBox());
    app.gps.dispose();
  });
}
