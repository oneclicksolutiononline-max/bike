import 'dart:async';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';
import '../l10n/strings.dart';
import '../l10n/tongue.dart';
import '../layout.dart';
import '../services/consents.dart';
import '../services/gps_tracker.dart';
import '../services/journeys.dart';
import '../state/bike_store.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/ios_ui.dart';
import '../widgets/shell_actions.dart';
import '../widgets/words.dart';
import 'modals.dart';
import 'profile_fields.dart' show PickField;
import 'trip_detail_screen.dart';
import '../widgets/cockpit.dart';

// How one went: asked after a journey, and kept as a history of the day. Only
// what was the own bike becomes a trip; an auto or a bus never adds to it.

const journeyModes = {
  'bike': 'My bike',
  'auto': 'Auto',
  'bus': 'Bus',
  'train': 'Train',
  'taxi': 'Taxi',
  'other': 'Other vehicle',
  'walk': 'On foot',
};

IconData journeyIcon(Object? mode) => switch (mode) {
      'bike' => Icons.two_wheeler_rounded,
      'auto' => Icons.electric_rickshaw_rounded,
      'bus' => Icons.directions_bus_rounded,
      'train' => Icons.train_rounded,
      'taxi' => Icons.local_taxi_rounded,
      'walk' => Icons.directions_walk_rounded,
      'ask' => Icons.help_outline_rounded,
      _ => Icons.commute_rounded,
    };

/// Without a fare there is nothing to pay for these.
bool _free(Object? mode) => mode == 'bike' || mode == 'walk' || mode == 'ask';

String _way(Map j) => [j['start_place'], j['end_place']]
    .where((x) => '${x ?? ''}'.isNotEmpty)
    .join(' → ');

String _span(Map j) => [
      '${Fmt.km(j['distance_m'] as num?)} km',
      Fmt.timeSpan(j['start_at'], j['end_at'])
    ].join(', ');

Future<bool> _send(BuildContext context, BikeStore store, String method,
    String key, Map<String, dynamic> body) async {
  final r = await store.sync.submit(
      id: const Uuid().v4(),
      type: 'journey',
      method: method,
      path: '/api/journeys/${Uri.encodeComponent(key)}',
      body: body);
  if (!r.ok && context.mounted) showSnack(context, r.error, error: true);
  return r.ok;
}

/// Says how a journey was made. Everything but the bike and walking is asked
/// what it cost; that can be left empty.
/// True once it is kept, here or on the server.
Future<bool> answerJourney(BuildContext context, BikeStore store,
    Journeys journeys, Map j, String mode,
    {String? purpose,
    String note = '',
    ({num? rs, String note})? paid,
    bool quiet = false}) async {
  final body = <String, dynamic>{
    'mode': mode,
    if (mode == 'bike') 'bike_id': store.bikeId,
    if (purpose != null) 'ride_purpose': purpose,
    if (note.isNotEmpty) 'note': note,
  };
  if (!_free(mode)) {
    paid ??= await _askFare(context, mode, j);
    if (paid == null || !context.mounted) return false;
    body['fare'] = paid.rs;
    if (paid.note.isNotEmpty) body['note'] = paid.note;
  }
  journeys.said(j);
  unawaited(HapticFeedback.selectionClick());
  final ok = await _send(context, store, 'PUT', Journeys.keyOf(j), body);
  if (!ok) {
    journeys.said(j, yes: false);
    return false;
  }
  unawaited(store.refresh());
  if (context.mounted && !quiet) {
    showSnack(
        context,
        mode == 'bike'
            ? 'Saved as a trip of your bike'
            : 'Saved in your travel history');
  }
  return true;
}

Future<({num? rs, String note})?> _askFare(
        BuildContext context, String mode, Map j) =>
    showBikeSheet<({num? rs, String note})>(
        context, 'How much did you pay?', _Fare(mode: mode, journey: j));

/// It was no journey at all.
Future<bool> dropJourney(BuildContext context, BikeStore store,
    Journeys journeys, Map<String, dynamic> j) async {
  journeys.said(j);
  final ok = await _send(context, store, 'DELETE', Journeys.keyOf(j), const {});
  if (!ok) journeys.said(j, yes: false);
  return ok;
}

