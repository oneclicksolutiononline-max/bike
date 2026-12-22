import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../api_client.dart';
import '../services/notification_service.dart';
import '../services/sync_engine.dart';
import '../utils.dart';

/// Connection state shown on Home. [at] has minute precision.
/// [updating] while saved figures are shown and the server is still asked.
typedef LiveStatus = ({bool online, DateTime? at, bool updating});

/// Groups of server data. Each tab shows one of them.
enum DataSection { home, trips, money, reports, garage }

/// Single source of truth for everything the tabs show.
///
/// The server says when something changed, and only then is it read again.
/// Without that live connection it is asked every [liveInterval].
/// Listeners are only notified when something actually changed.
class BikeStore extends ChangeNotifier {
  static const liveInterval = Duration(seconds: 45);

  /// Saved figures are shown only when the server takes longer than this.
  static const patience = Duration(milliseconds: 1200);

  final BikeApi api;
  final SyncEngine sync;

  /// Called when the server no longer accepts this device's session.
  final VoidCallback? onSessionExpired;

  BikeStore({required this.api, required this.sync, this.onSessionExpired});

  String? bikeId;
  String lastPurpose = 'personal';

  Map<String, dynamic>? dash;
  List history = [];
  List transactions = [];
  Map<String, dynamic> totals = const {};
  List docs = [];
  List services = [];
  List items = [];
  List vendors = [];
  Map<String, dynamic>? report;

  String tripsMonth = Fmt.thisMonth();
  String moneyMonth = Fmt.thisMonth();
  String reportPeriod = 'monthly';
  DateTime reportAnchor = DateTime.now();
  DateTimeRange? reportRange;

  DataSection active = DataSection.home;
  final status =
      ValueNotifier<LiveStatus>((online: true, at: null, updating: false));
  final Set<DataSection> _loaded = {};
  final Set<DataSection> _failed = {};
  final Map<String, String> _seen = {};
  Timer? _timer;
  bool _polling = false;
  bool _pollAgain = false;
  bool _disposed = false;
  final _generation = {for (final s in DataSection.values) s: 0};
  String? _alertSignature;

  bool isLoaded(DataSection s) => _loaded.contains(s);

  /// The last read failed and nothing is cached for this section.
  bool hasFailed(DataSection s) => _failed.contains(s);

  Map<String, dynamic>? get bike =>
      dash?['selected_bike'] as Map<String, dynamic>?;
  List get bikes => (dash?['bikes'] as List?) ?? [];
  num? get latestOdoM => dash?['latest_odo_m'] as num?;

  /// Last meter reading plus the distance tracked since then.
  num? get currentOdoM => (dash?['current_odo_m'] ?? latestOdoM) as num?;
  Map get lifetime => (dash?['lifetime'] as Map?) ?? const {};
  Map<String, dynamic>? get openRide =>
      dash?['open_ride'] as Map<String, dynamic>?;
  List get alerts => (dash?['alerts'] as List?) ?? [];
  List get bikeAlerts => (dash?['bike_alerts'] as List?) ?? [];

  /// Newest first. Empty while another month is open in Trips.
  List<Map<String, dynamic>> get todaysTrips => [
        for (final g in history)
          if ((g as Map)['date'] == Fmt.todayYmd())
            for (final i in (g['items'] as List?) ?? const [])
              if ((i as Map)['kind'] == 'ride' && i['status'] != 'open')
                Map<String, dynamic>.from(i),
      ];

  /// How far the petrol left in the tank should last.
  double? get rangeKm {
    final ml = fuelAnalytics['estimated_fuel_ml'] as num?;
    final kmpl = mileageKmpl;
    return ml == null || kmpl == null ? null : ml / 1000 * kmpl;
  }

