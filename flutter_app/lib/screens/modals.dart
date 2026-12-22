import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:uuid/uuid.dart';
import '../api_client.dart';
import '../core/calc.dart';
import '../l10n/app_localizations.dart';
import '../l10n/strings.dart';
import '../services/ocr_service.dart';
import '../services/sync_engine.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/ios_ui.dart';

export '../widgets/ios_ui.dart' show showSnack;

const _uuid = Uuid();

/// Bottom sheet above the tab bar. Close it from inside with its own context.
Future<T?> showBikeSheet<T>(BuildContext context, String title, Widget child) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    useRootNavigator: true,
    backgroundColor: context.palette.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 36,
            height: 5,
            margin: const EdgeInsets.only(top: 8),
            decoration: BoxDecoration(
                color: ctx.palette.muted.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(99)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 12, 6),
            child: Row(
              children: [
                Expanded(
                    child: Text(title,
                        style: const TextStyle(
                            fontSize: 21,
                            letterSpacing: -0.6,
                            fontWeight: FontWeight.w700))),
                IconButton(
                    tooltip: 'Close',
                    style: IconButton.styleFrom(
                        backgroundColor: ctx.palette.fill,
                        minimumSize: const Size(32, 32),
                        padding: EdgeInsets.zero),
                    onPressed: () => Navigator.pop(ctx),
                    icon: Icon(CupertinoIcons.xmark,
                        size: 15, color: ctx.palette.muted)),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(
                  20, 8, 20, 20 + MediaQuery.paddingOf(ctx).bottom),
              child: child,
            ),
          ),
        ],
      ),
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
          TextField(
              controller: nameCtrl,
              decoration: InputDecoration(labelText: l.bikeNameLabel)),
          const SizedBox(height: 10),
          Text(l.distanceModeLabel,
              style:
                  const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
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
                      fontSize: 12,
                      color: ctx.palette.accent,
                      fontWeight: FontWeight.w600)),
            ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
                child: TextField(
                    controller: regCtrl,
                    textCapitalization: TextCapitalization.characters,
                    decoration: InputDecoration(labelText: l.plateOptional))),
            const SizedBox(width: 10),
            Expanded(
                child: TextField(
                    controller: tankCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: l.tankSizeL))),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
                child: TextField(
                    controller: expCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: l.mileageKmpl))),
            const SizedBox(width: 10),
            Expanded(
                child: TextField(
                    controller: priceCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: l.petrolRateLabel))),
          ]),
          if (!isEdit && distanceMode != 'gps_only') ...[
            const SizedBox(height: 10),
            TextField(
                controller: odoCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: l.openingOdo)),
          ],
          const SizedBox(height: 10),
          TextField(
              controller: vOdoCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: l.virtualOdoBase)),
          const SizedBox(height: 10),
          TextField(
              controller: brandCtrl,
              decoration: InputDecoration(labelText: l.brandOptional)),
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

// ---------- Start Ride Config Result ----------
class StartRideSelection {
  final String purpose;
  final String distanceMode;
  final int? startOdoM;
  final String? destination;
  final String? note;
  final String? photoKey;
  final String? serverRideId;
  final String clientRideId;
  final bool offlineQueued;

  StartRideSelection({
    required this.purpose,
    required this.distanceMode,
    this.startOdoM,
    this.destination,
    this.note,
    this.photoKey,
    this.serverRideId,
    required this.clientRideId,
    this.offlineQueued = false,
  });
}

