import 'dart:async';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:shared_preferences/shared_preferences.dart';
import '../state/account.dart';
import '../state/bike_store.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/ios_ui.dart';
import 'about_screen.dart';
import 'meter.dart';
import 'journeys.dart';
import 'parked.dart';
import 'signs.dart';
import 'garage_screens.dart';
import 'language_screen.dart';
import 'legal_screen.dart';
import 'report_screen.dart';
import 'profile_screen.dart';
import 'ride_actions.dart';
import 'transaction_screen.dart';
import 'trip_detail_screen.dart';
import '../widgets/words.dart';
import '../l10n/tongue.dart';
import '../layout.dart';
import 'admin/admin_screen.dart';

Future<void> openSearch(BuildContext context,
        {required BikeStore store,
        required RideActions actions,
        required Account account,
        required ValueChanged<int> goTo}) =>
    Navigator.of(context).push(CupertinoPageRoute<void>(
        title: 'Search',
        builder: (_) => SearchScreen(
            store: store, actions: actions, account: account, goTo: goTo)));

/// Something the app can do or show. [words] are other names people use.
typedef _Place = ({
  IconData icon,
  String title,
  String words,
  void Function(BuildContext) open
});

/// Searches every screen and action, and every record, from the first letter.
class SearchScreen extends StatefulWidget {
  final BikeStore store;
  final RideActions actions;
  final Account account;
  final ValueChanged<int> goTo;
  const SearchScreen(
      {super.key,
      required this.store,
      required this.actions,
      required this.account,
      required this.goTo});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  static const _recentKey = 'mb_recent_searches';
  final _text = TextEditingController();
  Timer? _wait;
  int _turn = 0;
  bool _searching = false;
  List<Map> _records = const [];
  List<String> _recent = const [];

  BikeStore get store => widget.store;
  RideActions get actions => widget.actions;

