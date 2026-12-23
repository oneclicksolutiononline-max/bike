import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import '../api_client.dart';
import '../services/google_auth.dart';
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
  String? _token;
  DateTime _tokenUntil = DateTime(2000);
  final Set<String> _testing = {};

  @override
  void initState() {
    super.initState();
    _load().then((_) => _testOld());
  }

  Future<void> _load() async {
    final r = await widget.api.get('/api/integrations');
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
  Future<String?> _confirm() async {
    if (_token != null && _tokenUntil.isAfter(DateTime.now())) return _token;
    if (!await confirmDialog(context,
        title: 'Confirm it is you',
        message:
            'Keys can cost money, so choose your Google account once more.',
        action: 'Continue')) {
      return null;
    }
    String? error;
    try {
      final id = await googleIdToken();
      if (id == null) return null;
      final r = await widget.api
          .send('POST', '/api/auth/step-up/verify', body: {'id_token': id});
      if (r.ok) {
        _tokenUntil = DateTime.now().add(const Duration(minutes: 4));
        return _token = '${r.data['step_up_token']}';
      }
      error = r.isOffline ? 'No internet connection. Try again.' : r.error;
    } catch (_) {
      error = 'Google could not confirm it is you. Try again.';
    }
    if (mounted) showSnack(context, error, error: true);
    return null;
  }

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
        .where((i) => '${i['id']}'.startsWith('google_') == google)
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
                : [_group(google: false), _group(google: true)],
      );
}

/// Sends a code to the account's email and exchanges it for a short permit.
