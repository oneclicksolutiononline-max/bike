import 'dart:async';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import '../l10n/tongue.dart';
import '../layout.dart';
import '../state/account.dart';
import '../state/bike_store.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/ios_ui.dart';
import '../widgets/words.dart';
import 'account_screens.dart';
import '../services/app_lock.dart';
import 'modals.dart' show showBikeSheet;

/// What is asked for, before it is certain.
typedef _Wish = ({bool keepVehicles, bool now});

const _kinds = {
  'trips': 'Trips',
  'petrol': 'Petrol',
  'bills': 'Maintenance',
  'expenses': 'Other expenses',
  'income': 'Income',
  'services': 'Service',
  'journeys': 'Travel history',
  'documents': 'Documents',
  'photos': 'Photos',
  'vehicles': 'Vehicles',
  'people': 'People',
};

/// People decide what becomes of their records: begin again with none, or
/// delete the account. Both can be taken back for some days.
class DeleteScreen extends StatefulWidget {
  final BikeStore store;
  final Account account;

  /// The records on this phone are other ones now: everything is read again.
  final VoidCallback onFresh;

  /// The account is closed.
  final VoidCallback onGone;
  const DeleteScreen(
      {super.key,
      required this.store,
      required this.account,
      required this.onFresh,
      required this.onGone});

  @override
  State<DeleteScreen> createState() => _DeleteScreenState();
}

class _DeleteScreenState extends State<DeleteScreen> {
  Map<String, dynamic>? _state;
  String? _problem;
  bool _busy = false;

  BikeStore get store => widget.store;
  Map get _counts => (_state?['counts'] as Map?) ?? const {};
  int get _days => (_state?['days'] as num?)?.toInt() ?? 7;

  @override
  void initState() {
    super.initState();
    // Sending what waits tells other pages, which is not possible yet.
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_load()));
  }

  Future<void> _load() async {
    // What still waits on this phone counts too.
    await store.sync.flush(force: true);
    final r = await store.api.get('/api/erase');
    if (!mounted) return;
    setState(() {
      _state = r.ok && !r.fromCache ? r.data : null;
      _problem = _state != null
          ? null
          : r.isOffline || r.ok
              ? 'You need the internet to delete something.'
              : r.error;
    });
  }

  Future<void> _ask(bool account) async {
    if (_busy) return;
    final wish = await showBikeSheet<_Wish>(
        context,
        account ? 'Delete my account' : 'Start afresh',
        _Sure(
            account: account,
            days: _days,
            unsent: store.sync.pendingCount,
            vehicles: ((_counts['vehicles'] as num?) ?? 0) > 0));
    if (wish == null || !mounted) return;
    // The phone's own lock last, where it has one.
    if (await AppLock.available() &&
        !await AppLock.confirm(tr('Delete my data'))) {
      return;
    }
    if (!mounted) return;
    await _send(
        account ? '/api/account/close' : '/api/erase',
        {
          'confirm': 'DELETE',
          'now': wish.now,
          if (!account) 'keep_vehicles': wish.keepVehicles,
        },
        account
            ? (wish.now ? 'Your account is deleted' : 'Your account is closed')
            : 'You start afresh now',
        gone: account);
  }

  Future<void> _send(String path, Map<String, dynamic> body, String done,
      {bool gone = false}) async {
    setState(() => _busy = true);
    final r = await store.api.send('POST', path, body: body);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!r.ok) {
      return showSnack(context,
          r.isOffline ? 'You need the internet to delete something.' : r.error,
          error: true);
    }
    unawaited(HapticFeedback.mediumImpact());
    showSnack(context, done);
    await widget.account.afresh();
    gone ? widget.onGone() : widget.onFresh();
  }

  Future<void> _forGood() async {
    if (!await confirmDialog(context,
        title: 'Delete the old records for good?',
        message: 'Nobody can bring them back then, My Bike neither.',
        action: 'Delete',
        destructive: true)) {
      return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    final r = await store.api
        .send('POST', '/api/erase/now', body: {'confirm': 'DELETE'});
    if (!mounted) return;
    setState(() => _busy = false);
    showSnack(context, r.ok ? 'The old records are deleted' : r.error,
        error: !r.ok);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette, s = _state;
    final waiting = s?['waiting'] as Map?;
    final riding = s?['riding'] == true, paying = s?['paying'] == true;
    return AppPage(title: 'Delete my data', children: [
      if (s == null && _problem == null) const LoadingBlock(),
      if (_problem != null)
        Panel(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(_problem!, style: const TextStyle(height: 1.45)),
            const SizedBox(height: 12),
            OutlinedButton(
                onPressed: () => unawaited(_load()),
                child: const Text('Try again')),
          ]),
        ),
      if (waiting != null)
        Panel(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(
                'Your old records wait until ${Fmt.date(Fmt.ymd(DateTime.parse('${waiting['erase_at']}').toLocal()))}',
                style: const TextStyle(
                    fontSize: Type.section,
                    height: 1.3,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(
                'You can have them back until then. What you entered since stays as well.',
                style: TextStyle(height: 1.45, color: p.muted)),
            const SizedBox(height: 14),
            FilledButton.icon(
                onPressed: _busy
                    ? null
                    : () => _send('/api/erase/undo', const {},
                        'Your old records are back'),
                icon: const Icon(CupertinoIcons.arrow_uturn_left, size: 20),
                label: const Text('Bring them back')),
            const SizedBox(height: 4),
            TextButton(
                onPressed: _busy ? null : _forGood,
                style: TextButton.styleFrom(foregroundColor: p.danger),
                child: const Text('Delete them for good now')),
          ]),
        ),
      if (s != null) ...[
        Section(
          footer: riding
              ? 'End the trip first.'
              : paying
                  ? 'Because you pay for My Bike, your data is kept safe for $_days more days and you can take it back. If you want it gone at once, you can say so.'
                  : 'You can take it back for $_days days. After that nobody can, My Bike neither.',
          children: [
            RowTile(
                icon: CupertinoIcons.arrow_counterclockwise,
                title: 'Start afresh',
                subtitle: 'All records go, your account stays',
                chevron: true,
                onTap: riding || _busy ? null : () => _ask(false)),
            if (s['can_close'] == true)
              RowTile(
                  icon: CupertinoIcons.trash,
                  title: 'Delete my account',
                  subtitle: 'Everything goes, and every phone is signed out',
                  destructive: !riding,
                  chevron: true,
                  onTap: riding || _busy ? null : () => _ask(true)),
          ],
        ),
        if (s['can_close'] != true)
          Text(
              'This account runs My Bike, so it cannot be deleted. Its records can.',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: Type.small, height: 1.45, color: p.muted)),
        Section(children: [
          RowTile(
              icon: CupertinoIcons.square_arrow_up,
              title: 'Make a backup first',
              subtitle: 'One file with everything, only for you',
              chevron: true,
              onTap: () => pushPage(
                  context, 'Backup and restore', BackupScreen(store: store))),
        ]),
        Section(
          header: 'What is here',
          children: [
            for (final MapEntry(:key, :value) in _kinds.entries)
              if (((_counts[key] as num?) ?? 0) > 0)
                RowTile(title: value, value: '${_counts[key]}'),
            if (!_counts.values.any((n) => (n as num) > 0))
              const RowTile(title: 'No records yet'),
          ],
        ),
      ],
    ]);
  }
}

