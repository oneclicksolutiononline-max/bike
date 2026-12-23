import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import '../l10n/app_localizations.dart';
import '../l10n/strings.dart';
import '../services/ocr_service.dart';
import '../state/bike_store.dart';
import '../theme.dart';
import '../utils.dart';
import 'camera_screen.dart';
import 'modals.dart';
import '../widgets/words.dart';
import '../l10n/tongue.dart';
import '../services/sync_engine.dart';
import 'package:uuid/uuid.dart';
import '../services/ai_consent.dart';
import '../layout.dart';
import 'plan_screens.dart' show allow;

const _docTypes = {
  'RC': 'Registration (RC)',
  'PUC': 'Pollution (PUC)',
  'INSURANCE': 'Insurance',
  'LICENSE': 'Driving licence',
  'INVOICE': 'Invoice',
  'WARRANTY': 'Warranty',
  'OTHER': 'Other',
};

Future<void> _pickDate(BuildContext context, TextEditingController ctrl,
    {required int daysAhead, bool futureOnly = false}) async {
  final now = DateTime.now();
  final d = await showDatePicker(
      context: context,
      initialDate:
          DateTime.tryParse(ctrl.text) ?? now.add(Duration(days: daysAhead)),
      firstDate: futureOnly ? now : DateTime(2015),
      lastDate: DateTime(now.year + 25));
  if (d != null) ctrl.text = Fmt.ymd(d);
}

/// Adds a document, or replaces [renew] with its renewed version.
Future<void> openDocumentSheet(BuildContext context, BikeStore store,
    {Map<String, dynamic>? renew}) async {
  final bike = store.bike;
  if (bike == null) return;
  if (!await allow(context, store.plans, 'documents') || !context.mounted) {
    return;
  }
  final l = AppLocalizations.of(context);
  var type = _docTypes.containsKey(renew?['doc_type'])
      ? renew!['doc_type'].toString()
      : (renew == null ? 'PUC' : 'OTHER');
  final title = TextEditingController(text: renew?['title']?.toString() ?? '');
  final number =
      TextEditingController(text: renew?['doc_number']?.toString() ?? '');
  final expiry = TextEditingController();
  final cost = TextEditingController();
  final entry = const Uuid().v4();
  String? fileKey;
  PendingFile? waiting;
  String? scanMsg;
  var busy = false;

  await showBikeSheet(
    context,
    renew == null ? 'Add document' : 'Renew ${renew['title']}',
    StatefulBuilder(builder: (ctx, setS) {
      Future<void> scan() async {
        await AiConsent.ask(ctx);
        if (!ctx.mounted) return;
        final f = await takePhoto(ctx, hint: 'Keep the whole paper in view');
        if (f == null || !ctx.mounted) return;
        setS(() => scanMsg = l.checkingDots);
        final paper = PendingFile(
            const Uuid().v4(), f.path, 'doc', bike['id']?.toString());
        final up = await store.api
            .upload(f, 'doc', bikeId: paper.bikeId, uploadId: paper.id);
        fileKey = up.ok ? '${up.data['key']}' : paper.token;
        waiting = up.ok ? null : paper;
        final res = await OcrService.scanDocument(f, store.api);
        if (_docTypes.containsKey(res.docType)) type = res.docType!;
        if (res.title != null) title.text = res.title!;
        if (res.docNumber != null) number.text = res.docNumber!;
        if (res.expiryDate != null) expiry.text = res.expiryDate!;
        if (res.amount != null) cost.text = res.amount!.toString();
        if (!ctx.mounted) return;
        setS(() => scanMsg = res.message);
      }

      Future<void> save() async {
        setS(() => busy = true);
        final r = await store.sync.submit(
            id: entry,
            type: 'document',
            path: '/api/documents',
            files: [
              if (waiting != null) waiting!
            ],
            body: {
              'bike_id': bike['id'],
              'doc_type': type,
              'title': title.text.trim().isEmpty
                  ? _docTypes[type]
                  : title.text.trim(),
              'doc_number': number.text.trim(),
              'expiry_date': expiry.text.isEmpty ? null : expiry.text,
              'cost': cost.text.trim().isEmpty
                  ? '0'
                  : AppStrings.normalizeDigits(cost.text.trim()),
              'file_key': fileKey,
              'renew_from_id': renew?['id'],
            });
        if (!ctx.mounted) return;
        if (r.ok) {
          Navigator.pop(ctx);
          store.refreshGarage();
          showSnack(
              context,
              r.kept
                  ? 'Saved on this phone. It will sync when you are online.'
                  : l.savedMsg);
        } else {
          setS(() => busy = false);
          showSnack(ctx, r.error, error: true);
        }
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OutlinedButton.icon(
              onPressed: busy ? null : scan,
              icon: const Icon(CupertinoIcons.doc_text_viewfinder, size: 20),
              label: const Text('Scan document')),
          if (scanMsg != null) ...[
            const SizedBox(height: 8),
            Text(scanMsg!,
                style: TextStyle(
                    fontSize: Type.caption, color: ctx.palette.muted)),
          ],
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            key: ValueKey(type),
            initialValue: type,
            isExpanded: true,
            decoration: InputDecoration(labelText: tr('Type')),
            items: [
              for (final e in _docTypes.entries)
                DropdownMenuItem(value: e.key, child: Text(e.value))
            ],
            onChanged: (v) => setS(() => type = v ?? 'OTHER'),
          ),
          const SizedBox(height: 10),
          TextField(
              controller: title,
              decoration: InputDecoration(labelText: tr('Name (optional)'))),
          const SizedBox(height: 10),
          TextField(
              controller: number,
              decoration: InputDecoration(labelText: tr('Document number'))),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: TextField(
                  controller: expiry,
                  readOnly: true,
                  decoration: InputDecoration(labelText: tr('Expiry date')),
                  onTap: () => _pickDate(ctx, expiry, daysAhead: 180)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                  controller: cost,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: tr('Cost (₹)'))),
            ),
          ]),
          const SizedBox(height: 14),
          FilledButton(
              onPressed: busy ? null : save,
              child: Text(busy ? l.savingDots : l.saveDocument)),
        ],
      );
    }),
  );
}

