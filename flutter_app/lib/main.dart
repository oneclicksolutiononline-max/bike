import 'dart:async';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:shared_preferences/shared_preferences.dart';
import 'api_client.dart';
import 'data/local_db.dart';
import 'l10n/tongue.dart';
import 'screens/approvals_screen.dart';
import 'screens/delete_screen.dart';
import 'screens/home_shell.dart';
import 'screens/lent_ride.dart';
import 'screens/login_screen.dart';
import 'screens/setup_guide.dart';
import 'services/app_lock.dart';
import 'services/backup_service.dart';
import 'services/auto_backup.dart';
import 'services/consents.dart';
import 'services/faults.dart';
import 'services/gps_tracker.dart';
import 'services/lent_link.dart';
import 'services/notification_service.dart';
import 'services/sync_engine.dart';
import 'services/updater_service.dart';
import 'state/account.dart';
import 'state/bike_store.dart';
import 'services/google_auth.dart';
import 'theme.dart';
import 'widgets/ride_map.dart';
import 'widgets/ios_ui.dart';
import 'widgets/opening.dart';
import 'widgets/words.dart';
import 'services/crash_help.dart';
import 'services/home_widget.dart';
import 'services/journeys.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Faults.listen();
  await NotificationService.init();
  runApp(const MyBikeNativeApp());
}

class MyBikeNativeApp extends StatefulWidget {
  const MyBikeNativeApp({super.key});
  @override
  State<MyBikeNativeApp> createState() => _MyBikeNativeAppState();
}

enum _Stage { starting, noConnection, signedOut, agree, setup, ready }

class _MyBikeNativeAppState extends State<MyBikeNativeApp> {
  final BikeApi _api = BikeApi();
  late final Account _account = Account(_api);

  /// How often the records were emptied or brought back.
  int _times = 0;
  late SyncEngine _sync = SyncEngine(_api);
  final GpsTracker _gps = GpsTracker();
  final UpdaterService _updater = UpdaterService();

  ThemeMode _themeMode = ThemeMode.dark;
  _Stage _stage = _Stage.starting;
  final _opening = Opening();

  final _pages = GlobalKey<NavigatorState>();
  int _lents = 0;

  /// Opens the page of a lent vehicle on top of whatever is there, signed in
  /// or not: for a link, and for a trip that is running on this phone.
  Future<void> _lent({bool resume = false}) async {
    final link = await LentTrip.take();
    if (link == null && (_lents > 0 || !resume)) return;
    if (link == null && await LentTrip.state() == null) return;
    if (link?.lang != null && await Tongue.untouched()) {
      await Tongue.choose(link!.lang!);
    }
    final pages = _pages.currentState;
    if (!mounted || pages == null) return;
    // A second link takes the place of the first.
    if (_lents > 0) pages.popUntil((r) => r.settings.name != 'lent');
    _lents++;
    await pages.push(MaterialPageRoute<void>(
        fullscreenDialog: true,
        settings: const RouteSettings(name: 'lent'),
        builder: (_) => LentRide(trip: LentTrip(_api.baseUrl), link: link)));
    _lents--;
  }

  static String _setupKey(String userId) => 'mb_setup_done_$userId';

  /// Goes on to [stage], and the opening with it.
  void _to(_Stage stage) {
    if (stage == _Stage.signedOut) {
      _opening.signIn();
    } else if (_gps.localRideId != null) {
      // Whoever is riding looks for the trip, not for a picture.
      _opening.drop();
    } else {
      _opening.through();
    }
    setState(() => _stage = stage);
  }

  @override
  void initState() {
    super.initState();
    _opening.begin(
        still: WidgetsBinding.instance.platformDispatcher.accessibilityFeatures
            .disableAnimations);
    LentTrip.channel.setMethodCallHandler((c) async {
      if (c.method == 'opened') await _lent();
    });
    Consents.pages = _pages;
    Consents.changed.addListener(_consents);
    unawaited(_boot().whenComplete(() => _lent(resume: true)));
  }

  @override
  void dispose() {
    Consents.changed.removeListener(_consents);
    _opening.dispose();
    _gps.dispose();
    _updater.dispose();
    super.dispose();
  }