// ---------- Start / Rollover / End Ride Modal ----------
Future<StartRideSelection?> openStartRideSheet(
  BuildContext context,
  BikeApi api, {
  required SyncEngine sync,
  required Map<String, dynamic> bike,
  required num? latestOdoM,
  required String defaultMode,
  required String defaultPurpose,
  String? prefilledDestination,
  Map<String, dynamic>? prefill,
}) async {
  final odoCtrl =
      TextEditingController(text: prefill?['odo_km']?.toString() ?? '');
  final placeCtrl = TextEditingController(
      text: prefilledDestination ?? prefill?['place']?.toString() ?? '');
  final noteCtrl =
      TextEditingController(text: prefill?['note']?.toString() ?? '');
  String mode = ['gps_only', 'odo_only', 'both'].contains(defaultMode)
      ? defaultMode
      : 'gps_only';
  String purpose = ['personal', 'rapido', 'other_work'].contains(defaultPurpose)
      ? defaultPurpose
      : 'personal';
  final picker = ImagePicker();
  String? photoKey;
  File? pickedFile;
  String? ocrMsg;
  bool busy = false;
  bool scanning = false;
  StartRideSelection? outcome;

  final l = AppLocalizations.of(context);
  await showBikeSheet(
    context,
    l.startRide,
    StatefulBuilder(builder: (ctx, setS) {
      Future<void> capture(ImageSource src) async {
        final x = await picker.pickImage(
            source: src, maxWidth: 1280, imageQuality: 78);
        if (x == null) return;
        final file = File(x.path);
        setS(() {
          pickedFile = file;
          scanning = true;
          ocrMsg = l.checkingDots;
        });
        final ocr = await OcrService.scanMeter(file, api);
        if (ocr.odoKm != null) odoCtrl.text = ocr.odoKm!.toStringAsFixed(1);
        try {
          photoKey = await api.uploadFile(file, 'meter',
              bikeId: bike['id']?.toString());
        } catch (_) {}
        if (!ctx.mounted) return;
        setS(() {
          scanning = false;
          ocrMsg = ocr.message;
        });
      }

      Future<void> submit({String rolloverMode = 'auto'}) async {
        final odoNorm = AppStrings.normalizeDigits(odoCtrl.text.trim());
        if (mode == 'odo_only' && odoNorm.isEmpty) {
          showSnack(ctx, l.enterOpeningOdo, error: true);
          return;
        }
        setS(() => busy = true);
        final clientRideId = 'cride_${_uuid.v4()}';
        final odoDouble = odoNorm.isNotEmpty ? double.tryParse(odoNorm) : null;
        final odoM = odoDouble != null ? (odoDouble * 1000).round() : null;
        final payload = <String, dynamic>{
          'bike_id': bike['id'],
          'client_ride_id': clientRideId,
          'distance_mode': mode,
          'ride_purpose': purpose,
          if (odoNorm.isNotEmpty) 'odo_km': odoNorm,
          'place': placeCtrl.text.trim(),
          'note': noteCtrl.text.trim(),
          'photo_key': photoKey,
          'source': ocrMsg != null ? 'ocr' : 'manual',
          'mode': rolloverMode,
        };

        final res = await api.send('POST', '/api/rides/start',
            body: payload, idemKey: clientRideId);
        if (!ctx.mounted) return;

        if (res.status == 409 && res.data['needs_rollover_confirm'] == true) {
          setS(() => busy = false);
          final info = res.data;
          final choice = await showBikeSheet<String>(
            ctx,
            l.closePrevTitle,
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${Fmt.date(info['open_ride']?['business_date']?.toString())}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 16),
                FilledButton(
                    onPressed: () => Navigator.pop(ctx, 'rollover'),
                    child: Text(l.closePrevBtn)),
                const SizedBox(height: 8),
                OutlinedButton(
                    onPressed: () => Navigator.pop(ctx, 'keep_open'),
                    child: Text(l.sameRideOvernight)),
              ],
            ),
          );
          if (choice != null) await submit(rolloverMode: choice);
          return;
        }

        if (res.ok) {
          HapticFeedback.mediumImpact();
          outcome = StartRideSelection(
            purpose: purpose,
            distanceMode: mode,
            startOdoM: odoM,
            destination:
                placeCtrl.text.trim().isEmpty ? null : placeCtrl.text.trim(),
            note: noteCtrl.text.trim().isEmpty ? null : noteCtrl.text.trim(),
            photoKey: photoKey,
            serverRideId: res.data['ride']?['id']?.toString(),
            clientRideId: clientRideId,
          );
          Navigator.pop(ctx);
        } else if (res.isOffline) {
          // Offline-first: queue mutation & start locally right away!
          await sync.enqueue(
            entityType: 'ride_start',
            entityId: clientRideId,
            method: 'POST',
            path: '/api/rides/start',
            body: payload,
          );
          outcome = StartRideSelection(
            purpose: purpose,
            distanceMode: mode,
            startOdoM: odoM,
            destination:
                placeCtrl.text.trim().isEmpty ? null : placeCtrl.text.trim(),
            note: noteCtrl.text.trim().isEmpty ? null : noteCtrl.text.trim(),
            photoKey: photoKey,
            clientRideId: clientRideId,
            offlineQueued: true,
          );
          if (ctx.mounted) Navigator.pop(ctx);
        } else {
          setS(() => busy = false);
          showSnack(ctx, res.error, error: true);
        }
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l.purposeLabel,
              style:
                  const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          AppSegmented<String>(
            options: {
              'personal': l.purposePersonal,
              'rapido': l.purposeRapido,
              'other_work': l.workShort
            },
            value: purpose,
            onChanged: (v) => setS(() => purpose = v),
          ),
          const SizedBox(height: 12),
          Text(l.distanceModeLabel,
              style:
                  const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          AppSegmented<String>(
            options: {
              'gps_only': l.modeGpsShort,
              'both': l.modeBothShort,
              'odo_only': l.modeOdoShort
            },
            value: mode,
            onChanged: (v) => setS(() => mode = v),
          ),
          if (mode != 'gps_only') ...[
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed:
                      scanning ? null : () => capture(ImageSource.camera),
                  icon: const Icon(CupertinoIcons.camera_fill),
                  label: Text(l.scanMeter),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: scanning ? null : () => capture(ImageSource.gallery),
                icon: const Icon(CupertinoIcons.photo),
                label: Text(l.gallery),
              ),
            ]),
            if (pickedFile != null) ...[
              const SizedBox(height: 10),
              ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Image.file(pickedFile!,
                      height: 110, width: double.infinity, fit: BoxFit.cover)),
            ],
            if (ocrMsg != null) ...[
              const SizedBox(height: 6),
              Text(ocrMsg!,
                  style: TextStyle(
                      fontSize: 12,
                      color: ctx.palette.accent,
                      fontWeight: FontWeight.w600)),
            ],
            const SizedBox(height: 10),
            TextField(
              controller: odoCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
              textAlign: TextAlign.center,
              decoration: InputDecoration(
                  labelText: latestOdoM != null
                      ? 'Odometer (last ${Fmt.km(latestOdoM)} km)'
                      : 'Odometer (km)'),
            ),
          ],
          const SizedBox(height: 10),
          TextField(
              controller: placeCtrl,
              decoration: InputDecoration(labelText: l.destNameOptional)),
          const SizedBox(height: 10),
          TextField(
              controller: noteCtrl,
              decoration: InputDecoration(labelText: l.noteOptional)),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: busy ? null : () => submit(),
            child: Text(busy
                ? l.startingDots
                : (mode == 'gps_only' ? l.startGpsRide : l.confirmStartRide)),
          ),
        ],
      );
    }),
  );
  return outcome;
}

