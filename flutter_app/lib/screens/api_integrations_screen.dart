import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import '../api_client.dart';
import '../l10n/app_localizations.dart';
import '../services/secure_session.dart';
import '../theme.dart';
import '../utils.dart';
import 'modals.dart';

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
  String? _stepUpToken;
  DateTime? _stepUpExpiry;
  String? _testingId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final res = await widget.api.get('/api/integrations');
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
              errMsg = localOk
                  ? 'Internet required to modify encrypted server keys.'
                  : res.error;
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
              child: Text(busy ? '...' : l.confirm),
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
                    showSnack(ctx,
                        'Biometric confirmed — enter PIN once to issue server token.');
                  }
                } catch (_) {}
              },
              icon: const Icon(Icons.fingerprint_rounded),
              label: const Text('Fingerprint'),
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
              Container(
                padding: const EdgeInsets.all(10),
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                    color: BikeColors.warningSoft,
                    borderRadius: BorderRadius.circular(12)),
                child: Text(
                  l.localeName == 'mr'
                      ? 'Android Maps SDK की APK मध्ये बिल्डच्या वेळी जोडली जाते. नवीन की जतन केल्यावर "नवीन APK अपडेट आवश्यक" दिसेल.'
                      : 'The Android Maps SDK key is compiled into the APK manifest. Saving a replacement marks status as Pending Update until the next signed release.',
                  style: const TextStyle(
                      fontSize: 12.5,
                      color: BikeColors.warning,
                      fontWeight: FontWeight.w600),
                ),
              ),
            TextField(
              controller: keyCtrl,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: 'API Key',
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
                        showSnack(context, l.apiConnected);
                      } else {
                        setS(() {
                          busy = false;
                          errMsg = res.error;
                        });
                      }
                    },
              child: Text(busy ? '...' : l.save),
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
    showSnack(
        context, res.ok ? 'Connection OK (${res.data['status']})' : res.error,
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
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.remove),
        content: Text(l.localeName == 'mr'
            ? 'ही API की एन्क्रिप्टेड व्हॉल्टमधून काढायची का?'
            : 'Remove this API key from the encrypted vault?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l.cancel)),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true), child: Text(l.remove)),
        ],
      ),
    );
    if (ok != true) return;
    final res = await _sendWithStepUp('DELETE', '/api/integrations/$id', tok);
    if (!mounted) return;
    if (res.ok) {
      await _load();
      showSnack(
          context, l.localeName == 'mr' ? 'API की काढली.' : 'API key removed.');
    } else {
      showSnack(context, res.error, error: true);
    }
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'connected':
        return BikeColors.success;
      case 'pending_update':
        return BikeColors.warning;
      case 'invalid':
      case 'error':
        return BikeColors.danger;
      default:
        return BikeColors.lightMuted;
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
    return Scaffold(
      appBar: AppBar(
          title: Text(l.secApiIntegrations,
              style: const TextStyle(fontWeight: FontWeight.w800))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: [
                if (!_masterKeyConfigured)
                  Container(
                    padding: const EdgeInsets.all(12),
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                        color: BikeColors.warningSoft,
                        borderRadius: BorderRadius.circular(14)),
                    child: Text(
                      l.localeName == 'mr'
                          ? 'Worker वर CREDENTIALS_MASTER_KEY सेट केलेले नाही. सुरक्षित एन्क्रिप्शनसाठी ते Cloudflare Secret म्हणून जोडा.'
                          : 'CREDENTIALS_MASTER_KEY is not configured on the bike-api Worker. Add it as a Cloudflare Worker secret before saving keys.',
                      style: const TextStyle(
                          fontSize: 12.5,
                          color: BikeColors.warning,
                          fontWeight: FontWeight.w600),
                    ),
                  ),
                ..._items.map((item) {
                  final id = item['id'].toString();
                  final status = item['status']?.toString() ?? 'not_configured';
                  final configured = item['configured'] == true;
                  final enabled = item['enabled'] == true;
                  final col = _statusColor(status);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text('${item['label']}',
                                      style: const TextStyle(
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.w800)),
                                ),
                                Switch(
                                    value: enabled,
                                    onChanged: (v) => _toggle(id, v, l)),
                              ],
                            ),
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Chip(
                                  label: Text(_statusLabel(status, l),
                                      style: TextStyle(
                                          color: col,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 12)),
                                  backgroundColor: col.withValues(alpha: 0.14),
                                  visualDensity: VisualDensity.compact,
                                ),
                                if (item['masked_key'] != null)
                                  Text('${item['masked_key']}',
                                      style: const TextStyle(
                                          fontFamily: 'monospace',
                                          fontSize: 12.5)),
                              ],
                            ),
                            if (item['last_tested_at'] != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                    '${l.apiLastTested}: ${Fmt.todayRelativeTime(item['last_tested_at']?.toString())}',
                                    style: const TextStyle(
                                        fontSize: 12,
                                        color: BikeColors.lightMuted)),
                              ),
                            if (item['updated_at'] != null)
                              Text(
                                  '${l.apiLastUpdated}: ${Fmt.todayRelativeTime(item['updated_at']?.toString())}',
                                  style: const TextStyle(
                                      fontSize: 12,
                                      color: BikeColors.lightMuted)),
                            if (id == 'anthropic')
                              Text(
                                  '${l.apiMonthlyUsage}: ${item['used_this_month'] ?? 0} / ${item['monthly_limit'] ?? 500}',
                                  style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600)),
                            if (item['last_error'] != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text('${item['last_error']}',
                                    style: const TextStyle(
                                        fontSize: 12,
                                        color: BikeColors.danger)),
                              ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                FilledButton.tonalIcon(
                                  onPressed: () => _editKey(item, l),
                                  icon: Icon(
                                      configured
                                          ? Icons.swap_horiz_rounded
                                          : Icons.add_rounded,
                                      size: 18),
                                  label: Text(configured ? l.replace : l.add),
                                ),
                                if (configured)
                                  OutlinedButton.icon(
                                    onPressed: _testingId == id
                                        ? null
                                        : () => _testKey(id),
                                    icon: _testingId == id
                                        ? const SizedBox(
                                            width: 15,
                                            height: 15,
                                            child: CircularProgressIndicator(
                                                strokeWidth: 2))
                                        : const Icon(
                                            Icons.network_check_rounded,
                                            size: 18),
                                    label: Text(l.testConnection),
                                  ),
                                if (item['source'] == 'vault')
                                  TextButton.icon(
                                    onPressed: () => _remove(id, l),
                                    icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        size: 18,
                                        color: BikeColors.danger),
                                    label: Text(l.remove,
                                        style: const TextStyle(
                                            color: BikeColors.danger)),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
              ],
            ),
    );
  }
}