/// Asks about every journey that nobody has told about yet, one after the
/// other, as soon as My Bike is opened. Gives how many were answered.
Future<int> askJourneys(BuildContext context, BikeStore store) async =>
    await showBikeSheet<int>(
        context, 'How did you go?', _AskAll(store: store)) ??
    0;

class _AskAll extends StatefulWidget {
  final BikeStore store;
  const _AskAll({required this.store});

  @override
  State<_AskAll> createState() => _AskAllState();
}

class _AskAllState extends State<_AskAll> {
  Journeys get journeys => widget.store.journeys;
  int _done = 0;
  bool _busy = false;

  /// The page closes only when what was said is kept.
  Future<void> _run(Future<bool> Function() answer) async {
    if (_busy) return;
    setState(() => _busy = true);
    final ok = await answer();
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (ok) _done++;
    });
    if (ok && journeys.open(widget.store).isEmpty)
      Navigator.pop(context, _done);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: journeys,
      builder: (context, _) {
        final all = journeys.open(widget.store), p = context.palette;
        // What is on its way is shown until it is kept.
        if (_busy || all.isEmpty) {
          return const Padding(
              padding: EdgeInsets.symmetric(vertical: 60),
              child: Column(children: [
                CupertinoActivityIndicator(radius: 13),
                SizedBox(height: 12),
                Text('Saving', style: TextStyle(fontSize: Type.body)),
              ]));
        }
        final j = all.first, many = _done + all.length > 1;
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                  'My Bike noticed this trip by itself. Say what it was, and it is saved.',
                  style: TextStyle(
                      fontSize: Type.body, height: 1.4, color: p.muted)),
              const SizedBox(height: 14),
              if (many)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text('Trip ${_done + 1} of ${_done + all.length}',
                      style: TextStyle(
                          fontSize: Type.label,
                          fontWeight: FontWeight.w700,
                          color: p.accent)),
                ),
              Panel(
                margin: EdgeInsets.zero,
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: JourneyQuestion(
                    key: ValueKey(Journeys.keyOf(j)),
                    store: widget.store,
                    journey: j,
                    remark: true,
                    run: _run),
              ),
              const SizedBox(height: 8),
              TextButton(
                  onPressed: () => Navigator.pop(context, _done),
                  child: const Text('Later')),
            ]);
      });
}

class _Fare extends StatefulWidget {
  final String mode;
  final Map journey;
  const _Fare({required this.mode, required this.journey});

  @override
  State<_Fare> createState() => _FareState();
}

class _FareState extends State<_Fare> {
  final _rs = TextEditingController(), _note = TextEditingController();

  @override
  void dispose() {
    _rs.dispose();
    _note.dispose();
    super.dispose();
  }

  void _done() {
    final text = _rs.text.trim(), rs = AppStrings.parseNum(text);
    if (text.isNotEmpty && (rs == null || rs < 0)) {
      return showSnack(context, 'Enter the amount.', error: true);
    }
    Navigator.pop(context, (rs: rs, note: _note.text.trim()));
  }

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(journeyIcon(widget.mode),
              size: 24, color: context.palette.accent),
          const SizedBox(width: 10),
          Expanded(
              child: Text(_span(widget.journey),
                  style: const TextStyle(
                      fontSize: Type.body, fontWeight: FontWeight.w600))),
        ]),
        const SizedBox(height: 14),
        TextField(
            key: const ValueKey('fare'),
            controller: _rs,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onSubmitted: (_) => _done(),
            style: const TextStyle(
                fontFamily: BikeTheme.fontFamily,
                fontFamilyFallback: BikeTheme.fontFamilyFallback,
                fontSize: 32,
                letterSpacing: -1,
                fontWeight: FontWeight.w700),
            decoration:
                InputDecoration(labelText: tr('Fare'), prefixText: '₹ ')),
        const SizedBox(height: 10),
        TextField(
            controller: _note,
            maxLength: 200,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
                labelText: tr('Remark (optional)'), counterText: '')),
        const SizedBox(height: 14),
        FilledButton(onPressed: _done, child: const Text('Save')),
      ]);
}

/// On Home after journeys: every one that nobody has told about yet, and what
/// each of them was. One is open at a time; the others stand below it.
class AskCard extends StatefulWidget {
  final BikeStore store;
  final Journeys journeys;
  const AskCard({super.key, required this.store, required this.journeys});

