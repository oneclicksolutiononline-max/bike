import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import '../state/bike_store.dart';
import '../theme.dart';
import '../utils.dart';
import 'document_form.dart' show PdfScreen;
import '../widgets/cockpit.dart';
import '../widgets/ios_ui.dart';
import '../widgets/media_image.dart';
import '../widgets/words.dart';
import '../l10n/tongue.dart';
import '../layout.dart';

IconData transactionIcon(Object? kind) => switch (kind) {
      'fuel' => Icons.local_gas_station_rounded,
      'maintenance' => CupertinoIcons.wrench_fill,
      'income' || 'job' => CupertinoIcons.arrow_down_left,
      'document' => CupertinoIcons.doc_fill,
      _ => CupertinoIcons.doc_text_fill,
    };

Widget transactionTile(BuildContext context, BikeStore store, Map t) {
  final p = context.palette;
  final isIn = t['direction'] == 'in';
  final items = (t['items'] as List?) ?? const [];
  final photos = (t['photos'] as List?) ?? const [];
  return RowTile(
    icon: transactionIcon(t['kind']),
    tint: isIn
        ? p.success
        : switch (t['kind']) {
            'fuel' =>
              p.isDark ? const Color(0xFFC9CCD2) : const Color(0xFF3A3D43),
            'maintenance' => BikeColors.primary,
            _ => p.muted,
          },
    title: Fmt.capitalize(t['title']),
    subtitle: switch (t['kind']) {
      'fuel' =>
        '${Fmt.litres(t['qty_ml'] as num?)} L at ${Fmt.rs(t['rate_paise'] as num?)}',
      'maintenance' when items.isNotEmpty =>
        items.map((i) => '${(i as Map)['name']}').join(', '),
      _ => '${t['note'] ?? ''}',
    },
    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
      if (photos.isNotEmpty) ...[
        Icon(CupertinoIcons.paperclip, size: 15, color: p.muted),
        const SizedBox(width: 6),
      ],
      Text('${isIn ? '+' : ''}${Fmt.rsShort(t['amount_paise'] as num?)}',
          style: TextStyle(
              fontSize: Type.body,
              letterSpacing: -0.3,
              fontWeight: FontWeight.w700,
              color: isIn ? p.success : p.text,
              fontFeatures: const [FontFeature.tabularFigures()])),
    ]),
    chevron: true,
    onTap: () => pushPage(
        context, 'Transaction', TransactionScreen(store: store, entry: t)),
  );
}

/// One entry in full, with its bill photos.
class TransactionScreen extends StatelessWidget {
  final BikeStore store;
  final Map entry;
  const TransactionScreen(
      {super.key, required this.store, required this.entry});

  static const _paths = {
    'fuel': '/api/fuel/',
    'maintenance': '/api/maintenance/',
    'income': '/api/income/',
    'expense': '/api/expenses/',
  };

