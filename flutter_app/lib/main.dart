import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api_client.dart';
import 'l10n/app_localizations.dart';
import 'screens/home_shell.dart';
import 'screens/pin_screen.dart';
import 'services/gps_tracker.dart';
import 'services/notification_service.dart';
import 'services/secure_session.dart';
import 'services/sync_engine.dart';
import 'services/updater_service.dart';
import 'theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NotificationService.init();
  runApp(const MyBikeNativeApp());
}

class MyBikeNativeApp extends StatefulWidget {
  const MyBikeNativeApp({super.key});
  @override
  State<MyBikeNativeApp> createState() => _MyBikeNativeAppState();
}

class _MyBikeNativeAppState extends State<MyBikeNativeApp> {
  final BikeApi _api = BikeApi();
  late final SyncEngine _sync = SyncEngine(_api);
  final GpsTracker _gps = GpsTracker();
  final UpdaterService _updater = UpdaterService();

  ThemeMode _themeMode = ThemeMode.dark;
  bool _booted = false;
  bool _pinSet = false;
  bool _offline = false;
  bool _enrolledLocally = false;
  bool _authed = false;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  @override
  void dispose() {
    _gps.dispose();
    _updater.dispose();
    super.dispose();
  }

  Future<void> _boot() async {
    await _api.init();
    await _gps.initAndRecover();
    await _updater.init();
    final prefs = await SharedPreferences.getInstance();
    _themeMode = switch (prefs.getString('mb_theme')) {
      'light' => ThemeMode.light,
      'system' => ThemeMode.system,
      _ => ThemeMode.dark,
    };
    _enrolledLocally = await SecureSession.isDeviceEnrolled();

    final res = await _api.get('/api/auth/status');
    if (!mounted) return;
    setState(() {
      _booted = true;
      _offline = res.isOffline;
      _pinSet = res.data['pin_set'] == true;
      _authed = res.ok && res.data['authenticated'] == true;
    });
    if (_authed) _afterUnlock();
  }

  void _afterUnlock() {
    unawaited(_sync.flush());
    unawaited(_updater.checkForUpdate());
  }

  Future<void> _setTheme(ThemeMode mode) async {
    setState(() => _themeMode = mode);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('mb_theme', mode.name);
  }

  Future<void> _logout() async {
    await _api.send('POST', '/api/auth/logout');
    await _api.clearSession();
    if (mounted) setState(() => _authed = false);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'My Bike',
      debugShowCheckedModeBanner: false,
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: BikeTheme.light(),
      darkTheme: BikeTheme.dark(),
      themeMode: _themeMode,
      home: !_booted
          ? const Scaffold(
              body: Center(child: CupertinoActivityIndicator(radius: 14)))
          : !_authed
              ? PinUnlockScreen(
                  api: _api,
                  pinSet: _pinSet,
                  offlineMode: _offline,
                  enrolledLocally: _enrolledLocally,
                  onRetryOnline: _boot,
                  onUnlocked: () {
                    setState(() {
                      _pinSet = true;
                      _enrolledLocally = true;
                      _authed = true;
                    });
                    _afterUnlock();
                  },
                )
              : HomeShell(
                  api: _api,
                  sync: _sync,
                  gps: _gps,
                  updater: _updater,
                  themeMode: _themeMode,
                  onThemeChanged: _setTheme,
                  onLogout: _logout,
                  onSessionExpired: () => setState(() {
                    _authed = false;
                    _pinSet = true;
                    _offline = false;
                  }),
                ),
    );
  }
}