// ---------- End / Finish Review Modal (handles GPS-only, Odo-only, and Both!) ----------
Future<bool> openEndRideReviewSheet(
  BuildContext context,
  BikeApi api, {
  required SyncEngine sync,
  required Map<String, dynamic> bike,
  required Map<String, dynamic> openRide,
  required double gpsDistanceM,
  required int elapsedSec,
  required int movingSec,
  required int pausedSec,
  required int gapCount,
  required String distanceMode,
  double? mileageKmpl,
  int? fuelPricePaise,
}) async {
  final odoCtrl = TextEditingController();
  final placeCtrl =
      TextEditingController(text: openRide['end_place']?.toString() ?? '');
  final manualKmCtrl =
      TextEditingController(text: (gpsDistanceM / 1000.0).toStringAsFixed(2));
  String sourceChoice = distanceMode == 'gps_only' ? 'gps' : 'odo';
  bool busy = false;
  bool closed = false;

  final l = AppLocalizations.of(context);
  await showBikeSheet(
    context,
    l.reviewEndRideTitle,
    StatefulBuilder(builder: (ctx, setS) {
      final odoVal = AppStrings.parseNum(odoCtrl.text);
      final startOdoM = (openRide['start_odo_m'] as num?)?.toInt();
      final odoDistM = (odoVal != null && startOdoM != null)
          ? ((odoVal * 1000).round() - startOdoM)
          : null;
      final selectedDistM = sourceChoice == 'manual_review'
          ? ((AppStrings.parseNum(manualKmCtrl.text) ?? 0) * 1000).round()
          : (sourceChoice == 'odo' && odoDistM != null
              ? odoDistM
              : gpsDistanceM.round());
      final fuelEst = BikeCalc.estimateFuelForDistance(
        distanceM: selectedDistM,
        mileageKmpl: mileageKmpl,
        fuelPricePaisePerL: fuelPricePaise,
      );

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Callout(
            color: ctx.palette.accent,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${l.gpsDistance}: ${Fmt.km2(gpsDistanceM)} km',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                if (openRide['planned_distance_m'] != null)
                  Text(
                      '${l.plannedDistance}: ${Fmt.km2(openRide['planned_distance_m'])} km',
                      style: const TextStyle(fontSize: 12.5)),
                Text(
                    '${l.elapsedTime} ${Fmt.duration(elapsedSec)} · ${l.movingTime} ${Fmt.duration(movingSec)} · ${l.gpsGaps}: $gapCount',
                    style: const TextStyle(fontSize: 12)),
                const SizedBox(height: 4),
                Text(
                  '${l.estPetrol}: ${fuelEst.fuelMl != null ? '${Fmt.litres(fuelEst.fuelMl)} L (${Fmt.rs(fuelEst.fuelCostPaise)})' : '${l.setMileage} / ${l.setFuelPrice}'}',
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: ctx.palette.accent),
                ),
              ],
            ),
          ),
          if (distanceMode != 'gps_only') ...[
            const SizedBox(height: 12),
            TextField(
              controller: odoCtrl,
              onChanged: (_) => setS(() {}),
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: startOdoM != null
                    ? 'Odometer (last ${Fmt.km(startOdoM)} km)'
                    : 'Odometer (km)',
              ),
            ),
            if (odoDistM != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '${l.odoDistance}: ${Fmt.km2(odoDistM)} km vs GPS: ${Fmt.km2(gpsDistanceM)} km (${Fmt.km2((gpsDistanceM - odoDistM).abs())} km)',
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
            const SizedBox(height: 10),
            AppSegmented<String>(
              options: {
                'odo': l.modeOdoShort,
                'gps': 'GPS',
                'manual_review': 'Manual'
              },
              value: sourceChoice,
              onChanged: (v) => setS(() => sourceChoice = v),
            ),
          ],
          if (sourceChoice == 'manual_review' ||
              (distanceMode == 'gps_only' && gpsDistanceM == 0)) ...[
            const SizedBox(height: 10),
            TextField(
              controller: manualKmCtrl,
              onChanged: (_) => setS(() {}),
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: l.liveKm),
            ),
          ],
          const SizedBox(height: 10),
          TextField(
              controller: placeCtrl,
              decoration: InputDecoration(labelText: l.destNameOptional)),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    setS(() => busy = true);
                    final rideId = openRide['id']?.toString() ?? '';
                    final body = <String, dynamic>{
                      if (odoCtrl.text.trim().isNotEmpty)
                        'odo_km':
                            AppStrings.normalizeDigits(odoCtrl.text.trim()),
                      'gps_distance_m': gpsDistanceM.round(),
                      'distance_source': sourceChoice,
                      if (sourceChoice == 'manual_review')
                        'manual_distance_km': AppStrings.normalizeDigits(
                            manualKmCtrl.text.trim()),
                      'elapsed_sec': elapsedSec,
                      'moving_sec': movingSec,
                      'paused_sec': pausedSec,
                      'gap_count': gapCount,
                      'place': placeCtrl.text.trim(),
                    };
                    final res = await api.send(
                        'POST', '/api/rides/$rideId/close',
                        body: body, idemKey: 'close_$rideId');
                    if (!ctx.mounted) return;
                    if (res.ok) {
                      closed = true;
                      Navigator.pop(ctx);
                      showSnack(context,
                          '${l.endRide} (${Fmt.km2(res.data['distance_m'])} km)');
                    } else if (res.isOffline) {
                      await sync.enqueue(
                        entityType: 'ride_close',
                        entityId: rideId,
                        method: 'POST',
                        path: '/api/rides/$rideId/close',
                        body: body,
                      );
                      closed = true;
                      if (ctx.mounted) {
                        Navigator.pop(ctx);
                        showSnack(context, l.savedOnPhone);
                      }
                    } else {
                      setS(() => busy = false);
                      showSnack(ctx, res.error, error: true);
                    }
                  },
            child: Text(busy ? l.savingDots : l.saveEndRide),
          ),
        ],
      );
    }),
  );
  return closed;
}

