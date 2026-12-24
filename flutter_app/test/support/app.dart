import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:my_bike/data/local_db.dart';
import 'package:my_bike/l10n/tongue.dart';
import 'package:my_bike/services/consents.dart';
import 'package:my_bike/services/vault.dart';
import 'package:my_bike/screens/home_shell.dart';
import 'package:my_bike/services/gps_tracker.dart';
import 'package:my_bike/services/updater_service.dart';
import 'package:my_bike/state/account.dart';
import 'package:my_bike/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'fakes.dart';

/// Answers the local database channel as an empty database.
void mockPlugins() {
  // Asked and agreed; approvals_test asks for real.
  Consents.pretend(Consents.all);
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;
  LocalDb.file = inMemoryDatabasePath;
  LocalDb.owner = 'owner';
  unawaited(LocalDb.close());
  FlutterSecureStorage.setMockInitialValues({});
  Vault.forgetKey();
  // Asked and allowed; account_test asks about the first time.
  SharedPreferences.setMockInitialValues({'mb_ai_ok_usr_1': true});
  final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  m.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => Directory.systemTemp.path);
  // Tracking service: records calls and answers like a phone that allows all.
  gpsCalls.clear();
  m.setMockMethodCallHandler(const MethodChannel('com.mybike.my_bike/gps'),
      (call) async {
    gpsCalls.add(call.method);
    return switch (call.method) {
      'status' => {'running': false},
      'fixesSince' => pendingFixes,
      'placeName' => (call.arguments as Map)['lat'] < 18.51 ? 'Baner' : 'Wakad',
      'batteryUnrestricted' => true,
      'takeEndRequest' => false,
      'deviceName' => 'Pixel 7',
      _ => true,
    };
  });
  for (final c in ['updates', 'service_updates']) {
    m.setMockStreamHandler(EventChannel('flutter.baseflow.com/geolocator_$c'),
        MockStreamHandler.inline(onListen: (_, __) {}));
  }
  m.setMockMethodCallHandler(
      const MethodChannel('com.mybike.my_bike/help'),
      (c) async => c.method == 'state'
          ? {'on': true, 'sensor': true, 'may_call': true, 'may_show': true}
          : true);
  m.setMockMethodCallHandler(
      const MethodChannel('flutter.baseflow.com/geolocator'),
      (call) async => switch (call.method) {
            'isLocationServiceEnabled' => true,
            'checkPermission' || 'requestPermission' => locationAllowed ? 2 : 0,
            'getLocationAccuracy' => approximateOnly ? 0 : 1,
            'getLastKnownPosition' || 'getCurrentPosition' => {
                'latitude': 18.5,
                'longitude': 73.8,
                'timestamp': DateTime.now().millisecondsSinceEpoch,
                'accuracy': 8.0,
              },
            _ => null,
          });
}

final gpsCalls = <String>[];
List<Map<String, Object?>> pendingFixes = [];
bool locationAllowed = true;

const sampleUser = {
  'id': 'usr_1',
  'email': 'asha@example.com',
  'first_name': 'Asha',
  'surname': 'Patil',
  'birth_date': '1995-04-03',
  'country': 'India',
  'phone': '+91 9000000000',
  'completion': 50,
  'missing': [
    'photo_key',
    'city',
    'blood_group',
    'emergency_name',
    'emergency_phone',
    'licence_number'
  ],
};

class TestApp {
  final FakeApi api;
  late final account = Account(api);
  final updater = UpdaterService();
  final gps = GpsTracker();
  final theme = ValueNotifier(ThemeMode.light);
  int loggedOut = 0;
  late final FakeSync sync = FakeSync(api);
  TestApp([FakeApi? api]) : api = api ?? FakeApi();

  /// Signs in the sample person before the shell is shown.
  Future<void> signIn() => account.set(sampleUser);

  Widget get widget => ValueListenableBuilder(
        valueListenable: Tongue.code,
        builder: (_, language, __) => ValueListenableBuilder(
          valueListenable: theme,
          builder: (_, mode, __) => MaterialApp(
            locale: Locale(language),
            debugShowCheckedModeBanner: false,
            theme: BikeTheme.light(),
            darkTheme: BikeTheme.dark(),
            themeMode: mode,
            supportedLocales: Tongue.locales,
            localizationsDelegates: Tongue.delegates,
            home: HomeShell(
              api: api,
              account: account,
              sync: sync,
              gps: gps,
              updater: updater,
              themeMode: mode,
              onThemeChanged: (m) => theme.value = m,
              onLogout: () => loggedOut++,
              onSessionExpired: () {},
            ),
          ),
        ),
      );
}

/// The rider switched precise location off.
bool approximateOnly = false;
