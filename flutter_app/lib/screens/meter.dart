import 'dart:async';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../l10n/strings.dart';
import '../l10n/tongue.dart';
import '../layout.dart';
import '../services/ai_consent.dart';
import '../services/meter.dart';
import '../state/bike_store.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/cockpit.dart';
import '../widgets/ios_ui.dart';
import '../widgets/motion.dart';
import '../widgets/shell_actions.dart';
import '../widgets/words.dart';
import 'camera_screen.dart';
import 'modals.dart';

const _icon = CupertinoIcons.gauge;

/// Reads the meter: at the start or the end of a day, or [reading] again.
Future<void> openMeter(BuildContext context, BikeStore store,
        {String? kind, Map? reading}) =>
    showBikeSheet<void>(context, 'Meter reading',
        _MeterForm(store: store, kind: kind, reading: reading));

class _MeterForm extends StatefulWidget {
  final BikeStore store;
  final String? kind;
  final Map? reading;
  const _MeterForm({required this.store, this.kind, this.reading});

  @override
  State<_MeterForm> createState() => _MeterFormState();
}

class _MeterFormState extends State<_MeterForm> {
  BikeStore get store => widget.store;
  Map? get _old => widget.reading;
  late final Map? _meter = store.meter;
  late String _kind = _old?['kind']?.toString() ??
      widget.kind ??
      Meter.nextOf(_meter, DateTime.now());
  final _km = TextEditingController();
  final _id = const Uuid().v4();
  bool _busy = false, _reading = false;
  String? _message;

  /// What has to be said about the number first: lower, or much.
  String? _ask;

  /// The reading as the server has it, to say what came out of it.
  Map? _saved;

  bool get _used => _meter?['used'] == true;
  num? get _last => (_meter?['last'] as Map?)?['odo_m'] as num?;

  /// Where the meter should stand, by the last reading and the trips since.
  num? get _should => _used ? store.currentOdoM : null;

  @override
  void initState() {
    super.initState();
    _fill();
  }

  /// In the morning it most often stands where the evening left it.
  void _fill() {
    final was =
        _old?['odo_m'] as num? ?? (_meter?[_kind] as Map?)?['odo_m'] as num?;
    if (was != null) {
      _km.text = Meter.text(was);
    } else if (_kind == 'start' && _should != null) {
      final whole = Meter.whole(_should!) * 1000;
      _km.text = Meter.text(_last != null && _last! > whole ? _last! : whole);
    } else {
      _km.text = '';
    }
  }

  @override
  void dispose() {
    _km.dispose();
    super.dispose();
  }

  double? get _value {
    final v = AppStrings.parseNum(_km.text)?.toDouble();
    return v == null || v < 0 || v >= 1e6 ? null : v;
  }

  Future<void> _photo() async {
    await AiConsent.ask(context);
    if (!mounted) return;
    final f = await takePhoto(context, hint: 'Only the meter, close up');
    if (f == null || !mounted) return;
    setState(() {
      _reading = true;
      _message = null;
    });
    final r = await Meter.read(f, store.api, _should);
    if (!mounted) return;
    setState(() {
      _reading = false;
      _message = r.message;
      if (r.km != null) _km.text = Meter.text(r.km! * 1000);
      _ask = null;
    });
  }

  /// The same questions the server has, asked here so that they are answered
  /// without internet too.
  String? _doubt(double km) {
    if (!_used || _old != null) return null;
    final m = km * 1000, last = _last, had = _meter?[_kind] != null;
    if (had) return null;
    if (last != null && m < last) return 'lower';
    return _should != null && m - _should! > Meter.muchM ? 'much' : null;
  }

