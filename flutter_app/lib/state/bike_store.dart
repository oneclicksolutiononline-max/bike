import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../api_client.dart';
import '../data/answer_cache.dart';
import '../services/journeys.dart';
import '../services/notification_service.dart';
import '../services/meter.dart';
import '../services/reminders.dart';
import '../services/sync_engine.dart';
import '../services/vault.dart';
import '../utils.dart';
import 'plans.dart';

/// How far what a page shows can be trusted.
enum Freshness {
  /// The server has confirmed it.
  live,

  /// A copy on this phone, while the server is asked.
  updating,

  /// A copy on this phone, because the server cannot be reached.
  offline,

  /// The server answered with an error.
  failed,
}

/// [at] is when the server last confirmed the page, to the minute.
typedef LiveStatus = ({Freshness state, DateTime? at});

/// Where the bike was left.
class Parked {
  final double lat, lng;

  /// When, in UTC.
  final String at;
  final String? place, note;
  const Parked(
      {required this.lat,
      required this.lng,
      required this.at,
      this.place,
      this.note});

  static Parked? of(Object? j) {
    if (j is! Map || j['lat'] is! num || j['lng'] is! num) return null;
    String? word(Object? v) => '${v ?? ''}'.trim().isEmpty ? null : '$v'.trim();
    return Parked(
        lat: (j['lat'] as num).toDouble(),
        lng: (j['lng'] as num).toDouble(),
        at: '${j['at'] ?? ''}',
        place: word(j['place']),
        note: word(j['note']));
  }

  Map<String, dynamic> toJson() =>
      {'lat': lat, 'lng': lng, 'at': at, 'place': place, 'note': note};
}

/// Groups of server data. Each tab shows one of them.
enum DataSection { home, trips, money, reports, garage }

/// Single source of truth for everything the tabs show.
///
/// The server says which records changed, and only what was made from them is
/// read again (see `BikeApi.get`). Without that live connection it is asked
/// for changes, first after [liveInterval] and then less and less often.
/// Listeners are only notified when something actually changed.
class BikeStore extends ChangeNotifier {
  static const liveInterval = Duration(seconds: 15);
  static const slowestInterval = Duration(minutes: 5);

  /// Saved figures are shown only when the server takes longer than this.
  static const patience = Duration(milliseconds: 1200);

  final BikeApi api;
  final SyncEngine sync;

  /// Called when the server no longer accepts this device's session.
  final VoidCallback? onSessionExpired;

  BikeStore({required this.api, required this.sync, this.onSessionExpired});

  /// What this person's plan opens.
  late final plans = Plans(api);

  String? bikeId;
  String lastPurpose = 'personal';

  Map<String, dynamic>? dash;
  List history = [];

  /// Figures of the whole month, however many of its trips are loaded.
  Map<String, dynamic> tripTotals = const {};
  List tripDays = const [];
  String? _moreTrips;
  bool loadingTrips = false;
  bool get hasMoreTrips => _moreTrips != null;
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

  /// Of every page by itself.
  final status = ValueNotifier<Map<DataSection, LiveStatus>>(const {});
  LiveStatus statusOf(DataSection s) =>
      status.value[s] ?? (state: Freshness.updating, at: null);
  bool get online => statusOf(active).state != Freshness.offline;

  final Set<DataSection> _loaded = {};
  final Set<DataSection> _failed = {};

  /// What each part of a page was last made from. A part has one place here,
  /// whatever bike or month it shows, so this cannot grow.
  final Map<String, (String, Map<String, dynamic>)> _seen = {};
  Timer? _timer;
  Timer? _midnight;
  Duration _wait = liveInterval;

  /// The day the shown months were chosen on.
  @visibleForTesting
  String day = Fmt.todayYmd();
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
  List get alerts => [
        if (dash?['answers'] case {'id': final id, 'n': final n})
          {
            'id': id,
            'kind': 'answer',
            'severity': 'info',
            'title': 'My Bike has answered you',
            'subtitle': n == 1 ? '1 answer' : '$n answers',
          },
        ...?dash?['alerts'] as List?,
        ...signs
      ];
  List get bikeAlerts => [...?dash?['bike_alerts'] as List?, ...signs];

