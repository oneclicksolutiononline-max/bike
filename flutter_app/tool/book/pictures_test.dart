import 'dart:async';
import 'dart:math' show cos, sin;
// Draws the pictures of the booklet from the real app, with sample records:
//   scripts/make_book_pictures.sh      (needs the Noto fonts for Hindi and Marathi)
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_bike/l10n/tongue.dart';
import 'package:my_bike/screens/lent_ride.dart';
import 'package:my_bike/screens/login_screen.dart';
import 'package:my_bike/screens/modals.dart';
import 'package:my_bike/services/lent_link.dart';
import 'package:my_bike/services/share_app.dart';
import 'package:my_bike/theme.dart';
import 'package:my_bike/screens/approvals_screen.dart';
import 'package:my_bike/core/calc.dart';
import 'package:my_bike/data/local_db.dart';
import 'package:my_bike/data/photo_store.dart';
import 'package:my_bike/screens/studio_screen.dart';
import 'package:my_bike/services/consents.dart';
import 'package:my_bike/services/studio.dart';
import 'package:my_bike/widgets/ride_map.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../../test/support/app.dart';
import '../../test/support/fakes.dart';
import 'map.dart';
import 'widget_picture.dart';

const _out = String.fromEnvironment('OUT'),
    _lang = String.fromEnvironment('LANG_CODE', defaultValue: 'en'),
    _only = String.fromEnvironment('ONLY');
final _frame = GlobalKey();

Future<void> _font(String family, List<String> files) async {
  final f = FontLoader(family);
  for (final path in files) {
    f.addFont(File(path).readAsBytes().then((b) => ByteData.view(b.buffer)));
  }
  await f.load();
}

/// One picture on its way: the app, and how a person gets to the place.
class _Tour {
  final WidgetTester t;
  final TestApp app;
  _Tour(this.t, this.app);

  FakeApi get api => app.api;
  Finder get _list => find.byType(Scrollable).hitTestable();

  Future<void> settle() => t.pumpAndSettle();
  Finder text(String english) => find.text(tr(english));

  Future<void> tap(String english) async {
    await t.tap(text(english).hitTestable().last);
    await settle();
  }

  Future<void> tab(String english) => tap(english);

  Future<void> show(String english, {double at = .3, Finder? what}) async {
    final f = what ?? text(english);
    // Further down the page is made only once it is near.
    for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
      await scroll(160);
    }
    await Scrollable.ensureVisible(t.element(f.first), alignment: at);
    await settle();
  }

  Future<void> person() async {
    await t.tap(find.byKey(const ValueKey('person')).hitTestable());
    await settle();
  }

  /// A row of the person's page.
  Future<void> row(String english) async {
    await person();
    await show(english, at: .5);
    await tap(english);
  }

  Future<void> add(String english) async {
    await t.tap(find.bySemanticsLabel(tr('Add')).last);
    await settle();
    await show(english, at: .5);
    await tap(english);
  }

  Future<void> scroll(double down) async {
    await t.drag(_list.first, Offset(0, -down));
    await settle();
  }

  Future<void> type(int field, String what) async {
    await t.enterText(find.byType(TextField).at(field), what);
    await settle();
    FocusManager.instance.primaryFocus?.unfocus();
    await settle();
  }

  /// A trip that has been going for some minutes.
  Future<void> ride() async {
    await t.drag(text('Slide to start'), const Offset(340, 0));
    await settle();
    app.gps.startWallAt =
        DateTime.now().toUtc().subtract(const Duration(minutes: 9));
    final now = DateTime.now().millisecondsSinceEpoch;
    var lat = 18.5, lng = 73.8;
    pendingFixes = [
      for (var i = 0; i < 260; i++)
        () {
          i < 90
              ? lat += .00016
              : i < 180
                  ? lng += .00017
                  : lat += .00015;
          return {
            'ride_id': app.gps.localRideId,
            'time_ms': now + i * 2000,
            'mono_ms': 1000 + i * 2000,
            'lat': lat,
            'lng': lng,
            'accuracy': 6.0,
            'speed': 10.5,
            'bearing': i < 90 || i >= 180 ? 0.0 : 90.0,
          };
        }()
    ];
    await app.gps.catchUp();
    pendingFixes = [];
    await settle();
  }
}