  Future<void> _save({bool sure = false, bool fromHere = false}) async {
    final km = _value;
    if (_busy || km == null) return;
    if (!sure && !fromHere) {
      if (_doubt(km) case final ask?) return setState(() => _ask = ask);
    }
    setState(() => _busy = true);
    final now = DateTime.now();
    final day = '${_old?['date'] ?? Meter.dayOf(_meter, _kind, now)}';
    final r = await store.sync.submit(
        // Said differently it is another entry.
        id: '$_id$_kind$km$sure$fromHere',
        type: 'meter',
        path: '/api/meter',
        body: {
          'bike_id': store.bikeId,
          'kind': _kind,
          'odo_km': km,
          'date': day,
          'at': now.toUtc().toIso8601String(),
          if (sure) 'sure': true,
          if (fromHere) 'from_here': true,
        });
    if (!mounted) return;
    if (!r.ok) {
      return setState(() {
        _busy = false;
        _ask = r.data['ask']?.toString();
        if (_ask == null) showSnack(context, r.error, error: true);
      });
    }
    unawaited(HapticFeedback.mediumImpact());
    final saved = r.data['reading'] as Map?;
    if (r.kept) store.keepMeter(_kind, day, (km * 1000).round());
    unawaited(store.refresh());
    if (Meter.missing(saved) > 0 || ((saved?['over_m'] as num?) ?? 0) > 0) {
      return setState(() {
        _busy = false;
        _saved = saved;
      });
    }
    final came = saved?['meter_m'] as num?;
    showSnack(
        context,
        r.kept
            ? 'Saved on this phone. It will sync when you are online.'
            : _kind == 'close' && came != null
                ? '${Fmt.km(came)} km, and your trips say the same'
                : 'Meter reading saved');
    Navigator.pop(context);
  }

  Future<void> _delete() async {
    if (!await confirmDialog(context,
            title: 'Delete this reading?',
            message: 'Your trips and entries stay.',
            action: 'Delete',
            destructive: true) ||
        !mounted) {
      return;
    }
    setState(() => _busy = true);
    final r = await store.api.send('DELETE', '/api/meter/${_old!['id']}');
    if (!mounted) return;
    if (!r.ok) {
      setState(() => _busy = false);
      return showSnack(context, r.error, error: true);
    }
    await store.refresh();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette, saved = _saved;
    if (saved != null) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        MeterGap(
            store: store,
            reading: saved,
            onDone: () => Navigator.maybePop(context)),
        const SizedBox(height: 6),
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Later')),
      ]);
    }
    final km = _value, last = _last;
    final gone = km == null || last == null || !_used || _old != null
        ? null
        : km * 1000 - last;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_old == null)
        AppSegmented<String>(
            options: const {'start': 'Start reading', 'close': 'Close reading'},
            value: _kind,
            onChanged: (v) => setState(() {
                  _kind = v;
                  _ask = null;
                  _fill();
                }))
      else
        Text(
            '${Fmt.dayTitle('${_old!['date']}')}, ${tr(_kind == 'start' ? 'Start reading' : 'Close reading')}',
            style: TextStyle(fontSize: Type.body, color: p.muted)),
      const SizedBox(height: 14),
      TextField(
          key: const ValueKey('meter_km'),
          controller: _km,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() => _ask = null),
          textAlign: TextAlign.center,
          style: const TextStyle(
              fontSize: Type.large,
              letterSpacing: 1,
              fontWeight: FontWeight.w700,
              fontFeatures: [FontFeature.tabularFigures()]),
          decoration: InputDecoration(
              labelText: tr('Number on the meter'), suffixText: 'km')),
      const SizedBox(height: 10),
      OutlinedButton.icon(
          onPressed: _reading || _busy ? null : _photo,
          icon: _reading
              ? const CupertinoActivityIndicator()
              : const Icon(CupertinoIcons.camera, size: 19),
          label: Text(_reading ? 'Reading the photo' : 'Read it from a photo')),
      if (_message != null) InfoStrip(_message!),
      if (!_used)
        const InfoStrip(
            'The first time this only says where the meter stands. Your trips, petrol and mileage stay as they are.')
      else if (gone != null && gone >= 0 && _ask == null)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(
              '${Fmt.km(gone)} km since the last reading, ${Meter.text(last!)} km',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: Type.small, color: p.muted)),
        ),
      if (_ask == 'lower' || _ask == 'much') ...[
        InfoStrip(_ask == 'lower'
            ? 'That is less than the last reading. Correct the number, or say that the meter was changed.'
            : 'That is much more than your trips say. Look at the number once more.'),
        if (_ask == 'much') ...[
          OutlinedButton(
              onPressed: _busy ? null : () => _save(sure: true),
              child: const Text('It is right, I rode that far')),
          const SizedBox(height: 8),
        ],
        OutlinedButton(
            onPressed: _busy ? null : () => _save(fromHere: true),
            child: Text(_ask == 'lower'
                ? 'The meter was changed'
                : 'Count from this number')),
      ],
      const SizedBox(height: 14),
      if (_ask == null)
        FilledButton(
            onPressed: _busy || _reading || km == null ? null : _save,
            child: Text(_busy ? 'Saving' : 'Save reading')),
      if (_old != null)
        TextButton(
            onPressed: _busy ? null : _delete,
            style: TextButton.styleFrom(foregroundColor: BikeColors.danger),
            child: const Text('Delete this reading')),
    ]);
  }
}