// ---------- Add Fuel Modal (nullable ODO for GPS-only + 3 photos) ----------
Future<void> openFuelSheet(
  BuildContext context,
  BikeApi api, {
  required Map<String, dynamic> bike,
  required num? latestOdoM,
  Map<String, dynamic>? prefill,
  required VoidCallback onSaved,
}) async {
  final isGpsOnly =
      bike['distance_mode'] == 'gps_only' || bike['meter_working'] == 0;
  final odoCtrl = TextEditingController(
      text: prefill?['odo_km']?.toString() ??
          (latestOdoM != null ? (latestOdoM / 1000).toStringAsFixed(1) : ''));
  final qtyCtrl =
      TextEditingController(text: prefill?['qty_l']?.toString() ?? '');
  final rateCtrl = TextEditingController(
      text: prefill?['rate']?.toString() ??
          (bike['default_fuel_price_paise'] != null
              ? ((bike['default_fuel_price_paise'] as num) / 100)
                  .toStringAsFixed(2)
              : ''));
  final amtCtrl =
      TextEditingController(text: prefill?['amount']?.toString() ?? '');
  final pumpCtrl =
      TextEditingController(text: prefill?['place']?.toString() ?? '');
  bool isFull = prefill?['is_full_tank'] == true;
  bool busy = false;
  final keys = <String, String?>{'meter': null, 'pump': null, 'receipt': null};
  final files = <String, File?>{'meter': null, 'pump': null, 'receipt': null};
  String? statusMsg;
  final picker = ImagePicker();

  final vRes = await api.get('/api/vendors?type=pump');
  final pumps = (vRes.data['vendors'] as List?) ?? [];

  if (!context.mounted) return;
  final l = AppLocalizations.of(context);
  await showBikeSheet(
    context,
    l.addFuel,
    StatefulBuilder(builder: (ctx, setS) {
      void recalc() {
        final q = AppStrings.parseNum(qtyCtrl.text) ?? 0;
        final r = AppStrings.parseNum(rateCtrl.text) ?? 0;
        if (q > 0 && r > 0) amtCtrl.text = (q * r).toStringAsFixed(2);
      }

      Future<void> pickSlot(String slot, String label) async {
        final x = await picker.pickImage(
            source: ImageSource.camera, maxWidth: 1280, imageQuality: 78);
        if (x == null) return;
        final f = File(x.path);
        setS(() {
          files[slot] = f;
          statusMsg = l.checkingDots;
        });
        try {
          keys[slot] =
              await api.uploadFile(f, slot, bikeId: bike['id']?.toString());
        } catch (_) {}
        final ocr = slot == 'meter'
            ? await OcrService.scanMeter(f, api)
            : await OcrService.scanFuelPhoto(f, api, slot);
        if (ocr.odoKm != null) odoCtrl.text = ocr.odoKm!.toStringAsFixed(1);
        if (ocr.qtyL != null) qtyCtrl.text = ocr.qtyL!.toStringAsFixed(2);
        if (ocr.rate != null) rateCtrl.text = ocr.rate!.toStringAsFixed(2);
        if (ocr.amount != null) amtCtrl.text = ocr.amount!.toStringAsFixed(2);
        if (ocr.vendorName != null) pumpCtrl.text = ocr.vendorName!;
        if (!ctx.mounted) return;
        setS(() => statusMsg = ocr.message);
      }

      Widget slotTile(String slot, String label) {
        final f = files[slot];
        return Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => pickSlot(slot, label),
            child: Container(
              height: 78,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                    color: f != null
                        ? BikeColors.success
                        : Colors.grey.withValues(alpha: 0.4),
                    width: 1.4),
                image: f != null
                    ? DecorationImage(image: FileImage(f), fit: BoxFit.cover)
                    : null,
              ),
              child: f == null
                  ? Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                          const Icon(CupertinoIcons.camera, size: 22),
                          const SizedBox(height: 3),
                          Text(label,
                              style: const TextStyle(
                                  fontSize: 11.5, fontWeight: FontWeight.w600)),
                        ])
                  : Align(
                      alignment: Alignment.bottomCenter,
                      child: Container(
                          width: double.infinity,
                          color: Colors.black54,
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(label,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 10.5))),
                    ),
            ),
          ),
        );
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            slotTile('meter', l.modeOdoShort),
            const SizedBox(width: 8),
            slotTile('pump', 'Pump'),
            const SizedBox(width: 8),
            slotTile('receipt', 'Slip'),
          ]),
          if (statusMsg != null) ...[
            const SizedBox(height: 8),
            Text(statusMsg!,
                style: TextStyle(
                    fontSize: 12,
                    color: ctx.palette.accent,
                    fontWeight: FontWeight.w600)),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: odoCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
                labelText: isGpsOnly ? l.gpsOnlyHint : 'Odometer (km)'),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
                child: TextField(
                    controller: qtyCtrl,
                    onChanged: (_) => recalc(),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: 'Qty (L)'))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: rateCtrl,
                    onChanged: (_) => recalc(),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: l.petrolRateLabel))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: amtCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: 'Amount ₹'))),
          ]),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l.fullTankTitle,
                style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(l.fullTankSub, style: const TextStyle(fontSize: 12)),
            value: isFull,
            onChanged: (v) => setS(() => isFull = v),
          ),
          TextField(
              controller: pumpCtrl,
              decoration: InputDecoration(labelText: l.pumpNameLabel)),
          if (pumps.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
                spacing: 6,
                children: pumps
                    .take(5)
                    .map((p) => ActionChip(
                        label: Text('${p['name']}'),
                        onPressed: () => pumpCtrl.text = '${p['name']}'))
                    .toList()),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    setS(() => busy = true);
                    final res = await api.send('POST', '/api/fuel', body: {
                      'bike_id': bike['id'],
                      'client_id': 'fuel_${_uuid.v4()}',
                      if (odoCtrl.text.trim().isNotEmpty)
                        'odo_km':
                            AppStrings.normalizeDigits(odoCtrl.text.trim()),
                      'qty_l': AppStrings.normalizeDigits(qtyCtrl.text.trim()),
                      'rate': AppStrings.normalizeDigits(rateCtrl.text.trim()),
                      'amount': AppStrings.normalizeDigits(amtCtrl.text.trim()),
                      'is_full_tank': isFull,
                      'pump_name': pumpCtrl.text.trim(),
                      'meter_photo_key': keys['meter'],
                      'pump_photo_key': keys['pump'],
                      'receipt_photo_key': keys['receipt'],
                    });
                    if (!ctx.mounted) return;
                    if (res.ok) {
                      HapticFeedback.mediumImpact();
                      Navigator.pop(ctx);
                      onSaved();
                      showSnack(context, l.fuelSaved);
                    } else {
                      setS(() => busy = false);
                      showSnack(ctx, res.error, error: true);
                    }
                  },
            child: Text(busy ? l.savingDots : l.saveFuel),
          ),
        ],
      );
    }),
  );
}

