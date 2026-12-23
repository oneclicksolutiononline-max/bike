import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import '../api_client.dart';
import '../services/step_up.dart';
import '../theme.dart';
import '../widgets/ios_ui.dart';
import 'modals.dart' show showBikeSheet;
import '../widgets/words.dart';
import '../l10n/tongue.dart';
import '../layout.dart';

/// Two keys: Claude for reading bills, Google for route planning. Each is
/// tested as it is saved and works from then on. Only masked keys come back.
class ApiIntegrationsScreen extends StatefulWidget {
  final BikeApi api;
  final String email;
  const ApiIntegrationsScreen(
      {super.key, required this.api, required this.email});

  @override
  State<ApiIntegrationsScreen> createState() => _ApiIntegrationsScreenState();
}

class _ApiIntegrationsScreenState extends State<ApiIntegrationsScreen> {
  List<Map<String, dynamic>> _items = const [];
  bool _loading = true;
  ApiResult? _failed;
  final Set<String> _testing = {};

  @override
  void initState() {
    super.initState();
    _load().then((_) => _testOld());
  }

  Future<void> _load() async {
    final r = await widget.api.get('/api/integrations?all=1');
    if (!mounted) return;
    setState(() {
      _loading = false;
      _failed = r.ok ? null : r;
      if (r.ok) {
        _items = [
          for (final e in (r.data['integrations'] as List?) ?? const [])
            Map<String, dynamic>.from(e as Map)
        ];
      }
    });
  }

  /// Keys not checked for a day are tested again when the page opens.
  Future<void> _testOld() async {
    final old = _items.where((i) {
      final at = DateTime.tryParse('${i['last_tested_at'] ?? ''}');
      return i['configured'] == true &&
          (at == null ||
              DateTime.now().difference(at) > const Duration(days: 1));
    }).map((i) => '${i['id']}');
    if (old.isNotEmpty) await _test(old.toList());
  }

  Future<void> _test(List<String> ids) async {
    setState(() => _testing.addAll(ids));
    await Future.wait(
        ids.map((id) => widget.api.send('POST', '/api/integrations/$id/test')));
    if (!mounted) return;
    setState(() => _testing.removeAll(ids));
    await _load();
  }

  /// The same Google account confirms every change to a key.
  Future<String?> _confirm() => StepUp.token(context, widget.api,
      why: 'Keys can cost money, so choose your Google account once more.');