/// What the meter and the trips say about the same time, and one tap to put
/// it right.
class MeterGap extends StatefulWidget {
  final BikeStore store;
  final Map reading;
  final VoidCallback? onDone;
  const MeterGap(
      {super.key, required this.store, required this.reading, this.onDone});

  @override
  State<MeterGap> createState() => _MeterGapState();
}

class _MeterGapState extends State<MeterGap> {
  bool _busy = false;

  Future<void> _add() async {
    if (_busy) return;
    setState(() => _busy = true);
    final store = widget.store;
    final r = await store.api
        .send('POST', '/api/meter/${widget.reading['id']}/missing', body: {
      'ride_purpose': store.lastPurpose,
      'note': tr('Kilometres from the meter'),
      'client_id': 'meter_${widget.reading['id']}_${widget.reading['odo_m']}',
    });
    if (!mounted) return;
    if (!r.ok) {
      setState(() => _busy = false);
      return showSnack(context, r.error, error: true);
    }
    unawaited(HapticFeedback.mediumImpact());
    showSnack(
        context, '${Fmt.km(r.data['distance_m'] as num?)} km added as a trip');
    widget.onDone?.call();
    await store.refresh();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette, r = widget.reading;
    final miss = Meter.missing(r), over = (r['over_m'] as num?) ?? 0;
    final waits = (r['waiting_m'] as num?) ?? 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FigureRow([
        (
          value: '${Fmt.km(r['meter_m'] as num?)} km',
          label: 'Meter',
          color: null
        ),
        (
          value: '${Fmt.km(r['trips_m'] as num?)} km',
          label: 'Trips',
          color: null
        ),
        (
          value: '${Fmt.km(miss > 0 ? miss : over)} km',
          label: miss > 0 ? 'In no trip' : 'Too much',
          color: BikeColors.orange
        ),
      ]),
      const SizedBox(height: 10),
      if (miss <= 0)
        Text(
            'Your trips have more kilometres than the meter. Look whether one is entered twice.',
            style: TextStyle(fontSize: Type.small, height: 1.4, color: p.muted))
      else if (waits > 0)
        Text(
            'Some trips still wait for your answer on Home. Say first what they were, then see what is left.',
            style: TextStyle(fontSize: Type.small, height: 1.4, color: p.muted))
      else
        FilledButton.tonal(
            onPressed: _busy ? null : _add,
            child: Text(_busy ? 'Saving' : 'Add ${Fmt.km(miss)} km as a trip')),
    ]);
  }
}

/// On Home: what to read next, and what the day came to.
class MeterCard extends StatefulWidget {
  final BikeStore store;
  const MeterCard({super.key, required this.store});

  @override
  State<MeterCard> createState() => _MeterCardState();
}

class _MeterCardState extends State<MeterCard> {
  static const _no = 'mb_meter_no_';
  BikeStore get store => widget.store;

