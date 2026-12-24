import 'dart:io';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:uuid/uuid.dart';
import '../api_client.dart';
import '../core/calc.dart';
import '../l10n/app_localizations.dart';
import '../l10n/strings.dart';
import 'studio_screen.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/ios_ui.dart';
import 'crop_screen.dart';
import 'camera_screen.dart';
import '../widgets/media_image.dart';
import '../widgets/words.dart';
import '../l10n/tongue.dart';
import '../services/consents.dart';
import '../services/studio.dart';
import '../services/sync_engine.dart';
import '../services/ai_consent.dart';

export '../widgets/ios_ui.dart' show showSnack;
import '../layout.dart';

const _uuid = Uuid();

/// Full-screen form above the tab bar. Close it from inside with its own
/// context.
Future<T?> showBikeSheet<T>(BuildContext context, String title, Widget child) {
  return Navigator.of(context, rootNavigator: true).push<T>(
    CupertinoPageRoute(
      fullscreenDialog: true,
      title: title,
      builder: (ctx) {
        final side = Room.of(ctx).side(Room.form);
        return Scaffold(
          backgroundColor: ctx.palette.bg,
          body: SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: IconButton(
                      tooltip: tr('Close'),
                      padding: const EdgeInsets.all(14),
                      onPressed: () => Navigator.pop(ctx),
                      icon: Icon(CupertinoIcons.xmark,
                          size: 22, color: ctx.palette.accent)),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(side, 0, side, 8),
                  child: Semantics(
                    header: true,
                    child: Text(title,
                        style: const TextStyle(
                            fontSize: Type.title,
                            letterSpacing: -1,
                            fontWeight: FontWeight.w700)),
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: EdgeInsets.fromLTRB(
                        side, 6, side, 20 + MediaQuery.paddingOf(ctx).bottom),
                    child: child,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

// ---------- Add / Edit Bike Modal (supports broken-meter GPS-only bikes!) ----------
Future<void> openBikeSheet(
  BuildContext context,
  BikeApi api, {
  Map<String, dynamic>? existing,
  required VoidCallback onSaved,
}) async {
  final isEdit = existing != null;
  final nameCtrl =
      TextEditingController(text: existing?['name']?.toString() ?? '');
  final regCtrl =
      TextEditingController(text: existing?['reg_number']?.toString() ?? '');
  final tankCtrl = TextEditingController(
    text: existing?['tank_capacity_ml'] != null
        ? ((existing!['tank_capacity_ml'] as num) / 1000).toString()
        : '',
  );
  final odoCtrl = TextEditingController(text: '');
  final expCtrl = TextEditingController(
      text: existing?['expected_mileage_kmpl']?.toString() ?? '');
  final priceCtrl = TextEditingController(
    text: existing?['default_fuel_price_paise'] != null
        ? ((existing!['default_fuel_price_paise'] as num) / 100)
            .toStringAsFixed(2)
        : '',
  );
  final vOdoCtrl = TextEditingController(
    text: existing?['virtual_odo_base_m'] != null
        ? ((existing!['virtual_odo_base_m'] as num) / 1000).toStringAsFixed(1)
        : '',
  );
  final brandCtrl =
      TextEditingController(text: existing?['brand']?.toString() ?? '');
  String distanceMode = existing?['distance_mode']?.toString() ?? 'gps_only';
  bool busy = false;

  final l = AppLocalizations.of(context);
  await showBikeSheet(
    context,
    isEdit ? l.editBikeTitle : l.addBikeBtn,
    StatefulBuilder(builder: (ctx, setS) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isEdit) ...[
            _BikePhoto(api: api, bike: existing, onSaved: onSaved),
            const SizedBox(height: 14),
          ],
          TextField(
              controller: nameCtrl,
              decoration: InputDecoration(labelText: tr(l.bikeNameLabel))),
          const SizedBox(height: 10),
          Text(l.distanceModeLabel,
              style: const TextStyle(
                  fontSize: Type.caption, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          AppSegmented<String>(
            options: {
              'gps_only': l.modeGpsShort,
              'both': l.modeBothShort,
              'odo_only': l.modeOdoShort
            },
            value: distanceMode,
            onChanged: (v) => setS(() => distanceMode = v),
          ),
          if (distanceMode == 'gps_only')
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(l.gpsOnlyHint,
                  style: TextStyle(
                      fontSize: Type.caption,
                      color: ctx.palette.accent,
                      fontWeight: FontWeight.w600)),
            ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
                child: TextField(
                    controller: regCtrl,
                    textCapitalization: TextCapitalization.characters,
                    decoration:
                        InputDecoration(labelText: tr(l.plateOptional)))),
            const SizedBox(width: 10),
            Expanded(
                child: TextField(
                    controller: tankCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: tr(l.tankSizeL)))),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
                child: TextField(
                    controller: expCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: tr(l.mileageKmpl)))),
            const SizedBox(width: 10),
            Expanded(
                child: TextField(
                    controller: priceCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration:
                        InputDecoration(labelText: tr(l.petrolRateLabel)))),
          ]),
          if (!isEdit && distanceMode != 'gps_only') ...[
            const SizedBox(height: 10),
            TextField(
                controller: odoCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: tr(l.openingOdo))),
          ],
          const SizedBox(height: 10),
          TextField(
              controller: vOdoCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: tr(l.virtualOdoBase))),
          const SizedBox(height: 10),
          TextField(
              controller: brandCtrl,
              decoration: InputDecoration(labelText: tr(l.brandOptional))),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    if (nameCtrl.text.trim().isEmpty) {
                      showSnack(ctx, l.enterBikeName, error: true);
                      return;
                    }
                    setS(() => busy = true);
                    final body = <String, dynamic>{
                      'name': nameCtrl.text.trim(),
                      'reg_number': regCtrl.text.trim(),
                      'tank_capacity_l':
                          AppStrings.normalizeDigits(tankCtrl.text.trim()),
                      'expected_mileage_kmpl':
                          AppStrings.normalizeDigits(expCtrl.text.trim()),
                      'default_fuel_price':
                          AppStrings.normalizeDigits(priceCtrl.text.trim()),
                      'virtual_odo_base_km':
                          AppStrings.normalizeDigits(vOdoCtrl.text.trim()),
                      'distance_mode': distanceMode,
                      'meter_working': distanceMode != 'gps_only',
                      'brand': brandCtrl.text.trim(),
                    };
                    if (!isEdit &&
                        distanceMode != 'gps_only' &&
                        odoCtrl.text.trim().isNotEmpty) {
                      body['initial_odo_km'] =
                          AppStrings.normalizeDigits(odoCtrl.text.trim());
                    }
                    final res = await api.send(isEdit ? 'PUT' : 'POST',
                        isEdit ? '/api/bikes/${existing['id']}' : '/api/bikes',
                        body: body);
                    if (!ctx.mounted) return;
                    if (res.ok) {
                      HapticFeedback.mediumImpact();
                      Navigator.pop(ctx);
                      onSaved();
                      showSnack(context, isEdit ? l.bikeUpdated : l.bikeAdded);
                    } else {
                      setS(() => busy = false);
                      showSnack(ctx, res.error, error: true);
                    }
                  },
            child: Text(
                busy ? l.savingDots : (isEdit ? l.saveChanges : l.saveBike)),
          ),
        ],
      );
    }),
  );
}