  /// The petrol budget and the mileage of this bike, when they say something.
  List<Map<String, dynamic>> get signs => [
        for (final j in (dash?['signs'] as List?) ?? const [])
          if (j is Map)
            if (_signText(j) case (final title, final text)?)
              {...j, 'title': title, 'subtitle': text}
      ];

  /// Null for a kind this version does not know.
  static (String, String)? _signText(Map j) {
    num n(String k) => (j[k] as num?) ?? 0;
    final used = n('used_paise'), budget = n('budget_paise');
    return switch (j['kind']) {
      'budget' => (
          'Petrol budget',
          used > budget
              ? '${Fmt.rsWhole(used - budget)} over ${Fmt.rsWhole(budget)}'
              : '${Fmt.rsWhole(used)} of ${Fmt.rsWhole(budget)} used'
        ),
      'mileage' => (
          'Mileage is down',
          '${n('now_kmpl')} km/L instead of ${n('usual_kmpl')}'
        ),
      _ => null
    };
  }

  int? get fuelBudgetPaise => (bike?['fuel_budget_paise'] as num?)?.toInt();
  num get monthFuelPaise =>
      ((dash?['month_summary'] as Map?)?['fuel_paise'] as num?) ?? 0;

  // ---------- Which alerts were read ----------
  /// The same alert counts as new again only when it gets more serious.
  static String _alertKey(Map a) => '${a['id']}:${a['severity']}';
  static const _kRead = 'mb_alerts_read', _kTold = 'mb_alerts_told';
  Set<String> _read = {}, _told = {};
  bool _readKnown = false;

  Future<void> _loadRead() async {
    if (_readKnown) return;
    final prefs = await SharedPreferences.getInstance();
    _read = {...?prefs.getStringList(_kRead)};
    _told = {...?prefs.getStringList(_kTold)};
    _readKnown = true;
  }

  List<Map> get unreadAlerts => !_readKnown
      ? const []
      : [
          for (final a in alerts.cast<Map>())
            if (!_read.contains(_alertKey(a))) a
        ];