  /// Not known until the phone has said whether it was refused.
  bool _refused = true;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((s) {
      final no = s.getBool('$_no${store.bikeId}') ?? false;
      if (mounted) setState(() => _refused = no);
    });
  }

  Future<void> _never() async {
    setState(() => _refused = true);
    (await SharedPreferences.getInstance())
        .setBool('$_no${store.bikeId}', true);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette, m = store.meter, now = DateTime.now();
    if (m == null || store.openRide != null) return const SizedBox.shrink();
    final used = m['used'] == true;
    if (!used && (m['offer'] != true || _refused))
      return const SizedBox.shrink();
    final start = m['start'] as Map?, close = m['close'] as Map?;
    final gap = m['missing'] as Map?;
    final next = Meter.nextOf(m, now);
    final came = close?['meter_m'] as num?;
    final (title, line) = !used
        ? (
            'Does your meter work?',
            'Read it morning and evening. My Bike finds the kilometres you forgot.'
          )
        : close != null
            ? (
                came == null
                    ? 'Meter read for today'
                    : '${Fmt.km(came)} km today',
                'Meter at ${Meter.text(close['odo_m'] as num)} km'
              )
            : start != null
                ? (
                    'Meter reading',
                    'Started at ${Meter.text(start['odo_m'] as num)} km'
                  )
                : (
                    'Meter reading',
                    switch (m['last']) {
                      {'odo_m': final num o} => 'Last ${Meter.text(o)} km',
                      _ => ''
                    }
                  );
    final button = used && close == null
        ? FilledButton.tonal(
            key: const ValueKey('meter_open'),
            onPressed: () => openMeter(context, store, kind: next),
            child: Text(next == 'start' ? 'Day start' : 'Day end'))
        : null;
    // Beside the words only where both have room.
    final low = MediaQuery.sizeOf(context).width /
            MediaQuery.textScalerOf(context).scale(1) <
        330;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Panel(
        margin: EdgeInsets.zero,
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Pressable(
                key: const ValueKey('meter_book'),
                onTap: used
                    ? () => pushPage(
                        context, 'Meter book', MeterScreen(store: store))
                    : () => openMeter(context, store),
                child: Row(children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                        color: p.fill, borderRadius: BorderRadius.circular(15)),
                    child: Icon(_icon, size: 23, color: p.text),
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title,
                              style: const TextStyle(
                                  fontSize: Type.heading,
                                  letterSpacing: -.4,
                                  fontWeight: FontWeight.w700)),
                          const SizedBox(height: 2),
                          Text(line,
                              style: TextStyle(
                                  fontSize: Type.small,
                                  height: 1.35,
                                  color: p.muted)),
                        ]),
                  ),
                ]),
              ),
            ),
            if (button != null && !low) ...[
              const SizedBox(width: 10),
              button,
            ],
          ]),
          if (button != null && low) ...[
            const SizedBox(height: 12),
            button,
          ],
          if (!used)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(children: [
                Expanded(
                    child: TextButton(
                        onPressed: _never, child: const Text('Not now'))),
                Expanded(
                    child: FilledButton.tonal(
                        onPressed: () => openMeter(context, store),
                        child: const Text('Enter reading'))),
              ]),
            ),
          if (gap != null) ...[
            const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Divider(height: 1)),
            MeterGap(store: store, reading: gap),
          ],
        ]),
      ),
    );
  }
}

/// Every day of a month with its two readings, and the reminder.
class MeterScreen extends StatefulWidget {
  final BikeStore store;
  const MeterScreen({super.key, required this.store});

  @override
  State<MeterScreen> createState() => _MeterScreenState();
}

class _MeterScreenState extends State<MeterScreen> {
  BikeStore get store => widget.store;
  String _month = Fmt.thisMonth();
  Map<String, dynamic>? _data;
  bool _failed = false;
  int? _remind = Meter.nine;

  @override
  void initState() {
    super.initState();
    unawaited(Meter.remindAt().then((m) {
      if (mounted) setState(() => _remind = m);
    }));
    unawaited(_load());
    store.addListener(_load);
  }