  /// More than these are only counted.
  static const shown = 5;

  @override
  State<AskCard> createState() => _AskCardState();
}

class _AskCardState extends State<AskCard> {
  /// The one that is open; the newest at first.
  String? _open;

  BikeStore get store => widget.store;
  Journeys get journeys => widget.journeys;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: journeys,
      builder: (context, _) {
        final all = journeys.open(store);
        if (all.isEmpty) return const SizedBox.shrink();
        final p = context.palette, many = all.length > 1;
        final open = all.firstWhere((j) => Journeys.keyOf(j) == _open,
            orElse: () => all.first);
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Panel(
            margin: EdgeInsets.zero,
            padding: const EdgeInsets.fromLTRB(16, 15, 16, 8),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    const Expanded(
                      child: Text('How did you go?',
                          style: TextStyle(
                              fontSize: Type.section,
                              letterSpacing: -.5,
                              fontWeight: FontWeight.w700)),
                    ),
                    if (many) Pill('${all.length} trips', large: true),
                  ]),
                  if (many)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text('Say for each one what it was.',
                          style:
                              TextStyle(fontSize: Type.small, color: p.muted)),
                    ),
                  for (final (i, j) in all.take(AskCard.shown).indexed) ...[
                    if (i > 0) const Divider(height: 1),
                    j == open
                        ? Padding(
                            padding: EdgeInsets.only(top: many ? 11 : 3),
                            child: JourneyQuestion(
                                key: ValueKey(Journeys.keyOf(j)),
                                store: store,
                                journey: j,
                                lead: many
                                    ? _number(context, i + 1, true)
                                    : null))
                        : _waiting(context, j, i + 1),
                  ],
                  if (all.length > AskCard.shown)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                          '${all.length - AskCard.shown} more after this',
                          style:
                              TextStyle(fontSize: Type.small, color: p.muted)),
                    ),
                ]),
          ),
        );
      });

  Widget _number(BuildContext context, int n, bool on) {
    final p = context.palette;
    return Container(
      width: 26,
      height: 26,
      alignment: Alignment.center,
      decoration: BoxDecoration(
          color: on
              ? p.tint(BikeColors.primary)
              : p.isDark
                  ? p.fill
                  : const Color(0xFFF0F1F3),
          shape: BoxShape.circle),
      child: Text('$n',
          textScaler: TextScaler.noScaling,
          style: TextStyle(
              fontSize: Type.small,
              fontWeight: FontWeight.w700,
              color: on ? p.accent : p.muted)),
    );
  }

  Widget _waiting(BuildContext context, Map<String, dynamic> j, int n) =>
      Semantics(
        button: true,
        child: InkWell(
          onTap: () => setState(() => _open = Journeys.keyOf(j)),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 11),
            child: Row(children: [
              _number(context, n, false),
              const SizedBox(width: 11),
              Expanded(child: _About(j)),
              Icon(CupertinoIcons.chevron_down,
                  size: 15, color: context.palette.muted),
            ]),
          ),
        ),
      );
}

/// When, how far and from where to where.
class _About extends StatelessWidget {
  final Map j;
  const _About(this.j);

  @override
  Widget build(BuildContext context) {
    final p = context.palette, way = _way(j);
    final at = DateTime.tryParse('${j['start_at']}')?.toLocal();
    final day = at == null ? null : Fmt.ymd(at);
    return Text(
        own([
          tr(_span(j)),
          if (way.isNotEmpty) way,
          if (day != null && day != Fmt.todayYmd()) tr(Fmt.dayTitle(day)),
        ].join('\n')),
        style: TextStyle(fontSize: Type.small, height: 1.4, color: p.muted));
  }
}

/// What one journey was: the vehicle, and for the bike what for.
class JourneyQuestion extends StatefulWidget {
  final BikeStore store;
  final Map<String, dynamic> journey;
  final Widget? lead;

  /// Offers a line for own words beside the purpose.
  final bool remark;

  /// Has each answer brought about; without it, it says itself what was saved.
  final Future<void> Function(Future<bool> Function() answer)? run;
  const JourneyQuestion(
      {super.key,
      required this.store,
      required this.journey,
      this.lead,
      this.remark = false,
      this.run});