  Map<String, dynamic> get fuelAnalytics =>
      (dash?['fuel_analytics'] as Map<String, dynamic>?) ?? {};
  double? get mileageKmpl =>
      (fuelAnalytics['active_mileage_kmpl'] as num?)?.toDouble();
  int? get fuelPricePaise =>
      (fuelAnalytics['active_fuel_price_paise'] as num?)?.toInt();

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    bikeId = prefs.getString('mb_selected_bike');
    lastPurpose = prefs.getString('mb_last_purpose') ?? 'personal';
    await sync.refreshCounts();
    await refresh();
    startLive();
  }

  void startLive() {
    if (_disposed) return;
    _timer?.cancel();
    api.connect(pollNow);
    _timer = Timer.periodic(liveInterval, (_) {
      if (!api.isLive || sync.pendingCount > 0) pollNow();
    });
  }

  void stopLive() {
    api.disconnect();
    _timer?.cancel();
    _timer = null;
  }

  /// One silent refresh of the dashboard and the visible tab.
  Future<void> pollNow() async {
    if (_disposed) return;
    // A change that arrives during a read is read right after it.
    if (_polling) {
      _pollAgain = true;
      return;
    }
    _polling = true;
    try {
      do {
        _pollAgain = false;
        if (sync.pendingCount > 0) await sync.flush();
        await refresh();
      } while (_pollAgain && !_disposed);
    } finally {
      _polling = false;
    }
  }

  /// Re-reads the dashboard and the visible tab.
  Future<void> refresh() async {
    await load(DataSection.home);
    // Home also lists the latest rides.
    await load(active == DataSection.home ? DataSection.trips : active);
  }

  void open(DataSection s) {
    active = s;
    unawaited(load(s));
  }

  /// Documents, services and saved lists, plus the alerts they drive.
  Future<void> refreshGarage() =>
      Future.wait([load(DataSection.garage), load(DataSection.home)]);

  /// Returns false when the other bike's data could not be read.
  Future<bool> selectBike(String? id) async {
    if (id == null || id == bikeId) return true;
    final previous = bikeId;
    bikeId = id;
    for (final s in DataSection.values) {
      _bump(s);
    }
    history = [];
    transactions = [];
    totals = const {};
    docs = [];
    services = [];
    report = null;
    _loaded
      ..clear()
      ..add(DataSection.home);
    _seen.clear();
    _failed.clear();
    _notify();
    await load(DataSection.home);
    final switched = bike?['id']?.toString() == id;
    if (!switched) bikeId = previous;
    await _rememberBike();
    await load(active);
    return switched;
  }

  void _bump(DataSection s) => _generation[s] = _generation[s]! + 1;

  Future<void> _rememberBike() async {
    if (bikeId == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('mb_selected_bike', bikeId!);
  }

  Future<void> rememberPurpose(String purpose) async {
    lastPurpose = purpose;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('mb_last_purpose', purpose);
  }

  void setTripsMonth(String month) {
    tripsMonth = month;
    history = [];
    _reload(DataSection.trips);
  }

  void setMoneyMonth(String month) {
    moneyMonth = month;
    transactions = [];
    totals = const {};
    _reload(DataSection.money);
  }

  void setReport({String? period, DateTime? anchor, DateTimeRange? range}) {
    reportPeriod = period ?? reportPeriod;
    reportAnchor = anchor ?? reportAnchor;
    reportRange = range ?? reportRange;
    report = null;
    _reload(DataSection.reports);
  }

  /// Moves the report one day, week, month or year back or forward.
  void shiftReport(int by) {
    final a = reportAnchor;
    setReport(
      anchor: switch (reportPeriod) {
        'daily' => DateTime(a.year, a.month, a.day + by),
        'weekly' => DateTime(a.year, a.month, a.day + 7 * by),
        'yearly' => DateTime(a.year + by, 1, 1),
        _ => DateTime(a.year, a.month + by, 1),
      },
    );
  }

  void _reload(DataSection s) {
    _bump(s);
    _loaded.remove(s);
    _failed.remove(s);
    _notify();
    unawaited(load(s));
  }

  String get _reportQuery {
    final a = Fmt.ymd(reportAnchor);
    final range = reportRange;
    return switch (reportPeriod) {
      'daily' || 'weekly' => 'period=$reportPeriod&date=$a',
      'yearly' => 'period=yearly&year=${a.substring(0, 4)}',
      'range' when range != null =>
        'period=range&from=${Fmt.ymd(range.start)}&to=${Fmt.ymd(range.end)}',
      _ => 'period=monthly&month=${a.substring(0, 7)}',
    };
  }

  Future<void> load(DataSection section) async {
    // Everything else belongs to a bike, which the dashboard tells us.
    if (section != DataSection.home && bikeId == null) {
      await load(DataSection.home);
    }
    final gen = _generation[section];
    var changed = !_loaded.contains(section);
    var failed = false;

    // Applies a response unless the bike or period changed while it was on
    // its way.
    Future<void> fetch(String path, String cacheKey,
        void Function(Map<String, dynamic>) apply) async {
      final late = _loaded.contains(section)
          ? null
          : Timer(patience, () async {
              final old = await api.kept(cacheKey);
              if (old == null ||
                  _disposed ||
                  _loaded.contains(section) ||
                  gen != _generation[section]) {
                return;
              }
              apply(old.data);
              final st = status.value;
              status.value = (online: st.online, at: st.at, updating: true);
              _notify();
            });
      final ApiResult r;
      try {
        r = await api.get(path, cacheKey: cacheKey);
      } finally {
        late?.cancel();
      }
      if (_disposed || gen != _generation[section]) return;
      if (r.needsAuth) {
        onSessionExpired?.call();
        return;
      }
      _setStatus(
          fresh: r.ok && !r.fromCache, online: !r.isOffline && !r.fromCache);
      if (!r.ok) {
        failed = true;
        return;
      }
      final sig = jsonEncode(r.data);
      if (_seen[cacheKey] == sig && !changed) return;
      _seen[cacheKey] = sig;
      apply(r.data);
      changed = true;
    }

    final id = bikeId;
    if (section == DataSection.home) {
      final q = id != null ? '?bike_id=${Uri.encodeComponent(id)}' : '';
      await fetch('/api/dashboard$q', 'dashboard_${id ?? 'default'}', (d) {
        dash = d;
      });
      await _afterDashboard();
    } else if (id != null) {
      final q = '?bike_id=${Uri.encodeComponent(id)}';
      switch (section) {
        case DataSection.home:
          break;
        case DataSection.trips:
          final m = tripsMonth;
          await fetch('/api/history$q&month=$m', 'history_${id}_$m',
              (d) => history = (d['groups'] as List?) ?? []);
        case DataSection.money:
          final m = moneyMonth;
          await fetch('/api/transactions$q&month=$m', 'money_${id}_$m', (d) {
            transactions = (d['entries'] as List?) ?? [];
            totals = Map<String, dynamic>.from((d['totals'] as Map?) ?? {});
          });
        case DataSection.reports:
          final rq = _reportQuery;
          await fetch(
              '/api/reports$q&$rq', 'report_${id}_$rq', (d) => report = d);
        case DataSection.garage:
          await Future.wait([
            fetch('/api/documents$q', 'docs_$id',
                (d) => docs = (d['documents'] as List?) ?? []),
            fetch('/api/services$q', 'svcs_$id',
                (d) => services = (d['services'] as List?) ?? []),
            fetch('/api/items', 'items',
                (d) => items = (d['items'] as List?) ?? []),
            fetch('/api/vendors', 'vendors',
                (d) => vendors = (d['vendors'] as List?) ?? []),
          ]);
      }
    } else if (dash == null) {
      failed = true;
    }
    if (_disposed || gen != _generation[section]) return;
    failed = failed && !_loaded.contains(section);
    if (failed != _failed.contains(section)) {
      failed ? _failed.add(section) : _failed.remove(section);
      changed = true;
    }
    if (!failed) _loaded.add(section);
    if (changed) _notify();
  }

  Future<void> _afterDashboard() async {
    final sel = bike;
    if (sel != null && bikeId != sel['id']?.toString()) {
      bikeId = sel['id']?.toString();
      await _rememberBike();
    }
    // Only touch the system notification when the alerts themselves change.
    final sig = jsonEncode(alerts);
    if (dash != null && sig != _alertSignature) {
      _alertSignature = sig;
      await NotificationService.syncAlertSummary(alerts);
    }
  }

  void _setStatus({required bool fresh, required bool online}) {
    final n = DateTime.now();
    status.value = (
      online: online,
      updating: false,
      at: fresh
          ? DateTime(n.year, n.month, n.day, n.hour, n.minute)
          : status.value.at,
    );
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    api.disconnect();
    _timer?.cancel();
    status.dispose();
    super.dispose();
  }
}