  @override
  void dispose() {
    store.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final m = _month, b = store.bikeId;
    final r = await store.api
        .get('/api/meter?bike_id=$b&month=$m', cacheKey: 'meter_${b}_$m');
    if (!mounted || m != _month) return;
    setState(() {
      _failed = !r.ok;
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

  Future<void> _setRemind(int? minutes) async {
    setState(() => _remind = minutes);
    await Meter.setRemindAt(minutes);
    await store.setReminders();
  }

  Future<void> _time() async {
    final m = _remind ?? Meter.nine;
    final t = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60));
    if (t != null) await _setRemind(t.hour * 60 + t.minute);
  }

  @override
  Widget build(BuildContext context) {
    final all = ((_data?['readings'] as List?) ?? const []).whereType<Map>();
    final days = <String, List<Map>>{};
    for (final r in all) {
      (days['${r['date']}'] ??= []).add(r);
    }
    num sum(String k) => all.fold<num>(0, (s, r) => s + ((r[k] as num?) ?? 0));
    final at = _remind;
    return AppPage(
      title: 'Meter book',
      onRefresh: _load,
      trailing: HeadButton(
          size: 34,
          icon: CupertinoIcons.add,
          label: 'Meter reading',
          onTap: () => openMeter(context, store)),
      children: [
        PeriodStepper(
            label: Fmt.monthTitle(_month),
            onPrevious: () => _shift(-1),
            onNext: _month.compareTo(Fmt.thisMonth()) >= 0
                ? null
                : () => _shift(1)),
        const SizedBox(height: 8),
        if (_data == null)
          _failed ? const LoadFailed() : const LoadingBlock()
        else if (days.isEmpty)
          const EmptyState(
              icon: _icon,
              title: 'No readings this month',
              message: 'Enter the first one with the plus.')
        else ...[
          Panel(
              child: FigureRow([
            (
              value: '${Fmt.km(sum('meter_m'))} km',
              label: 'Meter',
              color: null
            ),
            (
              value: '${Fmt.km(sum('trips_m'))} km',
              label: 'Trips',
              color: null
            ),
            (
              value: '${Fmt.km(sum('missing_m'))} km',
              label: 'In no trip',
              color: sum('missing_m') > 0 ? BikeColors.orange : null
            ),
          ])),
          for (final day in days.keys.toList().reversed)
            Section(header: Fmt.dayTitle(day), children: [
              for (final r in days[day]!) _row(r),
              for (final r in days[day]!)
                if (Meter.missing(r) > 0 || ((r['over_m'] as num?) ?? 0) > 0)
                  Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                      child: MeterGap(
                          key: ValueKey(r['id']), store: store, reading: r)),
            ]),
        ],
        Section(
            footer: 'Only on evenings when the day is not closed yet.',
            children: [
              RowTile(
                  icon: CupertinoIcons.bell,
                  title: 'Remind me in the evening',
                  trailing: CupertinoSwitch(
                      value: at != null,
                      onChanged: (on) => _setRemind(on ? Meter.nine : null))),
              if (at != null)
                RowTile(
                    icon: CupertinoIcons.clock,
                    title: 'Time',
                    value: Fmt.clock(DateTime(2000, 1, 1, at ~/ 60, at % 60)),
                    chevron: true,
                    onTap: _time),
            ]),
      ],
    );
  }

  Widget _row(Map r) => RowTile(
      icon: r['kind'] == 'start' ? CupertinoIcons.sunrise : CupertinoIcons.moon,
      title: r['kind'] == 'start' ? 'Day start' : 'Day end',
      subtitle: r['from_here'] == true
          ? 'Counted from here'
          : ((r['meter_m'] as num?) ?? 0) == 0
              ? null
              : '${Fmt.km(r['meter_m'] as num?)} km since the last reading',
      value: '${Meter.text(r['odo_m'] as num)} km',
      chevron: true,
      onTap: () => openMeter(context, store, reading: r));
}
