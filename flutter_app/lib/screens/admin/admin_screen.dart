import 'dart:async';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import '../../api_client.dart';
import '../../guide/guide.dart';
import '../../layout.dart';
import '../../services/step_up.dart';
import '../../state/account.dart';
import '../../theme.dart';
import '../../utils.dart';
import '../../widgets/cockpit.dart';
import '../../widgets/ios_ui.dart';
import '../../widgets/words.dart';
import '../ai_assistant_screen.dart';
import '../api_integrations_screen.dart';
import 'costs_screen.dart';
import 'limits_screen.dart';
import 'money_screen.dart';
import 'people_screen.dart';
import 'plans_admin_screen.dart';
import 'records_screens.dart';
import 'sheet_form.dart';
import 'storage_screen.dart';

/// Reads one of the admin's addresses and shows it, again whenever there are
/// new numbers. Nothing of it is kept on the phone.
class AdminLoader extends StatefulWidget {
  final BikeApi api;
  final String title;
  final String path;
  final Widget? trailing;

  /// Numbers that change while someone looks at them.
  final bool live;
  final int? lead;
  final List<Widget> Function(BuildContext, Map<String, dynamic>, AdminPage)
      builder;
  const AdminLoader(
      {super.key,
      required this.api,
      required this.title,
      required this.path,
      required this.builder,
      this.trailing,
      this.lead,
      this.live = false});

  @override
  State<AdminLoader> createState() => _AdminLoaderState();
}

/// What a page of the admin can do.
abstract interface class AdminPage {
  Future<void> reload();

  /// Sends a change, with a fresh proof of who is asking. True when it worked.
  Future<bool> change(String method, String path,
      [Map<String, dynamic>? body, String? done]);
}

class _AdminLoaderState extends State<AdminLoader> implements AdminPage {
  Map<String, dynamic>? _data;
  ApiResult? _failed;
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    if (widget.live) widget.api.adminNews.addListener(reload);
    unawaited(reload());
  }

  @override
  void didUpdateWidget(AdminLoader old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path) unawaited(reload());
  }

  @override
  void dispose() {
    widget.api.adminNews.removeListener(reload);
    super.dispose();
  }

  @override
  Future<void> reload() async {
    final mine = ++_asked;
    final r = await widget.api.get(widget.path);
    // An answer to an earlier question is not shown any more.
    if (!mounted || mine != _asked) return;
    setState(() {
      _failed = r.ok ? null : r;
      if (r.ok) _data = r.data;
    });
  }

  @override
  Future<bool> change(String method, String path,
      [Map<String, dynamic>? body, String? done]) async {
    final r = await StepUp.send(
        context, widget.api, method, '/api/admin/$path', body);
    if (r == null) return false;
    if (r.ok) await reload();
    if (mounted) {
      showSnack(context, r.ok ? done ?? 'Saved.' : r.error, error: !r.ok);
    }
    return r.ok;
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    return AppPage(
      title: widget.title,
      onRefresh: reload,
      trailing: widget.trailing,
      lead: d == null ? null : widget.lead,
      children: [
        if (d == null)
          _failed == null
              ? const LoadingBlock()
              : LoadFailed(status: _failed!.status, error: _failed!.error)
        else ...[
          if (_failed != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text('Not up to date. ${_failed!.error}',
                  style: TextStyle(
                      fontSize: Type.small, color: context.palette.warning)),
            ),
          ...widget.builder(context, d, this),
        ],
      ],
    );
  }
}

