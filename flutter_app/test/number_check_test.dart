import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_bike/api_client.dart';
import 'package:my_bike/screens/number_check.dart';
import 'package:my_bike/theme.dart';
import 'support/app.dart';
import 'support/fakes.dart';

void main() {
  setUp(mockPlugins);

  testWidgets('one tap on the number of the SIM, and it is known', (t) async {
    Map<String, dynamic> phone = {'number': null, 'shown': false};
    const channel = MethodChannel('com.mybike.my_bike/updater');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel, (c) async => c.method == 'simNumber' ? phone : null);
    addTearDown(() => t.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));
    final api = FakeApi();
    bool? done;
    await t.pumpWidget(MaterialApp(
        theme: BikeTheme.light(),
        home: Builder(
            builder: (c) => TextButton(
                onPressed: () async =>
                    done = await NumberCheckScreen.open(c, api),
                child: const Text('go')))));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    Future<void> show() async {
      await t.tap(find.text('Show my number'));
      await t.pumpAndSettle();
    }

    await show();
    expect(find.text('This phone does not show the number of its SIM.'),
        findsOneWidget);

    // Closed without a choice: nothing went wrong.
    phone = {'number': null, 'shown': true};
    await show();
    expect(find.textContaining('does not show'), findsNothing);
    expect(find.text('Show my number'), findsOneWidget);

    phone = {'number': '+12025550100', 'shown': true};
    api.replies['/api/number'] = ApiResult(400, false,
        {'ok': false, 'error': 'Only Indian mobile numbers can be checked.'});
    await show();
    expect(find.textContaining('Only Indian'), findsOneWidget);

    phone = {'number': '+919876543210', 'shown': true};
    api.replies['/api/number'] =
        ApiResult(200, true, {'ok': true, 'number': '9876543210'});
    await show();
    expect(find.text('+91 9876543210'), findsOneWidget);
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
    expect(done, isTrue);
  });
}