// ---------- Paid Ride Job Modal (Rapido / other work) ----------
Future<void> openJobSheet(
  BuildContext context,
  SyncEngine sync, {
  required String rideId,
  required double? mileageKmpl,
  required int? fuelPricePaise,
  required VoidCallback onSaved,
}) async {
  final entry = _uuid.v4();
  final fareCtrl = TextEditingController();
  final dedCtrl = TextEditingController(text: '0');
  final tipsCtrl = TextEditingController(text: '0');
  final parkCtrl = TextEditingController(text: '0');
  final tollCtrl = TextEditingController(text: '0');
  final pickupCtrl = TextEditingController(text: '0');
  final paidCtrl = TextEditingController(text: '0');
  final returnCtrl = TextEditingController(text: '0');
  final durMinCtrl = TextEditingController(text: '0');
  bool isNetPayout = false;
  bool busy = false;

  final l = AppLocalizations.of(context);
  await showBikeSheet(
    context,
    l.addPaidJobTitle,
    StatefulBuilder(builder: (ctx, setS) {
      final fareP = ((AppStrings.parseNum(fareCtrl.text) ?? 0) * 100).round();
      final econ = BikeCalc.computeJobEconomics(
        grossOrPayoutPaise: fareP,
        tipsPaise: ((AppStrings.parseNum(tipsCtrl.text) ?? 0) * 100).round(),
        deductionsPaise: isNetPayout
            ? 0
            : ((AppStrings.parseNum(dedCtrl.text) ?? 0) * 100).round(),
        tollsPaise: ((AppStrings.parseNum(tollCtrl.text) ?? 0) * 100).round(),
        parkingPaise: ((AppStrings.parseNum(parkCtrl.text) ?? 0) * 100).round(),
        pickupM: ((AppStrings.parseNum(pickupCtrl.text) ?? 0) * 1000).round(),
        paidM: ((AppStrings.parseNum(paidCtrl.text) ?? 0) * 1000).round(),
        emptyReturnM:
            ((AppStrings.parseNum(returnCtrl.text) ?? 0) * 1000).round(),
        durationSec: ((AppStrings.parseNum(durMinCtrl.text) ?? 0) * 60).round(),
        mileageKmpl: mileageKmpl,
        fuelPricePaisePerL: fuelPricePaise,
      );

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l.netPayoutToggle,
                style: const TextStyle(
                    fontSize: Type.small, fontWeight: FontWeight.w700)),
            value: isNetPayout,
            onChanged: (v) => setS(() => isNetPayout = v),
          ),
          Row(children: [
            Expanded(
                child: TextField(
                    controller: fareCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                        labelText: tr(isNetPayout
                            ? l.netPayoutLabel
                            : l.grossFareLabel)))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: dedCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: tr(l.feeDedLabel)))),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
                child: TextField(
                    controller: tipsCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration:
                        InputDecoration(labelText: tr(l.tipsExtraLabel)))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: parkCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration:
                        InputDecoration(labelText: tr(l.parkingLabel)))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: tollCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: tr(l.tollLabel)))),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
                child: TextField(
                    controller: pickupCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: tr(l.pickupKm)))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: paidCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: tr(l.paidKm)))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: returnCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: tr(l.returnKm)))),
          ]),
          const SizedBox(height: 8),
          TextField(
              controller: durMinCtrl,
              onChanged: (_) => setS(() {}),
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: tr(l.workDurationMin))),
          const SizedBox(height: 12),
          Callout(
            color: ctx.palette.success,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    '${l.liveKm}: ${Fmt.km(econ.workM)} km · ${l.estPetrol}: ${econ.estFuelCostPaise != null ? Fmt.rs(econ.estFuelCostPaise) : l.setMileage}',
                    style: const TextStyle(fontSize: Type.caption)),
                Text(
                    '${l.netEarnings}: ${Fmt.rs(econ.netEarningsPaise)}  (${econ.earnPerWorkKmPaise != null ? '${Fmt.rs(econ.earnPerWorkKmPaise)}/km' : '—'})',
                    style: TextStyle(
                        fontSize: Type.label,
                        fontWeight: FontWeight.w700,
                        color: ctx.palette.success)),
              ],
            ),
          ),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    setS(() => busy = true);
                    final res = await sync.submit(
                        id: entry,
                        type: 'job',
                        path: '/api/rides/$rideId/jobs',
                        body: {
                          'client_id': entry,
                          'platform': 'rapido',
                          'gross_fare':
                              AppStrings.normalizeDigits(fareCtrl.text.trim()),
                          'is_net_payout': isNetPayout,
                          'tips':
                              AppStrings.normalizeDigits(tipsCtrl.text.trim()),
                          'deductions': isNetPayout
                              ? '0'
                              : AppStrings.normalizeDigits(dedCtrl.text.trim()),
                          'parking':
                              AppStrings.normalizeDigits(parkCtrl.text.trim()),
                          'tolls':
                              AppStrings.normalizeDigits(tollCtrl.text.trim()),
                          'pickup_km': AppStrings.normalizeDigits(
                              pickupCtrl.text.trim()),
                          'paid_km':
                              AppStrings.normalizeDigits(paidCtrl.text.trim()),
                          'empty_return_km': AppStrings.normalizeDigits(
                              returnCtrl.text.trim()),
                          'duration_sec':
                              ((AppStrings.parseNum(durMinCtrl.text) ?? 0) * 60)
                                  .round(),
                        });
                    if (!ctx.mounted) return;
                    if (res.ok) {
                      Navigator.pop(ctx);
                      onSaved();
                      showSnack(
                          context,
                          res.kept
                              ? 'Saved on this phone. It will sync when you are online.'
                              : l.jobSaved);
                    } else {
                      setS(() => busy = false);
                      showSnack(ctx, res.error, error: true);
                    }
                  },
            child: Text(busy ? l.savingDots : l.saveJob),
          ),
        ],
      );
    }),
  );
}

