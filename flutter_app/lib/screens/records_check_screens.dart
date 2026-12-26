import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import '../l10n/tongue.dart';
import '../state/bike_store.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/ios_ui.dart';
import '../widgets/words.dart';
import 'transaction_screen.dart';
import '../layout.dart';

const _names = {
  'fuel': 'Petrol',
  'maintenance': 'Maintenance',
  'expense': 'Expense',
  'expenses': 'Expense',
  'income': 'Income',
  'document': 'Document',
  'service': 'Service',
  'services': 'Service',
  'service_done': 'Service',
  'job': 'Paid job',
  'stop': 'Stop',
  'ride_start': 'Start trip',
  'trip_add': 'Trip',
  'meter': 'Meter reading',
  'parked': 'Where the bike stands',
  'budget': 'Petrol budget',
  'journey': 'Journey',
  'ride_close': 'End trip',
  'trip_end': 'End trip',
  'money': 'Expense',
  'photo': 'Photo',
};

/// Entries that are on this phone and not on the server yet.
class WaitingScreen extends StatelessWidget {
  final BikeStore store;
  const WaitingScreen({super.key, required this.store});

  static String? _about(Map b) {
    final amount = b['amount'] as Object?;
    final words = [
      b['source'],
      b['category'],
      b['vendor_name'],
      b['pump_name'],
      b['title'],
      b['name'],
      b['place'],
    ].where((x) => '${x ?? ''}'.trim().isNotEmpty).firstOrNull;
    return [
      if (amount != null) '₹$amount',
      if (words != null) '$words',
    ].join(' · ');
  }

  Future<void> _open(BuildContext context, String id, String? problem) async {
    if (problem == null) {
      await store.sync.flush(force: true);
      return store.refresh();
    }
    if (await confirmDialog(context,
        title: 'Remove this entry?',
        message:
            'It was never sent to your account. Once removed it cannot be brought back.',
        action: 'Remove',
        destructive: true)) {
      await store.sync.discard(id);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: store.sync,
      builder: (context, _) => FutureBuilder(
          future: store.sync.waiting(),
          builder: (context, found) {
            final p = context.palette;
            final list = found.data;
            return AppPage(
                title: 'Waiting to sync',
                onRefresh: () async {
                  await store.sync.flush(force: true);
                  await store.refresh();
                },
                children: [
                  if (list == null)
                    const LoadingBlock()
                  else if (list.isEmpty)
                    const EmptyState(
                        icon: CupertinoIcons.checkmark_circle,
                        title: 'Everything is synced',
                        message: 'Every entry is in your account.')
                  else
                    Section(
                      footer:
                          'These are safe on this phone and are sent by themselves. Pull down to try now.',
                      children: [
                        for (final m in list)
                          RowTile(
                            title: _names[m.type] ?? 'Other',
                            subtitle: [
                              if (_about(m.body)!.isNotEmpty) _about(m.body)!,
                              m.problem ?? Fmt.todayRelativeTime(m.at),
                            ].join('\n'),
                            subtitleColor: m.problem == null ? null : p.danger,
                            chevron: true,
                            onTap: () => _open(context, m.id, m.problem),
                          ),
                      ],
                    ),
                ]);
          }));
}

/// Entries of one kind with the same day, amount and name. The person decides.
class DoubleEntriesScreen extends StatefulWidget {
  final BikeStore store;
  const DoubleEntriesScreen({super.key, required this.store});
  @override
  State<DoubleEntriesScreen> createState() => _DoubleEntriesScreenState();
}

class _DoubleEntriesScreenState extends State<DoubleEntriesScreen> {
  List<Map>? _groups;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await widget.store.api.get(
        '/api/duplicates?bike_id=${Uri.encodeComponent(widget.store.bikeId ?? '')}');
    if (!mounted) return;
    setState(() {
      _error = r.ok ? null : r.error;
      if (r.ok) _groups = ((r.data['groups'] as List?) ?? []).cast<Map>();
    });
  }

  /// The day's transactions hold everything there is to know about an entry.
  Future<void> _show(Map g, String id) async {
    final r = await widget.store.api.get(
        '/api/transactions?bike_id=${Uri.encodeComponent(widget.store.bikeId ?? '')}&month=${'${g['date']}'.substring(0, 7)}');
    if (!mounted) return;
    final t = ((r.data['entries'] as List?) ?? const [])
        .cast<Map>()
        .where((e) => '${e['id']}' == id)
        .firstOrNull;
    if (t == null) {
      showSnack(context, r.ok ? 'That entry is no longer here.' : r.error,
          error: true);
      return;
    }
    await pushPage(context, 'Transaction',
        TransactionScreen(store: widget.store, entry: t));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final groups = _groups;
    return AppPage(title: 'Find double entries', onRefresh: _load, children: [
      if (groups == null)
        _error == null ? const LoadingBlock() : const LoadFailed()
      else if (groups.isEmpty)
        const EmptyState(
            icon: CupertinoIcons.checkmark_circle,
            title: 'No double entries',
            message: 'No two entries have the same day, amount and name.')
      else ...[
        for (final g in groups)
          Section(
            header:
                '${Fmt.rsShort(g['amount_paise'] as num?)} · ${tr(Fmt.dayTitle('${g['date']}'))}',
            footer: g['likely'] == true
                ? 'Added within a few minutes of each other, so probably saved twice.'
                : 'Perhaps two real entries.',
            children: [
              for (final e in (g['entries'] as List).cast<Map>())
                RowTile(
                  title: Fmt.capitalize(g['title'] ?? _names[g['kind']]),
                  subtitle: Fmt.todayRelativeTime('${e['created_at']}'),
                  chevron: true,
                  onTap: () => _show(g, '${e['id']}'),
                ),
            ],
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
              'Nothing is removed by itself. Open an entry to look at it or delete it.',
              style: TextStyle(
                  fontSize: Type.caption,
                  height: 1.4,
                  color: context.palette.muted)),
        ),
      ],
    ]);
  }
}