// ---------- Paid Ride Job Modal (Rapido / other work) ----------
Future<void> openJobSheet(
  BuildContext context,
  BikeApi api, {
  required String rideId,
  required double? mileageKmpl,
  required int? fuelPricePaise,
  required VoidCallback onSaved,
}) async {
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
                    fontSize: 13.5, fontWeight: FontWeight.w700)),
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
                        labelText: isNetPayout
                            ? l.netPayoutLabel
                            : l.grossFareLabel))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: dedCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: l.feeDedLabel))),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
                child: TextField(
                    controller: tipsCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: l.tipsExtraLabel))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: parkCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: l.parkingLabel))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: tollCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: l.tollLabel))),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
                child: TextField(
                    controller: pickupCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: l.pickupKm))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: paidCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: l.paidKm))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: returnCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: l.returnKm))),
          ]),
          const SizedBox(height: 8),
          TextField(
              controller: durMinCtrl,
              onChanged: (_) => setS(() {}),
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: l.workDurationMin)),
          const SizedBox(height: 12),
          Callout(
            color: ctx.palette.success,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    '${l.liveKm}: ${Fmt.km(econ.workM)} km · ${l.estPetrol}: ${econ.estFuelCostPaise != null ? Fmt.rs(econ.estFuelCostPaise) : l.setMileage}',
                    style: const TextStyle(fontSize: 12.5)),
                Text(
                    '${l.netEarnings}: ${Fmt.rs(econ.netEarningsPaise)}  (${econ.earnPerWorkKmPaise != null ? '${Fmt.rs(econ.earnPerWorkKmPaise)}/km' : '—'})',
                    style: TextStyle(
                        fontSize: 15,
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
                    final res = await api
                        .send('POST', '/api/rides/$rideId/jobs', body: {
                      'client_id': 'job_${_uuid.v4()}',
                      'platform': 'rapido',
                      'gross_fare':
                          AppStrings.normalizeDigits(fareCtrl.text.trim()),
                      'is_net_payout': isNetPayout,
                      'tips': AppStrings.normalizeDigits(tipsCtrl.text.trim()),
                      'deductions': isNetPayout
                          ? '0'
                          : AppStrings.normalizeDigits(dedCtrl.text.trim()),
                      'parking':
                          AppStrings.normalizeDigits(parkCtrl.text.trim()),
                      'tolls': AppStrings.normalizeDigits(tollCtrl.text.trim()),
                      'pickup_km':
                          AppStrings.normalizeDigits(pickupCtrl.text.trim()),
                      'paid_km':
                          AppStrings.normalizeDigits(paidCtrl.text.trim()),
                      'empty_return_km':
                          AppStrings.normalizeDigits(returnCtrl.text.trim()),
                      'duration_sec':
                          ((AppStrings.parseNum(durMinCtrl.text) ?? 0) * 60)
                              .round(),
                    });
                    if (!ctx.mounted) return;
                    if (res.ok) {
                      Navigator.pop(ctx);
                      onSaved();
                      showSnack(context, l.jobSaved);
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
                    decoration: InputDecoration(labelText: l.grossFareLabel))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: feeCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: l.feeDedLabel))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: parkCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: l.parkingLabel))),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
                child: TextField(
                    controller: pickupCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: l.pickupKm))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: tripCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: l.paidKm))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: returnCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: l.returnKm))),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
                child: TextField(
                    controller: milCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: l.mileageKmpl))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: priceCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: l.petrolRateLabel))),
          ]),
          const SizedBox(height: 14),
          Callout(
            color: negative ? ctx.palette.danger : ctx.palette.success,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    '${l.liveKm}: ${Fmt.km(econ.workM)} km · ${l.estPetrol}: ${Fmt.litres(econ.estFuelMl)} L (${Fmt.rs(econ.estFuelCostPaise)})',
                    style: const TextStyle(fontSize: 13)),
                const SizedBox(height: 4),
                Text(
                  '${l.netEarnings}: ${Fmt.rs(econ.netEarningsPaise)}',
                  style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color:
                          negative ? ctx.palette.danger : ctx.palette.success),
                ),
                Text(
                  '${econ.earnPerWorkKmPaise != null ? '${Fmt.rs(econ.earnPerWorkKmPaise)}/km' : '—'} · ${econ.earnPerPaidKmPaise != null ? '${Fmt.rs(econ.earnPerPaidKmPaise)}/paid km' : '—'}',
                  style: const TextStyle(
                      fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ],
      );
    }),
  );
}