// ---------- Quick Offer Calculator (standalone, never saved as ride) ----------
Future<void> openOfferCalculatorSheet(
  BuildContext context, {
  required double? mileageKmpl,
  required int? fuelPricePaise,
}) async {
  final fareCtrl = TextEditingController(text: '205');
  final pickupCtrl = TextEditingController(text: '3');
  final tripCtrl = TextEditingController(text: '25');
  final returnCtrl = TextEditingController(text: '2');
  final feeCtrl = TextEditingController(text: '10');
  final parkCtrl = TextEditingController(text: '5');
  final milCtrl =
      TextEditingController(text: mileageKmpl?.toStringAsFixed(1) ?? '50');
  final priceCtrl = TextEditingController(
      text: fuelPricePaise != null
          ? (fuelPricePaise / 100).toStringAsFixed(0)
          : '105');

  final l = AppLocalizations.of(context);
  await showBikeSheet(
    context,
    l.offerCalcTitle,
    StatefulBuilder(builder: (ctx, setS) {
      final econ = BikeCalc.computeJobEconomics(
        grossOrPayoutPaise:
            ((AppStrings.parseNum(fareCtrl.text) ?? 0) * 100).round(),
        deductionsPaise:
            ((AppStrings.parseNum(feeCtrl.text) ?? 0) * 100).round(),
        parkingPaise: ((AppStrings.parseNum(parkCtrl.text) ?? 0) * 100).round(),
        pickupM: ((AppStrings.parseNum(pickupCtrl.text) ?? 0) * 1000).round(),
        paidM: ((AppStrings.parseNum(tripCtrl.text) ?? 0) * 1000).round(),
        emptyReturnM:
            ((AppStrings.parseNum(returnCtrl.text) ?? 0) * 1000).round(),
        mileageKmpl: AppStrings.parseNum(milCtrl.text),
        fuelPricePaisePerL:
            ((AppStrings.parseNum(priceCtrl.text) ?? 0) * 100).round(),
      );
      final negative = (econ.netEarningsPaise ?? 0) < 0;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(
                child: TextField(
                    controller: fareCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration:
                        InputDecoration(labelText: tr(l.grossFareLabel)))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: feeCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: tr(l.feeDedLabel)))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: parkCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration:
                        InputDecoration(labelText: tr(l.parkingLabel)))),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
                child: TextField(
                    controller: pickupCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: tr(l.pickupKm)))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: tripCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: tr(l.paidKm)))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: returnCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: tr(l.returnKm)))),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
                child: TextField(
                    controller: milCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: tr(l.mileageKmpl)))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: priceCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration:
                        InputDecoration(labelText: tr(l.petrolRateLabel)))),
          ]),
          const SizedBox(height: 14),
          Callout(
            color: negative ? ctx.palette.danger : ctx.palette.success,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    '${l.liveKm}: ${Fmt.km(econ.workM)} km · ${l.estPetrol}: ${Fmt.litres(econ.estFuelMl)} L (${Fmt.rs(econ.estFuelCostPaise)})',
                    style: const TextStyle(fontSize: Type.caption)),
                const SizedBox(height: 4),
                Text(
                  '${l.netEarnings}: ${Fmt.rs(econ.netEarningsPaise)}',
                  style: TextStyle(
                      fontSize: Type.large,
                      fontWeight: FontWeight.w700,
                      color:
                          negative ? ctx.palette.danger : ctx.palette.success),
                ),
                Text(
                  '${econ.earnPerWorkKmPaise != null ? '${Fmt.rs(econ.earnPerWorkKmPaise)}/km' : '—'} · ${econ.earnPerPaidKmPaise != null ? 'Paid km: ${Fmt.rs(econ.earnPerPaidKmPaise)}/km' : '—'}',
                  style: const TextStyle(
                      fontSize: Type.caption, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ],
      );
    }),
  );
}

