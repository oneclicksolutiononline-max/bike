import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../api_client.dart';
import '../l10n/app_localizations.dart';
import '../services/gps_tracker.dart';
import '../services/sync_engine.dart';
import '../services/updater_service.dart';
import '../state/bike_store.dart';
import '../theme.dart';
import '../widgets/update_banner.dart';
import 'ride_actions.dart';
import 'tabs/costs_tab.dart';
import 'tabs/home_tab.dart';
import 'tabs/more_tab.dart';
import 'tabs/reports_tab.dart';
import 'tabs/trips_tab.dart';

/// Five tabs, each with its own navigation stack.
///
/// Back always goes one step: first to the previous page in the tab, then to
/// Home, and only from Home out of the app.
class HomeShell extends StatefulWidget {
  final BikeApi api;
  final SyncEngine sync;
  final GpsTracker gps;
  final UpdaterService updater;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeChanged;
  final VoidCallback onLogout;
  final VoidCallback onSessionExpired;

  const HomeShell({
    super.key,
    required this.api,
    required this.sync,
    required this.gps,
    required this.updater,
    required this.themeMode,
    required this.onThemeChanged,
    required this.onLogout,
    required this.onSessionExpired,
  });

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  static const _count = 5;
  static const _updateCheckEvery = Duration(minutes: 30);

  late final BikeStore _store = BikeStore(
    api: widget.api,
    sync: widget.sync,
    onSessionExpired: () {
      // Never interrupt a ride that is being recorded.
      if (!_actions.recordingHere) widget.onSessionExpired();
    },
  );
  late final RideActions _actions = RideActions(_store, widget.gps);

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
    unawaited(_store.init());
    _startUpdateTimer();
  }

  @override
  void didUpdateWidget(HomeShell old) {
    super.didUpdateWidget(old);
    _theme.value = widget.themeMode;
  }

  void _startUpdateTimer() {
    _updateTimer?.cancel();
    _updateTimer = Timer.periodic(
        _updateCheckEvery, (_) => widget.updater.checkForUpdate());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _updateTimer?.cancel();
    _store.dispose();
    _theme.dispose();
    for (final c in _scrolls) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _store.startLive();
      _startUpdateTimer();
      unawaited(widget.sync.flush().then((_) => _store.pollNow()));
      unawaited(widget.updater.checkForUpdate());
    } else if (state == AppLifecycleState.paused) {
      _store.stopLive();
      _updateTimer?.cancel();
    }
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
    setState(() {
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
      _select(0);
    } else {
      await SystemNavigator.pop();
    }
  }

  Widget _root(int i) => switch (i) {
        0 => HomeTab(
            store: _store,
            gps: widget.gps,
            actions: _actions,
            scroll: _scrolls[0]),
        1 => TripsTab(store: _store, scroll: _scrolls[1]),
        2 => CostsTab(store: _store, actions: _actions, scroll: _scrolls[2]),
        3 => ReportsTab(store: _store, scroll: _scrolls[3]),
        _ => MoreTab(
            store: _store,
            actions: _actions,
            gps: widget.gps,
            updater: widget.updater,
            themeMode: _theme,
            onThemeChanged: widget.onThemeChanged,
            onLogout: widget.onLogout,
            scroll: _scrolls[4]),
      };

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final titles = [l.tabHome, l.tabTrips, l.tabCosts, l.tabReports, l.tabMore];
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: Scaffold(
        extendBody: true,
        body: IndexedStack(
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
        ),
        bottomNavigationBar: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListenableBuilder(
              listenable: widget.gps,
              builder: (_, __) => UpdateBanner(
                  updater: widget.updater,
                  isRideActive: _actions.recordingHere),
            ),
            ListenableBuilder(
              listenable: widget.updater,
              builder: (_, __) => _TabBar(
                index: _tab,
                labels: titles,
                badgeOnLast: widget.updater.availableUpdate != null,
                onTap: _select,
                onAdd: _add,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Floating capsule of tabs with a separate button for adding things.
class _TabBar extends StatelessWidget {
  static const _icons = [
    CupertinoIcons.house_fill,
    CupertinoIcons.map_fill,
    CupertinoIcons.creditcard_fill,
    CupertinoIcons.chart_bar_fill,
    CupertinoIcons.ellipsis,
  ];

  final int index;
  final List<String> labels;
  final bool badgeOnLast;
  final ValueChanged<int> onTap;
  final VoidCallback onAdd;
  const _TabBar(
      {required this.index,
      required this.labels,
      required this.badgeOnLast,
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
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
          child: Row(
            children: [
              Expanded(child: _capsule()),
              const SizedBox(width: 10),
              Semantics(
                button: true,
                label: 'Add',
                excludeSemantics: true,
                child: Material(
                  color: BikeColors.primary,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () {
                      HapticFeedback.lightImpact();
                      onAdd();
                    },
                    child: const SizedBox(
                        width: 64,
                        height: 64,
                        child: Icon(CupertinoIcons.add,
                            size: 29, color: Colors.white)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _capsule() => Container(
        height: 64,
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: BikeColors.capsule,
          borderRadius: BorderRadius.circular(32),
          border: Border.all(color: Colors.white12),
        ),
        child: LayoutBuilder(builder: (context, box) {
          final w = box.maxWidth / labels.length;
          return Stack(
            children: [
              AnimatedPositioned(
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeOutCubic,
                left: w * index,
                top: 0,
                bottom: 0,
                width: w,
                child: DecoratedBox(
                    decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(27))),
              ),
              Row(children: [
                for (int i = 0; i < labels.length; i++)
                  Expanded(child: _item(i)),
              ]),
            ],
          );
        }),
      );

  Widget _item(int i) {
    final on = i == index;
    final c = on ? Colors.black : const Color(0xFFB9BCC2);
    return Semantics(
      selected: on,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onTap(i),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Badge(
              isLabelVisible: badgeOnLast && i == labels.length - 1,
              smallSize: 8,
              backgroundColor: BikeColors.primary,
              child: Icon(_icons[i], size: 21, color: c),
            ),
            const SizedBox(height: 3),
            Text(labels[i],
                maxLines: 1,
                // The bar has a fixed height.
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                    fontSize: 10.5,
                    letterSpacing: -0.1,
                    fontWeight: FontWeight.w600,
                    color: c)),
          ],
        ),
      ),
    );
  }
}
