import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:uuid/uuid.dart';
import '../api_client.dart';
import '../core/calc.dart';
import '../l10n/strings.dart';
import '../services/ocr_service.dart';
import '../services/sync_engine.dart';
import '../theme.dart';
import '../utils.dart';

const _uuid = Uuid();

Future<T?> showBikeSheet<T>(BuildContext context, String title, Widget child) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Theme.of(context).cardTheme.color,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 42,
            height: 4,
            margin: const EdgeInsets.only(top: 10, bottom: 6),
            decoration: BoxDecoration(
                color: Colors.grey.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(99)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 10, 8),
            child: Row(
              children: [
                Expanded(
                    child: Text(title,
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w800))),
                IconButton(
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close_rounded)),
              ],
            ),
          ),
          const Divider(height: 1),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 22),
              child: child,
            ),
          ),
        ],
      ),
    ),
  );
}

void showSnack(BuildContext context, String msg, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(msg, style: const TextStyle(fontWeight: FontWeight.w600)),
      backgroundColor: error ? BikeColors.danger : BikeColors.cockpit,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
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

  await showBikeSheet(
    context,
    isEdit ? 'Edit Bike' : 'Add New Bike',
    StatefulBuilder(builder: (ctx, setS) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
              controller: nameCtrl,
              decoration:
                  const InputDecoration(labelText: 'Bike Name / Nickname *')),
          const SizedBox(height: 10),
          const Text('Distance mode',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'gps_only', label: Text('GPS only')),
              ButtonSegment(value: 'both', label: Text('Both')),
              ButtonSegment(value: 'odo_only', label: Text('Meter')),
            ],
            selected: {distanceMode},
            onSelectionChanged: (v) => setS(() => distanceMode = v.first),
          ),
          if (distanceMode == 'gps_only')
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                  'मीटर बंद आहे — no odometer reading required anywhere.',
                  style: TextStyle(
                      fontSize: 12,
                      color: BikeColors.primary,
                      fontWeight: FontWeight.w600)),
            ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
                child: TextField(
                    controller: regCtrl,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                        labelText: 'Plate No. (optional)'))),
            const SizedBox(width: 10),
            Expanded(
                child: TextField(
                    controller: tankCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration:
                        const InputDecoration(labelText: 'Tank Size (L)'))),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
                child: TextField(
                    controller: expCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration:
                        const InputDecoration(labelText: 'Mileage (km/L)'))),
            const SizedBox(width: 10),
            Expanded(
                child: TextField(
                    controller: priceCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration:
                        const InputDecoration(labelText: 'Petrol ₹/L'))),
          ]),
          if (!isEdit && distanceMode != 'gps_only') ...[
            const SizedBox(height: 10),
            TextField(
                controller: odoCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration:
                    const InputDecoration(labelText: 'Opening ODO (km)')),
          ],
          const SizedBox(height: 10),
          TextField(
              controller: vOdoCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                  labelText: 'Virtual ODO baseline km (optional)')),
          const SizedBox(height: 10),
          TextField(
              controller: brandCtrl,
              decoration: const InputDecoration(labelText: 'Brand (optional)')),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    if (nameCtrl.text.trim().isEmpty) {
                      showSnack(ctx, 'Enter a bike name', error: true);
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
                      showSnack(
                          context, isEdit ? 'Bike updated' : 'Bike added!');
                    } else {
                      setS(() => busy = false);
                      showSnack(ctx, res.error, error: true);
                    }
                  },
            child: Text(
                busy ? 'Saving...' : (isEdit ? 'Save Changes' : 'Save Bike')),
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

  await showBikeSheet(
    context,
    'Start Ride / फेरी सुरू',
    StatefulBuilder(builder: (ctx, setS) {
      Future<void> capture(ImageSource src) async {
        final x = await picker.pickImage(
            source: src, maxWidth: 1280, imageQuality: 78);
        if (x == null) return;
        final file = File(x.path);
        setS(() {
          pickedFile = file;
          scanning = true;
          ocrMsg = 'Scanning odometer (ML Kit + AI)...';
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
          showSnack(ctx, 'Enter opening odometer reading', error: true);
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
            'Close Previous & Start New?',
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Your previous ride (${Fmt.date(info['open_ride']?['business_date']?.toString())}) is still open. '
                  'Closing it now avoids double counting.',
                  style: const TextStyle(height: 1.45),
                ),
                const SizedBox(height: 16),
                FilledButton(
                    onPressed: () => Navigator.pop(ctx, 'rollover'),
                    child: const Text('Close Previous & Start New')),
                const SizedBox(height: 8),
                OutlinedButton(
                    onPressed: () => Navigator.pop(ctx, 'keep_open'),
                    child: const Text('Same Ride Still Active (Overnight)')),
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
          Navigator.pop(ctx);
        } else {
          setS(() => busy = false);
          showSnack(ctx, res.error, error: true);
        }
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Purpose',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'personal', label: Text('Personal')),
              ButtonSegment(value: 'rapido', label: Text('Rapido')),
              ButtonSegment(value: 'other_work', label: Text('Work')),
            ],
            selected: {purpose},
            onSelectionChanged: (v) => setS(() => purpose = v.first),
          ),
          const SizedBox(height: 12),
          const Text('Distance mode',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'gps_only', label: Text('मीटर बंद')),
              ButtonSegment(value: 'both', label: Text('Both')),
              ButtonSegment(value: 'odo_only', label: Text('Meter')),
            ],
            selected: {mode},
            onSelectionChanged: (v) => setS(() => mode = v.first),
          ),
          if (mode != 'gps_only') ...[
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed:
                      scanning ? null : () => capture(ImageSource.camera),
                  icon: const Icon(Icons.camera_alt_rounded),
                  label: const Text('Scan Meter'),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: scanning ? null : () => capture(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('Gallery'),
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
                  style: const TextStyle(
                      fontSize: 12,
                      color: BikeColors.primary,
                      fontWeight: FontWeight.w600)),
            ],
            const SizedBox(height: 10),
            TextField(
              controller: odoCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
              textAlign: TextAlign.center,
              decoration: InputDecoration(
                  labelText: latestOdoM != null
                      ? 'Odometer km (Last: ${Fmt.km(latestOdoM)})'
                      : 'Odometer km'),
            ),
          ],
          const SizedBox(height: 10),
          TextField(
              controller: placeCtrl,
              decoration:
                  const InputDecoration(labelText: 'Destination (optional)')),
          const SizedBox(height: 10),
          TextField(
              controller: noteCtrl,
              decoration: const InputDecoration(labelText: 'Note (optional)')),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: busy ? null : () => submit(),
            child: Text(busy
                ? 'Starting...'
                : (mode == 'gps_only'
                    ? 'Start GPS Ride'
                    : 'Confirm & Start Ride')),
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

  await showBikeSheet(
    context,
    'Review & End Ride',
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
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
                color: BikeColors.primarySoft,
                borderRadius: BorderRadius.circular(14)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('GPS measured: ${Fmt.km2(gpsDistanceM)} km',
                    style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: BikeColors.lightText)),
                if (openRide['planned_distance_m'] != null)
                  Text('Planned: ${Fmt.km2(openRide['planned_distance_m'])} km',
                      style: const TextStyle(
                          fontSize: 12.5, color: BikeColors.lightText)),
                Text(
                    'Elapsed ${Fmt.duration(elapsedSec)} · Moving ${Fmt.duration(movingSec)} · Gaps: $gapCount',
                    style: const TextStyle(
                        fontSize: 12, color: BikeColors.lightText)),
                const SizedBox(height: 4),
                Text(
                  'Est. fuel: ${fuelEst.fuelMl != null ? '${Fmt.litres(fuelEst.fuelMl)} L (${Fmt.rs(fuelEst.fuelCostPaise)})' : 'Set mileage / price'}',
                  style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: BikeColors.primary),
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
                    ? 'Closing ODO km (Start: ${Fmt.km(startOdoM)})'
                    : 'Closing ODO km',
              ),
            ),
            if (odoDistM != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Odometer: ${Fmt.km2(odoDistM)} km vs GPS: ${Fmt.km2(gpsDistanceM)} km (diff ${Fmt.km2((gpsDistanceM - odoDistM).abs())} km)',
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
            const SizedBox(height: 10),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'odo', label: Text('Odometer')),
                ButtonSegment(value: 'gps', label: Text('GPS')),
                ButtonSegment(value: 'manual_review', label: Text('Manual')),
              ],
              selected: {sourceChoice},
              onSelectionChanged: (v) => setS(() => sourceChoice = v.first),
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
              decoration:
                  const InputDecoration(labelText: 'Reviewed distance (km)'),
            ),
          ],
          const SizedBox(height: 10),
          TextField(
              controller: placeCtrl,
              decoration:
                  const InputDecoration(labelText: 'End location (optional)')),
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
                          'Ride ended (${Fmt.km2(res.data['distance_m'])} km)');
                    } else if (res.isOffline) {
                      await sync.enqueue(
                        entityType: 'ride_close',
                        entityId: rideId,
                        method: 'POST',
                        path: '/api/rides/$rideId/close',
                        body: body,
                      );
                      closed = true;
                      Navigator.pop(ctx);
                      showSnack(
                          context, 'Saved on phone — will sync when online.');
                    } else {
                      setS(() => busy = false);
                      showSnack(ctx, res.error, error: true);
                    }
                  },
            child: Text(busy ? 'Saving...' : 'Save & End Ride'),
          ),
        ],
      );
    }),
  );
  return closed;
}