// ---------- Native Voice Input Sheet ----------
Future<void> openVoiceSheet(BuildContext context, BikeApi api,
    {required Function(Map<String, dynamic>) onParsed}) async {
  final speech = SpeechToText();
  final textCtrl = TextEditingController();
  bool listening = false;
  bool parsing = false;
  final l = AppLocalizations.of(context);

  await showBikeSheet(
    context,
    l.voiceSheetTitle,
    StatefulBuilder(builder: (ctx, setS) {
      Future<void> toggleMic() async {
        if (listening) {
          await speech.stop();
          setS(() => listening = false);
          return;
        }
        if (!await Consents.need('voice')) return;
        final ok = await speech.initialize();
        if (!ok) {
          if (ctx.mounted) showSnack(ctx, l.micDenied, error: true);
          return;
        }
        setS(() => listening = true);
        await speech.listen(
            listenOptions: SpeechListenOptions(localeId: Tongue.speech),
            onResult: (r) => setS(() => textCtrl.text = r.recognizedWords));
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: GestureDetector(
              onTap: toggleMic,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                width: 78,
                height: 78,
                decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: listening ? BikeColors.danger : BikeColors.primary),
                child: Icon(
                    listening
                        ? CupertinoIcons.stop_fill
                        : CupertinoIcons.mic_fill,
                    color: Colors.white,
                    size: 36),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(listening ? l.listeningTapStop : l.voiceHint,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: Type.caption)),
          const SizedBox(height: 12),
          TextField(
              controller: textCtrl,
              maxLines: 2,
              decoration: InputDecoration(hintText: tr(l.voiceTypeHint))),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: parsing
                ? null
                : () async {
                    final txt = textCtrl.text.trim();
                    if (txt.isEmpty) return;
                    setS(() => parsing = true);
                    final res =
                        await api.send('POST', '/api/ai/parse-voice', body: {
                      'transcript': txt,
                      'without_ai': await AiConsent.get() != true,
                    });
                    if (!ctx.mounted) return;
                    Navigator.pop(ctx);
                    if (res.ok && res.data['data'] is Map) {
                      onParsed(
                          Map<String, dynamic>.from(res.data['data'] as Map));
                    } else {
                      showSnack(context, res.error, error: true);
                    }
                  },
            child: Text(parsing ? l.parsingDots : l.fillFormAuto),
          ),
        ],
      );
    }),
  );
  await speech.stop();
}