  @override
  State<JourneyQuestion> createState() => _JourneyQuestionState();
}

class _JourneyQuestionState extends State<JourneyQuestion> {
  /// It was the bike, and what for is still asked.
  bool _bike = false;
  final _note = TextEditingController();

  BikeStore get store => widget.store;
  Map<String, dynamic> get j => widget.journey;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _say(String mode, {String? purpose}) {
    final note = _note.text.trim(), run = widget.run;
    Future<bool> answer() =>
        answerJourney(context, store, store.journeys, j, mode,
            purpose: purpose, note: note, quiet: run != null);
    if (run == null) {
      unawaited(answer());
    } else if (_free(mode)) {
      unawaited(run(answer));
    } else {
      // The fare is asked first, and this question stays behind it.
      unawaited(_paid(mode, run));
    }
  }

  Future<void> _paid(String mode,
      Future<void> Function(Future<bool> Function() answer) run) async {
    final paid = await _askFare(context, mode, j);
    if (paid == null || !mounted) return;
    await run(() => answerJourney(context, store, store.journeys, j, mode,
        paid: paid, quiet: true));
  }

  void _none() {
    Future<bool> answer() => dropJourney(context, store, store.journeys, j);
    final run = widget.run;
    unawaited(run == null ? answer() : run(answer));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final began = j['start_lat'] is num && j['start_lng'] is num
        ? (
            lat: (j['start_lat'] as num).toDouble(),
            lng: (j['start_lng'] as num).toDouble()
          )
        : null;
    final near = ownBike(began, store.parked);
    final modes = [
      if (near != OwnBike.no) 'bike',
      'auto',
      'bus',
      'train',
      'taxi',
      'other',
      if (near == OwnBike.no) 'bike',
    ];
    Widget chip(IconData? icon, String label, bool likely, VoidCallback go) =>
        ActionChip(
            avatar: icon == null
                ? null
                : Icon(icon, size: 18, color: likely ? Colors.black : p.text),
            backgroundColor: likely ? BikeColors.primary : null,
            side: likely ? BorderSide.none : null,
            labelStyle: likely
                ? const TextStyle(
                    color: Colors.black, fontWeight: FontWeight.w700)
                : null,
            label: Text(label),
            onPressed: go);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        if (widget.lead != null) ...[
          widget.lead!,
          const SizedBox(width: 11),
        ],
        Expanded(child: _About(j)),
      ]),
      const SizedBox(height: 12),
      if (_bike) ...[
        const Text('What was it for?',
            style: TextStyle(fontSize: Type.body, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        if (widget.remark) ...[
          TextField(
              controller: _note,
              maxLength: 200,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                  labelText: tr('Remark (optional)'), counterText: '')),
          const SizedBox(height: 10),
        ],
        Wrap(spacing: 8, children: [
          for (final x in const ['personal', 'rapido', 'other_work'])
            chip(null, Fmt.purpose(x), x == store.lastPurpose, () {
              setState(() => _bike = false);
              _say('bike', purpose: x);
            }),
        ]),
      ] else
        Wrap(spacing: 8, children: [
          for (final m in modes)
            chip(
                journeyIcon(m),
                journeyModes[m]!,
                m == 'bike' && near == OwnBike.likely,
                () => m == 'bike' ? setState(() => _bike = true) : _say(m)),
        ]),
      Align(
        alignment: AlignmentDirectional.centerEnd,
        child: _bike
            ? TextButton(
                onPressed: () => setState(() => _bike = false),
                child: const Text('Back'))
            : TextButton(onPressed: _none, child: const Text('Not a journey')),
      ),
    ]);
  }
}

/// The travel history of a month, its switch, and what it all cost.
class JourneysScreen extends StatefulWidget {
  final BikeStore store;
  final Journeys journeys;
  const JourneysScreen(
      {super.key, required this.store, required this.journeys});

  @override
  State<JourneysScreen> createState() => _JourneysScreenState();
}

class _JourneysScreenState extends State<JourneysScreen> {
  String _month = Fmt.thisMonth();
  Map<String, dynamic>? _data;
  String? _error;
  bool _switching = false;
  BikeStore get store => widget.store;
  Journeys get journeys => widget.journeys;

  @override
  void initState() {
    super.initState();
    unawaited(journeys.load());
    unawaited(_load());
    store.addListener(_load);
  }