/// Says plainly what goes and what stays, and asks for a word that nobody
/// types by mistake.
class _Sure extends StatefulWidget {
  final bool account, vehicles;
  final int days, unsent;
  const _Sure(
      {required this.account,
      required this.vehicles,
      required this.days,
      required this.unsent});

  @override
  State<_Sure> createState() => _SureState();
}

class _SureState extends State<_Sure> {
  final _word = TextEditingController();
  bool _keep = true, _now = false;

  @override
  void dispose() {
    _word.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette, account = widget.account;
    Widget line(IconData icon, String text, Color color) => Padding(
          padding: const EdgeInsets.only(bottom: 11),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 21, color: color),
            const SizedBox(width: 11),
            Expanded(child: Text(text, style: const TextStyle(height: 1.4))),
          ]),
        );
    final ready = _word.text.trim().toUpperCase() == 'DELETE';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (account) ...[
        line(
            CupertinoIcons.trash,
            'Everything goes: your profile, vehicles, trips, money, papers and photos.',
            p.danger),
        line(CupertinoIcons.device_phone_portrait,
            'Every phone is signed out, and links you gave stop.', p.danger),
        line(
            CupertinoIcons.info,
            'What stays: payments you made, because the law asks for it, and that a free trial was used. They do not name you.',
            p.muted),
      ] else ...[
        line(
            CupertinoIcons.trash,
            'Trips, petrol, bills, expenses, income, services, travel history and talks with Sufi go.',
            p.danger),
        line(CupertinoIcons.checkmark_circle,
            'Your account, name, language and settings stay.', p.success),
      ],
      if (!_now)
        line(
            CupertinoIcons.arrow_uturn_left,
            account
                ? 'Changed your mind? Sign in again within ${widget.days} days and everything is back.'
                : 'Changed your mind? This page brings everything back for ${widget.days} days.',
            p.success),
      if (widget.unsent > 0)
        line(
            CupertinoIcons.exclamationmark_triangle,
            '${widget.unsent} entries have not been sent from this phone yet. They cannot be brought back.',
            p.danger),
      const SizedBox(height: 4),
      Section(children: [
        if (!account && widget.vehicles)
          RowTile(
              title: 'Keep my vehicles',
              subtitle: 'With their papers, people and meter',
              trailing: CupertinoSwitch(
                  value: _keep,
                  activeTrackColor: BikeColors.activeGreen,
                  onChanged: (v) => setState(() => _keep = v))),
        RowTile(
            title: 'Delete for good at once',
            subtitle: 'Nobody can bring it back then',
            trailing: CupertinoSwitch(
                value: _now,
                activeTrackColor: p.danger,
                onChanged: (v) => setState(() => _now = v))),
      ]),
      TextField(
          key: const ValueKey('delete_word'),
          controller: _word,
          autocorrect: false,
          enableSuggestions: false,
          textCapitalization: TextCapitalization.characters,
          onChanged: (_) => setState(() {}),
          decoration:
              InputDecoration(labelText: tr('Write DELETE to confirm'))),
      const SizedBox(height: 14),
      FilledButton(
          style: FilledButton.styleFrom(
              backgroundColor: BikeColors.danger,
              foregroundColor: Colors.white),
          onPressed: ready
              ? () => Navigator.pop<_Wish>(
                  context, (keepVehicles: _keep, now: _now))
              : null,
          child: Text(account ? 'Delete my account' : 'Start afresh')),
    ]);
  }
}