// ---------- Add Stop Modal ----------
Future<void> openAddStopSheet(
  BuildContext context,
  SyncEngine sync, {
  required String rideId,
  double? lat,
  double? lng,
  required VoidCallback onSaved,
}) async {
  final entry = _uuid.v4();
  final nameCtrl = TextEditingController();
  final noteCtrl = TextEditingController();
  bool busy = false;
  final l = AppLocalizations.of(context);
  await showBikeSheet(
    context,
    l.addStop,
    StatefulBuilder(builder: (ctx, setS) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
              controller: nameCtrl,
              autofocus: true,
              decoration: InputDecoration(labelText: tr(l.stopPlaceName))),
          const SizedBox(height: 10),
          TextField(
              controller: noteCtrl,
              decoration: InputDecoration(labelText: tr(l.noteOptional))),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    if (nameCtrl.text.trim().isEmpty) {
                      showSnack(ctx, l.enterPlaceName, error: true);
                      return;
                    }
                    setS(() => busy = true);
                    final res = await sync.submit(
                        id: entry,
                        type: 'stop',
                        path: '/api/rides/$rideId/stop',
                        body: {
                          'time': DateTime.now().toUtc().toIso8601String(),
                          'name': nameCtrl.text.trim(),
                          'note': noteCtrl.text.trim(),
                          if (lat != null) 'lat': lat,
                          if (lng != null) 'lng': lng,
                        });
                    if (!ctx.mounted) return;
                    if (res.ok) {
                      HapticFeedback.mediumImpact();
                      Navigator.pop(ctx);
                      onSaved();
                      showSnack(
                          context,
                          res.kept
                              ? 'Saved on this phone. It will sync when you are online.'
                              : l.stopAdded);
                    } else {
                      setS(() => busy = false);
                      showSnack(ctx, res.error, error: true);
                    }
                  },
            child: Text(busy ? l.savingDots : l.saveStop),
          ),
        ],
      );
    }),
  );
}

