import 'dart:async';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';
import '../l10n/strings.dart';
import '../l10n/tongue.dart';
import '../layout.dart';
import '../services/gps_tracker.dart';
import '../services/journeys.dart';
import '../state/bike_store.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/ios_ui.dart';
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
Future<void> answerJourney(BuildContext context, BikeStore store,
    Journeys journeys, Map j, String mode) async {
  final body = <String, dynamic>{
    'mode': mode,
    if (mode == 'bike') 'bike_id': store.bikeId
  };
  if (!_free(mode)) {
    final paid = await showBikeSheet<({num? rs, String note})>(
        context, 'How much did you pay?', _Fare(mode: mode, journey: j));
    if (paid == null || !context.mounted) return;
    body['fare'] = paid.rs;
    if (paid.note.isNotEmpty) body['note'] = paid.note;
  }
  journeys.said(j);
  unawaited(HapticFeedback.selectionClick());
  final ok = await _send(context, store, 'PUT', Journeys.keyOf(j), body);
  if (!ok) return journeys.said(j, yes: false);
  await store.refresh();
  if (context.mounted) {
    showSnack(
        context,
        mode == 'bike'
            ? 'Saved as a trip of your bike'
            : 'Saved in your travel history');
  }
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

/// On Home after a journey: with one tap it is settled.
class AskCard extends StatelessWidget {
  final BikeStore store;
  final Journeys journeys;
  const AskCard({super.key, required this.store, required this.journeys});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: journeys,
      builder: (context, _) {
        final all = journeys.open(store);
        if (all.isEmpty) return const SizedBox.shrink();
        final p = context.palette, j = all.first, way = _way(j);
        final began = j['start_lat'] is num && j['start_lng'] is num
            ? (
                lat: (j['start_lat'] as num).toDouble(),
                lng: (j['start_lng'] as num).toDouble()
              )
            : null;
        final own = ownBike(began, store.parked);
        final modes = [
          if (own != OwnBike.no) 'bike',
          'auto',
          'bus',
          'train',
          'taxi',
          'other',
          if (own == OwnBike.no) 'bike',
        ];
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Panel(
            margin: EdgeInsets.zero,
            padding: const EdgeInsets.fromLTRB(16, 15, 16, 8),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('How did you go?',
                      style: TextStyle(
                          fontSize: Type.section,
                          letterSpacing: -.5,
                          fontWeight: FontWeight.w700)),
                  const SizedBox(height: 3),
                  Text([_span(j), if (way.isNotEmpty) way].join('\n'),
                      style: TextStyle(
                          fontSize: Type.small, height: 1.4, color: p.muted)),
                  const SizedBox(height: 12),
                  Wrap(spacing: 8, runSpacing: 0, children: [
                    for (final m in modes)
                      ActionChip(
                          avatar: Icon(journeyIcon(m),
                              size: 18,
                              color: m == 'bike' && own == OwnBike.likely
                                  ? Colors.black
                                  : p.text),
                          backgroundColor: m == 'bike' && own == OwnBike.likely
                              ? BikeColors.primary
                              : null,
                          labelStyle: m == 'bike' && own == OwnBike.likely
                              ? const TextStyle(
                                  color: Colors.black,
                                  fontWeight: FontWeight.w700)
                              : null,
                          label: Text(journeyModes[m]!),
                          onPressed: () =>
                              answerJourney(context, store, journeys, j, m)),
                  ]),
                  Row(children: [
                    if (all.length > 1)
                      Expanded(
                          child: Text('${all.length - 1} more after this',
                              style: TextStyle(
                                  fontSize: Type.small, color: p.muted)))
                    else
                      const Spacer(),
                    TextButton(
                        onPressed: () async {
                          journeys.said(j);
                          if (!await _send(context, store, 'DELETE',
                              Journeys.keyOf(j), const {})) {
                            journeys.said(j, yes: false);
                          }
                        },
                        child: const Text('Not a journey')),
                  ]),
                ]),
          ),
        );
      });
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
    final go = await confirmDialog(context,
        title: 'Follow your journeys?',
        message:
            'My Bike notices when you travel, also while it is closed, and asks afterwards how you went. GPS runs only while you are on the way, and a notification always shows it. Only you see your history, and you can delete any of it. Android will ask for location "all the time" and for physical activity.',
        action: 'Switch on');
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
          trailing: IconButton(
              tooltip: tr('Add a journey'),
              onPressed: () => _edit(),
              icon: Icon(CupertinoIcons.add, size: 25, color: p.accent)),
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