  @override
  void dispose() {
    store.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final m = _month;
    final r =
        await store.api.get('/api/journeys?month=$m', cacheKey: 'journeys_$m');
    if (!mounted || m != _month) return;
    setState(() {
      _error = r.ok ? null : r.error;
      if (r.ok) _data = r.data;
    });
  }

  void _shift(int by) {
    setState(() {
      _month = Fmt.shiftMonth(_month, by);
      _data = null;
    });
    unawaited(_load());
  }

  Future<void> _switch(bool on) async {
    if (_switching) return;
    if (!on) return journeys.turnOff();
    final go = await Consents.need('journeys',
        hint:
            'Android then asks for location "all the time" and for physical activity. GPS runs only while you are on the way, and a notification always shows it.');
    if (!go || !mounted) return;
    setState(() => _switching = true);
    final wrong = await journeys.turnOn();
    if (!mounted) return;
    setState(() => _switching = false);
    if (wrong.isNotEmpty) return showSnack(context, wrong, error: true);
    showSnack(context, 'My Bike follows your journeys now');
    await GpsTracker.askBatteryUnrestricted();
  }

  Future<void> _edit([Map<String, dynamic>? j]) async {
    if (j != null && j['kind'] == 'ride') {
      if (j['bike_id'] != store.bikeId) {
        return showSnack(context,
            'This trip belongs to another vehicle. Switch to it to open the trip.');
      }
      return pushPage(
          context, Fmt.trip(j), TripDetailScreen(store: store, ride: j));
    }
    final changed = await showBikeSheet<bool>(
        context,
        j == null ? 'Add a journey' : 'Edit the journey',
        _Edit(store: store, journey: j));
    if (changed != true || !mounted) return;
    if (j != null) journeys.said(j);
    await store.refresh();
    await _load();
  }