// ---------- Direct Expense Modal ----------
Future<void> openExpenseSheet(
  BuildContext context,
  BikeApi api, {
  required String rideId,
  required VoidCallback onSaved,
}) async {
  final amtCtrl = TextEditingController();
  final noteCtrl = TextEditingController();
  String cat = 'parking';
  bool busy = false;
  final l = AppLocalizations.of(context);
  await showBikeSheet(
    context,
    l.addRideExpenseTitle,
    StatefulBuilder(builder: (ctx, setS) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<String>(
            initialValue: cat,
            decoration: InputDecoration(labelText: l.categoryLabel),
            items: const ['parking', 'toll', 'puncture', 'tea', 'other']
                .map((c) =>
                    DropdownMenuItem(value: c, child: Text(Fmt.capitalize(c))))
                .toList(),
            onChanged: (v) => setS(() => cat = v ?? 'other'),
          ),
          const SizedBox(height: 10),
          TextField(
              controller: amtCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: l.amountLabel)),
          const SizedBox(height: 10),
          TextField(
              controller: noteCtrl,
              decoration: InputDecoration(labelText: l.noteOptional)),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    setS(() => busy = true);
                    final res = await api
                        .send('POST', '/api/rides/$rideId/expenses', body: {
                      'client_id': 'exp_${_uuid.v4()}',
                      'category': cat,
                      'amount': AppStrings.normalizeDigits(amtCtrl.text.trim()),
                      'note': noteCtrl.text.trim(),
                    });
                    if (!ctx.mounted) return;
                    if (res.ok) {
                      Navigator.pop(ctx);
                      onSaved();
                      showSnack(context, l.expenseSaved);
                    } else {
                      setS(() => busy = false);
                      showSnack(ctx, res.error, error: true);
                    }
                  },
            child: Text(busy ? l.savingDots : l.saveExpense),
          ),
        ],
      );
    }),
  );
}

