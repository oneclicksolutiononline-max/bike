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

  testWidgets('the message opens written, and its arrival is seen by itself',
      (t) async {
    Map? opened;
    const channel = MethodChannel('com.mybike.my_bike/updater');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
        (c) async {
      if (c.method == 'openExternalUrl') opened = c.arguments as Map;
      return true;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));
    final api = _Api();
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
    api.replies['/api/number'] = ApiResult(503, false,
        {'ok': false, 'error': 'Numbers cannot be checked right now.'});
    await t.tap(find.text('Open the message'));
    await t.pumpAndSettle();
    expect(find.text('Numbers cannot be checked right now.'), findsOneWidget);
    expect(opened, isNull);

    api.replies['/api/number'] = ApiResult(200, true,
        {'to': '+919000000001', 'text': 'MYBIKE ABCD2345', 'minutes': 10});
    await t.tap(find.text('Open the message'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect((opened!['url'], opened!['text']),
        ('smsto:+919000000001', 'MYBIKE ABCD2345'));
    expect(find.text('Waiting for your message'), findsOneWidget);
    await t.pump(const Duration(seconds: 4));
    expect(find.text('Waiting for your message'), findsOneWidget);

    // Somebody else has this number.
    api.state = {'last': 'taken'};
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(find.textContaining('another account'), findsOneWidget);
    api.state = {'last': 'waiting'};
    await t.tap(find.text('Open the message'));
    await t.pump(const Duration(milliseconds: 100));
    api.state = {'last': 'proven', 'number': '9876543210'};
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(find.text('+91 9876543210'), findsOneWidget);
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
    expect(done, isTrue);
  });
}

class _Api extends FakeApi {
  Map<String, dynamic> state = {'last': 'waiting'};
  @override
  Future<ApiResult> get(String path, {String? cacheKey}) async =>
      ApiResult(200, true, {'ok': true, 'on': true, ...state});
}
