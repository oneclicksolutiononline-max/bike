import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import '../api_client.dart';
import '../l10n/app_localizations.dart';
import '../services/secure_session.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/ios_ui.dart';
import 'modals.dart' show showBikeSheet;

/// Secure API & Integrations settings screen (`Settings > API & Integrations`).
/// - Requires fresh PIN/Biometric step-up verification before any credential change.
/// - Displays ONLY masked keys; raw secrets never leave the encrypted Worker vault.
/// - Google Maps Android SDK key changes display "Pending Update" until a new signed APK is installed.
class ApiIntegrationsScreen extends StatefulWidget {
  final BikeApi api;
  const ApiIntegrationsScreen({super.key, required this.api});

  @override
  State<ApiIntegrationsScreen> createState() => _ApiIntegrationsScreenState();
}

class _ApiIntegrationsScreenState extends State<ApiIntegrationsScreen> {
  final _localAuth = LocalAuthentication();
  List<Map<String, dynamic>> _items = [];
  bool _masterKeyConfigured = false;
  bool _loading = true;
  ApiResult? _failed;
  String? _stepUpToken;
  DateTime? _stepUpExpiry;
  String? _testingId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final res = await widget.api.get('/api/integrations');
    _failed = res.ok ? null : res;
    if (res.ok) {
      _masterKeyConfigured = res.data['master_key_configured'] == true;
      _items = ((res.data['integrations'] as List?) ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<String?> _ensureStepUp(AppLocalizations l) async {
    if (_stepUpToken != null &&
        _stepUpExpiry != null &&
        _stepUpExpiry!.isAfter(DateTime.now())) {
      return _stepUpToken;
    }

    // Offer biometric shortcut if available (still obtains server-signed step-up token via PIN fallback)
    final pinCtrl = TextEditingController();
    String? errMsg;
    bool busy = false;
    String? token;

    await showBikeSheet(
      context,
      l.apiVerifyPinTitle,
      StatefulBuilder(builder: (ctx, setS) {
        Future<void> tryPin(String pin) async {
          setS(() {
            busy = true;
            errMsg = null;
          });
          final res = await widget.api
              .send('POST', '/api/auth/verify-pin', body: {'pin': pin});
          if (!ctx.mounted) return;
          if (res.ok && res.data['step_up_token'] != null) {
            token = res.data['step_up_token'].toString();
            Navigator.pop(ctx);
          } else {
            // Offline hint if server unreachable
            final localOk =
                res.isOffline && await SecureSession.verifyOfflinePin(pin);
            setS(() {
              busy = false;
              errMsg = localOk ? l.internetNeededForKeys : res.error;
            });
          }
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l.apiVerifyPinDesc,
                style: const TextStyle(fontSize: 14, height: 1.4)),
            const SizedBox(height: 12),
            TextField(
              controller: pinCtrl,
              obscureText: true,
              keyboardType: TextInputType.number,
              maxLength: 8,
              decoration: InputDecoration(labelText: 'PIN', errorText: errMsg),
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: busy ? null : () => tryPin(pinCtrl.text.trim()),
              child: Text(busy ? l.checkingDots : l.confirm),
            ),
            TextButton.icon(
              onPressed: () async {
                try {
                  final ok = await _localAuth.canCheckBiometrics &&
                      await _localAuth.authenticate(
                          localizedReason: l.apiVerifyPinDesc,
                          options: const AuthenticationOptions(
                              biometricOnly: false));
                  if (ok && ctx.mounted) {
                    showSnack(ctx, l.biometricConfirmedPin);
                  }
                } catch (_) {}
              },
              icon: const Icon(Icons.fingerprint_rounded),
              label: Text(l.fingerprint),
            ),
          ],
        );
      }),
    );

    if (token != null) {
      _stepUpToken = token;
      _stepUpExpiry =
          DateTime.now().add(const Duration(minutes: 4, seconds: 30));
    }
    return token;
  }

