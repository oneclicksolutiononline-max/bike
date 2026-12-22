import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_bike/theme.dart';
import 'package:my_bike/widgets/ios_ui.dart';

void main() {
  testWidgets('an outdated server is not reported as a network problem',
      (t) async {
    await t.pumpWidget(MaterialApp(
        theme: BikeTheme.light(),
        home: const Scaffold(body: LoadFailed(status: 404))));
    expect(find.text('Server update needed'), findsOneWidget);
    await t.pumpWidget(MaterialApp(
        theme: BikeTheme.light(),
        home: const Scaffold(body: LoadFailed(status: 0))));
    expect(find.text('Could not load this page'), findsOneWidget);
  });
}
