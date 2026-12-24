import 'dart:async';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import '../l10n/app_localizations.dart';
import '../state/bike_store.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/bike_visuals.dart';
import '../widgets/cockpit.dart';
import '../widgets/ios_ui.dart';
import '../widgets/shell_actions.dart';
import 'garage_sheets.dart';
import 'modals.dart';
import 'signs.dart';
import '../widgets/words.dart';
import '../l10n/tongue.dart';
import 'plan_screens.dart' show allow;
import 'report_screen.dart';

/// List row for one alert; opens the page where it can be dealt with.
Widget alertTile(BuildContext context, BikeStore store, Map a) {
  final isDoc = a['kind'] == 'document';
  final sign = a['kind'] == 'budget' || a['kind'] == 'mileage';
  final sev = '${a['severity']}';
  if (a['kind'] == 'answer') {
    return RowTile(
        icon: CupertinoIcons.chat_bubble_text,
        title: '${a['title']}',
        subtitle: '${a['subtitle']}',
        chevron: true,
        onTap: () =>
            pushPage(context, 'Report a problem', ReportScreen(store: store)));
  }
  return RowTile(
    icon: sign
        ? signIcon(a['kind'])
        : isDoc
            ? CupertinoIcons.doc_fill
            : CupertinoIcons.wrench_fill,
    color: switch (sev) {
      'error' => BikeColors.red,
      'warning' => BikeColors.orange,
      _ => null,
    },
    title: '${a['title']}',
    subtitle: '${a['subtitle']}',
    subtitleColor: sev == 'info' ? null : severityColor(context, sev),
    chevron: true,
    onTap: () => sign
        ? openSign(context, store, a)
        : isDoc
            ? pushPage(context, 'Documents', DocumentsScreen(store: store))
            : pushPage(context, 'Service', ServicesScreen(store: store)),
  );
}

/// Asks, then records the service as done today.
Future<void> completeService(
    BuildContext context, BikeStore store, String id, String title) async {
  if (!await confirmDialog(context,
      title: 'Mark as done?',
      message:
          '$title will be recorded as done today. Repeating services are scheduled again.',
      action: 'Done')) {
    return;
  }
  final odo = store.latestOdoM;
  final res = await store.sync.submit(
      // Tapped twice, or sent twice, it is still done once.
      id: 'done_$id',
      type: 'service_done',
      path: '/api/services/$id/complete',
      body: {
        'completed_date': Fmt.todayYmd(),
        if (odo != null) 'completed_odo_km': (odo / 1000).toStringAsFixed(1),
      });
  if (context.mounted) {
    showSnack(
        context,
        res.kept
            ? 'Saved on this phone. It will sync when you are online.'
            : res.ok
                ? 'Marked as done'
                : res.error,
        error: !res.ok);
  }
  if (res.ok) await store.refreshGarage();
}

class AlertsScreen extends StatefulWidget {
  final BikeStore store;
  const AlertsScreen({super.key, required this.store});

  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen> {
  BikeStore get store => widget.store;

  @override
  void initState() {
    super.initState();
    store.addListener(_read);
    WidgetsBinding.instance.addPostFrameCallback((_) => _read());
  }

  @override
  void dispose() {
    store.removeListener(_read);
    super.dispose();
  }

  /// Whatever is on this page has been read, also what arrives meanwhile.
  void _read() {
    if (store.unreadAlerts.isNotEmpty) unawaited(store.readAlerts());
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          // Grouped so it is clear which bike each alert is about.
          final byBike = <String, List<Map>>{};
          for (final a in store.alerts) {
            (byBike['${(a as Map)['bike_name'] ?? 'My Bike'}'] ??= []).add(a);
          }
          return AppPage(
            title: 'Alerts',
            onRefresh: store.refresh,
            children: [
              if (byBike.isEmpty)
                const EmptyState(
                  icon: CupertinoIcons.bell,
                  title: 'All clear',
                  message:
                      'Service and document reminders will show up here before they are due.',
                )
              else
                for (final e in byBike.entries)
                  Section(header: e.key, children: [
                    for (final a in e.value) alertTile(context, store, a)
                  ]),
            ],
          );
        },
      );
}

class VehiclesScreen extends StatelessWidget {
  final BikeStore store;
  const VehiclesScreen({super.key, required this.store});