  Future<void> _delete(BuildContext context) async {
    if (!await confirmDialog(context,
        title: 'Delete this entry?',
        message:
            '${Fmt.rs(entry['amount_paise'] as num?)} on ${Fmt.date('${entry['date']}')} will be removed from all totals.',
        action: 'Delete',
        destructive: true)) {
      return;
    }
    final r = await store.api
        .send('DELETE', '${_paths[entry['kind']]}${entry['id']}');
    if (!context.mounted) return;
    if (!r.ok) {
      showSnack(context, r.error, error: true);
      return;
    }
    Navigator.pop(context);
    await store.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final t = entry;
    final items = ((t['items'] as List?) ?? const []).cast<Map>();
    final photos = ((t['photos'] as List?) ?? const []).cast<Object>();
    num n(String k) => (t[k] as num?) ?? 0;
    return AppPage(
      title: Fmt.capitalize(t['title']),
      children: [
        HeroFigure(
            label: t['direction'] == 'in'
                ? 'Received'
                : switch (t['kind']) {
                    'fuel' => 'Petrol',
                    'maintenance' => 'Maintenance',
                    'document' => 'Document',
                    _ => 'Expense',
                  },
            value: Fmt.rsShort(t['amount_paise'] as num?),
            note: Fmt.dayTitle('${t['date']}')),
        const SizedBox(height: 18),
        if (items.isNotEmpty)
          Section(header: 'Items', children: [
            for (final i in items)
              RowTile(
                  title: '${i['name']}',
                  subtitle: i['qty'] == 1
                      ? null
                      : '${i['qty']} × ${Fmt.rs(i['unit_rate_paise'] as num?)}',
                  value: Fmt.rs(i['total_paise'] as num?)),
            if (n('labour_paise') > 0)
              RowTile(title: 'Labour', value: Fmt.rs(n('labour_paise'))),
            if (n('discount_paise') > 0)
              RowTile(
                  title: 'Discount', value: '−${Fmt.rs(n('discount_paise'))}'),
          ]),
        if (t['kind'] == 'fuel')
          Section(header: 'Details', children: [
            RowTile(title: 'Litres', value: '${Fmt.litres(n('qty_ml'))} L'),
            RowTile(title: 'Rate per litre', value: Fmt.rs(n('rate_paise'))),
            if (t['is_full_tank'] == 1)
              const RowTile(title: 'Filled to full', value: 'Yes'),
            if (t['odo_m'] != null)
              RowTile(
                  title: 'Meter reading', value: '${Fmt.km(n('odo_m'))} km'),
          ]),
        if ('${t['note'] ?? ''}'.isNotEmpty)
          Section(
              header: 'Note', children: [RowTile(title: own('${t['note']}'))]),
        if (photos.isNotEmpty) ...[
          const Text('Photos',
              style: TextStyle(
                  fontSize: Type.section,
                  letterSpacing: -0.5,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          for (final k in photos)
            if ('$k'.endsWith('.pdf'))
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: OutlinedButton.icon(
                    onPressed: () => Navigator.of(context, rootNavigator: true)
                        .push(CupertinoPageRoute<void>(
                            builder: (_) => PdfScreen(
                                store: store,
                                id: '$k',
                                title: '${t['title']}'))),
                    icon: const Icon(CupertinoIcons.doc_text_fill, size: 20),
                    label: const Text('Open the PDF')),
              )
            else
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Semantics(
                  button: true,
                  label: tr('Open photo'),
                  child: GestureDetector(
                    onTap: () => Navigator.of(context, rootNavigator: true)
                        .push(CupertinoPageRoute<void>(
                            fullscreenDialog: true,
                            builder: (_) =>
                                PhotoScreen(store: store, id: '$k'))),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: SizedBox(
                          height: 240,
                          child: StoredPhoto(
                              store: store, id: '$k', fit: BoxFit.cover)),
                    ),
                  ),
                ),
              ),
          const SizedBox(height: 14),
        ],
        if (_paths.containsKey(t['kind']))
          Section(children: [
            RowTile(
                title: 'Delete entry',
                destructive: true,
                onTap: () => _delete(context)),
          ]),
      ],
    );
  }
}

class StoredPhoto extends StatelessWidget {
  final BikeStore store;
  final String id;
  final BoxFit fit;
  const StoredPhoto(
      {super.key, required this.store, required this.id, required this.fit});

  @override
  Widget build(BuildContext context) => Image(
        image: MediaImage(store.api, id),
        fit: fit,
        loadingBuilder: (_, child, progress) => progress == null
            ? child
            : ColoredBox(
                color: context.palette.fill,
                child: const Center(child: CupertinoActivityIndicator())),
        errorBuilder: (_, __, ___) => ColoredBox(
            color: context.palette.fill,
            child: Center(
                child: Text('The photo could not be loaded',
                    style: TextStyle(color: context.palette.muted)))),
      );
}

class PhotoScreen extends StatelessWidget {
  final BikeStore store;
  final String id;
  const PhotoScreen({super.key, required this.store, required this.id});

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
            backgroundColor: Colors.black, foregroundColor: Colors.white),
        body: InteractiveViewer(
            maxScale: 6,
            child: SizedBox.expand(
                child: StoredPhoto(store: store, id: id, fit: BoxFit.contain))),
      );
}