  Future<void> _wipe() async {
    if (!await confirmDialog(context,
        title: 'Delete the whole history?',
        message:
            'All journeys without your bike are deleted, of every month. Trips of your bike stay. This cannot be undone.',
        action: 'Delete',
        destructive: true)) {
      return;
    }
    final r = await store.api.send('DELETE', '/api/journeys?all=1');
    if (!mounted) return;
    showSnack(context, r.ok ? 'History deleted' : r.error, error: !r.ok);
    await store.refresh();
    await _load();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: Listenable.merge([journeys, store]),
      builder: (context, _) {
        final p = context.palette;
        final list = ((_data?['list'] as List?) ?? const [])
            .whereType<Map>()
            .map(Map<String, dynamic>.from)
            .toList();
        final totals = (_data?['totals'] as Map?) ?? const {};
        num paid(bool Function(String) of) =>
            totals.entries.where((e) => of('${e.key}')).fold<num>(
                0, (s, e) => s + ((e.value as Map)['paid_paise'] as num));
        final days = <String, List<Map<String, dynamic>>>{};
        for (final j in list) {
          (days['${j['business_date']}'] ??= []).add(j);
        }
        return AppPage(
          title: 'Travel history',
          onRefresh: _load,
          trailing: HeadButton(
              size: 34,
              icon: CupertinoIcons.add,
              label: 'Add a journey',
              onTap: () => _edit()),
          children: [
            Section(
                footer:
                    'The way is kept for 60 days. After that one line stays for each journey: the day, from, to, how you went and what it cost.',
                children: [
                  RowTile(
                      icon: CupertinoIcons.location_fill,
                      title: 'Follow my journeys',
                      subtitle: journeys.on
                          ? 'Asks you after each one'
                          : 'Off. Nothing is followed.',
                      trailing: _switching
                          ? const CupertinoActivityIndicator()
                          : CupertinoSwitch(
                              value: journeys.on, onChanged: _switch)),
                  if (journeys.on)
                    RowTile(
                        icon: CupertinoIcons.pause_circle,
                        title: 'Not today',
                        subtitle: 'Goes on by itself tomorrow',
                        trailing: CupertinoSwitch(
                            value: journeys.pausedToday,
                            onChanged: journeys.pause)),
                  if (journeys.on && journeys.refused)
                    RowTile(
                        icon: CupertinoIcons.exclamationmark_triangle,
                        color: BikeColors.orange,
                        title: 'This phone stopped My Bike',
                        subtitle:
                            'Allow it to run without battery limits, otherwise journeys are missed.',
                        chevron: true,
                        onTap: GpsTracker.askBatteryUnrestricted),
                ]),
            PeriodStepper(
                label: Fmt.monthTitle(_month),
                onPrevious: () => _shift(-1),
                onNext: _month.compareTo(Fmt.thisMonth()) >= 0
                    ? null
                    : () => _shift(1)),
            const SizedBox(height: 8),
            if (_data == null)
              _error == null ? const LoadingBlock() : const LoadFailed()
            else if (list.isEmpty)
              const EmptyState(
                  icon: Icons.commute_rounded,
                  title: 'No journeys this month',
                  message:
                      'Switch it on above, or add one yourself with the plus.')
            else ...[
              Panel(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                    FigureRow([
                      (
                        value: Fmt.rsWhole(paid((m) => m != 'bike')),
                        label: 'Fares paid',
                        color: null
                      ),
                      (
                        value: Fmt.rsWhole(paid((m) => m == 'bike')),
                        label: 'Petrol of your bike',
                        color: null
                      ),
                    ]),
                    const SizedBox(height: 12),
                    Wrap(spacing: 14, runSpacing: 8, children: [
                      for (final m in [...journeyModes.keys, 'ask'])
                        if (totals[m] case final Map t)
                          Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(journeyIcon(m), size: 17, color: p.muted),
                            const SizedBox(width: 5),
                            Flexible(
                                child: Text(
                                    '${Fmt.km(t['distance_m'] as num?)} km',
                                    style: TextStyle(
                                        fontSize: Type.small, color: p.muted))),
                          ]),
                    ]),
                  ])),
              for (final e in days.entries)
                Section(header: Fmt.dayTitle(e.key), children: [
                  for (final j in e.value) _tile(context, j),
                ]),
            ],
            const SizedBox(height: 4),
            Section(children: [
              RowTile(
                  title: 'Delete the whole history',
                  destructive: true,
                  onTap: _wipe),
            ]),
          ],
        );
      });

  Widget _tile(BuildContext context, Map<String, dynamic> j) {
    final way = _way(j), mode = j['mode'], ride = j['kind'] == 'ride';
    final paid = (ride ? j['est_fuel_cost_paise'] : j['fare_paise']) as num?;
    return RowTile(
      icon: journeyIcon(mode),
      title: way.isEmpty
          ? (mode == 'ask'
              ? 'How did you go?'
              : journeyModes[mode] ?? 'Other vehicle')
          : own(way),
      subtitle: [
        [
          tr(mode == 'ask'
              ? 'How did you go?'
              : ride && j['bike_name'] != null
                  ? '${j['bike_name']}'
                  : journeyModes[mode] ?? 'Other vehicle'),
          _span(j)
        ].join(', '),
        if ('${j['note'] ?? ''}'.isNotEmpty) own('${j['note']}'),
      ].join('\n'),
      value: paid == null ? null : Fmt.rsWhole(paid),
      chevron: true,
      onTap: () => _edit(j),
    );
  }
}

class _Edit extends StatefulWidget {
  final BikeStore store;
  final Map<String, dynamic>? journey;
  const _Edit({required this.store, this.journey});

  @override
  State<_Edit> createState() => _EditState();
}

class _EditState extends State<_Edit> {
  late final Map<String, dynamic>? j = widget.journey;
  late String _mode =
      j == null || j!['mode'] == 'ask' ? 'auto' : '${j!['mode']}';
  late final _rs = TextEditingController(
      text: j?['fare_paise'] == null
          ? ''
          : ((j!['fare_paise'] as num) / 100)
              .toStringAsFixed(2)
              .replaceFirst(RegExp(r'\.?0+$'), ''));
  late final _km = TextEditingController(
      text: j == null
          ? ''
          : ((j!['distance_m'] as num) / 1000).toStringAsFixed(1));
  late final _from = TextEditingController(text: '${j?['start_place'] ?? ''}');
  late final _to = TextEditingController(text: '${j?['end_place'] ?? ''}');
  late final _note = TextEditingController(text: '${j?['note'] ?? ''}');
  DateTime? _day;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_rs, _km, _from, _to, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDay() async {
    final now = DateTime.now();
    final d = await showDatePicker(
        context: context,
        initialDate: _day ?? now,
        firstDate: DateTime(now.year - 2),
        lastDate: now);
    if (d == null || !mounted) return;
    setState(() => _day = Fmt.ymd(d) == Fmt.ymd(now)
        ? null
        : DateTime(d.year, d.month, d.day, 12));
  }

