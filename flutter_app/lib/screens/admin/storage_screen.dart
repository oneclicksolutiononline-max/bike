import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import '../../api_client.dart';
import '../../l10n/tongue.dart';
import '../../layout.dart';
import '../../theme.dart';
import '../../utils.dart';
import '../../widgets/charts.dart';
import '../../widgets/cockpit.dart';
import '../../widgets/ios_ui.dart';
import '../../widgets/words.dart';
import 'admin_screen.dart';

/// How much room everything takes, and files that nothing uses. Only sizes are
/// shown; the files themselves are never opened here.
class StorageScreen extends StatefulWidget {
  final BikeApi api;
  const StorageScreen({super.key, required this.api});

  @override
  State<StorageScreen> createState() => _StorageScreenState();
}

class _StorageScreenState extends State<StorageScreen> {
  final Set<String> _chosen = {};
  String? _scan;

  static const _kinds = {
    'bike': 'Bike photos',
    'bike_photo': 'Bike photos',
    'bill': 'Bills',
    'fuel': 'Bills',
    'maintenance_bill': 'Bills',
    'receipt': 'Bills',
    'document': 'Documents',
    'profile': 'Profile photos',
    'meter': 'Meter photos',
    'gps_points': 'GPS points',
    'routes': 'Routes',
  };
  static const _why = {
    'no_account': 'Its account is gone',
    'not_known': 'Sent, but never saved',
    'not_used': 'No entry uses it',
  };

  Future<void> _look(AdminPage page) async {
    String? cursor;
    var files = 0;
    setState(() => _scan = 'Looking');
    do {
      final r = await widget.api.send('POST', '/api/admin/strays/scan',
          body: {if (cursor != null) 'cursor': cursor},
          timeout: const Duration(seconds: 60));
      if (!mounted) return;
      if (!r.ok) {
        showSnack(context, r.error, error: true);
        break;
      }
      files += (r.data['looked_at'] as num).toInt();
      cursor = r.data['cursor'] as String?;
      setState(() => _scan = '$files files looked at');
    } while (cursor != null);
    setState(() => _scan = null);
    await page.reload();
  }

  @override
  Widget build(BuildContext context) => AdminLoader(
        api: widget.api,
        title: 'Storage',
        path: '/api/admin/storage',
        lead: 2,
        builder: (context, d, page) {
          final p = context.palette;
          final t = d['total'] as Map, inc = d['included_mb'] as Map;
          final days = (d['days'] as List).cast<Map>();
          final strays = (d['strays'] as List).cast<Map>();
          final people = (d['people'] as List).cast<Map>();
          _chosen.removeWhere((k) => strays.every((s) => s['key'] != k));
          final kinds = <String, num>{};
          for (final e in (d['kinds'] as Map).entries) {
            final n = _kinds[e.key] ?? 'Other files';
            kinds[n] = (kinds[n] ?? 0) + (e.value as num);
          }
          final sorted = kinds.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value));
          final all = (t['db_bytes'] as num) +
              (t['media_bytes'] as num) +
              (t['d1_bytes'] as num);
          // Growth since the last day of the month before.
          final start = days
              .where(
                  (x) => '${x['day']}'.compareTo('${Fmt.thisMonth()}-01') < 0)
              .lastOrNull;
          final grown = start == null
              ? null
              : all -
                  (start['db_bytes'] as num) -
                  (start['media_bytes'] as num) -
                  (start['d1_bytes'] as num);
          Widget part(String name, num bytes, String metric) {
            final mb = (inc[metric] as num?) ?? 0;
            return RowTile(
              title: name,
              subtitle: mb == 0
                  ? null
                  : 'Free: ${Fmt.bytesHuman((mb * 1e6).round())}',
              value: Fmt.bytesHuman(bytes.round()),
              below: mb == 0
                  ? null
                  : LifeBar(
                      fraction: bytes / 1e6 / mb,
                      color: bytes / 1e6 > mb ? p.danger : BikeColors.primary),
            );
          }

