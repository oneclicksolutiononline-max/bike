import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_bike/guide/book.dart';
import 'package:my_bike/guide/whats_new.dart';
import 'package:my_bike/screens/about_screen.dart';
import 'package:my_bike/services/book_file.dart';
import 'package:my_bike/theme.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'support/app.dart';

String _read(String path) => File(path).readAsStringSync();

/// Pages that a person never sees, or only the owner of My Bike.
const _notInTheBooklet = {
  'API keys', 'Admin', 'Claude key', 'Google key', // only for the owner
  'My plan', 'Compare plans', 'AutoPay', // not on sale
  'Transaction', // explained with all transactions
};

void main() {
  setUp(mockPlugins);

  // Without these a new page could be forgotten in the booklet: a release
  // runs all tests first.
  group('the booklet misses nothing', () {
    final order = [
      for (final l in _read('assets/book/topics.txt').trim().split('\n'))
        if (l.contains('|') && !l.startsWith('#'))
          l.split('|').map((x) => x.trim()).toList()
    ];

    test('every page and form of the app is explained in it', () {
      final said = {
        for (final o in order)
          for (final page in o[2].split(';')) page.trim()
      };
      final there = <String, String>{};
      for (final f in Directory('lib').listSync(recursive: true)) {
        if (f is! File ||
            !f.path.endsWith('.dart') ||
            f.path.contains('/admin/')) {
          continue;
        }
        final code = f.readAsStringSync();
        for (final re in [
          RegExp(r"pushPage(?:<[^(]*>)?\(\s*\w+,\s*'([^'$]+)'"),
          RegExp(r"showBikeSheet(?:<[^(]*>)?\(\s*\w+,\s*'([^'$]+)'"),
        ]) {
          for (final m in re.allMatches(code)) {
            there[m[1]!] = f.path;
          }
        }
      }
      expect(there.length, greaterThan(30), reason: 'the search works');
      final missing = [
        for (final MapEntry(key: page, value: file) in there.entries)
          if (!said.contains(page) && !_notInTheBooklet.contains(page))
            '"$page" ($file)'
      ];
      expect(missing, isEmpty,
          reason: 'Explain it in assets/book (all three languages), add it to '
              'topics.txt, and run scripts/make_book_pictures.sh');
    });

    test('all three languages say the same, with the words of the app', () {
      final words = _read('assets/lang/en.txt').split('\n').toSet();
      List<String> shape(String l) => [
            for (final line in _read('assets/book/$l.txt').trim().split('\n'))
              [
                '=#-!@'.contains(line[0]) ? line[0] : 'text',
                if ('=#@'.contains(line[0])) line.split(' ')[1],
                ...(RegExp(r'\{[^}]*\}')
                    .allMatches(line)
                    .map((m) => m[0]!)
                    .toList()
                  ..sort()),
              ].join(' ')
          ];
      final en = shape('en');
      for (final l in Book.languages.keys) {
        expect(shape(l), en, reason: l);
        for (final m
            in RegExp(r'\{([^}]+)\}').allMatches(_read('assets/book/$l.txt'))) {
          expect(words.contains(m[1]) || m[1] == '3D', isTrue,
              reason: 'no button is called "${m[1]}"');
        }
      }
      expect([
        for (final line in en)
          if (line.startsWith('# ')) line.substring(2)
      ], [
        for (final o in order) o[0]
      ]);
    });

    test('every picture is there, and they are of this version', () {
      final used = {
        for (final o in order)
          for (final x in o[1].split(','))
            if (x.trim() != '-') '${x.trim()}.webp'
      };
      for (final l in Book.languages.keys) {
        expect({
          for (final f in Directory('assets/book/$l').listSync())
            f.uri.pathSegments.last
        }, used, reason: l);
      }
      final version = RegExp(r'^version: (\d+\.\d+)\.', multiLine: true)
          .firstMatch(_read('pubspec.yaml'))![1];
      expect(_read('assets/book/made.txt').trim(), version,
          reason: 'run scripts/make_book_pictures.sh for this version');
      expect('${WhatsNew.version ~/ 10000}.${WhatsNew.version ~/ 100 % 100}',
          version);
    });
  });

  testWidgets('it is read in the app, in a language of its own, and printed',
      (t) async {
    PackageInfo.setMockInitialValues(
        appName: 'My Bike',
        packageName: 'my.bike',
        version: '9.8.7',
        buildNumber: '90807',
        buildSignature: '');
    final asked = <String>[], printed = <String>[];
    // What an earlier run has fetched.
    final kept = Directory('${Directory.systemTemp.path}/book');
    if (kept.existsSync()) kept.deleteSync(recursive: true);
    BookFile.newClient = () => MockClient((r) async {
          asked.add(r.url.path.split('/releases/').last);
          return r.url.path.contains('/latest/')
              ? http.Response('%PDF-1.7 booklet', 200)
              : http.Response('', 404);
        });
    addTearDown(() => BookFile.newClient = http.Client.new);
    const printing = MethodChannel('net.nfet.printing');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(printing,
        (c) async {
      printed.add(c.method);
      return 1;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(printing, null));
    t.view.physicalSize = const Size(1179, 2556);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final app = TestApp();
    await app.signIn();
    await t.pumpWidget(app.widget);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('person')).hitTestable());
    await t.pumpAndSettle();
    Future<void> show(String text) async {
      for (var i = 0; i < 60 && find.text(text).evaluate().isEmpty; i++) {
        await t.drag(
            find.byType(Scrollable).hitTestable().first, const Offset(0, -220));
        await t.pump();
      }
      await Scrollable.ensureVisible(t.element(find.text(text).last),
          alignment: .5);
      await t.pumpAndSettle();
    }

    // The files are read for real, outside of the test's own time.
    Future<void> read() async {
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 300));
        await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 120)));
      }
      await t.pumpAndSettle();
    }

    await show('About My Bike');
    await t.tap(find.text('About My Bike'));
    await read();
    expect(find.text('One Click Solution'), findsWidgets);
    await show('मराठी');
    await t.tap(find.text('मराठी'));
    await read();
    await show('ट्रिप सुरू करा');
    await t.tap(find.text('ट्रिप सुरू करा'));
    await t.pumpAndSettle();
    // The button is called what it is called in the Marathi app.
    expect(find.textContaining('सुरू करायला सरकवा', findRichText: true),
        findsOneWidget);
    await show('Next');
    await t.tap(find.text('Next'));
    await t.pumpAndSettle();
    expect(find.text('ट्रिप चालू असताना'), findsWidgets);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();

    await t.drag(
        find.byType(Scrollable).hitTestable().first, const Offset(0, 9000));
    await t.pumpAndSettle();
    await show('Print or save the booklet');
    await t.tap(find.text('Print or save the booklet'));
    await t.pumpAndSettle();
    await t.tap(find.text('Landscape'));
    await t.pumpAndSettle();
    await t.tap(find.text('Print'));
    // The file is really written, which can take a while on a busy computer.
    for (var i = 0; i < 160 && printed.isEmpty; i++) {
      await t.pump(const Duration(milliseconds: 200));
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)));
    }
    expect(asked.length, 2);
    expect(asked.first, 'download/v9.8.7/MyBike-guide-mr-landscape.pdf');
    expect(asked.last, 'latest/download/MyBike-guide-mr-landscape.pdf');
    expect(printed, contains('printPdf'));
    await t.pumpWidget(const SizedBox());
    app.gps.dispose();
  });

  testWidgets('every topic fits on a small phone with large letters',
      (t) async {
    t.view.physicalSize = const Size(640, 1280);
    t.view.devicePixelRatio = 2;
    t.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAllTestValues);
    List<String> lines(String path) => _read(path).trimRight().split('\n');
    final en = lines('assets/lang/en.txt');
    for (final l in Book.languages.keys) {
      final own = lines('assets/lang/$l.txt');
      final b = Book.parse(
          l, lines('assets/book/$l.txt'), lines('assets/book/topics.txt'), {
        for (final (i, w) in en.indexed) w: own[i],
      });
      for (final (i, x) in b.topics.indexed) {
        expect(x.about, isNotEmpty, reason: '$l ${x.id}');
        expect(x.steps.length, greaterThan(1), reason: '$l ${x.id}');
        await t.pumpWidget(MaterialApp(
            theme: BikeTheme.light(),
            home: BookPage(key: ValueKey('$l$i'), book: b, at: i)));
        await t.pump();
        expect(t.takeException(), isNull, reason: '$l ${x.id}');
      }
    }
    await t.pumpWidget(const SizedBox());
  });
}