/// Adds a service reminder by date, by distance, or both.
Future<void> openServiceSheet(BuildContext context, BikeStore store) async {
  final entry = const Uuid().v4();
  final bike = store.bike;
  if (bike == null) return;
  if (!await allow(context, store.plans, 'reminders') || !context.mounted) {
    return;
  }
  final l = AppLocalizations.of(context);
  final title = TextEditingController();
  final date = TextEditingController();
  final km = TextEditingController();
  final everyDays = TextEditingController();
  final everyKm = TextEditingController();
  var busy = false;
  String? numOrNull(TextEditingController c) =>
      c.text.trim().isEmpty ? null : AppStrings.normalizeDigits(c.text.trim());

  await showBikeSheet(
    context,
    'Add service',
    StatefulBuilder(builder: (ctx, setS) {
      Future<void> save() async {
        if (title.text.trim().isEmpty) {
          showSnack(ctx, 'Enter a service name', error: true);
          return;
        }
        setS(() => busy = true);
        final r = await store.sync
            .submit(id: entry, type: 'service', path: '/api/services', body: {
          'bike_id': bike['id'],
          'title': title.text.trim(),
          'due_date': date.text.isEmpty ? null : date.text,
          'due_odo_km': numOrNull(km),
          'interval_days': numOrNull(everyDays),
          'interval_km': numOrNull(everyKm),
        });
        if (!ctx.mounted) return;
        if (r.ok) {
          Navigator.pop(ctx);
          store.refreshGarage();
          showSnack(
              context,
              r.kept
                  ? 'Saved on this phone. It will sync when you are online.'
                  : l.savedMsg);
        } else {
          setS(() => busy = false);
          showSnack(ctx, r.error, error: true);
        }
      }

      Widget number(TextEditingController c, String label) => Expanded(
          child: TextField(
              controller: c,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: tr(label))));

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
              controller: title,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                  labelText: tr('Service name'),
                  hintText: tr('Engine oil change'))),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: TextField(
                  controller: date,
                  readOnly: true,
                  decoration: InputDecoration(labelText: tr('Due date')),
                  onTap: () =>
                      _pickDate(ctx, date, daysAhead: 30, futureOnly: true)),
            ),
            const SizedBox(width: 10),
            number(km, 'Due at (km)'),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            number(everyDays, 'Repeat (days)'),
            const SizedBox(width: 10),
            number(everyKm, 'Repeat (km)'),
          ]),
          const SizedBox(height: 14),
          FilledButton(
              onPressed: busy ? null : save,
              child: Text(busy ? l.savingDots : l.saveReminder)),
        ],
      );
    }),
  );
}