// ---------- Add Maintenance / Part Sheet ----------
Future<void> openMaintSheet(
  BuildContext context,
  BikeApi api, {
  required Map<String, dynamic> bike,
  required num? latestOdoM,
  required VoidCallback onSaved,
}) async {
  final vRes = await api.get('/api/vendors');
  final iRes = await api.get('/api/items');
  final vendors = (vRes.data['vendors'] as List?) ?? [];
  final itemsMaster = (iRes.data['items'] as List?) ?? [];
  final vendorCtrl = TextEditingController();
  final itemCtrl = TextEditingController();
  final qtyCtrl = TextEditingController(text: '1');
  final rateCtrl = TextEditingController();
  final labourCtrl = TextEditingController(text: '0');
  final odoCtrl = TextEditingController(
      text: latestOdoM != null ? (latestOdoM / 1000).toStringAsFixed(1) : '');
  final warCtrl = TextEditingController();
  bool busy = false;

  if (!context.mounted) return;
  final l = AppLocalizations.of(context);
  await showBikeSheet(
    context,
    l.addPartMaint,
    StatefulBuilder(builder: (ctx, setS) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
              controller: vendorCtrl,
              decoration: InputDecoration(labelText: l.garageVendorLabel)),
          if (vendors.isNotEmpty)
            Wrap(
                spacing: 6,
                children: vendors
                    .take(5)
                    .map((v) => ActionChip(
                        label: Text('${v['name']}'),
                        onPressed: () => vendorCtrl.text = '${v['name']}'))
                    .toList()),
          const SizedBox(height: 10),
          TextField(
              controller: itemCtrl,
              decoration: InputDecoration(labelText: l.partWorkItemLabel)),
          if (itemsMaster.isNotEmpty)
            Wrap(
              spacing: 6,
              children: itemsMaster
                  .take(6)
                  .map((m) => ActionChip(
                        label: Text('${m['name']}'),
                        onPressed: () {
                          itemCtrl.text = '${m['name']}';
                          if (m['last_rate_paise'] != null) {
                            rateCtrl.text =
                                ((m['last_rate_paise'] as num) / 100)
                                    .toString();
                          }
                        },
                      ))
                  .toList(),
            ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
                child: TextField(
                    controller: qtyCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(labelText: l.qtyLabel))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: rateCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: l.rateLabel))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: labourCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: l.labourLabel))),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
                child: TextField(
                    controller: odoCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: 'Odometer (km)'))),
            const SizedBox(width: 10),
            Expanded(
                child: TextField(
                    controller: warCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(labelText: l.warrantyMonths))),
          ]),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    setS(() => busy = true);
                    final res =
                        await api.send('POST', '/api/maintenance', body: {
                      'bike_id': bike['id'],
                      'vendor_name': vendorCtrl.text.trim(),
                      if (odoCtrl.text.trim().isNotEmpty)
                        'odo_km':
                            AppStrings.normalizeDigits(odoCtrl.text.trim()),
                      'labour':
                          AppStrings.normalizeDigits(labourCtrl.text.trim()),
                      'items': [
                        {
                          'item_name': itemCtrl.text.trim(),
                          'qty': AppStrings.parseNum(qtyCtrl.text) ?? 1,
                          'unit_rate': AppStrings.parseNum(rateCtrl.text) ?? 0,
                          'warranty_months': int.tryParse(
                              AppStrings.normalizeDigits(warCtrl.text.trim())),
                        }
                      ],
                    });
                    if (!ctx.mounted) return;
                    if (res.ok) {
                      HapticFeedback.mediumImpact();
                      Navigator.pop(ctx);
                      onSaved();
                      showSnack(context, l.maintSaved);
                    } else {
                      setS(() => busy = false);
                      showSnack(ctx, res.error, error: true);
                    }
                  },
            child: Text(busy ? l.savingDots : l.saveMaintenance),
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
        final ok = await speech.initialize();
        if (!ok) {
          if (ctx.mounted) showSnack(ctx, l.micDenied, error: true);
          return;
        }
        setS(() => listening = true);
        await speech.listen(
            listenOptions: SpeechListenOptions(localeId: 'en_IN'),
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
              style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 12),
          TextField(
              controller: textCtrl,
              maxLines: 2,
              decoration: InputDecoration(hintText: l.voiceTypeHint)),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: parsing
                ? null
                : () async {
                    final txt = textCtrl.text.trim();
                    if (txt.isEmpty) return;
                    setS(() => parsing = true);
                    final res = await api.send('POST', '/api/ai/parse-voice',
                        body: {'transcript': txt});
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
  BikeApi api, {
  required String rideId,
  double? lat,
  double? lng,
  required VoidCallback onSaved,
}) async {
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
              decoration: InputDecoration(labelText: l.stopPlaceName)),
          const SizedBox(height: 10),
          TextField(
              controller: noteCtrl,
              decoration: InputDecoration(labelText: l.noteOptional)),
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
                    final res = await api
                        .send('POST', '/api/rides/$rideId/stop', body: {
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
                      showSnack(context, l.stopAdded);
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