  Future<void> _select(BuildContext context, Map bike) async {
    if (bike['id'] == store.bikeId) return;
    final ok = await store.selectBike(bike['id']?.toString());
    if (!context.mounted) return;
    showSnack(context,
        ok ? 'Now showing ${bike['name']}' : 'Could not switch while offline',
        error: !ok);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => AppPage(
        title: 'Vehicles',
        trailing: _AddButton(
            tooltip: tr(l.addBikeBtn),
            onPressed: () async {
              if (await allow(context, store.plans, 'bikes') &&
                  context.mounted) {
                await openBikeSheet(context, store.api, onSaved: store.refresh);
              }
            }),
        children: [
          if (store.bikes.isEmpty)
            EmptyState(
                icon: Icons.two_wheeler_rounded,
                title: l.addBikeTitle,
                message: l.addBikeSub)
          else
            Section(
              footer: 'The ticked bike is used on every tab.',
              children: [
                for (final raw in store.bikes)
                  _row(context, l, raw as Map<String, dynamic>)
              ],
            ),
        ],
      ),
    );
  }

  Widget _row(
      BuildContext context, AppLocalizations l, Map<String, dynamic> b) {
    final reg = b['reg_number']?.toString() ?? '';
    return RowTile(
      icon: Icons.two_wheeler_rounded,
      title: '${b['name']}',
      subtitle: [
        if (reg.isNotEmpty) reg,
        if (b['distance_mode'] == 'gps_only') l.gpsOnly,
        if (b['tank_capacity_ml'] != null)
          '${Fmt.litresShort(b['tank_capacity_ml'] as num)} L tank',
      ].join(' · '),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (b['id'] == store.bikeId)
            Icon(CupertinoIcons.checkmark_alt,
                semanticLabel: 'Selected',
                color: context.palette.accent,
                size: 22),
          TextButton(
              onPressed: () => openBikeSheet(context, store.api,
                  existing: b, onSaved: store.refresh),
              child: const Text('Edit')),
        ],
      ),
      onTap: () => _select(context, b),
    );
  }
}

class DocumentsScreen extends StatefulWidget {
  final BikeStore store;
  const DocumentsScreen({super.key, required this.store});

  @override
  State<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends State<DocumentsScreen> {
  final Set<String> _revealed = {};

  @override
  void initState() {
    super.initState();
    unawaited(widget.store.load(DataSection.garage));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final store = widget.store;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final docs = store.docs.where((d) => d['is_current'] == 1).toList();
        return AppPage(
          title: 'Documents',
          onRefresh: store.refreshGarage,
          trailing: _AddButton(
              tooltip: tr('Add document'),
              onPressed: store.bike == null
                  ? null
                  : () => openDocumentSheet(context, store)),
          children: [
            if (store.hasFailed(DataSection.garage))
              const LoadFailed()
            else if (!store.isLoaded(DataSection.garage))
              const LoadingBlock()
            else if (docs.isEmpty)
              const EmptyState(
                icon: CupertinoIcons.doc,
                title: 'No documents yet',
                message:
                    'Add your RC, PUC and insurance to get a reminder before they expire.',
              )
            else
              Section(
                footer:
                    'Document numbers stay hidden. Tap a document to show its number.',
                children: [
                  for (final d in docs) _row(l, d as Map<String, dynamic>)
                ],
              ),
          ],
        );
      },
    );
  }

  Widget _row(AppLocalizations l, Map<String, dynamic> d) {
    final id = '${d['id']}';
    final comp = (d['computed'] as Map?) ?? {};
    final number = d['doc_number']?.toString() ?? '';
    final shown = _revealed.contains(id);
    final type = '${d['doc_type']}';
    final days = comp['days_left'] as num?;
    return RowTile(
      icon: switch (type) {
        'INSURANCE' => CupertinoIcons.shield_fill,
        'PUC' => CupertinoIcons.wind,
        'LICENSE' => CupertinoIcons.person_crop_rectangle_fill,
        _ => CupertinoIcons.doc_fill,
      },
      title: '${d['title']}',
      subtitle: [
        '${comp['label'] ?? ''}',
        if (number.isNotEmpty) shown ? number : Fmt.maskDoc(number),
      ].where((x) => x.isNotEmpty).join('\n'),
      subtitleColor: ['error', 'overdue', 'expired', 'soon', 'due', 'urgent']
              .contains(comp['status'])
          ? severityColor(context, '${comp['status']}')
          : null,
      below: days == null || days < 0
          ? null
          : LifeBar(
              fraction: days / 365,
              color: days <= 30
                  ? severityColor(context, 'soon')
                  : context.palette.text),
      trailing: TextButton(
          onPressed: () => openDocumentSheet(context, widget.store, renew: d),
          child: Text(l.renewBtn)),
      onTap: number.isEmpty
          ? null
          : () =>
              setState(() => shown ? _revealed.remove(id) : _revealed.add(id)),
    );
  }
}