  Future<void> _boot() async {
    setState(() => _stage = _Stage.starting);
    final prefs = await SharedPreferences.getInstance();
    _themeMode = switch (prefs.getString('mb_theme')) {
      'light' => ThemeMode.light,
      'system' => ThemeMode.system,
      _ => ThemeMode.dark,
    };
    await Future.wait([
      Tongue.init(),
      _api.init(),
      AppLock.init(),
      MapLooks.load(),
      _updater.init()
    ]);
    unawaited(Faults.start(_api.baseUrl));
    final known = _api.hasSession && await _account.restore();
    if (known) {
      // Open at once with what is on the phone; the server is asked meanwhile.
      await _enter();
      unawaited(_confirmSession());
      return;
    }
    final res = await _api.get('/api/auth/status');
    if (!mounted) return;
    googleClientId = res.data['google_client_id']?.toString() ?? googleClientId;
    if (res.isOffline) {
      _to(_Stage.noConnection);
    } else if (res.ok && res.data['authenticated'] == true) {
      await _signedIn(Map<String, dynamic>.from(res.data['user'] as Map),
          existing: true);
    } else {
      _to(_Stage.signedOut);
    }
  }

  Future<void> _confirmSession() async {
    final res = await _api.get('/api/auth/status');
    if (!mounted || !res.ok) return;
    googleClientId = res.data['google_client_id']?.toString() ?? googleClientId;
    if (res.data['authenticated'] == true) {
      await _account.set(Map<String, dynamic>.from(res.data['user'] as Map));
      await _api.renewSession();
    } else {
      _sessionExpired();
    }
  }