  /// The person has seen the list: the number, the notification and the dot
  /// on the app's icon go away.
  Future<void> readAlerts() async {
    await _loadRead();
    final now = {for (final a in alerts.cast<Map>()) _alertKey(a)};
    await NotificationService.clearAlerts();
    if (_read.containsAll(now)) return;
    // Those that are over are forgotten, so the list stays short.
    _read = now;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kRead, _read.toList());
    _notify();
  }

  /// Tells about each alert once, not every time My Bike is opened.
  Future<void> _tellAlerts() async {
    if (dash == null) return;
    await _loadRead();
    final unread = unreadAlerts, keys = {for (final a in unread) _alertKey(a)};
    if (keys.isEmpty) {
      await NotificationService.clearAlerts();
    } else if (!_told.containsAll(keys)) {
      await NotificationService.syncAlertSummary(unread);
    }
    if (!setEquals(_told, keys)) {
      _told = keys;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_kTold, keys.toList());
    }
    _notify();
  }

  /// Newest first, whatever month is open in Trips.
  List<Map<String, dynamic>> get todaysTrips => [
        if (dash?['today'] == indiaToday())
          for (final t in (dash?['today_trips'] as List?) ?? const [])
            if ((t as Map)['status'] != 'open') Map<String, dynamic>.from(t),
      ];

  Map<String, dynamic>? get lastTrip =>
      todaysTrips.firstOrNull ?? dash?['last_trip'] as Map<String, dynamic>?;

  /// What the phone followed by itself.
  final journeys = Journeys();

  // ---------- Where the bike stands ----------
  static const _kParked = 'mb_parked';

  /// What this phone knows itself, which also works without internet.
  Map<String, Parked> _parkedHere = {};

  Future<void> _loadParked() async {
    try {
      final kept = (await SharedPreferences.getInstance()).getString(_kParked);
      final text = kept == null ? null : await Vault.open(kept);
      if (text == null) return;
      _parkedHere = {
        for (final e in (jsonDecode(text) as Map).entries)
          if (Parked.of(e.value) case final spot?) '${e.key}': spot
      };
      _notify();
    } catch (_) {}
  }

  Future<void> keepParked(Parked spot, {String? of}) async {
    final id = of ?? bikeId;
    if (id == null) return;
    _parkedHere = {..._parkedHere, id: spot};
    _notify();
    await (await SharedPreferences.getInstance()).setString(
        _kParked,
        await Vault.seal(jsonEncode(
            {for (final e in _parkedHere.entries) e.key: e.value.toJson()})));
  }

  /// Null during a trip, and when it has moved without anyone saying where to.
  Parked? get parked {
    if (openRide != null) return null;
    final sent = Parked.of(dash?['parked']), mine = _parkedHere[bikeId];
    if (mine == null) return sent;
    if (sent != null) return sent.at.compareTo(mine.at) >= 0 ? sent : mine;
    final last = lastTrip;
    final moved = '${last?['end_at'] ?? last?['start_at'] ?? ''}';
    return mine.at.compareTo(moved) >= 0 ? mine : null;
  }

  /// How far the petrol left in the tank should last.
  double? get rangeKm {
    final ml = fuelAnalytics['estimated_fuel_ml'] as num?;
    final kmpl = mileageKmpl;
    return ml == null || kmpl == null ? null : ml / 1000 * kmpl;
  }

  /// The same after [metres] more.
  double? rangeAfter(num metres) {
    final now = rangeKm;
    return now == null ? null : (now - metres / 1000).clamp(0, now).toDouble();
  }

  /// A link to the vehicle that is out, or null.
  Map<String, dynamic>? get share {
    final s = dash?['share'] as Map<String, dynamic>?;
    final until = DateTime.tryParse('${s?['expires_at']}');
    return s?['status'] == 'waiting' &&
            until != null &&
            until.isBefore(DateTime.now())
        ? null
        : s;
  }

  /// Someone else has the vehicle now.
  bool get lent => openRide?['rider_name'] != null;

  /// What the server knows, with the petrol that is still on its way there.
  Map<String, dynamic> get fuelAnalytics {
    final f = (dash?['fuel_analytics'] as Map<String, dynamic>?) ?? {};
    final cap = f['tank_capacity_ml'] as num?;
    var ml = f['estimated_fuel_ml'] as num?;
    final before = ml, now = DateTime.now();
    for (final b in _fuelWaits) {
      final at = DateTime.tryParse('${b['filled_at']}');
      // A slip of long ago says nothing about the tank of today.
      if ('${b['bike_id']}' != bikeId ||
          at == null ||
          now.difference(at).inHours >= 24) {
        continue;
      }
      if (b['is_full_tank'] == true && cap != null) {
        ml = cap;
      } else if (ml != null) {
        final rate = b['rate'] as num?, amount = b['amount'] as num?;
        final l = b['qty_l'] as num? ??
            (rate == null || amount == null || rate <= 0 ? 0 : amount / rate);
        ml = ml + l * 1000;
        if (cap != null && ml > cap) ml = cap;
      }
    }
    if (ml == before) return f;
    return {
      ...f,
      'estimated_fuel_ml': ml,
      if (cap != null && cap > 0)
        'estimated_fuel_percent': (ml! / cap * 100).round().clamp(0, 100),
    };
  }

  /// Counted until the server's own figures have it in them.
  List<Map<String, dynamic>> _fuelWaits = const [];
  int _waiting = 0;
  void _heardQueue() {
    if (_disposed) return;
    if (sync.waitingFuel.length > _fuelWaits.length) {
      _fuelWaits = sync.waitingFuel;
      _notify();
    }
    final sent = sync.pendingCount < _waiting;
    _waiting = sync.pendingCount;
    // What went up by itself is shown at once.
    if (sent && !_polling) unawaited(refresh());
  }

  /// The internet is there again: nothing waits for the next round.
  Future<void> _back() async {
    if (sync.pendingCount > 0) await sync.flush(early: true);
    if (!online) await pollNow();
  }

  double? get mileageKmpl =>
      (fuelAnalytics['active_mileage_kmpl'] as num?)?.toDouble();
  int? get fuelPricePaise =>
      (fuelAnalytics['active_fuel_price_paise'] as num?)?.toInt();

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    bikeId = prefs.getString('mb_selected_bike');
    lastPurpose = prefs.getString('mb_last_purpose') ?? 'personal';
    sync.addListener(_heardQueue);
    await sync.refreshCounts();
    unawaited(_loadParked());
    await refresh();
    startLive();
    unawaited(plans.load());
  }

  void startLive() {
    if (_disposed) return;
    api.onBack = () => unawaited(_back());
    api.connect(() => unawaited(pollNow()));
    _newDay();
    _soon();
  }

  void stopLive() {
    api.disconnect();
    _timer?.cancel();
    _midnight?.cancel();
    _timer = _midnight = null;
  }

  /// Back to asking often: the app was opened or something changed.
  void _soon() {
    _wait = liveInterval;
    _plan();
  }

  void _plan() {
    _timer?.cancel();
    if (_disposed) return;
    _timer = Timer(_wait, () async {
      final timer = _timer;
      final live = api.isLive;
      if (live && sync.pendingCount > 0) await sync.flush();
      final changed = !live && await _catchUp();
      // Stopped or started again meanwhile.
      if (timer != _timer) return;
      _wait = live || changed ? liveInterval : _wait * 2;
      if (_wait > slowestInterval) _wait = slowestInterval;
      _plan();
    });
  }

  /// At midnight "today", "this month" and days left change by themselves.
  void _newDay() {
    final before = day;
    day = Fmt.todayYmd();
    if (before != day) {
      final (was, now) = (before.substring(0, 7), day.substring(0, 7));
      if (tripsMonth == was && was != now) setTripsMonth(now);
      if (moneyMonth == was && was != now) setMoneyMonth(now);
      if (Fmt.ymd(reportAnchor) == before) setReport(anchor: DateTime.now());
      _notify();
    }
    _midnight?.cancel();
    final n = DateTime.now();
    _midnight =
        Timer(DateTime(n.year, n.month, n.day + 1, 0, 0, 2).difference(n), () {
      _newDay();
      unawaited(pollNow());
    });
  }

  /// Sends what waits on the phone, then shows what changed.
  Future<void> pollNow() => _catchUp();

  /// Returns whether anything had changed.
  Future<bool> _catchUp() async {
    if (_disposed) return false;
    // A change that arrives during a read is read right after it.
    if (_polling) {
      _pollAgain = true;
      return false;
    }
    _polling = true;
    var changed = false;
    try {
      do {
        _pollAgain = false;
        if (sync.pendingCount > 0) await sync.flush();
        if (!api.isLive && await api.check() == true) changed = true;
        await refresh();
      } while (_pollAgain && !_disposed);
    } finally {
      _polling = false;
    }
    return changed;
  }

  /// Shows the dashboard and the visible tab as they are now. Only what
  /// changed is read from the server.
  Future<void> refresh() => Future.wait([
        load(DataSection.home),
        // On Home the trips are read once, so Trips opens at once and search
        // finds them without the internet.
        if (active != DataSection.home)
          load(active)
        else if (!_loaded.contains(DataSection.trips))
          load(DataSection.trips),
      ]);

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
    _noTrips();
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
    _noTrips();
    _reload(DataSection.trips);
  }

  static const tripsPage = 100;

  void _showTrips(Map<String, dynamic> d) {
    history = (d['groups'] as List?) ?? [];
    tripTotals = Map<String, dynamic>.from((d['totals'] as Map?) ?? {});
    tripDays = (d['days'] as List?) ?? const [];
    _moreTrips = d['next']?.toString();
  }

  /// The next trips of the month, when the list has been scrolled near its end.
  Future<void> loadMoreTrips() async {
    final after = _moreTrips, id = bikeId, gen = _generation[DataSection.trips];
    if (after == null || loadingTrips || id == null) return;
    loadingTrips = true;
    _notify();
    final shown = history;
    final r = await api.get('/api/history?bike_id=${Uri.encodeComponent(id)}'
        '&month=$tripsMonth&page=$tripsPage&after=${Uri.encodeComponent(after)}');
    loadingTrips = false;
    if (_disposed || gen != _generation[DataSection.trips]) return;
    // Something changed and the list began anew meanwhile.
    if (r.ok && identical(shown, history)) {
      final next = ((r.data['groups'] as List?) ?? const []).cast<Map>();
      final list = [...history];
      for (final g in next) {
        final last = list.lastOrNull as Map?;
        if (last != null && last['date'] == g['date']) {
          list.last = {
            ...last,
            'items': [...last['items'] as List, ...g['items'] as List]
          };
        } else {
          list.add(g);
        }
      }
      history = list;
      _moreTrips = r.data['next']?.toString();
    }
    _notify();
  }

  void _noTrips() {
    history = [];
    tripTotals = const {};
    tripDays = const [];
    _moreTrips = null;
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
    Freshness? worst;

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
              _setStatus(section, Freshness.updating);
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
      final state = r.isOffline || r.fromCache
          ? Freshness.offline
          : r.ok
              ? Freshness.live
              : Freshness.failed;
      if (worst == null || state.index > worst!.index) worst = state;
      if (!r.ok) {
        failed = true;
        return;
      }
      // An answer that did not change is the same object.
      final part = Uri.parse(path).path;
      final (key, before) = _seen[part] ?? ('', null);
      if (!changed &&
          key == cacheKey &&
          before != null &&
          (identical(before, r.data) ||
              jsonEncode(before) == jsonEncode(r.data))) {
        return;
      }
      _seen[part] = (cacheKey, r.data);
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
          await fetch('/api/history$q&month=$m&page=$tripsPage',
              'history_${id}_$m', _showTrips);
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
    if (worst != null) _setStatus(section, worst!);
    if (section == DataSection.home &&
        worst == Freshness.live &&
        _fuelWaits.length != sync.waitingFuel.length) {
      _fuelWaits = sync.waitingFuel;
      changed = true;
    }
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
    final sig = jsonEncode([
      for (final a in alerts.cast<Map>()) _alertKey(a),
    ]);
    if (dash != null && sig != _alertSignature) {
      _alertSignature = sig;
      await _tellAlerts();
    }
    unawaited(setReminders());
  }

  /// What the phone reminds of by itself: dates that come up, and the meter.
  Future<void> setReminders() async {
    if (dash?['upcoming'] case final List all) {
      final now = DateTime.now();
      await NotificationService.remind(remindersFrom(all, now),
          meter: Meter.reminders(meter, await Meter.remindAt(), now));
    }
  }

  ({String? bike, String kind, String day, int m})? _ownMeter;

  /// Today's reading of the meter, also one that has not been sent yet.
  Map? get meter {
    final m = dash?['meter'] as Map?, o = _ownMeter;
    if (m == null || o == null || o.bike != bikeId || o.day != Fmt.todayYmd()) {
      return m;
    }
    final own = {'kind': o.kind, 'date': o.day, 'odo_m': o.m};
    if (m[o.kind] != null) return m;
    return {...m, 'used': true, o.kind: own, 'last': own};
  }

  void keepMeter(String kind, String day, int m) {
    _ownMeter = (bike: bikeId, kind: kind, day: day, m: m);
    _notify();
  }

  void _setStatus(DataSection s, Freshness state) {
    final n = DateTime.now();
    status.value = {
      ...status.value,
      s: (
        state: state,
        at: state == Freshness.live
            ? DateTime(n.year, n.month, n.day, n.hour, n.minute)
            : statusOf(s).at,
      ),
    };
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    sync.removeListener(_heardQueue);
    plans.dispose();
    stopLive();
    status.dispose();
    super.dispose();
  }
}
