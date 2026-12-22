import 'package:flutter/material.dart';
import '../api_client.dart';
import '../l10n/app_localizations.dart';
import '../theme.dart';
import 'api_integrations_screen.dart';
import 'modals.dart';

/// Claude AI Settings & Smart Analysis screen (`Settings > AI Assistant`).
class AiAssistantScreen extends StatefulWidget {
  final BikeApi api;
  final String? bikeId;
  const AiAssistantScreen({super.key, required this.api, this.bikeId});

  @override
  State<AiAssistantScreen> createState() => _AiAssistantScreenState();
}

class _AiAssistantScreenState extends State<AiAssistantScreen> {
  Map<String, dynamic> _status = {};
  bool _loading = true;
  bool _analyzing = false;
  String? _analysisText;
  String? _analysisTopic;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final res = await widget.api.get('/api/ai/status');
    if (res.ok) _status = res.data;
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _saveSettings(
      {String? modelId, int? monthlyLimit, bool? enabled}) async {
    final res = await widget.api.send('PUT', '/api/ai/settings', body: {
      if (modelId != null) 'model_id': modelId,
      if (monthlyLimit != null) 'monthly_limit': monthlyLimit,
      if (enabled != null) 'enabled': enabled,
    });
    if (!mounted) return;
    if (res.ok) {
      await _load();
      if (!mounted) return;
      showSnack(context, AppLocalizations.of(context).savedMsg);
    } else {
      showSnack(context, res.error, error: true);
    }
  }

  Future<void> _editMonthlyLimit(int currentLimit, AppLocalizations l) async {
    final ctrl = TextEditingController(text: '$currentLimit');
    final ok = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.editMonthlyLimit),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: l.aiMonthlyLimit,
            helperText: l.monthlyLimitHint,
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: Text(l.cancel)),
          FilledButton(
            onPressed: () {
              final v = int.tryParse(ctrl.text.trim());
              if (v == null || v < 10 || v > 10000) {
                showSnack(ctx, l.invalidLimit, error: true);
                return;
              }
              Navigator.pop(ctx, v);
            },
            child: Text(l.save),
          ),
        ],
      ),
    );
    if (ok != null) {
      await _saveSettings(monthlyLimit: ok);
    }
  }

  String _topicLabel(String? topic, AppLocalizations l) {
    switch (topic) {
      case 'expenses':
        return l.aiAnalyzeExpenses;
      case 'mileage':
        return l.aiAnalyzeMileage;
      case 'profitability':
        return l.aiAnalyzeProfit;
      case 'maintenance':
        return l.aiAnalyzeMaint;
      default:
        return l.secAiAssistant;
    }
  }

  Future<void> _runAnalysis(String topic, String lang) async {
    setState(() {
      _analyzing = true;
      _analysisTopic = topic;
      _analysisText = null;
    });
    final res = await widget.api.send('POST', '/api/ai/analyze', body: {
      'topic': topic,
      'lang': lang,
      if (widget.bikeId != null) 'bike_id': widget.bikeId,
    });
    if (!mounted) return;
    setState(() {
      _analyzing = false;
      _analysisText = res.ok ? res.data['analysis']?.toString() : res.error;
    });
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final models = ((_status['available_models'] as List?) ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final used = (_status['used_this_month'] as num?)?.toInt() ?? 0;
    final limit = (_status['monthly_limit'] as num?)?.toInt() ?? 500;
    final enabled = _status['enabled'] != false;
    final configured = _status['claude_configured'] == true;
    final curModel = _status['model_id']?.toString() ??
        (models.isNotEmpty
            ? models.first['id'].toString()
            : 'claude-sonnet-4-20250514');

    return Scaffold(
      appBar: AppBar(
          title: Text(l.secAiAssistant,
              style: const TextStyle(fontWeight: FontWeight.w800))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Claude AI',
                              style: TextStyle(fontWeight: FontWeight.w800)),
                          subtitle: Text(configured
                              ? '${_status['masked_key'] ?? l.apiConnected}'
                              : l.apiNotConfigured),
                          value: enabled,
                          onChanged: (v) => _saveSettings(enabled: v),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('${l.apiMonthlyUsage}: $used / $limit',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700)),
                            TextButton(
                              onPressed: () => _editMonthlyLimit(limit, l),
                              child: Text(l.editMonthlyLimit),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        LinearProgressIndicator(
                            value:
                                limit > 0 ? (used / limit).clamp(0.0, 1.0) : 0),
                        const SizedBox(height: 12),
                        if (models.isNotEmpty)
                          DropdownButtonFormField<String>(
                            initialValue: models.any((m) => m['id'] == curModel)
                                ? curModel
                                : models.first['id'].toString(),
                            decoration: InputDecoration(labelText: l.aiModel),
                            items: models
                                .map((m) => DropdownMenuItem(
                                    value: m['id'].toString(),
                                    child: Text('${m['label']}')))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) _saveSettings(modelId: v);
                            },
                          ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () => Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                            builder: (_) =>
                                                ApiIntegrationsScreen(
                                                    api: widget.api)))
                                    .then((_) => _load()),
                                icon: const Icon(Icons.key_rounded, size: 18),
                                label: Text(l.secApiIntegrations),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(l.aiConfirmBeforeSave,
                            style: const TextStyle(
                                fontSize: 12, color: BikeColors.lightMuted)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                        onPressed: _analyzing
                            ? null
                            : () => _runAnalysis('expenses', l.localeName),
                        icon: const Icon(Icons.receipt_long_outlined),
                        label: Text(l.aiAnalyzeExpenses)),
                    FilledButton.tonalIcon(
                        onPressed: _analyzing
                            ? null
                            : () => _runAnalysis('mileage', l.localeName),
                        icon: const Icon(Icons.speed_rounded),
                        label: Text(l.aiAnalyzeMileage)),
                    FilledButton.tonalIcon(
                        onPressed: _analyzing
                            ? null
                            : () => _runAnalysis('profitability', l.localeName),
                        icon: const Icon(Icons.trending_up_rounded),
                        label: Text(l.aiAnalyzeProfit)),
                    FilledButton.tonalIcon(
                        onPressed: _analyzing
                            ? null
                            : () => _runAnalysis('maintenance', l.localeName),
                        icon: const Icon(Icons.build_outlined),
                        label: Text(l.aiAnalyzeMaint)),
                  ],
                ),
                if (_analyzing) ...[
                  const SizedBox(height: 18),
                  const Center(child: CircularProgressIndicator()),
                ],
                if (_analysisText != null) ...[
                  const SizedBox(height: 14),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_topicLabel(_analysisTopic, l),
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: BikeColors.primary)),
                          const SizedBox(height: 8),
                          Text(_analysisText!,
                              style: const TextStyle(
                                  fontSize: 14.5, height: 1.55)),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}
