import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import '../api_client.dart';
import '../l10n/app_localizations.dart';
import '../theme.dart';
import '../widgets/ios_ui.dart';
import 'api_integrations_screen.dart';
import '../widgets/words.dart';
import '../l10n/tongue.dart';
import '../layout.dart';

/// Claude AI Settings & Smart Analysis screen (`Settings > AI Assistant`).
class AiAssistantScreen extends StatefulWidget {
  final BikeApi api;
  final String email;
  final String? bikeId;
  const AiAssistantScreen(
      {super.key, required this.api, required this.email, this.bikeId});

  @override
  State<AiAssistantScreen> createState() => _AiAssistantScreenState();
}

class _AiAssistantScreenState extends State<AiAssistantScreen> {
  Map<String, dynamic> _status = {};
  bool _loading = true;
  bool _analyzing = false;
  ApiResult? _failed;
  String? _analysisText;
  String? _analysisTopic;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final res = await widget.api.get('/api/ai/status');
    if (res.ok) _status = res.data;
    _failed = res.ok ? null : res;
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
            labelText: tr(l.aiMonthlyLimit),
            helperText: tr(l.monthlyLimitHint),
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

  Future<void> _runAnalysis(String topic) async {
    setState(() {
      _analyzing = true;
      _analysisTopic = topic;
      _analysisText = null;
    });
    final res = await widget.api.send('POST', '/api/ai/analyze', body: {
      'topic': topic,
      'language': Tongue.now.english,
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
    final p = context.palette;
    final models = ((_status['available_models'] as List?) ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final used = (_status['used_this_month'] as num?)?.toInt() ?? 0;
    final limit = (_status['monthly_limit'] as num?)?.toInt() ?? 500;
    final enabled = _status['enabled'] != false;
    final configured = _status['claude_configured'] == true;
    final curModel = models
        .where((m) => m['id'] == _status['model_id'])
        .firstOrNull?['id']
        ?.toString();

    return AppPage(
      title: 'AI Assistant',
      onRefresh: _load,
      children: _loading
          ? const [LoadingBlock()]
          : _failed != null
              ? [LoadFailed(status: _failed!.status, error: _failed!.error)]
              : [
                  Section(
                    header: 'Ask about your bike',
                    footer: l.aiConfirmBeforeSave,
                    children: [
                      _topic('expenses', CupertinoIcons.creditcard_fill,
                          'Where does my money go?', l),
                      _topic('mileage', CupertinoIcons.speedometer,
                          'Is my mileage healthy?', l),
                      _topic('profitability', CupertinoIcons.graph_square_fill,
                          'Is my work worth it?', l),
                      _topic('maintenance', CupertinoIcons.wrench_fill,
                          'What needs service next?', l),
                    ],
                  ),
                  if (_analysisText != null) ...[
                    Section(header: _topicLabel(_analysisTopic, l), children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: SelectableText(_analysisText!,
                            style: const TextStyle(
                                fontSize: Type.label, height: 1.5)),
                      ),
                    ]),
                  ],
                  Section(header: 'Settings', children: [
                    RowTile(
                      title: 'Use Claude AI',
                      trailing: CupertinoSwitch(
                          value: enabled,
                          activeTrackColor: BikeColors.activeGreen,
                          onChanged: (v) => _saveSettings(enabled: v)),
                    ),
                    RowTile(
                      title: 'API key',
                      value: configured ? l.apiConnected : 'Not added',
                      chevron: true,
                      onTap: () => pushPage(
                              context,
                              'API keys',
                              ApiIntegrationsScreen(
                                  api: widget.api, email: widget.email))
                          .then((_) => _load()),
                    ),
                    if (models.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: DropdownButtonFormField<String>(
                          key: ValueKey(curModel),
                          initialValue: curModel,
                          isExpanded: true,
                          decoration: InputDecoration(labelText: tr(l.aiModel)),
                          items: [
                            for (final m in models)
                              DropdownMenuItem(
                                  value: m['id'].toString(),
                                  child: Text('${m['label']}'))
                          ],
                          onChanged: (v) {
                            if (v != null) _saveSettings(modelId: v);
                          },
                        ),
                      ),
                    RowTile(
                      title: 'Used this month',
                      value: '$used of $limit',
                      chevron: true,
                      onTap: () => _editMonthlyLimit(limit, l),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                            minHeight: 6,
                            backgroundColor: p.fill,
                            value:
                                limit > 0 ? (used / limit).clamp(0.0, 1.0) : 0),
                      ),
                    ),
                  ]),
                ],
    );
  }

  Widget _topic(
      String topic, IconData icon, String question, AppLocalizations l) {
    final busy = _analyzing && _analysisTopic == topic;
    return RowTile(
      icon: icon,
      title: _topicLabel(topic, l),
      subtitle: question,
      chevron: !busy,
      trailing: busy ? const CupertinoActivityIndicator() : null,
      onTap: _analyzing ? null : () => _runAnalysis(topic),
    );
  }
}