  Future<void> _edit({required bool google}) async {
    final token = await _confirm();
    if (token == null || !mounted) return;
    final key = TextEditingController();
    var busy = false;
    String? error;
    final done = await showBikeSheet<ApiResult>(
      context,
      google ? 'Google key' : 'Claude key',
      StatefulBuilder(builder: (ctx, setS) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
                google
                    ? 'Create a key at console.cloud.google.com and switch on Routes, Places and Geocoding for it. One key is enough.'
                    : 'Create a key at platform.claude.com. Claude bills you for each photo it reads.',
                style: TextStyle(
                    fontSize: Type.body,
                    height: 1.4,
                    color: ctx.palette.muted)),
            const SizedBox(height: 14),
            TextField(
              controller: key,
              autofocus: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: tr('Key'),
                errorText: error,
                errorMaxLines: 4,
                suffixIcon: IconButton(
                  tooltip: tr('Paste'),
                  icon: const Icon(CupertinoIcons.doc_on_clipboard, size: 20),
                  onPressed: () async {
                    final c = await Clipboard.getData(Clipboard.kTextPlain);
                    key.text = c?.text?.trim() ?? key.text;
                  },
                ),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      if (key.text.trim().isEmpty) return;
                      setS(() {
                        busy = true;
                        error = null;
                      });
                      final r = await widget.api.sendWithExtraHeaders('PUT',
                          '/api/integrations/${google ? 'google' : 'anthropic'}',
                          body: {'api_key': key.text.trim()},
                          extraHeaders: {'X-Step-Up-Token': token});
                      if (!ctx.mounted) return;
                      if (r.ok) {
                        Navigator.pop(ctx, r);
                      } else {
                        setS(() {
                          busy = false;
                          error = r.error;
                        });
                      }
                    },
              child: Text(busy ? 'Testing the key' : 'Test and save'),
            ),
          ],
        );
      }),
    );
    if (done == null || !mounted) return;
    showSnack(context, 'Key saved. It is working now.');
    await _load();
  }

  Future<void> _remove(List<String> ids) async {
    if (!await confirmDialog(context,
        title: 'Remove this key?',
        message: 'What it does in My Bike will stop working.',
        action: 'Remove',
        destructive: true)) {
      return;
    }
    if (!mounted) return;
    final token = await _confirm();
    if (token == null) return;
    for (final id in ids) {
      final r = await widget.api.sendWithExtraHeaders(
          'DELETE', '/api/integrations/$id',
          extraHeaders: {'X-Step-Up-Token': token});
      if (!r.ok && mounted) showSnack(context, r.error, error: true);
    }
    await _load();
  }

  // ---------- Keys of several parts ----------
  static const _parts = {
    'cashfree': (
      'Cashfree',
      'Takes payments for plans by UPI AutoPay',
      'In the Cashfree dashboard: Payment Gateway, Developers, API Keys. There, also enter this address for webhooks:',
      {'client_id': 'Client ID', 'client_secret': 'Secret key'}
    ),
    'cashfree_test': (
      'Cashfree test',
      'To try everything out. Only you see it, and no money moves.',
      'In the Cashfree dashboard, switch to Test, then: Payment Gateway, Developers, API Keys. There, also enter this address for webhooks:',
      {'client_id': 'Client ID', 'client_secret': 'Secret key'}
    ),
    'cloudflare_analytics': (
      'Cloudflare usage',
      'Measures requests, rows and storage of My Bike',
      'Make an API token at dash.cloudflare.com with only "Account Analytics: Read". The account ID is on the same page.',
      {'account_id': 'Account ID', 'token': 'API token'}
    ),
    'anthropic_admin': (
      'Claude costs',
      'Reads what Claude really charged',
      'Make an Admin key at platform.claude.com. If other projects use the same account, give My Bike its own workspace and enter its ID.',
      {'token': 'Admin key', 'workspace_id': 'Workspace ID, if there is one'}
    ),
  };

  Future<void> _editParts(String id) async {
    final (name, _, how, fields) = _parts[id]!;
    final token = await _confirm();
    if (token == null || !mounted) return;
    final c = {for (final k in fields.keys) k: TextEditingController()};
    final cashfree = id.startsWith('cashfree'), live = id == 'cashfree';
    var busy = false;
    String? error;
    final done = await showBikeSheet<bool>(
      context,
      name,
      StatefulBuilder(
        builder: (ctx, setS) =>
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(how,
              style: TextStyle(
                  fontSize: Type.label, height: 1.4, color: ctx.palette.muted)),
          if (cashfree) ...[
            const SizedBox(height: 6),
            Text(own('${widget.api.baseUrl}/api/pay/cashfree'),
                style: const TextStyle(fontSize: Type.small)),
          ],
          const SizedBox(height: 14),
          for (final e in fields.entries) ...[
            TextField(
                controller: c[e.key],
                autocorrect: false,
                enableSuggestions: false,
                obscureText: !e.key.endsWith('id'),
                decoration: InputDecoration(labelText: tr(e.value))),
            const SizedBox(height: 10),
          ],
          if (cashfree) ...[
            Text(
                live
                    ? 'Live keys take real money from customers.'
                    : 'Test keys never take money.',
                style: TextStyle(
                    fontSize: Type.small,
                    color: live ? ctx.palette.warning : ctx.palette.muted)),
            const SizedBox(height: 12),
          ],
          if (error != null) ...[
            Text(error!,
                style:
                    TextStyle(fontSize: Type.label, color: ctx.palette.danger)),
            const SizedBox(height: 10),
          ],
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    setS(() {
                      busy = true;
                      error = null;
                    });
                    final r = await widget.api.sendWithExtraHeaders(
                        'PUT', '/api/integrations/$id',
                        body: {
                          for (final e in c.entries) e.key: e.value.text.trim(),
                          if (cashfree) 'mode': live ? 'live' : 'sandbox',
                        },
                        extraHeaders: {
                          'X-Step-Up-Token': token
                        });
                    if (!ctx.mounted) return;
                    r.ok
                        ? Navigator.pop(ctx, true)
                        : setS(() {
                            busy = false;
                            error = r.error;
                          });
                  },
            child: Text(busy ? 'Testing the key' : 'Test and save'),
          ),
        ]),
      ),
    );
    for (final x in c.values) {
      x.clear();
    }
    if (done != true || !mounted) return;
    showSnack(context, 'Key saved. It is working now.');
    await _load();
  }

  Future<void> _switch(String id, bool on) async {
    final token = await _confirm();
    if (token == null) return;
    final r = await widget.api.sendWithExtraHeaders(
        'POST', '/api/integrations/$id/toggle',
        body: {'enabled': on}, extraHeaders: {'X-Step-Up-Token': token});
    if (!r.ok && mounted) showSnack(context, r.error, error: true);
    await _load();
  }

  Widget _others() => Section(
        header: 'Payments and real costs',
        children: [
          for (final i in _items.where((x) => _parts.containsKey(x['id']))) ...[
            RowTile(
                title: _parts[i['id']]!.$1,
                subtitle: i['last_error'] != null
                    ? '${i['last_error']}'
                    : i['configured'] == true
                        ? own('${i['masked_key'] ?? ''}')
                        : _parts[i['id']]!.$2,
                value: i['configured'] == true
                    ? i['enabled'] == true
                        ? 'Replace'
                        : 'Off'
                    : 'Add',
                chevron: true,
                onTap: () => _editParts('${i['id']}')),
            if (i['configured'] == true)
              RowTile(
                  title: 'Remove key',
                  destructive: true,
                  onTap: () => _remove(['${i['id']}'])),
          ],
        ],
      );

  /// Every service can be stopped for a while without losing its key.
  Widget _switches() => Section(
        header: 'Switched on',
        footer:
            'Off: nobody can use it, and it costs nothing. The key stays. With Cashfree off nobody can buy a plan; AutoPay that is running goes on.',
        children: [
          for (final i in _items)
            if (i['configured'] == true)
              RowTile(
                title: _parts[i['id']]?.$1 ??
                    (i['id'] == 'anthropic'
                        ? 'Claude'
                        : '${i['label']}'
                            .replaceAll(RegExp(r'^Google | API$'), '')),
                trailing: CupertinoSwitch(
                    value: i['enabled'] == true,
                    activeTrackColor: BikeColors.activeGreen,
                    onChanged: (v) => _switch('${i['id']}', v)),
              ),
        ],
      );

  static const _does = {
    'anthropic': 'Reads bills and documents, analyses costs',
    'google_routes': 'Compares two-wheeler routes',
    'google_places': 'Finds places by name',
    'google_geocoding': 'Turns addresses into map points',
  };

  Widget _service(Map<String, dynamic> i) {
    final p = context.palette;
    final id = '${i['id']}';
    final on = i['configured'] == true;
    final ok = i['status'] == 'connected';
    return RowTile(
      title: id == 'anthropic'
          ? 'Claude'
          : '${i['label']}'.replaceAll(RegExp(r'^Google | API$'), ''),
      subtitle: on && !ok && i['last_error'] != null
          ? '${i['last_error']}'
          : _does[id],
      trailing: _testing.contains(id)
          ? const CupertinoActivityIndicator()
          : Text(
              !on
                  ? 'Not added'
                  : ok
                      ? 'Working'
                      : 'Not working',
              style: TextStyle(
                  fontSize: Type.label,
                  fontWeight: FontWeight.w500,
                  color: !on
                      ? p.muted
                      : ok
                          ? p.success
                          : p.danger)),
    );
  }

  Widget _group({required bool google}) {
    final list = _items
        .where((i) =>
            !_parts.containsKey(i['id']) &&
            '${i['id']}'.startsWith('google_') == google)
        .toList();
    final saved = [
      for (final i in list)
        if (i['configured'] == true) '${i['id']}'
    ];
    final claude = google ? null : list.firstOrNull;
    return Section(
      header: google ? 'Google' : 'Claude',
      footer: google
          ? 'Only the route planner needs this. Trip tracking and maps work without any key.'
          : claude == null || saved.isEmpty
              ? 'Without this key, petrol slips are still read on the phone, less reliably.'
              : '${claude['used_this_month'] ?? 0} of ${claude['monthly_limit'] ?? 500} requests used this month.',
      children: [
        for (final i in list) _service(i),
        RowTile(
            title: saved.isEmpty ? 'Add key' : 'Replace key',
            subtitle: saved.isEmpty
                ? null
                : list
                    .map((i) => i['masked_key'])
                    .whereType<String>()
                    .firstOrNull,
            chevron: true,
            onTap: () => _edit(google: google)),
        if (saved.isNotEmpty) ...[
          RowTile(
              title: 'Test now',
              onTap: _testing.isEmpty ? () => _test(saved) : null),
          RowTile(
              title: 'Remove key',
              destructive: true,
              onTap: () => _remove(saved)),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) => AppPage(
        title: 'API keys',
        onRefresh: _load,
        children: _loading
            ? const [LoadingBlock()]
            : _failed != null
                ? [LoadFailed(status: _failed!.status, error: _failed!.error)]
                : [
                    _group(google: false),
                    _group(google: true),
                    if (_items.any((i) => _parts.containsKey(i['id'])))
                      _others(),
                    if (_items.any((i) => i['configured'] == true)) _switches(),
                    Panel(
                        child: Text(
                            'The key that shows maps on the phone is part of the app and only works in it. It is changed with a new version, not here.',
                            style: TextStyle(
                                fontSize: Type.small,
                                height: 1.4,
                                color: context.palette.muted))),
                  ],
      );
}