  Future<void> _save() async {
    if (_busy) return;
    final km = AppStrings.parseNum(_km.text);
    if (km == null || km < .05) {
      return showSnack(context, 'Enter how many kilometres it was.',
          error: true);
    }
    final fare = _rs.text.trim(), rs = AppStrings.parseNum(fare);
    if (fare.isNotEmpty && (rs == null || rs < 0)) {
      return showSnack(context, 'Enter the amount.', error: true);
    }
    setState(() => _busy = true);
    final id = const Uuid().v4();
    // Only what was changed: a rounded figure must not replace the exact one.
    final same = j != null &&
        _km.text == ((j!['distance_m'] as num) / 1000).toStringAsFixed(1);
    final at = (_day ?? DateTime.now()).toUtc().toIso8601String();
    final body = <String, dynamic>{
      'mode': _mode,
      if (_mode == 'bike') 'bike_id': widget.store.bikeId,
      'fare': _free(_mode) ? null : rs,
      if (!same) 'distance_km': km,
      'start_place': _from.text.trim(),
      'end_place': _to.text.trim(),
      'note': _note.text.trim(),
      if (j == null) ...{'client_id': id, 'start_at': at, 'end_at': at},
    };
    final bool ok;
    if (j != null) {
      ok = await _send(context, widget.store, 'PUT', Journeys.keyOf(j!), body);
    } else {
      final r = await widget.store.sync
          .submit(id: id, type: 'journey', path: '/api/journeys', body: body);
      ok = r.ok;
      if (!ok && mounted) showSnack(context, r.error, error: true);
    }
    if (!mounted) return;
    ok ? Navigator.pop(context, true) : setState(() => _busy = false);
  }

  Future<void> _delete() async {
    if (_busy ||
        !await confirmDialog(context,
            title: 'Delete this journey?',
            message: 'It is taken out of your history for good.',
            action: 'Delete',
            destructive: true) ||
        !mounted) {
      return;
    }
    setState(() => _busy = true);
    final ok = await _send(
        context, widget.store, 'DELETE', Journeys.keyOf(j!), const {});
    if (!mounted) return;
    ok ? Navigator.pop(context, true) : setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    Widget field(TextEditingController c, String label, {Key? key}) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: TextField(
            key: key,
            controller: c,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(labelText: tr(label))));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 8, runSpacing: 0, children: [
        for (final e in journeyModes.entries)
          ChoiceChip(
              avatar: Icon(journeyIcon(e.key), size: 18),
              showCheckmark: false,
              label: Text(e.value),
              selected: _mode == e.key,
              onSelected: (_) => setState(() => _mode = e.key)),
      ]),
      if (!_free(_mode))
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: TextField(
              key: const ValueKey('fare'),
              controller: _rs,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration:
                  InputDecoration(labelText: tr('Fare'), prefixText: '₹ ')),
        ),
      Padding(
        padding: const EdgeInsets.only(top: 10),
        child: TextField(
            key: const ValueKey('journey_km'),
            controller: _km,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
                labelText: tr('Distance in km'), suffixText: 'km')),
      ),
      field(_from, 'From'),
      field(_to, 'To'),
      field(_note, 'Remark (optional)'),
      if (j == null) ...[
        const SizedBox(height: 10),
        PickField(
            label: 'When',
            value: _day == null
                ? tr('Today, just now')
                : Fmt.dayTitle(Fmt.ymd(_day!)),
            icon: CupertinoIcons.calendar,
            onTap: _pickDay),
      ],
      const SizedBox(height: 16),
      FilledButton(
          onPressed: _busy ? null : _save,
          child: Text(_busy ? 'Saving' : 'Save')),
      if (j != null)
        TextButton(
            onPressed: _busy ? null : _delete,
            style:
                TextButton.styleFrom(foregroundColor: context.palette.danger),
            child: const Text('Delete this journey')),
    ]);
  }
}
