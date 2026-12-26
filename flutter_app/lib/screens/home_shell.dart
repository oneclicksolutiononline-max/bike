import 'riding_view.dart';
import 'dart:math' as math;
import 'dart:async';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../api_client.dart';
import '../guide/guide.dart';
import '../guide/whats_new.dart';
import '../l10n/app_localizations.dart';
import '../services/gps_tracker.dart';
import '../services/app_lock.dart';
import '../services/gps_warmup.dart';
import '../services/home_widget.dart';
import '../services/journeys.dart';
import '../services/maps_service.dart';
import '../services/notification_service.dart';
import '../services/sync_engine.dart';
import '../services/updater_service.dart';
import '../state/account.dart';
import '../state/bike_store.dart';
import '../theme.dart';
import '../widgets/motion.dart';
import 'ride_actions.dart';
import 'tabs/transactions_tab.dart';
import 'tabs/home_tab.dart';
import 'profile_screen.dart';
import 'tabs/profile_tab.dart';
import 'tabs/reports_tab.dart';
import 'tabs/trips_tab.dart';
import '../state/sufi_chat.dart';
import '../widgets/shell_actions.dart';
import '../widgets/update_sheet.dart';
import '../widgets/ios_ui.dart';
import 'app_lock_screen.dart';
import 'garage_screens.dart';
import 'document_form.dart';
import 'journeys.dart';
import 'meter.dart';
import 'route_screen.dart';
import 'search_screen.dart';
import 'sufi_screen.dart';
import 'updates_screen.dart';
import '../widgets/words.dart';
import '../l10n/tongue.dart';
import '../layout.dart';

/// Five tabs, each with its own navigation stack.
///
/// Back always goes one step: first to the previous page in the tab, then to
/// Home, and only from Home out of the app.
class HomeShell extends StatefulWidget {
  final BikeApi api;
  final Account account;
  final SyncEngine sync;
  final GpsTracker gps;
  final UpdaterService updater;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeChanged;
  final VoidCallback onLogout;
  final VoidCallback? onFresh;
  final VoidCallback onSessionExpired;