/// A way through a town, for the picture of a trip.
String _way() {
  var lat = 18.55, lng = 73.79;
  return BikeCalc.encodePolyline([
    for (var i = 0; i < 90; i++)
      () {
        final turn = i < 26
            ? -.4
            : i < 40
                ? .9
                : i < 66
                    ? -.2 - i / 90
                    : .7;
        lat -= .0011 * cos(turn);
        lng += .0012 * sin(turn) + .00035;
        return (lat: lat, lng: lng);
      }()
  ]);
}

/// Every picture, by the id of its topic, and the way there.
final Map<String, Future<void> Function(_Tour)> _pictures = {
  'home': (u) async {},
  'start': (u) async {
    await u.t.pumpWidget(RepaintBoundary(
        key: _frame,
        child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: BikeTheme.light(),
            locale: Locale(_lang),
            supportedLocales: Tongue.locales,
            localizationsDelegates: Tongue.delegates,
            home: LoginScreen(api: u.api, onSignedIn: (_) {}))));
    await u.settle();
  },
  'bike': (u) async {
    openBikeSheet(u.t.element(find.byType(Scaffold).first), u.api,
        existing: u.api.bike, onSaved: () {});
    await u.settle();
  },
  'trip_start': (u) => u.show('Slide to start', at: .45),
  'riding': (u) => u.ride(),
  'riding_more': (u) async {
    await u.ride();
    await u.t.tap(find.byIcon(CupertinoIcons.chevron_up));
    await u.settle();
  },
  'near': (u) async {
    await u.ride();
    await u.tap('Food');
  },
  'trip_help': (u) async {
    await u.app.account.set({
      ...sampleUser,
      'emergency_name': 'Aai',
      'emergency_phone': '98000 00000'
    });
    await u.settle();
    await u.ride();
    await u.tap('Help');
  },
  'trip_end': (u) async {
    await u.ride();
    await u.tap('End');
  },
  'where_to': (u) async {
    await u.show('Where to?', at: .5);
    await u.tap('Where to?');
    await u.t.enterText(find.byType(CupertinoSearchTextField), 'tha');
    await u.t.pump(const Duration(milliseconds: 600));
    await u.settle();
  },
  'route': (u) async {
    await u.show('Where to?', at: .5);
    await u.tap('Where to?');
    await u.t.enterText(find.byType(CupertinoSearchTextField), 'tha');
    await u.t.pump(const Duration(milliseconds: 600));
    await u.settle();
    await u.t.tap(find.text('Thane Railway Station'));
    await u.settle();
  },
  'pumps': (u) async {
    await u.add('Petrol pumps near me');
  },
  'forgot': (u) async {
    u.app.api.usualWays = true;
    await u.add('Forgot to start the trip?');
    await u.t.tap(find.textContaining(' → ').at(1));
    await u.settle();
  },
  'meter': (u) async {
    await Scrollable.ensureVisible(
        u.t.element(find.byKey(const ValueKey('meter_open'))),
        alignment: .4);
    await u.settle();
    await u.t.tap(find.byKey(const ValueKey('meter_open')));
    await u.settle();
    await u.t.enterText(find.byKey(const ValueKey('meter_km')), '45074');
    FocusManager.instance.primaryFocus?.unfocus();
    await u.settle();
  },
  'meter_book': (u) async {
    await Scrollable.ensureVisible(
        u.t.element(find.byKey(const ValueKey('meter_book'))),
        alignment: .4);
    await u.settle();
    await u.t.tap(find.byKey(const ValueKey('meter_book')));
    await u.settle();
  },
  'trips': (u) => u.tab('Trips'),
  'trip_detail': (u) async {
    await u.tab('Trips');
    await u.t.tap(find.textContaining('Hinjawadi').hitTestable().first);
    await u.settle();
  },
  'share_trip': (u) async {
    u.api.tripPolyline = _way();
    await u.tab('Trips');
    await u.t.tap(find.textContaining('Hinjawadi').hitTestable().first);
    await u.settle();
    await u.t.tap(find.byTooltip(tr('Share this trip')));
    await u.settle();
  },
  'story': (u) async {
    await u.tab('Reports');
    await u.show('Story of the month');
    await u.tap('Story of the month');
    await u.tap('Next');
  },
  'studio': (u) async {
    // The standard bike stands for the person's own.
    final own = File('assets/bike/bike.webp');
    await u.t.runAsync(
        () => PhotoStore.keep(LocalDb.owner, 'a', own.readAsBytesSync()));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(Studio.phone, (c) async {
      own.copySync(c.arguments['to'] as String);
      return {'ok': true, 'width': 1105, 'height': 678};
    });
    unawaited(Navigator.of(u.t.element(find.byType(Scaffold).first),
            rootNavigator: true)
        .push(CupertinoPageRoute<void>(
            fullscreenDialog: true,
            builder: (_) => StudioScreen(api: u.api, photo: 'a'))));
    for (var i = 0; i < 12; i++) {
      await u.t.pump(const Duration(milliseconds: 120));
      await u.t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)));
    }
    await u.settle();
  },
  'history': (u) async {
    await u.tab('Trips');
    await u.tap('Travel history');
  },
  // The question comes by itself when the app opens.
  'journey_ask': (u) => u.settle(),
  'parked': (u) =>
      u.show('Pillar 14', at: .4, what: find.textContaining('Pillar 14')),
  'map': (u) async {
    await u.show('', what: find.byType(MapLookPicker), at: .25);
    await u.t.tap(find.byType(MapLookPicker));
    await u.settle();
  },
  'add': (u) async {
    await u.t.tap(find.bySemanticsLabel(tr('Add')).last);
    await u.settle();
  },
  'voice': (u) async {
    openVoiceSheet(u.t.element(find.byType(Scaffold).first), u.api,
        onParsed: (_) {});
    await u.settle();
  },
  'petrol': (u) async {
    await u.add('Petrol');
  },
  'maintenance': (u) => u.add('Maintenance'),
  'income': (u) => u.add('Income'),
  'expense': (u) => u.add('Other expense'),
  'job': (u) async {
    openJobSheet(u.t.element(find.byType(Scaffold).first), u.app.sync,
        rideId: 'r9', mileageKmpl: 55, fuelPricePaise: 10540, onSaved: () {});
    await u.settle();
  },
  'offer': (u) async {
    openOfferCalculatorSheet(u.t.element(find.byType(Scaffold).first),
        mileageKmpl: 55, fuelPricePaise: 10540);
    await u.settle();
  },
  'transactions': (u) => u.tab('Transactions'),
  'reports': (u) => u.tab('Reports'),
  'service': (u) => u.row('Service'),
  'service_add': (u) => u.add('Service reminder'),
  'documents': (u) => u.row('Documents'),
  'document_add': (u) => u.add('Document'),
  'alerts': (u) async {
    await u.t.tap(find.byIcon(CupertinoIcons.bell).hitTestable());
    await u.settle();
  },
  'vehicles': (u) => u.row('Vehicles'),
  'saved': (u) => u.row('Saved'),
  'share_vehicle': (u) async {
    await u.t.tap(find.bySemanticsLabel(tr('Share vehicle')));
    await u.settle();
  },
  'people': (u) async {
    u.api.withPeople();
    await u.row('People');
  },
  'person': (u) async {
    u.api.withPeople();
    await u.row('People');
    await u.t.tap(find.text('Ravi'));
    await u.settle();
  },
  'crash': (u) async {
    u.api.help = {
      'people': [
        {'name': 'Aai', 'phone': '9800000000', 'email': 'aai@example.com'}
      ],
      'key': 'K' * 22
    };
    await u.row('Help after a crash');
  },
  'sufi': (u) async {
    await u.t.tap(find.bySemanticsLabel(tr('Ask Sufi')).hitTestable().first);
    await u.settle();
  },
  'search': (u) async {
    await u.t.tap(find.byTooltip(tr('Search')).hitTestable().first);
    await u.settle();
    await u.t.enterText(find.byType(CupertinoSearchTextField), 'oil');
    await u.t.pump(const Duration(milliseconds: 600));
    await u.settle();
  },
  'profile': (u) => u.person(),
  'details': (u) => u.row('My details'),
  'language': (u) => u.row('Language'),
  'lock': (u) => u.row('App lock'),
  'phones': (u) => u.row('Signed-in phones'),
  'backup': (u) => u.row('Backup and restore'),
  'delete': (u) => u.row('Delete my data'),
  'legal': (u) => u.row('Privacy and terms'),
  'approvals': (u) async {
    // ignore: invalid_use_of_visible_for_testing_member
    Consents.pretend(['account', 'location', 'photos', 'ai']);
    await u.row('My approvals');
  },
  'allow': (u) async {
    // ignore: invalid_use_of_visible_for_testing_member
    Consents.pretend(['account']);
    unawaited(Navigator.of(u.t.element(find.byType(Scaffold).first),
            rootNavigator: true)
        .push(CupertinoPageRoute<void>(
            builder: (_) => PermissionScreen(
                onDone: () {}, onSignOut: () {}, onDelete: () {}))));
    await u.settle();
  },
  'report': (u) async {
    u.app.api.feedback = true;
    await u.row('Report a problem');
  },
  'delete_sure': (u) async {
    await u.row('Delete my data');
    await u.show('Start afresh', at: .6);
    await u.tap('Start afresh');
  },
  'updates': (u) async {
    u.app.updater.installedVersionName = const String.fromEnvironment('APP');
    await u.row('App updates');
  },
  'share_app': (u) async {
    shareMyBike(u.t.element(find.byType(Scaffold).first), 'https://my-bike');
    await u.settle();
  },
  'budget': (u) async {
    await u.show('Set a petrol budget', at: .5);
    await u.tap('Set a petrol budget');
    await u.t.enterText(find.byType(EditableText).first, '2500');
    await u.settle();
  },
  'double': (u) => u.row('Find double entries'),
  'lent': (u) async {},
  'own_link': (u) async {
    final trip = LentTrip('https://bike.test',
        client: MockClient((_) async => http.Response.bytes(
            utf8.encode(jsonEncode({
              'ok': true,
              'status': 'waiting',
              'owner': 'Asha',
              'vehicle': 'Shine 125',
              'busy': false,
              'person': {
                'name': 'Ravi',
                'month_m': 86200,
                'month_cost_paise': 18400,
                'month_petrol_paise': 20000,
                'balance_paise': 1600,
                'entries': [
                  {
                    'kind': 'trip',
                    'business_date': isoAt(0, 9, 0).substring(0, 10),
                    'distance_m': 12400,
                    'amount_paise': 2640
                  }
                ]
              }
            })),
            200)));
    u.t.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(LentTrip.channel, (_) async => null);
    await u.t.pumpWidget(RepaintBoundary(
        key: _frame,
        child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: BikeTheme.light(),
            locale: Locale(_lang),
            supportedLocales: Tongue.locales,
            localizationsDelegates: Tongue.delegates,
            home: LentRide(trip: trip, link: (
              token: 'Ab3_-Ab3_-Ab3_-Ab3_-Ab',
              key: null,
              lang: null
            )))));
    await u.settle();
  },
  'widget': (u) async {
    await u.t.pumpWidget(RepaintBoundary(
        key: _frame, child: WidgetPicture(locale: Locale(_lang))));
    await u.settle();
  },
};

