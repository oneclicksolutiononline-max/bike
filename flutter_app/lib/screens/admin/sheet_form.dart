import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import '../../l10n/tongue.dart';
import '../../layout.dart';
import '../../theme.dart';
import '../../utils.dart';
import '../../widgets/words.dart';
import '../modals.dart' show showBikeSheet;

/// A sheet with fields that is built again as they change.
Future<T?> showSheetForm<T>(BuildContext context, String title,
        List<Widget> Function(BuildContext, StateSetter) fields) =>
    showBikeSheet<T>(
      context,
      title,
      StatefulBuilder(
          builder: (ctx, setS) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: fields(ctx, setS))),
    );

class SheetField extends StatelessWidget {
  final TextEditingController c;
  final String label;
  final bool number;
  final int lines;
  final VoidCallback? onChanged;
  const SheetField(this.c, this.label,
      {super.key, this.number = false, this.lines = 1, this.onChanged});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
            controller: c,
            minLines: 1,
            maxLines: lines,
            keyboardType: number
                ? const TextInputType.numberWithOptions(decimal: true)
                : lines > 1
                    ? TextInputType.multiline
                    : null,
            onChanged: (_) => onChanged?.call(),
            decoration: InputDecoration(labelText: tr(label))),
      );
}

/// One of several, as a row of chips.
class SheetChoice<T> extends StatelessWidget {
  final String label;
  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onChanged;
  const SheetChoice(
      {super.key,
      required this.label,
      required this.options,
      required this.value,
      required this.onChanged});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label,
              style: TextStyle(
                  fontSize: Type.small, color: context.palette.muted)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final e in options.entries)
              ChoiceChip(
                  label: Text(e.value),
                  selected: e.key == value,
                  showCheckmark: false,
                  selectedColor: BikeColors.primary.withValues(alpha: .28),
                  onSelected: (_) => onChanged(e.key)),
          ]),
        ]),
      );
}

/// A day, chosen from the calendar.
class SheetDay extends StatelessWidget {
  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  const SheetDay(
      {super.key,
      required this.label,
      required this.value,
      required this.onChanged});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: OutlinedButton(
          onPressed: () async {
            final d = await showDatePicker(
                context: context,
                initialDate: DateTime.parse(value),
                firstDate: DateTime(2020),
                lastDate: DateTime(2100));
            if (d != null) onChanged(Fmt.ymd(d));
          },
          child: Row(children: [
            Expanded(child: Text(label)),
            Text(Fmt.date(value)),
            const SizedBox(width: 8),
            Icon(CupertinoIcons.calendar,
                size: 18, color: context.palette.muted),
          ]),
        ),
      );
}

/// Rupees or dollars typed by hand as whole paise or cents; null when it is
/// not an amount.
int? toMinor(String text) {
  final t = text.replaceAll(RegExp(r'[₹$,\s]'), '');
  final m = RegExp(r'^(-?)(\d{1,9})(?:\.(\d{1,2}))?$').firstMatch(t);
  if (m == null) return null;
  final v = int.parse(m[2]!) * 100 + int.parse((m[3] ?? '0').padRight(2, '0'));
  return m[1] == '-' ? -v : v;
}
