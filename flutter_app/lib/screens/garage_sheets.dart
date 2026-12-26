import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import '../l10n/app_localizations.dart';
import '../l10n/strings.dart';
import '../state/bike_store.dart';
import '../utils.dart';
import 'modals.dart';
import '../widgets/words.dart';
import '../l10n/tongue.dart';
import 'package:uuid/uuid.dart';
import 'plan_screens.dart' show allow;

Future<void> pickDay(BuildContext context, TextEditingController ctrl,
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
                      pickDay(ctx, date, daysAhead: 30, futureOnly: true)),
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