/// Ravi has the vehicle now.
void _lend(FakeApi api) {
  final now = DateTime.now().toUtc();
  String ago(int s) => now.subtract(Duration(seconds: s)).toIso8601String();
  final share = {
    'id': 'share_1',
    'status': 'riding',
    'rider_name': 'Ravi',
    'ride_id': 'srv_9',
    'signal': 'ok',
    'started_at': ago(780),
  };
  api
    ..openRide = {
      'id': 'srv_9',
      'bike_id': 'bike_1',
      'status': 'open',
      'rider_name': 'Ravi',
      'start_at': ago(780),
    }
    ..share = share
    ..lentNow = {
      'ok': true,
      'whole': true,
      'after': 2,
      'now': now.toIso8601String(),
      'points': [
        for (var i = 0; i < 12; i++) [18.500 + i * .0012, 73.80, 0],
        for (var i = 0; i < 9; i++) [18.5132, 73.80 + i * .0013, 0],
      ],
      'share': {
        ...share,
        'seen_at': ago(4),
        'distance_m': 5400,
        'hole_m': 0,
        'moving_sec': 700,
        'here': [now.millisecondsSinceEpoch, 18.5132, 73.8104, 10.0, 6],
      },
    };
}

void main() {
  setUpAll(() async {
    const noto = '/usr/share/fonts/truetype/noto/NotoSansDevanagari';
    await _font('BookIndic', ['$noto-Regular.ttf', '$noto-Bold.ttf']);
    await _font('MaterialIcons', [
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf'
    ]);
    const arabic = '/usr/share/fonts/truetype/noto/NotoSansArabic';
    await _font('BookArabic', ['$arabic-Regular.ttf', '$arabic-Bold.ttf']);
    // The questions that look like those of the phone have its font.
    await _font('Inter', ['assets/fonts/Inter.ttf']);
    for (final f in ['CupertinoSystemText', 'CupertinoSystemDisplay']) {
      await _font(
          f,
          _lang == 'en'
              ? ['assets/fonts/Inter.ttf']
              : ['$noto-Regular.ttf', '$noto-Bold.ttf']);
    }
    final pub = Platform.environment['PUB_CACHE'] ??
        '${Platform.environment['HOME']}/.pub-cache';
    final icons = Directory('$pub/hosted/pub.dev')
        .listSync()
        .firstWhere((e) => e.path.contains('cupertino_icons-'));
    await _font('packages/cupertino_icons/CupertinoIcons',
        ['${icons.path}/assets/CupertinoIcons.ttf']);
  });
  setUp(() {
    mockPlugins();
    // ignore: invalid_use_of_visible_for_testing_member
    PackageInfo.setMockInitialValues(
        appName: 'My Bike',
        packageName: 'x',
        version: const String.fromEnvironment('APP'),
        buildNumber: '1',
        buildSignature: '');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('com.mybike.my_bike/updater'),
            (c) async => c.method == 'canShelve' ? true : null);
  });

  for (final MapEntry(key: id, value: go) in _pictures.entries) {
    if (_only.isNotEmpty && !_only.split(',').contains(id)) continue;
    testWidgets(id, (t) async {
      t.view.physicalSize = const Size(780, 1690);
      t.view.devicePixelRatio = 2;
      t.view.padding = const FakeViewPadding(top: 56, bottom: 32);
      addTearDown(t.view.reset);
      RideMap.drawn = drawnTile;
      // This is a test, only not among those that every run makes.
      // ignore: invalid_use_of_visible_for_testing_member
      MapLookPicker.available = true;
      await t.runAsync(() => Tongue.choose(_lang));
      final app = TestApp(FakeApi()
        ..tripPolyline = 'wbuoB_wzaMcAGaBMsBScBQaAK}AOcBQ'
        ..parked = {
          'lat': 18.51,
          'lng': 73.8,
          'at': isoAt(0, 9, 10),
          'place': 'Hinjawadi',
          'note': 'Pillar 14'
        }
        ..ask = [
          if (id == 'journey_ask')
            {
              'id': 'jrn_9',
              'client_id': 'j9',
              'start_at': isoAt(0, 10, 15),
              'end_at': isoAt(0, 10, 40),
              'start_place': 'Baner',
              'end_place': 'Shivajinagar',
              'start_lat': 18.51,
              'start_lng': 73.8,
              'distance_m': 6200
            }
        ]);
      if (id == 'lent') _lend(app.api);
      if (id.startsWith('meter')) app.api.closeTheDay();
      // Before it is closed.
      if (id == 'meter')
        app.api.meter = {
          ...app.api.meter!,
          'close': null,
          'missing': null,
          'last': app.api.meterBook[2]
        };
      app.api.devices.addAll([
        for (final (name, me) in [
          ('Samsung Galaxy A55', true),
          ('Redmi Note 14', false)
        ])
          {
            'id': name,
            'device': name,
            'current': me,
            'created_at': isoAt(-20, 9, 0),
            'seen_at': isoAt(me ? 0 : -2, 9, 0)
          }
      ]);
      await app.account.set({...sampleUser, 'completion': 100, 'missing': []});
      await t.pumpWidget(RepaintBoundary(key: _frame, child: app.widget));
      await t.pumpAndSettle();
      for (final n in ['bike', 'night', 'icon']) {
        await t.runAsync(() => precacheImage(
            AssetImage('assets/bike/$n.webp'), _frame.currentContext!));
      }
      await t.pumpAndSettle();
      await go(_Tour(t, app));
      debugDisableShadows = false;
      void mark(RenderObject o) {
        o.markNeedsPaint();
        o.visitChildren(mark);
      }

      mark(_frame.currentContext!.findRenderObject()!);
      await t.pump(const Duration(milliseconds: 400));
      final box =
          _frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await t.runAsync(() async {
        final d = await (await box.toImage(pixelRatio: 2))
            .toByteData(format: ui.ImageByteFormat.png);
        File('$_out/$id.png').writeAsBytesSync(d!.buffer.asUint8List());
      });
      debugDisableShadows = true;
      await t.pumpWidget(const SizedBox());
      app.gps.dispose();
    });
  }
}