          return [
            Panel(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    HeroFigure(
                        label: 'Everything together',
                        value: Fmt.bytesHuman(all.round()),
                        note: '${t['files']} files of ${t['people']} people'),
                    const SizedBox(height: 14),
                    FigureRow([
                      (
                        value: grown == null
                            ? '—'
                            : '${grown < 0 ? '−' : '+'}${Fmt.bytesHuman(grown.abs().round())}',
                        label: 'This month',
                        color: null
                      ),
                      (
                        value: Fmt.rs(d['month_estimate_paise'] as num),
                        label: 'Cost this month, estimated',
                        color: null
                      ),
                    ]),
                  ]),
            ),
            Section(
                header: 'Where it is',
                footer:
                    'The free room is for everything on the same Cloudflare account.',
                children: [
                  part('Records of everyone', t['db_bytes'] as num,
                      'cf.do.storage'),
                  part('Photos, papers and GPS', t['media_bytes'] as num,
                      'cf.r2.storage'),
                  part('Accounts and payments', t['d1_bytes'] as num,
                      'cf.d1.storage'),
                ]),
            Panel(
              child: TimeChart(
                title: 'Growth',
                kind: ChartKind.lines,
                labels: [
                  for (final x in days)
                    Fmt.dayMonth(DateTime.parse('${x['day']}'))
                ],
                format: (v) => Fmt.bytesHuman(v.round()),
                series: [
                  ChartSeries('Records', seriesColor(0, p.isDark), [
                    for (final x in days) (x['db_bytes'] as num).toDouble()
                  ]),
                  ChartSeries(
                      'Photos, papers and GPS', seriesColor(1, p.isDark), [
                    for (final x in days) (x['media_bytes'] as num).toDouble()
                  ]),
                ],
              ),
            ),
            if (sorted.isNotEmpty)
              Section(header: 'What it is', children: [
                for (final e in sorted)
                  RowTile(title: e.key, value: Fmt.bytesHuman(e.value.round())),
              ]),
            Section(header: 'By person', children: [
              for (final x in people.take(20))
                RowTile(
                    title: own('${x['name']}'),
                    subtitle: '${x['files']} files',
                    value: Fmt.bytesHuman(
                        ((x['db_bytes'] as num) + (x['media_bytes'] as num))
                            .round())),
            ]),
            Section(
              header: 'Files that nothing uses',
              footer:
                  'Nothing is removed by itself. Before a file is removed the server looks once more whether an entry uses it.',
              children: [
                RowTile(
                    title: _scan ?? 'Look for them',
                    trailing: _scan == null
                        ? null
                        : const CupertinoActivityIndicator(),
                    onTap: _scan == null ? () => _look(page) : null),
                for (final s in strays)
                  RowTile(
                    title: own('${s['key']}'.split('/').last),
                    subtitle: [
                      tr(_why['${s['why']}'] ?? ''),
                      Fmt.date('${s['uploaded_at']}'.split('T').first),
                    ].join(', '),
                    value: Fmt.bytesHuman((s['size_bytes'] as num).toInt()),
                    trailing: Icon(
                        _chosen.contains(s['key'])
                            ? CupertinoIcons.checkmark_circle_fill
                            : CupertinoIcons.circle,
                        size: 22,
                        color: _chosen.contains(s['key'])
                            ? BikeColors.primary
                            : p.track),
                    onTap: () => setState(() => _chosen.contains(s['key'])
                        ? _chosen.remove(s['key'])
                        : _chosen.add('${s['key']}')),
                  ),
              ],
            ),
            if (strays.isNotEmpty) ...[
              OutlinedButton(
                  onPressed: () => setState(() =>
                      _chosen.length == strays.length
                          ? _chosen.clear()
                          : _chosen.addAll(strays.map((s) => '${s['key']}'))),
                  child: Text(_chosen.length == strays.length
                      ? 'Choose none'
                      : 'Choose all')),
              const SizedBox(height: 10),
              FilledButton(
                  style: FilledButton.styleFrom(
                      backgroundColor: BikeColors.danger,
                      minimumSize: const Size(64, Touch.button)),
                  onPressed: _chosen.isEmpty
                      ? null
                      : () async {
                          final n = _chosen.length;
                          if (await confirmDialog(context,
                              title: 'Remove $n files?',
                              message: 'They cannot be brought back.',
                              action: 'Remove',
                              destructive: true)) {
                            await page.change('POST', 'strays/delete',
                                {'keys': _chosen.toList()}, 'Removed.');
                          }
                        },
                  child: Text('Remove ${_chosen.length} files')),
            ],
          ];
        },
      );
}
