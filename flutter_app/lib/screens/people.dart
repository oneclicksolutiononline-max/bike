import 'dart:async';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';
import '../l10n/tongue.dart';
import '../layout.dart';
import '../state/bike_store.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/ios_ui.dart';
import '../widgets/words.dart';
import 'modals.dart';

/// What is open between the owner and one person, from the owner's side.
/// Above zero the owner owes them.
String openWith(String name, num paise) => paise.abs() < 100
    ? 'Nothing is open'
    : paise > 0
        ? 'You owe $name ${Fmt.rsWhole(paise)}'
        : '$name owes you ${Fmt.rsWhole(-paise)}';

Future<void> _send(String url, String vehicle) => Share.share(
    '${tr('This is your own link for $vehicle. Keep it. Open it to start and end your trips.').replaceAll('\u2060', '')}\n'
    '${url.replaceFirst('#', '?l=${Tongue.code.value}#')}');

/// Everyone who uses the vehicle again and again, each with their own account.
class PeopleScreen extends StatefulWidget {
  final BikeStore store;
  const PeopleScreen({super.key, required this.store});

  @override
  State<PeopleScreen> createState() => _PeopleScreenState();
}

class _PeopleScreenState extends State<PeopleScreen> {
  List<Map>? _people;
  Map _me = const {};
  String? _why;

  BikeStore get store => widget.store;
  String get _bike => own('${store.bike?['name'] ?? 'My Bike'}');

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final id = Uri.encodeComponent('${store.bike?['id']}');
    final r = await store.api.get('/api/people?bike_id=$id');
    if (!mounted) return;
    setState(() {
      _why = r.ok ? null : r.error;
      if (r.ok) {
        _people = ((r.data['people'] as List?) ?? const []).cast<Map>();
        _me = (r.data['me'] as Map?) ?? const {};
      }
    });
  }

  Future<void> _add() async {
    final made = await showBikeSheet<Map>(
        context, 'Add a person', _AddPerson(store: store));
    if (made == null || !mounted) return;
    unawaited(_load());
    if (made['url'] != null) await _send('${made['url']}', _bike);
  }

  Widget _row(String name, Map a,
          {String? below, VoidCallback? onTap}) =>
      RowTile(
          icon: onTap == null
              ? CupertinoIcons.person_fill
              : CupertinoIcons.person,
          title: name,
          subtitle: below,
          value: '${Fmt.km((a['month_m'] as num?) ?? 0)} km',
          chevron: onTap != null,
          onTap: onTap);

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final people = _people;
    return AppPage(title: 'People', onRefresh: _load, children: [
      Text(
          'Everyone who uses $_bike gets a link of their own. With it they start and end their trips and enter petrol they paid for. Each has their own account.',
          style: const TextStyle(fontSize: Type.body, height: 1.45)),
      const SizedBox(height: 16),
      if (_why != null && people == null) ...[
        Text(_why!, style: TextStyle(fontSize: Type.body, color: p.danger)),
        const SizedBox(height: 10),
        FilledButton(onPressed: _load, child: const Text('Try again')),
      ] else if (people == null)
        const LoadingBlock()
      else ...[
        Section(header: 'This month', children: [
          _row(tr('You'), _me,
              below:
                  'Petrol used ${Fmt.rsWhole((_me['month_cost_paise'] as num?) ?? 0)}'),
          for (final x in people)
            _row(own('${x['name']}'), x,
                below: openWith('${x['name']}', x['balance_paise'] as num),
                onTap: () async {
              await pushPage(
                  context,
                  own('${x['name']}'),
                  PersonScreen(
                      store: store, id: '${x['id']}', name: '${x['name']}'));
              unawaited(_load());
            }),
        ]),
        FilledButton.icon(
            onPressed: _add,
            icon: const Icon(CupertinoIcons.person_add, size: 20),
            label: const Text('Add a person')),
      ],
    ]);
  }
}

class _AddPerson extends StatefulWidget {
  final BikeStore store;
  const _AddPerson({required this.store});

  @override
  State<_AddPerson> createState() => _AddPersonState();
}