  Future<void> _signedIn(Map<String, dynamic> user,
      {bool existing = false}) async {
    await _account.set(user);
    if (existing) {
      // Someone updating from an older version has already set the app up.
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_setupKey(_account.id), true);
    }
    await _enter();
  }

  Future<void> _enter() async {
    final prefs = await SharedPreferences.getInstance();
    // Their own trip and entries, now that it is known who this is.
    await _gps.initAndRecover();
    await GpsTracker.finishInterrupted();
    if (!mounted) return;
    _sync = SyncEngine(_api);
    await Consents.load(_api, _sync);
    if (!mounted) return;
    unawaited(LocalDb.tidyTrips());
    unawaited(BackupService.tidy());
    // Someone who is riding is asked the next time.
    final open = _gps.localRideId != null || await Consents.mayOpen();
    if (!mounted) return;
    _to(!open
        ? _Stage.agree
        : prefs.getBool(_setupKey(_account.id)) == true
            ? _Stage.ready
            : _Stage.setup);
    unawaited(_sync.flush());
    unawaited(_updater.checkForUpdate(opening: true));
    unawaited(_backUp(_account.id));
    if (_stage == _Stage.ready) unawaited(_askAboutUsed(prefs));
  }

  /// Once the app has come to rest, and never beside a trip.
  Future<void> _backUp(String person) async {
    await Future<void>.delayed(const Duration(seconds: 25));
    if (!mounted || _account.id != person || _gps.localRideId != null) return;
    await AutoBackup.ifDue(_api, person);
  }

  /// Taken back what it cannot do without, here or on another phone.
  void _consents() {
    if (!mounted ||
        _stage != _Stage.ready ||
        _gps.localRideId != null ||
        !Consents.closed) {
      return;
    }
    _pages.currentState?.popUntil((r) => r.isFirst);
    setState(() => _stage = _Stage.agree);
  }

  Future<void> _agreed() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final before = prefs.getBool(_setupKey(_account.id)) == true;
    setState(() => _stage = before ? _Stage.ready : _Stage.setup);
    if (before) await _askAboutUsed(prefs);
  }

  /// What was already in use before approvals were kept, or whose words have
  /// changed: each is asked for now, and stops when the answer is no. Without
  /// an answer it is left as it is and asked for the next time.
  Future<void> _askAboutUsed(SharedPreferences prefs) async {
    final person = _account.id;
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    bool here() =>
        mounted &&
        _stage == _Stage.ready &&
        _account.id == person &&
        _gps.localRideId == null &&
        !AppLock.covered;
    if (here() && Consents.open('journeys')) {
      final journeys = Journeys();
      await journeys.load();
      if (journeys.on) {
        await Consents.need('journeys');
        if (Consents.refused('journeys')) await journeys.turnOff();
      }
    }
    if (here() &&
        Consents.open('crash') &&
        (await CrashHelp.state())['on'] == true) {
      await Consents.need('crash');
      if (Consents.refused('crash')) await CrashHelp.forget();
    }
    if (here() &&
        Consents.open('ai') &&
        prefs.getBool('mb_ai_ok_$person') == true) {
      await Consents.need('ai');
    }
  }

  void _deleteAccount() =>
      unawaited(_pages.currentState?.push(CupertinoPageRoute<void>(
          builder: (_) => DeleteScreen(
              store: BikeStore(api: _api, sync: _sync),
              account: _account,
              onFresh: _fresh,
              onGone: () {
                _pages.currentState?.popUntil((r) => r.isFirst);
                unawaited(_signOut());
              }))));

  Future<void> _setupDone() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_setupKey(_account.id), true);
    if (mounted) setState(() => _stage = _Stage.ready);
  }

  Future<void> _setTheme(ThemeMode mode) async {
    setState(() => _themeMode = mode);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('mb_theme', mode.name);
  }

  void _sessionExpired() {
    if (!mounted || _gps.localRideId != null) return;
    _to(_Stage.signedOut);
  }

  /// The person emptied their records, or brought them back: the app opens
  /// anew on what is there now.
  Future<void> _fresh() async {
    await NotificationService.forgetReminders();
    await HomeWidget.forget();
    _times++;
    await _enter();
  }

  Future<void> _signOut() async {
    await _api.send('POST', '/api/auth/logout');
    await _api.clearSession();
    await _account.clear();
    await NotificationService.forgetReminders();
    await Journeys.forget();
    await HomeWidget.forget();
    await CrashHelp.forget();
    await AppLock.reset();
    if (mounted) _to(_Stage.signedOut);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
        valueListenable: Tongue.code,
        builder: (_, language, __) => MaterialApp(
              title: 'My Bike',
              navigatorKey: _pages,
              debugShowCheckedModeBanner: false,
              locale: Locale(language),
              supportedLocales: Tongue.locales,
              localizationsDelegates: Tongue.delegates,
              theme: BikeTheme.light(),
              darkTheme: BikeTheme.dark(),
              themeMode: _themeMode,
              builder: (_, child) => OpeningLayer(
                  clock: _opening,
                  child: _stage == _Stage.starting
                      ? child!
                      : AppLockGate(
                          active: _stage == _Stage.ready, child: child!)),
              home: switch (_stage) {
                _Stage.starting => const Scaffold(
                    body:
                        Center(child: CupertinoActivityIndicator(radius: 14))),
                _Stage.noConnection => _NoConnection(onRetry: _boot),
                _Stage.signedOut => LoginScreen(
                    api: _api,
                    town: _opening,
                    onSignedIn: _signedIn,
                  ),
                _Stage.agree => PermissionScreen(
                    onDone: _agreed,
                    onSignOut: _signOut,
                    onDelete: _deleteAccount),
                _Stage.setup => SetupGuide(api: _api, onDone: _setupDone),
                _Stage.ready => HomeShell(
                    key: ValueKey('${_account.id} $_times'),
                    api: _api,
                    account: _account,
                    sync: _sync,
                    gps: _gps,
                    updater: _updater,
                    themeMode: _themeMode,
                    onThemeChanged: _setTheme,
                    onLogout: _signOut,
                    onFresh: _fresh,
                    onSessionExpired: _sessionExpired,
                  ),
              },
            ));
  }
}

class _NoConnection extends StatelessWidget {
  final VoidCallback onRetry;
  const _NoConnection({required this.onRetry});

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const EmptyState(
                  icon: CupertinoIcons.wifi_slash,
                  title: 'No internet connection',
                  message:
                      'My Bike needs the internet the first time you sign in. After that it also works offline.',
                ),
                FilledButton(
                    onPressed: onRetry, child: const Text('Try again')),
              ],
            ),
          ),
        ),
      );
}
