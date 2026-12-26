import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_bike/api_client.dart';
import 'package:my_bike/screens/document_form.dart';
import 'package:my_bike/services/ocr_service.dart';
import 'package:my_bike/l10n/app_localizations.dart';
import 'package:my_bike/state/bike_store.dart';
import 'package:my_bike/theme.dart';
import 'support/app.dart';
import 'support/fakes.dart';

void main() {
  setUp(mockPlugins);

  test('the phone itself finds what a printed paper says', () {
    final puc = OcrService.fromText('''
Pollution Under Control Certificate
Date : 25/03/2026   Time : 16:03
Validity upto : 24/03/2027''');
    expect((puc.type, puc.issued, puc.expires),
        ('PUC', '2026-03-25', '2027-03-24'));
    final policy = OcrService.fromText(
        'Two Wheeler Insurance Policy\nFrom 05-Apr-2026 to 04 April 2027');
    expect((policy.type, policy.expires), ('INSURANCE', '2027-04-04'));
    // One day alone, no kind, or no day at all says nothing.
    for (final x in [
      'Pollution certificate 24/03/2027',
      'Bill 24/03/2027 and 25/03/2027',
      'PUCC 31/02/2027 99/99/2027',
      ''
    ]) {
      expect(OcrService.fromText(x).foundSomething, isFalse, reason: x);
    }
  });

  test('a date that is none is not taken over', () {
    final r = OcrService.fromCloud({
      'doc_type': 'PUC',
      'doc_number': 'MH01',
      'expiry_date': 'soon',
      'issue_date': '2026-12-25',
      'cost': 70
    });
    expect((r.expires, r.issued, r.cost), (null, '2026-12-25', 70.0));
  });

  Future<BikeStore> open(WidgetTester t, FakeApi api, File pdf) async {
    t.view.physicalSize = const Size(1179, 2556);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    const channel = MethodChannel('com.mybike.my_bike/updater');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
        (c) async => c.method == 'pickPdf' ? {'path': pdf.path} : null);
    addTearDown(() => t.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));
    final store = BikeStore(api: api, sync: FakeSync(api));
    await store.load(DataSection.home);
    await t.pumpWidget(MaterialApp(
        theme: BikeTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
            body: Builder(
                builder: (c) => TextButton(
                    onPressed: () => openDocumentSheet(c, store),
                    child: const Text('go'))))));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    return store;
  }

  testWidgets('a PDF is read, fills the form, and goes with the entry',
      (t) async {
    late File pdf;
    await t.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp();
      pdf =
          await File('${dir.path}/puc.pdf').writeAsBytes('%PDF-1.4'.codeUnits);
    });
    final api = FakeApi();
    api.replies['/api/ai/ocr'] = ApiResult(200, true, {
      'ok': true,
      'data': {
        'doc_type': 'INSURANCE',
        'title': 'Bajaj policy',
        'doc_number': 'OG-1',
        'expiry_date': '2027-04-04',
        'cost': 1450
      }
    });
    final store = await open(t, api, pdf);
    // Typed before: reading does not write over it.
    await t.enterText(
        find.widgetWithText(TextField, 'Document number'), 'MY-7');
    await t.tap(find.text('PDF file'));
    for (var i = 0;
        i < 40 && find.text('PDF attached').evaluate().isEmpty;
        i++) {
      await t.pump(const Duration(milliseconds: 50));
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    await t.pumpAndSettle();
    expect(find.text('PDF attached'), findsOneWidget);
    expect(find.text('2027-04-04'), findsOneWidget);
    expect(find.text('MY-7'), findsOneWidget);
    expect(find.text('1450'), findsOneWidget);
    expect(api.bodies['/api/ai/ocr']?['mime_type'], 'application/pdf');
    await t.tap(find.text('Save document'));
    for (var i = 0; i < 60 && api.bodies['/api/documents'] == null; i++) {
      await t.pump(const Duration(milliseconds: 50));
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    final sent = api.bodies['/api/documents'] as Map;
    expect(sent['doc_type'], 'INSURANCE');
    expect(sent['file_key'], matches(RegExp(r'^doc/[0-9a-f-]{36}\.pdf$')));
    expect(sent.containsKey('renew_from_id'), isFalse);
    await t.pump(const Duration(seconds: 6));
    await t.pumpWidget(const SizedBox());
    store.dispose();
  });

  testWidgets('a second insurance: takes the place, or both stay', (t) async {
    final api = FakeApi();
    final store = await open(t, api, File('none'));
    store.docs = [
      {
        'id': 'old',
        'bike_id': store.bike!['id'],
        'doc_type': 'INSURANCE',
        'title': 'Insurance',
        'expiry_date': '2090-11-18',
        'is_current': 1
      }
    ];
    await t.tap(find.text('Pollution (PUC)'));
    await t.pumpAndSettle();
    await t.tap(find.text('Insurance').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Save document'));
    await t.pumpAndSettle();
    expect(find.text('Is this the new one?'), findsOneWidget);
    // Tapping beside it saves nothing.
    await t.tapAt(const Offset(10, 10));
    await t.pumpAndSettle();
    expect(api.bodies['/api/documents'], isNull);
    await t.tap(find.text('Save document'));
    await t.pumpAndSettle();
    await t.tap(find.text('Yes, it takes its place'));
    for (var i = 0; i < 60 && api.bodies['/api/documents'] == null; i++) {
      await t.pump(const Duration(milliseconds: 50));
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    expect((api.bodies['/api/documents'] as Map)['renew_from_id'], 'old');
    await t.pump(const Duration(seconds: 6));
    await t.pumpWidget(const SizedBox());
    store.dispose();
  });

  testWidgets('nothing is asked about one that has run out', (t) async {
    final api = FakeApi();
    final store = await open(t, api, File('none'));
    store.docs = [
      {
        'id': 'old',
        'bike_id': store.bike!['id'],
        'doc_type': 'PUC',
        'title': 'PUC',
        'expiry_date': '2024-11-18',
        'is_current': 1
      },
      {
        'id': 'rc',
        'bike_id': store.bike!['id'],
        'doc_type': 'RC',
        'title': 'RC',
        'expiry_date': '2024-11-18',
        'is_current': 1
      }
    ];
    await t.tap(find.text('Pollution (PUC)'));
    await t.pumpAndSettle();
    await t.tap(find.text('Registration (RC)').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Expiry date'));
    await t.pumpAndSettle();
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    await t.tap(find.text('Save document'));
    for (var i = 0; i < 60 && api.bodies['/api/documents'] == null; i++) {
      await t.pump(const Duration(milliseconds: 50));
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    expect(find.text('Is this the new one?'), findsNothing);
    expect((api.bodies['/api/documents'] as Map)['doc_type'], 'RC');
    await t.pump(const Duration(seconds: 6));
    await t.pumpWidget(const SizedBox());
    store.dispose();
  });

  testWidgets('a paper has a page of its own', (t) async {
    final api = FakeApi();
    final store = BikeStore(api: api, sync: FakeSync(api));
    await store.load(DataSection.home);
    store.docs = [
      {
        'id': 'd1',
        'bike_id': 'bike_1',
        'doc_type': 'PUC',
        'title': 'PUC',
        'doc_number': 'MH0123',
        'expiry_date': '2027-03-24',
        'cost_paise': 7000,
        'file_key': 'doc/a.pdf',
        'is_current': 1
      }
    ];
    await t.pumpWidget(MaterialApp(
        theme: BikeTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: DocumentScreen(store: store, id: 'd1')));
    await t.pumpAndSettle();
    for (final x in ['Open the PDF', 'MH0123', '24 Mar 2027', 'Change']) {
      expect(find.text(x), findsOneWidget, reason: x);
    }
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    store.dispose();
  });
}