class _AddPersonState extends State<_AddPerson> {
  final _name = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    if (_busy || _name.text.trim().isEmpty) return;
    setState(() => _busy = true);
    final r = await widget.store.api.send('POST', '/api/people',
        body: {'bike_id': widget.store.bike?['id'], 'name': _name.text.trim()});
    if (!mounted) return;
    setState(() => _busy = false);
    if (!r.ok) return showSnack(context, r.error, error: true);
    Navigator.pop(context, r.data['person'] as Map?);
  }

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
            controller: _name,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            maxLength: 40,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _go(),
            decoration:
                InputDecoration(labelText: tr('Name'), counterText: '')),
        const SizedBox(height: 16),
        FilledButton(
            onPressed: _busy || _name.text.trim().isEmpty ? null : _go,
            child: _busy
                ? const CupertinoActivityIndicator()
                : const Text('Add and send the link')),
        const SizedBox(height: 12),
        Text(
            'While they are on a trip you see on the map where the vehicle is. Whoever has the link can use it, so send it only to them.',
            style: TextStyle(
                fontSize: Type.small,
                height: 1.45,
                color: context.palette.muted)),
      ]);
}

/// The account of one person.
class PersonScreen extends StatefulWidget {
  final BikeStore store;
  final String id, name;
  const PersonScreen(
      {super.key, required this.store, required this.id, required this.name});

  @override
  State<PersonScreen> createState() => _PersonScreenState();
}

class _PersonScreenState extends State<PersonScreen> {
  Map? _p;
  List<Map> _entries = const [];
  String? _why;
  bool _busy = false;

  /// In a sentence; alone it is never translated.
  String get _name => widget.name;
  String get _path => '/api/people/${widget.id}';

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final r = await widget.store.api.get(_path);
    if (!mounted) return;
    setState(() {
      _why = r.ok ? null : r.error;
      if (r.ok) {
        _p = r.data['person'] as Map;
        _entries = ((r.data['entries'] as List?) ?? const []).cast<Map>();
      }
    });
  }

  Future<void> _money(String kind) async {
    final ok = await showBikeSheet<bool>(
        context,
        kind == 'gave' ? '$_name gave me money' : 'I gave $_name money',
        _Money(store: widget.store, path: '$_path/money', kind: kind));
    if (ok == true) unawaited(_load());
  }

  Future<void> _link() async {
    if (_busy ||
        !await confirmDialog(context,
            title: 'Make a new link?',
            message:
                'The old link stops working at once. The account of $_name stays.',
            action: 'New link')) {
      return;
    }
    setState(() => _busy = true);
    final r = await widget.store.api.send('POST', '$_path/link', body: {});
    if (!mounted) return;
    setState(() => _busy = false);
    if (!r.ok) return showSnack(context, r.error, error: true);
    unawaited(_load());
    await _send('${r.data['url']}', own('${widget.store.bike?['name']}'));
  }

  Future<void> _remove() async {
    if (_busy ||
        !await confirmDialog(context,
            title: 'Remove $_name?',
            message:
                'The link stops working and the account goes away. The trips stay in your records.',
            action: 'Remove',
            destructive: true)) {
      return;
    }
    setState(() => _busy = true);
    final r = await widget.store.api.send('DELETE', _path);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!r.ok) return showSnack(context, r.error, error: true);
    Navigator.pop(context);
  }

  Future<void> _undo(Map e) async {
    if (!await confirmDialog(context,
        title: 'Delete this entry?', action: 'Delete', destructive: true)) {
      return;
    }
    final r = await widget.store.api.send('DELETE', '$_path/money/${e['id']}');
    if (!mounted) return;
    if (!r.ok) return showSnack(context, r.error, error: true);
    unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette, x = _p;
    return AppPage(title: own(_name), onRefresh: _load, children: [
      if (x == null)
        _why == null
            ? const LoadingBlock()
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(_why!,
                    style: TextStyle(fontSize: Type.body, color: p.danger)),
                const SizedBox(height: 10),
                FilledButton(onPressed: _load, child: const Text('Try again')),
              ])
      else ...[
        Text(openWith(_name, x['balance_paise'] as num),
            style: const TextStyle(
                fontSize: Type.title,
                letterSpacing: -.7,
                height: 1.2,
                fontWeight: FontWeight.w700)),
        const SizedBox(height: 14),
        PersonFigures(x),
        const SizedBox(height: 14),
        Section(children: [
          RowTile(
              icon: CupertinoIcons.arrow_down_left,
              title: '$_name gave me money',
              chevron: true,
              onTap: () => _money('gave')),
          RowTile(
              icon: CupertinoIcons.arrow_up_right,
              title: 'I gave $_name money',
              chevron: true,
              onTap: () => _money('got')),
          if (x['url'] != null)
            RowTile(
                icon: CupertinoIcons.share,
                title: 'Send the link again',
                chevron: true,
                onTap: () =>
                    _send('${x['url']}', own('${widget.store.bike?['name']}'))),
          RowTile(
              icon: CupertinoIcons.link,
              title: 'Make a new link',
              chevron: true,
              onTap: _link),
        ]),
        if (_entries.isNotEmpty)
          Section(header: 'Everything so far', children: [
            for (final e in _entries)
              PersonEntry(e,
                  onTap: e['kind'] == 'gave' || e['kind'] == 'got'
                      ? () => _undo(e)
                      : null),
          ]),
        Section(children: [
          RowTile(title: 'Remove $_name', destructive: true, onTap: _remove),
        ]),
      ],
    ]);
  }
}