  const HomeShell({
    super.key,
    required this.api,
    required this.account,
    required this.sync,
    required this.gps,
    required this.updater,
    required this.themeMode,
    required this.onThemeChanged,
    required this.onLogout,
    this.onFresh,
    required this.onSessionExpired,
  });

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  /// A tab settles into place when it is opened.
  late final _arrive = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 280), value: 1);
  static const _count = 5;

  /// The person's page: opened by their photo, not by the bar of tabs.
  static const _person = 4;
  int _before = 0;
  static const _updateCheckEvery = Duration(minutes: 30);

  late final BikeStore _store = BikeStore(
    api: widget.api,
    sync: widget.sync,
    onSessionExpired: () {
      // Never interrupt a ride that is being recorded.
      if (!_actions.recordingHere) widget.onSessionExpired();
    },
  );
  late final RideActions _actions = RideActions(_store, widget.gps,
      begin: _beginTo, showTrip: () => _goTo(0));

  // ---------- Sufi ----------
  late final _sufi = SufiChat(store: _store, account: widget.account);

  void _askSufi() => unawaited(
      Navigator.of(context, rootNavigator: true).push(CupertinoPageRoute<void>(
          fullscreenDialog: true,
          title: 'Sufi',
          builder: (c) => SufiScreen(
              chat: _sufi,
              goTo: (b) {
                Navigator.pop(c);
                _follow(b);
              }))));

  /// Opens what one of Sufi's buttons stands for.
  void _follow(SufiButtonTo b) {
    const tabs = ['home', 'trips', 'transactions', 'reports', 'profile'];
    final page = b.page;
    final tab = tabs.indexOf(page ?? 'home');
    final within = switch (page) {
      'details' ||
      'vehicles' ||
      'documents' ||
      'service' ||
      'alerts' ||
      'app_lock' ||
      'updates' =>
        4,
      _ => tab < 0 ? _tab : tab,
    };
    _goTo(within);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _navKeys[within].currentContext;
      if (c == null) return;
      void push(String title, Widget w) => unawaited(
          pushPage(_navKeys[within].currentState!.overlay!.context, title, w));
      if (b.place case final to?) {
        return push(
            'Where to?',
            RouteScreen(
                actions: _actions,
                to: Place(label: to.name, lat: to.lat, lng: to.lng),
                from: GpsWarmup.fresh));
      }
      switch (page) {
        case 'details':
          push('My details',
              ProfileScreen(account: widget.account, store: _store));
        case 'vehicles':
          push('Vehicles', VehiclesScreen(store: _store));
        case 'documents':
          push('Documents', DocumentsScreen(store: _store));
        case 'service':
          push('Service', ServicesScreen(store: _store));
        case 'alerts':
          push('Alerts', AlertsScreen(store: _store));
        case 'app_lock':
          push('App lock', const AppLockScreen());
        case 'updates':
          push('Updates',
              UpdatesScreen(updater: widget.updater, actions: _actions));
        case 'scan_bill':
          _actions.scanBill(c);
        case 'voice_entry':
          _actions.voiceEntry(c);
        case 'add_petrol':
          _actions.addFuel(c);
        case 'add_maintenance':
          _actions.addMaintenance(c);
        case 'add_income':
          _actions.addIncome(c);
        case 'add_expense':
          _actions.addExpense(c);
        case 'add_document':
          openDocumentSheet(c, _store);
      }
    });
  }

  // ---------- Updates ----------
  bool _offering = false;

  /// Once each time the app is opened, never during a trip. Again only when
  /// the download is there and the popup was closed meanwhile.
  Future<void> _offerUpdate() async {
    final u = widget.updater;
    if (_offering ||
        u.popupOpen ||
        _actions.recordingHere ||
        !(u.canOffer || u.wantsToInstall)) {
      return;
    }
    _offering = true;
    await WidgetsBinding.instance.endOfFrame;
    if (mounted && (u.canOffer || u.wantsToInstall)) {
      await showUpdateSheet(context, u);
    }
    _offering = false;
    unawaited(_askJourneys());
  }

  // ---------- What is new ----------
  bool _guiding = false;

  /// After an update, once, as soon as Home shows something. Someone new has
  /// nothing to compare with and is not asked.
  Future<void> _welcome() async {
    final prefs = await SharedPreferences.getInstance();
    final seen = prefs.getInt(WhatsNew.seenKey) ?? 0;
    if (seen >= WhatsNew.version) return;
    if (widget.updater.previousVersionCode != null) {
      for (var i = 0; i < 40 && mounted && _store.dash == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      // Later, when the trip is over, it is asked with the next start.
      if (!mounted || _away || _actions.recordingHere) return;
      await prefs.setInt(WhatsNew.seenKey, WhatsNew.version);
      _offering = true;
      if (mounted &&
          await askForGuide(context,
              version: widget.updater.installedVersionName,
              admin: widget.account.isAdmin)) {
        await _showNews();
      }
      _offering = false;
      unawaited(_offerUpdate().then((_) => _askJourneys()));
      return;
    }
    await prefs.setInt(WhatsNew.seenKey, WhatsNew.version);
  }

  Future<void> _showNews() async {
    if (_guiding || !mounted) return;
    _guiding = true;
    await showGuide(context, WhatsNew.steps(admin: widget.account.isAdmin),
        goTo: _goTo, page: () => _navKeys[_tab].currentContext);
    _guiding = false;
  }

  void _beginTo(Place to, RouteOption? way) {
    _goTo(0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final home = _navKeys[0].currentContext;
      if (home != null) unawaited(_actions.startTrip(home, to: to, way: way));
    });
  }

  final _navKeys = List.generate(_count, (_) => GlobalKey<NavigatorState>());
  final _heroes =
      List.generate(_count, (_) => MaterialApp.createMaterialHeroController());
  final _scrolls = List.generate(_count, (_) => ScrollController());
  final Set<int> _built = {0};
  int _tab = 0;
  late final _theme = ValueNotifier(widget.themeMode);
  Timer? _updateTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_store.init().then((_) {
      unawaited(HomeWidget.takeStart().then((yes) {
        if (yes) _startFromWidget();
      }));
      return _journeys();
    }));
    _store.addListener(_askWhenKnown);
    HomeWidget.listen();
    HomeWidget.start.addListener(_startFromWidget);
    for (final x in _onWidget) {
      x.addListener(_tellWidget);
    }
    Journeys.listen();
    Journeys.opened.addListener(_showJourney);
    _startUpdateTimer();
    _warmUp();
    widget.gps.addListener(_warmUp);
    widget.updater.isRiding = () => _actions.recordingHere;
    widget.updater.addListener(_offerUpdate);
    unawaited(_offerUpdate());
    widget.gps.endRequested.addListener(_endFromNotification);
    NotificationService.tapped.addListener(_openAlerts);
    WidgetsBinding.instance
        .addPostFrameCallback((_) => widget.gps.checkEndRequest());
    if (NotificationService.tapped.value > 0) _openAlerts();
    NotificationService.meterTapped.addListener(_openMeter);
    if (NotificationService.meterTapped.value > 0) _openMeter();
    unawaited(_welcome());
  }

  @override
  void didUpdateWidget(HomeShell old) {
    super.didUpdateWidget(old);
    _theme.value = widget.themeMode;
  }

  /// GPS is found while the app is open, and handed over when a trip starts.
  bool _warm = false;
  void _warmUp() {
    final want = !_actions.recordingHere && !_away;
    if (want == _warm) return;
    // A trip has ended: an update that waited for it goes on.
    if (want) unawaited(widget.updater.goOn());
    _warm = want;
    want ? unawaited(GpsWarmup.start()) : GpsWarmup.stop();
  }

  bool _away = false;

  void _startUpdateTimer() {
    _updateTimer?.cancel();
    _updateTimer = Timer.periodic(
        _updateCheckEvery,
        (_) =>
            widget.updater.checkForUpdate().then((_) => widget.updater.goOn()));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _updateTimer?.cancel();
    widget.gps.endRequested.removeListener(_endFromNotification);
    NotificationService.tapped.removeListener(_openAlerts);
    NotificationService.meterTapped.removeListener(_openMeter);
    Journeys.opened.removeListener(_showJourney);
    HomeWidget.start.removeListener(_startFromWidget);
    for (final x in _onWidget) {
      x.removeListener(_tellWidget);
    }
    widget.gps.removeListener(_warmUp);
    widget.updater.removeListener(_offerUpdate);
    _sufi.dispose();
    GpsWarmup.stop();
    _store
      ..removeListener(_askWhenKnown)
      ..dispose();
    _theme.dispose();
    _arrive.dispose();
    for (final c in _scrolls) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _store.startLive();
      widget.updater.setAway(false);
      _away = _warm = false;
      _openSince = DateTime.now();
      _warmUp();
      _startUpdateTimer();
      unawaited(widget.sync.flush().then((_) => _store.pollNow()));
      unawaited(widget.updater.checkForUpdate());
      unawaited(widget.gps.catchUp());
      unawaited(_journeys());
      unawaited(widget.gps.checkEndRequest());
    } else if (state == AppLifecycleState.paused) {
      _store.stopLive();
      widget.updater.setAway(true);
      _away = true;
      _warmUp();
      _updateTimer?.cancel();
    }
  }

  /// What the phone followed while My Bike was closed.
  Future<void> _journeys() async {
    if (!mounted) return;
    await _store.journeys.load();
    if (mounted) await _store.journeys.bring(_store);
    if (mounted) await _askJourneys();
  }

  /// Those that were asked about since the app was started. Whoever chose
  /// "Later" is not asked again with every look at the app; the question
  /// stays on Home, and comes back with the next start.
  final Set<String> _asked = {};
  bool _asking = false;

  /// The server's list can come a little later than the app is open. Nobody
  /// is interrupted by it once the app is being used.
  DateTime _openSince = DateTime.now();
  void _askWhenKnown() {
    if (DateTime.now().difference(_openSince).inSeconds < 30) {
      unawaited(_askJourneys());
    }
  }

  /// Right after opening: what the trips were that began by themselves.
  Future<void> _askJourneys({bool again = false}) async {
    List<String> open() =>
        [for (final j in _store.journeys.open(_store)) Journeys.keyOf(j)];
    bool wanted() => mounted && open().any((k) => again || !_asked.contains(k));
    if (_asking || !wanted()) return;
    _asking = true;
    try {
      // Nothing is asked behind the app lock, which closes a moment after
      // coming back.
      if (AppLock.enabled.value) {
        do {
          await Future<void>.delayed(const Duration(milliseconds: 600));
          if (!mounted) return;
        } while (AppLock.covered);
      }
      final page = _navKeys[_tab].currentContext;
      if (page == null ||
          !page.mounted ||
          _away ||
          // Asked again when that is over.
          _offering ||
          _guiding ||
          _actions.recordingHere ||
          // A form that is being filled in is not covered.
          ModalRoute.of(context)?.isCurrent == false ||
          !wanted()) {
        return;
      }
      _asked.addAll(open());
      final n = await askJourneys(page, _store);
      if (n > 0 && mounted && page.mounted) showSnack(page, 'Saved');
    } finally {
      _asking = false;
    }
  }

  /// What the widget on the phone's home screen depends on.
  late final List<Listenable> _onWidget = [
    _store,
    AppLock.enabled,
    Tongue.code
  ];
  void _tellWidget() => unawaited(HomeWidget.tell(_store));

  /// Its button: the same as the slider on Home, with the same questions.
  Future<void> _startFromWidget() async {
    unawaited(HomeWidget.takeStart());
    if (!mounted) return;
    _goTo(0);
    if (_actions.recordingHere) return;
    // Behind the app lock nothing begins. It closes a moment after coming back.
    if (AppLock.enabled.value) {
      do {
        await Future<void>.delayed(const Duration(milliseconds: 600));
        if (!mounted) return;
      } while (AppLock.covered);
    }
    final home = _navKeys[0].currentContext;
    if (home != null && home.mounted) await _actions.startTrip(home);
  }

  /// The question stands on Home.
  void _showJourney() {
    if (!mounted || _actions.recordingHere) return;
    _goTo(0);
    unawaited(_askJourneys(again: true));
  }

  static const _alertsPage = (label: '', page: 'alerts', place: null);

  /// The notification about alerts was tapped.
  void _openAlerts() {
    if (NotificationService.tapped.value == 0) return;
    NotificationService.tapped.value = 0;
    if (!_actions.recordingHere) _follow(_alertsPage);
  }

  /// The evening's reminder to read the meter was tapped.
  void _openMeter() {
    if (NotificationService.meterTapped.value == 0) return;
    NotificationService.meterTapped.value = 0;
    if (_actions.recordingHere) return;
    if (_tab != 0) _select(0);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // Opened by the tap itself: what was read last comes a moment later.
      for (var i = 0; i < 40 && _store.dash == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      final home = _navKeys[0].currentContext;
      if (home != null && home.mounted && _store.bike != null) {
        await openMeter(home, _store, kind: 'close');
      }
    });
  }

  void _endFromNotification() {
    if (!widget.gps.endRequested.value) return;
    widget.gps.endRequested.value = false;
    if (_tab != 0) _select(0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final home = _navKeys[0].currentContext;
      if (home != null) unawaited(_actions.endTrip(home));
    });
  }

  /// Opens a tab at its first page, for search results and links.
  void _goTo(int i) {
    _navKeys[i].currentState?.popUntil((r) => r.isFirst);
    if (i != _tab) _select(i);
  }

  void _select(int i) {
    HapticFeedback.selectionClick();
    if (i == _tab) {
      // Tapping the current tab returns to its first page, then to the top.
      final nav = _navKeys[i].currentState;
      if (nav != null && nav.canPop()) {
        nav.popUntil((r) => r.isFirst);
      } else if (_scrolls[i].hasClients) {
        _scrolls[i].animateTo(0,
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeOutCubic);
      }
      return;
    }
    if (!stillness(context)) _arrive.forward(from: 0);
    setState(() {
      _before = _tab;
      _tab = i;
      _built.add(i);
    });
    _store.open(DataSection.values[i]);
  }

  void _add() {
    final tab = _navKeys[_tab].currentContext;
    if (tab != null) unawaited(_actions.quickAdd(tab));
  }

  Future<void> _onBack() async {
    final nav = _navKeys[_tab].currentState;
    if (nav != null && nav.canPop()) {
      await nav.maybePop();
    } else if (_tab != 0) {
      // The person's page is opened from another one, and goes back to it.
      _select(_tab == _person ? _before : 0);
    } else {
      await SystemNavigator.pop();
    }
  }

  Widget _root(int i) => switch (i) {
        0 => HomeTab(
            store: _store,
            gps: widget.gps,
            actions: _actions,
            account: widget.account,
            goTo: _goTo,
            scroll: _scrolls[0]),
        1 => TripsTab(store: _store, scroll: _scrolls[1]),
        2 => TransactionsTab(
            store: _store, actions: _actions, scroll: _scrolls[2]),
        3 => ReportsTab(store: _store, scroll: _scrolls[3]),
        _ => ProfileTab(
            store: _store,
            account: widget.account,
            actions: _actions,
            goTo: _goTo,
            gps: widget.gps,
            updater: widget.updater,
            onGuide: _showNews,
            themeMode: _theme,
            onThemeChanged: widget.onThemeChanged,
            onLogout: widget.onLogout,
            onFresh: widget.onFresh,
            scroll: _scrolls[4]),
      };

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final titles = [
      l.tabHome,
      l.tabTrips,
      'Transactions',
      l.tabReports,
      l.tabProfile
    ];
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: ShellActions(
        askSufi: _askSufi,
        person: _PersonButton(
            account: widget.account,
            updater: widget.updater,
            onTap: () {
              HapticFeedback.selectionClick();
              _goTo(_person);
            }),
        search: (c) => openSearch(c,
            store: _store,
            actions: _actions,
            account: widget.account,
            goTo: _goTo),
        child: Scaffold(
          extendBody: true,
          body: AnimatedBuilder(
              animation: _arrive,
              builder: (_, child) {
                final v = Curves.easeOutCubic.transform(_arrive.value);
                return Opacity(
                    opacity: .3 + .7 * v,
                    child: Transform.translate(
                        offset: Offset(0, 14 * (1 - v)), child: child));
              },
              child: IndexedStack(
                index: _tab,
                children: [
                  for (int i = 0; i < _count; i++)
                    TickerMode(
                      enabled: i == _tab,
                      child: !_built.contains(i)
                          ? const SizedBox.shrink()
                          : Navigator(
                              key: _navKeys[i],
                              observers: [_heroes[i]],
                              onGenerateInitialRoutes: (_, __) => [
                                CupertinoPageRoute(
                                    title: titles[i], builder: (_) => _root(i)),
                              ],
                            ),
                    ),
                ],
              )),
          bottomNavigationBar: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListenableBuilder(
                listenable: RidingView.clear,
                // A trip has the screen; its line, pulled up, brings the tabs.
                builder: (_, __) => _tab == 0 && RidingView.clear.value
                    ? const SizedBox(width: double.infinity)
                    : _TabBar(
                        index: _tab,
                        labels: titles.sublist(0, _person),
                        onTap: _select,
                        onAdd: _add,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The person's photo at the end of every heading. A dot says that an update
/// waits on their page.
class _PersonButton extends StatelessWidget {
  final Account account;
  final UpdaterService updater;
  final VoidCallback onTap;
  const _PersonButton(
      {required this.account, required this.updater, required this.onTap});

  @override
  Widget build(BuildContext context) => GuideTarget(
        id: 'tab_profile',
        child: Pressable(
          key: const ValueKey('person'),
          label: 'Profile',
          onTap: onTap,
          child: ListenableBuilder(
            listenable: Listenable.merge([account, updater]),
            builder: (_, __) => Badge(
              isLabelVisible: updater.availableUpdate != null,
              smallSize: 11,
              backgroundColor: BikeColors.primary,
              child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: HeadCircle.edge(context.palette)),
                  child: Avatar(account: account, size: 44)),
            ),
          ),
        ),
      );
}

/// Floating capsule of tabs with a separate button for adding things.
class _TabBar extends StatelessWidget {
  static const _icons = [
    CupertinoIcons.house_fill,
    CupertinoIcons.map_fill,
    CupertinoIcons.arrow_right_arrow_left,
    CupertinoIcons.chart_bar_fill,
  ];

  /// Past the last label when the person's page is open.
  final int index;
  final List<String> labels;
  final ValueChanged<int> onTap;
  final VoidCallback onAdd;
  const _TabBar(
      {required this.index,
      required this.labels,
      required this.onTap,
      required this.onAdd});

  @override
  Widget build(BuildContext context) {
    final bg = context.palette.bg;
    return DecoratedBox(
      // Content fades out behind the bar instead of being cut by it.
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [bg.withValues(alpha: 0), bg.withValues(alpha: 0.94), bg],
          stops: const [0, 0.45, 1],
        ),
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 10),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
          child: Centred(
              most: 480,
              child: Row(
                children: [
                  Expanded(child: _capsule(context.palette)),
                  const SizedBox(width: 10),
                  Pressable(
                    label: 'Add',
                    onTap: () {
                      HapticFeedback.lightImpact();
                      onAdd();
                    },
                    child: Container(
                        width: Touch.bar,
                        height: Touch.bar,
                        decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: const LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Color(0xFFFF7440),
                                  BikeColors.primary
                                ]),
                            boxShadow: context.palette.isDark
                                ? null
                                : const [
                                    BoxShadow(
                                        color: Color(0x40FF5A1F),
                                        blurRadius: 16,
                                        offset: Offset(0, 6))
                                  ]),
                        child: const Icon(CupertinoIcons.add,
                            size: 26, color: Colors.white)),
                  ),
                ],
              )),
        ),
      ),
    );
  }

  static const _labelStyle = TextStyle(
      fontFamily: BikeTheme.fontFamily,
      fontFamilyFallback: BikeTheme.fontFamilyFallback,
      fontSize: Type.tiny,
      letterSpacing: -0.15,
      fontWeight: FontWeight.w600);

  /// A long name, such as "Transactions", gets more room than the others.
  List<double> _shares(double width) {
    final wants = [
      for (final l in labels)
        math.max(
            50.0,
            16 +
                (TextPainter(
                        text: TextSpan(text: tr(l), style: _labelStyle),
                        textDirection: TextDirection.ltr)
                      ..layout())
                    .width)
    ];
    final all = wants.reduce((a, b) => a + b);
    return [for (final w in wants) w / all * width];
  }

  Widget _capsule(BikePalette p) => Container(
        height: Touch.bar,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: p.isDark ? BikeColors.capsule : BikeColors.capsuleLight,
          borderRadius: BorderRadius.circular(32),
          border: Border.all(color: p.isDark ? Colors.white12 : p.separator),
          boxShadow: p.isDark
              ? null
              : const [
                  BoxShadow(
                      color: Color(0x1A000000),
                      blurRadius: 18,
                      offset: Offset(0, 6))
                ],
        ),
        child: LayoutBuilder(builder: (context, box) {
          final share = _shares(box.maxWidth);
          final before = share.take(index).fold<double>(0, (a, b) => a + b);
          return Stack(
            children: [
              if (index < labels.length)
                AnimatedPositionedDirectional(
                  duration: const Duration(milliseconds: 320),
                  curve: Curves.easeOutCubic,
                  start: before,
                  top: 0,
                  bottom: 0,
                  width: share[index],
                  child: DecoratedBox(
                      decoration: BoxDecoration(
                          color: p.isDark
                              ? const Color(0x38FF5A1F)
                              : const Color(0xFFFFE9E0),
                          borderRadius: BorderRadius.circular(27))),
                ),
              Row(children: [
                for (int i = 0; i < labels.length; i++)
                  SizedBox(width: share[i], child: _item(i, p)),
              ]),
            ],
          );
        }),
      );

  Widget _item(int i, BikePalette p) {
    final on = i == index;
    final off = p.isDark ? const Color(0xFFB9BCC2) : const Color(0xFF5F636B);
    // Small letters need the deeper orange to be read on the tint.
    final c = on ? (p.isDark ? const Color(0xFFFF8A5C) : p.accent) : off;
    return Semantics(
      selected: on,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onTap(i),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(_icons[i], size: 21, color: on ? BikeColors.primary : off),
            const SizedBox(height: 3),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(labels[i],
                    maxLines: 1,
                    // The bar has a fixed height.
                    textScaler: TextScaler.noScaling,
                    style: _labelStyle.copyWith(color: c)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