/// The picture shown on Home: the standard one, or the owner's own bike.
class _BikePhoto extends StatefulWidget {
  final BikeApi api;
  final Map<String, dynamic> bike;
  final VoidCallback onSaved;
  const _BikePhoto(
      {required this.api, required this.bike, required this.onSaved});

  @override
  State<_BikePhoto> createState() => _BikePhotoState();
}

class _BikePhotoState extends State<_BikePhoto> {
  late String? _key = widget.bike['photo_key']?.toString();
  bool _busy = false;

  Future<bool> _save(Future<String?> Function() keyOf) async {
    setState(() => _busy = true);
    String? error;
    try {
      final key = await keyOf();
      final r = await widget.api.send('PUT', '/api/bikes/${widget.bike['id']}',
          body: {'photo_key': key});
      r.ok ? _key = key : error = r.error;
    } catch (_) {
      error = 'The photo could not be uploaded.';
    }
    if (!mounted) return false;
    setState(() => _busy = false);
    error == null ? widget.onSaved() : showSnack(context, error, error: true);
    return error == null;
  }

  Future<void> _pick() async {
    final f = await takePhoto(context, hint: 'Keep the whole bike in view');
    if (f == null || !mounted) return;
    final cut = await cropPhoto(context, f, ratio: 4 / 5, width: 1080);
    if (cut == null || !mounted) return;
    if (await _save(() =>
        widget.api.uploadFile(cut, 'bike', bikeId: '${widget.bike['id']}'))) {
      await _studio();
    }
  }

  /// The background is taken off, and the person decides on what they see.
  Future<void> _studio() async {
    if (_key == null || !mounted) return;
    await Navigator.of(context, rootNavigator: true).push<bool>(
        CupertinoPageRoute(
            title: 'Your bike in the studio',
            fullscreenDialog: true,
            builder: (_) => StudioScreen(api: widget.api, photo: _key!)));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => Row(children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Container(
            width: 104,
            height: 80,
            color: context.palette.surface,
            child: _busy
                ? const CupertinoActivityIndicator()
                : _key == null
                    ? Padding(
                        padding: const EdgeInsets.all(6),
                        child: Image.asset('assets/bike/bike.webp'))
                    : Image(
                        image: MediaImage(widget.api, _key!),
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) =>
                            Image.asset('assets/bike/bike.webp')),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Wrap(spacing: 4, children: [
            TextButton(
                onPressed: _busy ? null : _pick,
                child: Text(
                    _key == null ? 'Use my own bike photo' : 'Change photo')),
            if (_key != null && Platform.isAndroid)
              Studio.of(_key) == null
                  ? TextButton(
                      onPressed: _busy ? null : _studio,
                      child: const Text('Put it in the studio'))
                  : TextButton(
                      onPressed: () async {
                        await Studio.leave(_key!);
                        if (mounted) setState(() {});
                      },
                      child: const Text('Show the photo as it is')),
            if (_key != null)
              TextButton(
                  onPressed: _busy ? null : () => _save(() async => null),
                  child: const Text('Remove photo')),
          ]),
        ),
      ]);
}