/// Kilometres, petrol used and petrol paid of this month.
class PersonFigures extends StatelessWidget {
  final Map account;
  const PersonFigures(this.account, {super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    Widget one(String label, String value) => Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: TextStyle(fontSize: Type.caption, color: p.muted)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(value,
                style: const TextStyle(
                    fontSize: Type.large,
                    letterSpacing: -.5,
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()])),
          ),
        ]));
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
          color: p.surface, borderRadius: BorderRadius.circular(22)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        one('This month', '${Fmt.km((account['month_m'] as num?) ?? 0)} km'),
        const SizedBox(width: 12),
        one('Petrol used',
            Fmt.rsWhole((account['month_cost_paise'] as num?) ?? 0)),
        const SizedBox(width: 12),
        one('Petrol paid',
            Fmt.rsWhole((account['month_petrol_paise'] as num?) ?? 0)),
      ]),
    );
  }
}

/// A trip, petrol or money between the two, on one line. [mine] is how the
/// person themselves reads it.
class PersonEntry extends StatelessWidget {
  final Map e;
  final bool mine;
  final VoidCallback? onTap;
  const PersonEntry(this.e, {super.key, this.mine = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    final amount = Fmt.rsWhole((e['amount_paise'] as num?) ?? 0);
    final (icon, title) = switch (e['kind']) {
      'trip' => (
          Icons.two_wheeler_rounded,
          '${Fmt.km((e['distance_m'] as num?) ?? 0)} km'
        ),
      'petrol' => (Icons.local_gas_station_rounded, 'Paid for petrol'),
      'gave' => (
          CupertinoIcons.arrow_down_left,
          mine ? 'You gave' : 'Gave you'
        ),
      _ => (CupertinoIcons.arrow_up_right, mine ? 'You got' : 'Got from you'),
    };
    final note = '${e['note'] ?? ''}'.trim();
    return RowTile(
        icon: icon,
        title: title,
        subtitle:
            '${Fmt.dayTitle('${e['business_date']}')}${note.isEmpty ? '' : ' · ${own(note)}'}',
        value: amount,
        onTap: onTap);
  }
}

class _Money extends StatefulWidget {
  final BikeStore store;
  final String path, kind;
  const _Money({required this.store, required this.path, required this.kind});

  @override
  State<_Money> createState() => _MoneyState();
}

class _MoneyState extends State<_Money> {
  final _amount = TextEditingController(), _note = TextEditingController();
  final _id = const Uuid().v4();
  bool _busy = false;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    final r = await widget.store.api.send('POST', widget.path, body: {
      'id': _id,
      'kind': widget.kind,
      'amount': _amount.text.trim(),
      'note': _note.text.trim()
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (!r.ok) return showSnack(context, r.error, error: true);
    unawaited(HapticFeedback.mediumImpact());
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
            controller: _amount,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: tr('Amount (₹)'))),
        const SizedBox(height: 12),
        TextField(
            controller: _note,
            maxLength: 120,
            decoration: InputDecoration(
                labelText: tr('Note (optional)'), counterText: '')),
        const SizedBox(height: 16),
        FilledButton(
            onPressed: _busy ? null : _save,
            child: _busy
                ? const CupertinoActivityIndicator()
                : const Text('Save')),
      ]);
}