/// The front page of the Super Admin.
class AdminScreen extends StatelessWidget {
  final BikeApi api;
  final Account account;
  final String? bikeId;
  const AdminScreen(
      {super.key, required this.api, required this.account, this.bikeId});

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final from = Fmt.ymd(DateTime(now.year, now.month)), to = Fmt.ymd(now);
    return AdminLoader(
      api: api,
      title: 'Admin',
      path: '/api/admin/money?from=$from&to=$to',
      live: true,
      lead: 3,
      builder: (context, d, page) {
        final p = context.palette;
        final sums = d['now'] as Map, people = d['people'] as Map;
        final alerts = (d['alerts'] as List).cast<Map>();
        final needs = ((d['cost'] as Map)['needs_rate'] as List).isNotEmpty;
        void open(String title, Widget w) => pushPage(context, title, w);
        return [
          if (alerts.isNotEmpty)
            Panel(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final a in alerts.take(4))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(children: [
                          Icon(
                              a['level'] == 'info'
                                  ? CupertinoIcons.info
                                  : CupertinoIcons
                                      .exclamationmark_triangle_fill,
                              size: 19,
                              color: a['level'] == 'error'
                                  ? p.danger
                                  : a['level'] == 'warning'
                                      ? p.warning
                                      : p.muted),
                          const SizedBox(width: 10),
                          Expanded(
                              child: Text('${a['text']}',
                                  style: const TextStyle(
                                      fontSize: Type.label, height: 1.35))),
                        ]),
                      ),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton(
                          onPressed: () async {
                            await api.send('POST', '/api/admin/alerts/seen',
                                body: const {});
                            await page.reload();
                          },
                          child: const Text('Seen')),
                    ),
                  ]),
            )
          else
            const SizedBox.shrink(),
          TapPanel(
            onTap: () => open('Money', MoneyScreen(api: api)),
            child: Panel(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    HeroFigure(
                        label: 'Costs this month',
                        value: Fmt.rsWhole(sums['month'] as num),
                        note: needs
                            ? 'Enter the dollar rate in Costs and bills'
                            : estimateNote(sums)),
                    const SizedBox(height: 14),
                    FigureRow([
                      (
                        value: Fmt.rs(sums['today'] as num),
                        label: 'Today',
                        color: null
                      ),
                      (
                        value: Fmt.rs(sums['yesterday'] as num),
                        label: 'Yesterday',
                        color: null
                      ),
                      (
                        value: sums['projected'] == null
                            ? '—'
                            : Fmt.rsWhole(sums['projected'] as num),
                        label: 'Whole month, about',
                        color: null
                      ),
                    ]),
                  ]),
            ),
          ),
          Panel(
            child: FigureRow([
              (value: '${people['total']}', label: 'People', color: null),
              (value: '${people['active']}', label: 'Active', color: null),
              (value: '${people['trial']}', label: 'On trial', color: null),
              (value: '${people['paid']}', label: 'Paying', color: null),
            ]),
          ),
          Section(header: 'Money', children: [
            GuideTarget(
                id: 'admin_money',
                child: RowTile(
                    icon: CupertinoIcons.chart_bar,
                    title: 'Income and costs',
                    chevron: true,
                    onTap: () => open('Money', MoneyScreen(api: api)))),
            GuideTarget(
                id: 'admin_bills',
                child: RowTile(
                    icon: CupertinoIcons.doc_plaintext,
                    title: 'Costs and bills',
                    subtitle: 'Prices, invoices, dollar rate',
                    chevron: true,
                    onTap: () =>
                        open('Costs and bills', CostsScreen(api: api)))),
            GuideTarget(
                id: 'admin_limits',
                child: RowTile(
                    icon: CupertinoIcons.shield,
                    title: 'Limits and warnings',
                    chevron: true,
                    onTap: () =>
                        open('Limits and warnings', LimitsScreen(api: api)))),
            RowTile(
                icon: CupertinoIcons.creditcard,
                title: 'Payments',
                chevron: true,
                onTap: () => open('Payments', PaymentsScreen(api: api))),
          ]),
          Section(header: 'Customers', children: [
            GuideTarget(
                id: 'admin_people',
                child: RowTile(
                    icon: CupertinoIcons.person_2,
                    title: 'People',
                    value: '${people['total']}',
                    chevron: true,
                    onTap: () => open('People', PeopleScreen(api: api)))),
            GuideTarget(
                id: 'admin_plans',
                child: RowTile(
                    icon: CupertinoIcons.star,
                    title: 'Plans and prices',
                    chevron: true,
                    onTap: () =>
                        open('Plans and prices', PlansAdminScreen(api: api)))),
            RowTile(
                icon: CupertinoIcons.square_grid_2x2,
                title: 'What each plan opens',
                chevron: true,
                onTap: () =>
                    open('What each plan opens', FeatureTableScreen(api: api))),
            RowTile(
                icon: CupertinoIcons.gift,
                title: 'Free trial',
                chevron: true,
                onTap: () => open('Free trial', TrialScreen(api: api))),
          ]),
          Section(header: 'Behind the scenes', children: [
            GuideTarget(
                id: 'admin_keys',
                child: RowTile(
                    icon: Icons.key_outlined,
                    title: 'API keys',
                    chevron: true,
                    onTap: () => open(
                        'API keys',
                        ApiIntegrationsScreen(
                            api: api, email: account.email)))),
            RowTile(
                icon: CupertinoIcons.sparkles,
                title: 'Sufi: model and limit',
                chevron: true,
                onTap: () => open(
                    'Sufi settings',
                    AiAssistantScreen(
                        api: api, email: account.email, bikeId: bikeId))),
            RowTile(
                icon: CupertinoIcons.tray_full,
                title: 'Storage',
                chevron: true,
                onTap: () => open('Storage', StorageScreen(api: api))),
            RowTile(
                icon: CupertinoIcons.waveform_path_ecg,
                title: 'Health',
                chevron: true,
                onTap: () => open('Health', HealthScreen(api: api))),
            RowTile(
                icon: CupertinoIcons.list_bullet,
                title: 'What was done here',
                chevron: true,
                onTap: () => open('What was done here', AuditScreen(api: api))),
          ]),
        ];
      },
    );
  }
}

/// Says how much of a sum is only counted, not billed.
String estimateNote(Map m) {
  final open = (m['month_pending'] ?? m['pending']) as num? ?? 0;
  return open == 0 ? 'Confirmed by bills' : 'Estimated: ${Fmt.rsWhole(open)}';
}

/// A panel that can be tapped as a whole.
class TapPanel extends StatelessWidget {
  final VoidCallback onTap;
  final Widget child;
  const TapPanel({super.key, required this.onTap, required this.child});

  @override
  Widget build(BuildContext context) => Semantics(
      button: true,
      child: GestureDetector(
          behavior: HitTestBehavior.opaque, onTap: onTap, child: child));
}

/// Asks for one text or number in a sheet.
Future<String?> askFor(BuildContext context, String title, String label,
    {String start = '',
    String? help,
    bool number = false,
    String action = 'Save',
    String? Function(String)? check}) {
  final c = TextEditingController(text: start);
  return showSheetForm(context, title, (ctx, setS) {
    final problem = check?.call(c.text.trim());
    return [
      if (help != null) ...[
        Text(help,
            style: TextStyle(
                fontSize: Type.label, height: 1.4, color: ctx.palette.muted)),
        const SizedBox(height: 14),
      ],
      SheetField(c, label, number: number, onChanged: () => setS(() {})),
      const SizedBox(height: 16),
      FilledButton(
          onPressed: c.text.trim().isEmpty || problem != null
              ? null
              : () => Navigator.pop(ctx, c.text.trim()),
          child: Text(action)),
    ];
  });
}