  late final List<_Place> _places = [
    (
      icon: CupertinoIcons.play_circle_fill,
      title: 'Start trip',
      words: 'ride track gps go drive',
      open: actions.startTrip
    ),
    (
      icon: CupertinoIcons.clock_fill,
      title: 'Forgot to start the trip?',
      words: 'add missed manual km visarlo distance petrol trip',
      open: actions.forgotTrip
    ),
    (
      icon: CupertinoIcons.doc_text_viewfinder,
      title: 'Scan any bill',
      words: 'photo camera ocr receipt slip invoice',
      open: actions.scanBill
    ),
    (
      icon: Icons.local_gas_station_rounded,
      title: 'Add petrol',
      words: 'fuel gas litre pump fill',
      open: actions.addFuel
    ),
    (
      icon: CupertinoIcons.wrench_fill,
      title: 'Add maintenance',
      words: 'service repair part oil garage bill item',
      open: actions.addMaintenance
    ),
    (
      icon: CupertinoIcons.arrow_down_left,
      title: 'Add income',
      words: 'earning money rapido received payment',
      open: actions.addIncome
    ),
    (
      icon: CupertinoIcons.doc_text_fill,
      title: 'Add expense',
      words: 'parking toll washing cost spend',
      open: actions.addExpense
    ),
    (
      icon: Icons.currency_rupee_rounded,
      title: 'Petrol budget',
      words: 'limit month spend kharcha',
      open: (c) => openBudget(c, store)
    ),
    (
      icon: CupertinoIcons.gauge,
      title: 'Meter book',
      words: 'odometer meter reading start close daily km',
      open: (c) => pushPage(c, 'Meter book', MeterScreen(store: store))
    ),
    (
      icon: Icons.commute_rounded,
      title: 'Travel history',
      words: 'journey auto bus train taxi fare day pravas',
      open: (c) => pushPage(c, 'Travel history',
          JourneysScreen(store: store, journeys: store.journeys))
    ),
    (
      icon: Icons.local_parking_rounded,
      title: 'Take me to my bike',
      words: 'parked parking where find kuthe',
      open: (c) => pushPage(c, 'Your bike', ParkedScreen(store: store))
    ),
    (
      icon: CupertinoIcons.map_fill,
      title: 'Trips',
      words: 'history route km distance month day',
      open: (_) => widget.goTo(1)
    ),
    (
      icon: CupertinoIcons.arrow_right_arrow_left,
      title: 'Transactions',
      words: 'costs money spent petrol income bills',
      open: (_) => widget.goTo(2)
    ),
    (
      icon: CupertinoIcons.chart_bar_fill,
      title: 'Reports',
      words: 'summary export pdf excel week year balance',
      open: (_) => widget.goTo(3)
    ),
    (
      icon: Icons.two_wheeler_rounded,
      title: 'Vehicles',
      words: 'bike motorcycle add tank mileage',
      open: (c) => pushPage(c, 'Vehicles', VehiclesScreen(store: store))
    ),
    (
      icon: CupertinoIcons.doc_fill,
      title: 'Documents',
      words: 'rc puc insurance licence expiry papers',
      open: (c) => pushPage(c, 'Documents', DocumentsScreen(store: store))
    ),
    (
      icon: CupertinoIcons.wrench_fill,
      title: 'Service schedule',
      words: 'reminder due oil change',
      open: (c) => pushPage(c, 'Service', ServicesScreen(store: store))
    ),
    (
      icon: CupertinoIcons.cube_box_fill,
      title: 'Saved parts and garages',
      words: 'items vendors shops list',
      open: (c) => pushPage(c, 'Saved', SavedListsScreen(store: store))
    ),
    (
      icon: CupertinoIcons.chat_bubble_text_fill,
      title: 'Report a problem',
      words: 'help complaint feedback contact support bug idea wrong',
      open: (c) => pushPage(c, 'Report a problem', ReportScreen(store: store))
    ),
    (
      icon: CupertinoIcons.shield_fill,
      title: 'Privacy and terms',
      words: 'policy law data conditions rules',
      open: (c) => pushPage(c, 'Privacy and terms', const LegalScreen())
    ),
    (
      icon: CupertinoIcons.book_fill,
      title: 'About My Bike',
      words: 'help guide how booklet manual print pdf learn',
      open: (c) => pushPage(c, 'About My Bike', const AboutScreen())
    ),
    (
      icon: CupertinoIcons.bell_fill,
      title: 'Alerts',
      words: 'notifications due warning',
      open: (c) => pushPage(c, 'Alerts', AlertsScreen(store: store))
    ),
    (
      icon: CupertinoIcons.arrow_branch,
      title: 'Where to?',
      words: 'map navigation directions',
      open: actions.whereTo
    ),
    (
      icon: Icons.currency_rupee_rounded,
      title: 'Offer calculator',
      words: 'profit fare worth',
      open: actions.offerCalculator
    ),
    (
      icon: CupertinoIcons.mic_fill,
      title: 'Voice entry',
      words: 'speak talk microphone',
      open: actions.voiceEntry
    ),
    (
      icon: CupertinoIcons.person_crop_circle_fill,
      title: 'My details',
      words: 'profile name photo account email phone sign out logout',
      open: (c) => pushPage(
          c, 'My details', ProfileScreen(account: widget.account, store: store))
    ),
    if (widget.account.isAdmin)
      (
        icon: CupertinoIcons.gauge,
        title: 'Admin',
        words: 'costs money people plans prices api keys claude google storage',
        open: (c) => pushPage(
            c,
            'Admin',
            AdminScreen(
                api: store.api, account: widget.account, bikeId: store.bikeId))
      ),
    (
      icon: CupertinoIcons.globe,
      title: 'Language',
      words: 'marathi hindi english urdu bhasha',
      open: (c) => pushPage(c, 'Language', const LanguageScreen())
    ),
    (
      icon: CupertinoIcons.gear_solid,
      title: 'Settings',
      words: 'more appearance dark light theme lock update version backup sync',
      open: (_) => widget.goTo(4)
    ),
  ];

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) {
        setState(() => _recent = p.getStringList(_recentKey) ?? const []);
      }
    });
  }

  @override
  void dispose() {
    _wait?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _changed(String v) {
    _wait?.cancel();
    final q = v.trim();
    setState(() {
      _searching = q.isNotEmpty;
      _records = q.isEmpty ? const [] : _onPhone(q);
    });
    if (q.isEmpty) return;
    _wait = Timer(const Duration(milliseconds: 220), () => _ask(q));
  }

  Future<void> _ask(String q) async {
    final turn = ++_turn;
    final r = await store.api.get(
        '/api/search?bike_id=${Uri.encodeComponent(store.bikeId ?? '')}&q=${Uri.encodeComponent(q)}');
    if (!mounted || turn != _turn || q != _text.text.trim()) return;
    setState(() {
      _searching = false;
      if (r.ok) {
        _records = ((r.data['results'] as List?) ?? const []).cast<Map>();
      }
    });
  }

  /// Instant matches from what is already loaded; also all there is offline.
  List<Map> _onPhone(String q) {
    final s = q.toLowerCase();
    bool has(List<Object?> v) =>
        v.any((x) => '${x ?? ''}'.toLowerCase().contains(s));
    return [
      for (final g in store.history.cast<Map>())
        for (final r in ((g['items'] as List?) ?? const []).cast<Map>())
          if (r['kind'] == 'ride' &&
              has([r['start_place'], r['end_place'], r['note'], g['date']]))
            {
              ...r,
              'kind': 'ride',
              'date': g['date'],
              'title': Fmt.route(r) ?? 'Trip'
            },
      for (final t in store.transactions.cast<Map>())
        if (has([
          t['title'],
          t['note'],
          t['date'],
          ((t['items'] as List?) ?? const [])
              .map((i) => (i as Map)['name'])
              .join(' ')
        ]))
          t,
    ].take(20).toList();
  }

  /// Titles that start with the text first, then words, then anything inside.
  List<_Place> _matching(String q) {
    final s = q.toLowerCase();
    int rank(_Place p) {
      final t = '${p.title} ${tr(p.title)}'.toLowerCase();
      if (t.startsWith(s) || tr(p.title).startsWith(q)) return 0;
      if (t.split(' ').any((w) => w.startsWith(s))) return 1;
      if (p.words.split(' ').any((w) => w.startsWith(s))) return 2;
      if (t.contains(s) || p.words.contains(s)) return 3;
      return 9;
    }

    final found = [for (final p in _places) (rank(p), p)]
        .where((x) => x.$1 < 9)
        .toList()
      ..sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final x in found) x.$2];
  }

  Future<void> _remember() async {
    final q = _text.text.trim();
    if (q.length < 2) return;
    final list = {q, ..._recent}.take(6).toList();
    setState(() => _recent = list);
    await (await SharedPreferences.getInstance())
        .setStringList(_recentKey, list);
  }

  Future<void> _openRecord(Map r) async {
    unawaited(_remember());
    switch (r['kind']) {
      case 'ride':
        await pushPage(
            context,
            Fmt.trip(r),
            TripDetailScreen(store: store, ride: {
              ...Map<String, dynamic>.from(r),
              'business_date': r['date'],
            }));
      case 'document':
        await pushPage(context, 'Documents', DocumentsScreen(store: store));
      case 'service':
        await pushPage(context, 'Service', ServicesScreen(store: store));
      default:
        // The search result is short; the month's list has the full entry.
        var entry = r;
        if (r['direction'] == null) {
          final m = '${r['date']}'.substring(0, 7);
          final res = await store.api.get(
              '/api/transactions?bike_id=${Uri.encodeComponent(store.bikeId ?? '')}&month=$m');
          entry = ((res.data['entries'] as List?) ?? const [])
                  .cast<Map>()
                  .where((e) => e['id'] == r['id'])
                  .firstOrNull ??
              r;
        }
        if (!mounted) return;
        await pushPage(context, 'Transaction',
            TransactionScreen(store: store, entry: entry));
    }
  }

  Widget _placeTile(_Place p) => RowTile(
      icon: p.icon,
      title: p.title,
      chevron: true,
      onTap: () {
        unawaited(_remember());
        p.open(context);
      });

  Widget _recordTile(Map r) {
    final ride = r['kind'] == 'ride';
    return RowTile(
        icon: ride
            ? Icons.two_wheeler_rounded
            : r['kind'] == 'service'
                ? CupertinoIcons.wrench_fill
                : transactionIcon(r['kind']),
        title: Fmt.capitalize(r['title']),
        subtitle: [
          if (ride) Fmt.trip(r),
          if (r['date'] != null) Fmt.dayTitle('${r['date']}'),
          if ('${r['detail'] ?? ''}'.isNotEmpty) '${r['detail']}',
        ].join(' · '),
        value: ride
            ? (r['distance_m'] == null
                ? null
                : '${Fmt.km(r['distance_m'] as num)} km')
            : r['amount_paise'] == null
                ? null
                : Fmt.rsShort(r['amount_paise'] as num),
        chevron: true,
        onTap: () => _openRecord(r));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final q = _text.text.trim();
    final places = q.isEmpty ? _places.take(6).toList() : _matching(q);
    final nothing =
        q.isNotEmpty && places.isEmpty && _records.isEmpty && !_searching;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 6, 10),
              child: Row(children: [
                Expanded(
                  child: CupertinoSearchTextField(
                    controller: _text,
                    autofocus: true,
                    onChanged: _changed,
                    onSubmitted: (_) => _remember(),
                    placeholder: tr('Trips, bills, places, settings'),
                    style: TextStyle(
                        fontFamily: BikeTheme.fontFamily,
                        fontFamilyFallback: BikeTheme.fontFamilyFallback,
                        fontSize: Type.heading,
                        color: p.text),
                    padding:
                        const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
                  ),
                ),
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel')),
              ]),
            ),
            Expanded(
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.fromLTRB(
                    16, 10, 16, MediaQuery.paddingOf(context).bottom + 24),
                children: [
                  if (q.isEmpty && _recent.isNotEmpty)
                    Section(header: 'Recent', children: [
                      for (final r in _recent)
                        RowTile(
                            icon: CupertinoIcons.clock,
                            title: r,
                            onTap: () {
                              _text.text = r;
                              _changed(r);
                            }),
                    ]),
                  if (nothing)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 26),
                      child: Text(
                          'Nothing is recorded with "$q" yet. You may be looking for one of these.',
                          style: TextStyle(
                              fontSize: Type.body,
                              height: 1.4,
                              color: p.muted)),
                    ),
                  if (_records.isNotEmpty)
                    Section(
                        header: 'Your records',
                        children: [for (final r in _records) _recordTile(r)]),
                  if (places.isNotEmpty || nothing)
                    Section(
                        header:
                            q.isEmpty || nothing ? 'Suggestions' : 'In the app',
                        children: [
                          for (final x in nothing ? _places.take(8) : places)
                            _placeTile(x)
                        ]),
                  if (_searching && _records.isEmpty)
                    const Padding(
                        padding: EdgeInsets.all(16),
                        child: Center(child: CupertinoActivityIndicator())),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