  Future<void> _editKey(Map<String, dynamic> item, AppLocalizations l) async {
    final tok = await _ensureStepUp(l);
    if (tok == null || !mounted) return;
    final keyCtrl = TextEditingController();
    bool busy = false;
    String? errMsg;
    final id = item['id'].toString();
    final isAndroidSdk = item['requires_apk_rebuild'] == true;

    await showBikeSheet(
      context,
      '${item['configured'] == true ? l.replace : l.add}: ${item['label']}',
      StatefulBuilder(builder: (ctx, setS) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (isAndroidSdk)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Callout(
                    color: ctx.palette.warning,
                    child: Text(l.androidMapsNote,
                        style: const TextStyle(fontSize: 14, height: 1.35))),
              ),
            TextField(
              controller: keyCtrl,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: l.apiKeyLabel,
                hintText: id == 'anthropic' ? 'sk-ant-...' : 'AIza...',
                errorText: errMsg,
              ),
            ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      final raw = keyCtrl.text.trim();
                      if (raw.isEmpty) return;
                      setS(() {
                        busy = true;
                        errMsg = null;
                      });
                      final res = await _sendWithStepUp(
                        'PUT',
                        '/api/integrations/$id',
                        tok,
                        body: {'api_key': raw},
                      );
                      if (!ctx.mounted) return;
                      if (res.ok) {
                        Navigator.pop(ctx);
                        _load();
                        if (mounted) showSnack(context, l.apiConnected);
                      } else {
                        setS(() {
                          busy = false;
                          errMsg = res.error;
                        });
                      }
                    },
              child: Text(busy ? l.savingDots : l.save),
            ),
          ],
        );
      }),
    );
  }

  Future<ApiResult> _sendWithStepUp(String method, String path, String token,
      {Map<String, dynamic>? body}) async {
    // Reuse BikeApi baseUrl + secure session + X-Step-Up-Token header
    return widget.api.sendWithExtraHeaders(method, path,
        body: body, extraHeaders: {'X-Step-Up-Token': token});
  }

  Future<void> _testKey(String id) async {
    setState(() => _testingId = id);
    final res = await widget.api.send('POST', '/api/integrations/$id/test');
    if (!mounted) return;
    setState(() => _testingId = null);
    await _load();
    if (!mounted) return;
    final l = AppLocalizations.of(context);
    showSnack(
        context,
        res.ok
            ? '${l.connectionOk} (${_statusLabel(res.data['status']?.toString() ?? '', l)})'
            : res.error,
        error: !res.ok);
  }

  Future<void> _toggle(String id, bool enabled, AppLocalizations l) async {
    final tok = await _ensureStepUp(l);
    if (tok == null) return;
    final res = await _sendWithStepUp(
        'POST', '/api/integrations/$id/toggle', tok,
        body: {'enabled': enabled});
    if (!mounted) return;
    if (res.ok) {
      await _load();
    } else {
      showSnack(context, res.error, error: true);
    }
  }

  Future<void> _remove(String id, AppLocalizations l) async {
    final tok = await _ensureStepUp(l);
    if (tok == null || !mounted) return;
    final ok = await confirmDialog(context,
        title: 'Remove key?',
        message: l.removeKeyConfirm,
        action: l.remove,
        destructive: true);
    if (!ok) return;
    final res = await _sendWithStepUp('DELETE', '/api/integrations/$id', tok);
    if (!mounted) return;
    if (res.ok) {
      await _load();
      if (!mounted) return;
      showSnack(context, l.apiKeyRemoved);
    } else {
      showSnack(context, res.error, error: true);
    }
  }

  Color _statusColor(String status) {
    final p = context.palette;
    switch (status) {
      case 'connected':
        return p.success;
      case 'pending_update':
        return p.warning;
      case 'invalid':
      case 'error':
        return p.danger;
      default:
        return p.muted;
    }
  }

  String _statusLabel(String status, AppLocalizations l) {
    switch (status) {
      case 'connected':
        return l.apiConnected;
      case 'pending_update':
        return l.apiPendingUpdate;
      case 'invalid':
        return l.apiInvalid;
      case 'error':
        return l.apiError;
      case 'disabled':
        return l.disabled;
      default:
        return l.apiNotConfigured;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return AppPage(
      title: 'API keys',
      onRefresh: _load,
      children: _loading
          ? const [LoadingBlock()]
          : _failed != null
              ? [LoadFailed(status: _failed!.status, error: _failed!.error)]
              : [
                  if (!_masterKeyConfigured) ...[
                    Callout(
                        color: context.palette.warning,
                        icon: CupertinoIcons.exclamationmark_triangle_fill,
                        child: Text(l.masterKeyMissing,
                            style:
                                const TextStyle(fontSize: 14, height: 1.35))),
                    const SizedBox(height: 22),
                  ],
                  for (final item in _items) _integration(item, l),
                ],
    );
  }

  Widget _integration(Map<String, dynamic> item, AppLocalizations l) {
    final id = item['id'].toString();
    final status = item['status']?.toString() ?? 'not_configured';
    final configured = item['configured'] == true;
    final notes = [
      if (id == 'anthropic')
        '${item['used_this_month'] ?? 0} of ${item['monthly_limit'] ?? 500} requests used this month.',
      if (item['last_tested_at'] != null)
        '${l.apiLastTested}: ${Fmt.todayRelativeTime(item['last_tested_at']?.toString())}.',
      if (item['last_error'] != null) '${item['last_error']}',
    ];
    return Section(
      header: '${item['label']}',
      footer: notes.isEmpty ? null : notes.join(' '),
      separatorIndent: 16,
      children: [
        RowTile(
          title: _statusLabel(status, l),
          subtitle: item['masked_key']?.toString(),
          trailing: configured
              ? CupertinoSwitch(
                  value: item['enabled'] == true,
                  activeTrackColor: BikeColors.activeGreen,
                  onChanged: (v) => _toggle(id, v, l))
              : Icon(CupertinoIcons.circle_fill,
                  size: 10, color: _statusColor(status)),
        ),
        RowTile(
            title: configured ? 'Replace key' : 'Add key',
            chevron: true,
            onTap: () => _editKey(item, l)),
        if (configured)
          RowTile(
              title: l.testConnection,
              trailing:
                  _testingId == id ? const CupertinoActivityIndicator() : null,
              onTap: _testingId == id ? null : () => _testKey(id)),
        if (item['source'] == 'vault')
          RowTile(
              title: 'Remove key',
              destructive: true,
              onTap: () => _remove(id, l)),
      ],
    );
  }
}