// ---------- Add Fuel Modal (nullable ODO for GPS-only + 3 photos + Marathi numerals) ----------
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
  await showBikeSheet(
    context,
    'Add Fuel / पेट्रोल भरा',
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
          statusMsg = 'Scanning $label...';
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
                          const Icon(Icons.camera_alt_outlined, size: 22),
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
            slotTile('meter', 'Meter'),
            const SizedBox(width: 8),
            slotTile('pump', 'Pump'),
            const SizedBox(width: 8),
            slotTile('receipt', 'Slip'),
          ]),
          if (statusMsg != null) ...[
            const SizedBox(height: 8),
            Text(statusMsg!,
                style: const TextStyle(
                    fontSize: 12,
                    color: BikeColors.primary,
                    fontWeight: FontWeight.w600)),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: odoCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
                labelText: isGpsOnly
                    ? 'Odometer km (optional — meter off)'
                    : 'Odometer (km) *'),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
                child: TextField(
                    controller: qtyCtrl,
                    onChanged: (_) => recalc(),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Qty (L)'))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: rateCtrl,
                    onChanged: (_) => recalc(),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration:
                        const InputDecoration(labelText: 'Rate (₹/L)'))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: amtCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration:
                        const InputDecoration(labelText: 'Amount (₹)'))),
          ]),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Full Tank',
                style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: const Text('Enables true full-to-full mileage',
                style: TextStyle(fontSize: 12)),
            value: isFull,
            onChanged: (v) => setS(() => isFull = v),
          ),
          TextField(
              controller: pumpCtrl,
              decoration: const InputDecoration(labelText: 'Petrol Pump Name')),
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
                      showSnack(context, 'Fuel entry saved!');
                    } else {
                      setS(() => busy = false);
                      showSnack(ctx, res.error, error: true);
                    }
                  },
            child: Text(busy ? 'Saving...' : 'Save Fuel'),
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

  await showBikeSheet(
    context,
    'Add Paid Job (Rapido / Work)',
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
            title: const Text('Amount is already final net payout',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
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
                            ? 'Net payout (₹)'
                            : 'Gross fare (₹)'))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: dedCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration:
                        const InputDecoration(labelText: 'Fee / ded. (₹)'))),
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
                        const InputDecoration(labelText: 'Tips/extra (₹)'))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: parkCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration:
                        const InputDecoration(labelText: 'Parking (₹)'))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: tollCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Toll (₹)'))),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
                child: TextField(
                    controller: pickupCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Pickup km'))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: paidCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Paid km'))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: returnCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Return km'))),
          ]),
          const SizedBox(height: 8),
          TextField(
              controller: durMinCtrl,
              onChanged: (_) => setS(() {}),
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration:
                  const InputDecoration(labelText: 'Work duration (min)')),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                color: BikeColors.successSoft,
                borderRadius: BorderRadius.circular(12)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    'Work distance: ${Fmt.km(econ.workM)} km · Fuel: ${econ.estFuelCostPaise != null ? Fmt.rs(econ.estFuelCostPaise) : 'Set mileage/price'}',
                    style: const TextStyle(
                        fontSize: 12.5, color: BikeColors.lightText)),
                Text(
                    'Net earnings: ${Fmt.rs(econ.netEarningsPaise)}  (${econ.earnPerWorkKmPaise != null ? '${Fmt.rs(econ.earnPerWorkKmPaise)}/km' : '—'})',
                    style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: BikeColors.success)),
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
                      showSnack(
                          context,
                          res.data['exceeds_ride_distance'] == true
                              ? 'Job saved (note: leg km exceeds recorded ride).'
                              : 'Paid job saved!');
                    } else {
                      setS(() => busy = false);
                      showSnack(ctx, res.error, error: true);
                    }
                  },
            child: Text(busy ? 'Saving...' : 'Save Job'),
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

  await showBikeSheet(
    context,
    'Offer Calculator (Preview Only)',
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
                        const InputDecoration(labelText: 'Offer fare (₹)'))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: feeCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Fee (₹)'))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: parkCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration:
                        const InputDecoration(labelText: 'Parking (₹)'))),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
                child: TextField(
                    controller: pickupCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Pickup km'))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: tripCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Trip km'))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: returnCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Return km'))),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
                child: TextField(
                    controller: milCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration:
                        const InputDecoration(labelText: 'Mileage km/L'))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: priceCtrl,
                    onChanged: (_) => setS(() {}),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration:
                        const InputDecoration(labelText: 'Petrol ₹/L'))),
          ]),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
                color: negative
                    ? BikeColors.danger.withValues(alpha: 0.12)
                    : BikeColors.successSoft,
                borderRadius: BorderRadius.circular(14)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    'Total work: ${Fmt.km(econ.workM)} km · Fuel: ${Fmt.litres(econ.estFuelMl)} L (${Fmt.rs(econ.estFuelCostPaise)})',
                    style: const TextStyle(
                        fontSize: 13, color: BikeColors.lightText)),
                const SizedBox(height: 4),
                Text(
                  'Estimated net: ${Fmt.rs(econ.netEarningsPaise)}',
                  style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: negative ? BikeColors.danger : BikeColors.success),
                ),
                Text(
                  '${econ.earnPerWorkKmPaise != null ? '${Fmt.rs(econ.earnPerWorkKmPaise)}/work km' : '—'} · ${econ.earnPerPaidKmPaise != null ? '${Fmt.rs(econ.earnPerPaidKmPaise)}/paid km' : '—'}',
                  style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: BikeColors.lightText),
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
  await showBikeSheet(
    context,
    'Add Ride Expense',
    StatefulBuilder(builder: (ctx, setS) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<String>(
            value: cat,
            decoration: const InputDecoration(labelText: 'Category'),
            items: const ['parking', 'toll', 'puncture', 'tea', 'other']
                .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                .toList(),
            onChanged: (v) => setS(() => cat = v ?? 'other'),
          ),
          const SizedBox(height: 10),
          TextField(
              controller: amtCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Amount (₹) *')),
          const SizedBox(height: 10),
          TextField(
              controller: noteCtrl,
              decoration: const InputDecoration(labelText: 'Note (optional)')),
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
                      showSnack(context, 'Expense saved!');
                    } else {
                      setS(() => busy = false);
                      showSnack(ctx, res.error, error: true);
                    }
                  },
            child: Text(busy ? 'Saving...' : 'Save Expense'),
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
  await showBikeSheet(
    context,
    'Add Part / Maintenance',
    StatefulBuilder(builder: (ctx, setS) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
              controller: vendorCtrl,
              decoration:
                  const InputDecoration(labelText: 'Garage / Vendor Name')),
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
              decoration:
                  const InputDecoration(labelText: 'Part / Work Item *')),
          if (itemsMaster.isNotEmpty)
            Wrap(
              spacing: 6,
              children: itemsMaster
                  .take(6)
                  .map((m) => ActionChip(
                        label: Text('${m['name']}'),
                        onPressed: () {
                          itemCtrl.text = '${m['name']}';
                          if (m['last_rate_paise'] != null)
                            rateCtrl.text =
                                ((m['last_rate_paise'] as num) / 100)
                                    .toString();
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
                    decoration: const InputDecoration(labelText: 'Qty'))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: rateCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Rate (₹)'))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: labourCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration:
                        const InputDecoration(labelText: 'Labour (₹)'))),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
                child: TextField(
                    controller: odoCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                        labelText: 'Odometer km (opt.)'))),
            const SizedBox(width: 10),
            Expanded(
                child: TextField(
                    controller: warCtrl,
                    keyboardType: TextInputType.number,
                    decoration:
                        const InputDecoration(labelText: 'Warranty (months)'))),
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
                      showSnack(context, 'Saved! Item & vendor lists updated.');
                    } else {
                      setS(() => busy = false);
                      showSnack(ctx, res.error, error: true);
                    }
                  },
            child: Text(busy ? 'Saving...' : 'Save Maintenance'),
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

  await showBikeSheet(
    context,
    'Voice Log (English / Marathi / Hindi)',
    StatefulBuilder(builder: (ctx, setS) {
      Future<void> toggleMic() async {
        if (listening) {
          await speech.stop();
          setS(() => listening = false);
          return;
        }
        final ok = await speech.initialize();
        if (!ok) {
          showSnack(ctx, 'Microphone permission denied', error: true);
          return;
        }
        setS(() => listening = true);
        await speech.listen(
            localeId: 'en_IN',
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
                child: Icon(listening ? Icons.stop_rounded : Icons.mic_rounded,
                    color: Colors.white, size: 36),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
              listening
                  ? 'Listening... tap to stop'
                  : 'Tap mic & speak (e.g. "2.5 L petrol at 105.40")',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 12),
          TextField(
              controller: textCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                  hintText: 'Or type quick note here...')),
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
                    }
                  },
            child: Text(parsing ? 'Parsing...' : 'Fill Form Automatically'),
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
  await showBikeSheet(
    context,
    'Add stop',
    StatefulBuilder(builder: (ctx, setS) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
              controller: nameCtrl,
              autofocus: true,
              decoration:
                  const InputDecoration(labelText: 'Stop / Place name *')),
          const SizedBox(height: 10),
          TextField(
              controller: noteCtrl,
              decoration: const InputDecoration(labelText: 'Note (optional)')),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    if (nameCtrl.text.trim().isEmpty) {
                      showSnack(ctx, 'Enter a place name', error: true);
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
                      showSnack(context, 'Stop added');
                    } else {
                      setS(() => busy = false);
                      showSnack(ctx, res.error, error: true);
                    }
                  },
            child: Text(busy ? 'Saving...' : 'Save stop'),
          ),
        ],
      );
    }),
  );
}
