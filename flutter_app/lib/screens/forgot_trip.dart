import 'dart:async';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';
import '../l10n/tongue.dart';
import '../state/bike_store.dart';
import '../theme.dart';
import '../utils.dart';
import '../layout.dart';
import '../l10n/strings.dart';
import '../widgets/ios_ui.dart';
import '../widgets/words.dart';
import 'modals.dart' show showBikeSheet;
import 'profile_fields.dart' show PickField;

/// A trip that nobody started in the app. Only its kilometres are asked for;
/// petrol and cost follow from the mileage and the price of that day.
Future<void> openForgotTrip(BuildContext context, BikeStore store) =>
    showBikeSheet<void>(
        context, 'Forgot to start the trip?', _ForgotTrip(store: store));

class _ForgotTrip extends StatefulWidget {
  final BikeStore store;
  const _ForgotTrip({required this.store});

  @override
  State<_ForgotTrip> createState() => _ForgotTripState();
}

class _ForgotTripState extends State<_ForgotTrip> {
  static const _remarks = [
    'Forgot to start',
    'Phone was off',
    'Work',
    'Shopping'
  ];
  final _id = const Uuid().v4();
  final _km = TextEditingController();
  final _note = TextEditingController();

  /// Null for a trip that has just ended.
  DateTime? _day;
  bool _busy = false;

  BikeStore get store => widget.store;
  double? get _far {
    final v = AppStrings.parseNum(_km.text)?.toDouble();
    return v == null || v < .05 || v > 3000 ? null : v;
  }

  @override
  void dispose() {
    _km.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickDay() async {
    final now = DateTime.now();
    final d = await showDatePicker(
        context: context,
        initialDate: _day ?? now,
        firstDate: DateTime(now.year - 5),
        lastDate: now);
    if (d == null || !mounted) return;
    setState(() => _day = Fmt.ymd(d) == Fmt.ymd(now)
        ? null
        : DateTime(d.year, d.month, d.day, 12));
  }

  Future<void> _save() async {
    final km = _far;
    if (_busy) return;
    if (km == null) {
      return showSnack(context, 'Enter how many kilometres it was.',
          error: true);
    }
    setState(() => _busy = true);
    final r = await store.sync
        .submit(id: _id, type: 'trip_add', path: '/api/rides/add', body: {
      'bike_id': store.bikeId,
      'client_id': _id,
      'distance_km': km,
      'at': (_day ?? DateTime.now()).toUtc().toIso8601String(),
      'note': _note.text.trim(),
      'ride_purpose': store.lastPurpose,
    });
    if (!mounted) return;
    if (!r.ok) {
      setState(() => _busy = false);
      return showSnack(context, r.error, error: true);
    }
    unawaited(HapticFeedback.mediumImpact());
    final cost = (r.data['ride'] as Map?)?['est_fuel_cost_paise'] as num?;
    showSnack(
        context,
        r.kept
            ? 'Trip saved on this phone. It will sync by itself.'
            : cost == null
                ? 'Trip saved'
                : 'Trip saved: ${Fmt.km(km * 1000)} km, ${Fmt.rsWhole(cost)} petrol');
    Navigator.pop(context);
    unawaited(store.refresh());
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final km = _far, kmpl = store.mileageKmpl, price = store.fuelPricePaise;
    final ml =
        km == null || kmpl == null || kmpl <= 0 ? null : km / kmpl * 1000;
    final pace = kmpl == null
        ? ''
        : kmpl.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
    final left = km == null ? null : store.rangeAfter(km * 1000);
    Widget figure(String value, String label, {bool strong = false}) =>
        Expanded(
          child: Column(children: [
            FittedBox(
              child: Text(value,
                  style: TextStyle(
                      fontSize: Type.large,
                      letterSpacing: -.8,
                      fontWeight: FontWeight.w700,
                      color: strong ? p.accent : p.text,
                      fontFeatures: const [FontFeature.tabularFigures()])),
            ),
            const SizedBox(height: 2),
            Text(label,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: Type.small, color: p.muted)),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Enter how far it was. The rest is worked out for you.',
          style: TextStyle(fontSize: Type.body, height: 1.4, color: p.muted)),
      const SizedBox(height: 14),
      TextField(
          key: const ValueKey('forgot_km'),
          controller: _km,
          autofocus: true,
          onChanged: (_) => setState(() {}),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: const TextStyle(
              fontFamily: BikeTheme.fontFamily,
              fontFamilyFallback: BikeTheme.fontFamilyFallback,
              fontSize: 34,
              letterSpacing: -1.2,
              fontWeight: FontWeight.w700),
          decoration: InputDecoration(
              labelText: tr('Distance in km'),
              suffixText: 'km',
              suffixStyle: TextStyle(fontSize: Type.section, color: p.muted))),
      const SizedBox(height: 10),
      Semantics(
        liveRegion: true,
        child: Panel(
          margin: EdgeInsets.zero,
          padding: const EdgeInsets.fromLTRB(8, 15, 8, 13),
          child: Column(children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              figure(ml == null ? '—' : '${Fmt.litres(ml)} L', 'Petrol used'),
              figure(
                  ml == null || price == null
                      ? '—'
                      : Fmt.rsWhole((ml * price / 1000).round()),
                  'Petrol cost',
                  strong: true),
              if (_day == null)
                figure(left == null ? '—' : '${left.round()} km', 'Left after'),
            ]),
            const SizedBox(height: 11),
            Text(
                kmpl == null
                    ? 'Petrol is worked out once the mileage of your vehicle is known.'
                    : price == null
                        ? 'At $pace km a litre'
                        : 'At $pace km a litre and ${Fmt.rs(price)} per litre',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: Type.small, color: p.muted)),
          ]),
        ),
      ),
      const SizedBox(height: 10),
      TextField(
          key: const ValueKey('forgot_note'),
          controller: _note,
          maxLength: 200,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
              labelText: tr('Remark (optional)'), counterText: '')),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final r in _remarks)
          ActionChip(
              label: Text(r),
              onPressed: () => setState(() => _note.text = tr(r))),
      ]),
      const SizedBox(height: 10),
      PickField(
          label: 'When',
          value: _day == null
              ? tr('Today, just now')
              : Fmt.dayTitle(Fmt.ymd(_day!)),
          icon: CupertinoIcons.calendar,
          onTap: _pickDay),
      const SizedBox(height: 16),
      FilledButton(
          onPressed: _busy ? null : _save,
          child: Text(_busy ? 'Saving' : 'Save trip')),
    ]);
  }
}