class ServicesScreen extends StatefulWidget {
  final BikeStore store;
  const ServicesScreen({super.key, required this.store});

  @override
  State<ServicesScreen> createState() => _ServicesScreenState();
}

class _ServicesScreenState extends State<ServicesScreen> {
  @override
  void initState() {
    super.initState();
    unawaited(widget.store.load(DataSection.garage));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final store = widget.store;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final open =
            store.services.where((x) => x['status'] != 'completed').toList();
        return AppPage(
          title: l.serviceScheduleTitle,
          onRefresh: store.refreshGarage,
          trailing: _AddButton(
              tooltip: tr('Add service'),
              onPressed: store.bike == null
                  ? null
                  : () => openServiceSheet(context, store)),
          children: [
            if (store.hasFailed(DataSection.garage))
              const LoadFailed()
            else if (!store.isLoaded(DataSection.garage))
              const LoadingBlock()
            else if (open.isEmpty)
              EmptyState(
                  icon: CupertinoIcons.wrench,
                  title: 'No service planned',
                  message: l.serviceHint)
            else
              Section(children: [
                for (final raw in open) _row(raw as Map),
              ]),
          ],
        );
      },
    );
  }

  /// The smaller of time and distance left, when the repeat period is known.
  double? _life(Map sv, Map comp) {
    final parts = [
      for (final (left, every) in [
        (comp['days_left'], sv['interval_days']),
        (comp['km_left'], sv['interval_km']),
      ])
        if (left is num && every is num && every > 0) left / every,
    ];
    if (parts.isEmpty) return null;
    final least = parts.reduce((a, b) => a < b ? a : b);
    return least < 0 ? 0 : least;
  }

  Widget _row(Map sv) {
    final comp = (sv['computed'] as Map?) ?? {};
    final life = _life(sv, comp);
    final late = ['overdue', 'due', 'soon', 'urgent'].contains(comp['status']);
    return RowTile(
      icon: CupertinoIcons.wrench_fill,
      color: comp['status'] == 'overdue'
          ? BikeColors.red
          : late
              ? BikeColors.orange
              : null,
      title: '${sv['title']}',
      subtitle: '${comp['label'] ?? ''}',
      subtitleColor: late ? severityColor(context, '${comp['status']}') : null,
      below: life == null
          ? null
          : LifeBar(
              fraction: life,
              color: late
                  ? severityColor(context, '${comp['status']}')
                  : context.palette.text),
      trailing: TextButton(
          onPressed: () => completeService(
              context, widget.store, '${sv['id']}', '${sv['title']}'),
          child: const Text('Done')),
    );
  }
}

/// Parts and garages remembered from earlier bills.
class SavedListsScreen extends StatelessWidget {
  final BikeStore store;
  const SavedListsScreen({super.key, required this.store});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: store,
        builder: (context, _) => AppPage(
          title: 'Saved lists',
          onRefresh: store.refreshGarage,
          children: [
            if (store.items.isEmpty && store.vendors.isEmpty)
              const EmptyState(
                icon: CupertinoIcons.cube_box,
                title: 'Nothing saved yet',
                message:
                    'Parts, garages and pumps from your entries are remembered here for quick filling.',
              ),
            if (store.items.isNotEmpty)
              Section(header: 'Parts', children: [
                for (final i in store.items)
                  RowTile(
                      title: '${i['name']}',
                      value: i['last_rate_paise'] == null
                          ? null
                          : Fmt.rsShort(i['last_rate_paise'] as num)),
              ]),
            if (store.vendors.isNotEmpty)
              Section(header: 'Garages & pumps', children: [
                for (final v in store.vendors)
                  RowTile(
                      title: '${v['name']}',
                      subtitle: Fmt.capitalize(v['type'])),
              ]),
          ],
        ),
      );
}

class _AddButton extends StatelessWidget {
  final String tooltip;
  final VoidCallback? onPressed;
  const _AddButton({required this.tooltip, required this.onPressed});

  @override
  Widget build(BuildContext context) => HeadButton(
        size: 34,
        icon: CupertinoIcons.add,
        label: tooltip,
        onTap: onPressed,
      );
}
