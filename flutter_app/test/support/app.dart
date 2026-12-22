import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_bike/l10n/app_localizations.dart';
import 'package:my_bike/screens/home_shell.dart';
import 'package:my_bike/services/gps_tracker.dart';
import 'package:my_bike/services/updater_service.dart';
import 'package:my_bike/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'fakes.dart';

/// Answers the local database channel as an empty database.
void mockPlugins() {
  databaseFactory = databaseFactorySqflitePlugin;
  SharedPreferences.setMockInitialValues({});
  final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  m.setMockMethodCallHandler(const MethodChannel('com.tekartik.sqflite'),
      (call) async {
    return switch (call.method) {
      'getDatabasesPath' => '/tmp',
      'openDatabase' => {'id': 1},
      'query' => <String, Object?>{},
      'insert' || 'update' => 0,
      _ => null,
    };
  });
}

class TestApp {
  final FakeApi api;
  final updater = UpdaterService();
  final gps = GpsTracker();
  final theme = ValueNotifier(ThemeMode.light);
  int loggedOut = 0;
  TestApp([FakeApi? api]) : api = api ?? FakeApi();

  Widget get widget => ValueListenableBuilder(
        valueListenable: theme,
        builder: (_, mode, __) => MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: BikeTheme.light(),
          darkTheme: BikeTheme.dark(),
          themeMode: mode,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: HomeShell(
            api: api,
            sync: FakeSync(api),
            gps: gps,
            updater: updater,
            themeMode: mode,
            onThemeChanged: (m) => theme.value = m,
            onLogout: () => loggedOut++,
            onSessionExpired: () {},
          ),
        ),
      );
}
