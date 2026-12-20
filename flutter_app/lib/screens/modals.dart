import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:speech_to_text/speech_to_text.dart';
import '../api_client.dart';
import '../services/ocr_service.dart';
import '../theme.dart';
import '../utils.dart';

Future<T?> showBikeSheet<T>(BuildContext context, String title, Widget child) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Theme.of(context).cardTheme.color,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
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
            decoration: BoxDecoration(color: Colors.grey.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(99)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 10, 8),
            child: Row(
              children: [
                Expanded(child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
                IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded)),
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

// ---------- Add / Edit Bike Modal ----------
Future<void> openBikeSheet(BuildContext context, BikeApi api, {Map<String, dynamic>? existing, required VoidCallback onSaved}) async {
  final isEdit = existing != null;
  final nameCtrl = TextEditingController(text: existing?['name']?.toString() ?? '');
  final regCtrl = TextEditingController(text: existing?['reg_number']?.toString() ?? '');
  final tankCtrl = TextEditingController(
    text: existing?['tank_capacity_ml'] != null ? ((existing!['tank_capacity_ml'] as num) / 1000).toString() : '',
  );
  final odoCtrl = TextEditingController(text: '0');
  final expCtrl = TextEditingController(text: existing?['expected_mileage_kmpl']?.toString() ?? '');
  final brandCtrl = TextEditingController(text: existing?['brand']?.toString() ?? '');
  final showroomCtrl = TextEditingController(text: existing?['showroom']?.toString() ?? '');
  final svcKmCtrl = TextEditingController();
  final svcDateCtrl = TextEditingController();
  bool busy = false;

  await showBikeSheet(
    context,
    isEdit ? 'Edit Bike' : 'Add New Bike',
    StatefulBuilder(builder: (ctx, setS) {
      return Column(
        children: [
          TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Bike Name / Nickname *')),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: TextField(controller: regCtrl, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Plate No. (optional)'))),
            const SizedBox(width: 10),
            Expanded(child: TextField(controller: tankCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Tank Size (L) *'))),
          ]),
          if (!isEdit) ...[
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: TextField(controller: odoCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Opening ODO (km)'))),
              const SizedBox(width: 10),
              Expanded(child: TextField(controller: expCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Est. Mileage (km/L)'))),
            ]),
          ] else ...[
            const SizedBox(height: 10),
            TextField(controller: expCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Est. Mileage (km/L)')),
          ],
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: TextField(controller: brandCtrl, decoration: const InputDecoration(labelText: 'Brand'))),
            const SizedBox(width: 10),
            Expanded(child: TextField(controller: showroomCtrl, decoration: const InputDecoration(labelText: 'Showroom'))),
          ]),
          if (!isEdit) ...[
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: TextField(controller: svcKmCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: '1st Service km'))),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: svcDateCtrl,
                  readOnly: true,
                  decoration: const InputDecoration(labelText: '1st Service Date'),
                  onTap: () async {
                    final d = await showDatePicker(context: ctx, initialDate: DateTime.now().add(const Duration(days: 30)), firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 730)));
                    if (d != null) svcDateCtrl.text = d.toIso8601String().substring(0, 10);
                  },
                ),
              ),
            ]),
          ],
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
                      'tank_capacity_l': tankCtrl.text.trim(),
                      'expected_mileage_kmpl': expCtrl.text.trim(),
                      'brand': brandCtrl.text.trim(),
                      'showroom': showroomCtrl.text.trim(),
                    };
                    if (!isEdit) {
                      body['initial_odo_km'] = odoCtrl.text.trim().isEmpty ? '0' : odoCtrl.text.trim();
                      body['first_service_km'] = svcKmCtrl.text.trim();
                      body['first_service_date'] = svcDateCtrl.text.trim();
                    }
                    final res = await api.send(isEdit ? 'PUT' : 'POST', isEdit ? '/api/bikes/${existing['id']}' : '/api/bikes', body: body);
                    if (!ctx.mounted) return;
                    if (res.ok) {
                      HapticFeedback.mediumImpact();
                      Navigator.pop(ctx);
                      onSaved();
                      showSnack(context, isEdit ? 'Bike updated' : 'Bike added!');
                    } else {
                      setS(() => busy = false);
                      showSnack(ctx, res.error, error: true);
                    }
                  },
            child: Text(busy ? 'Saving...' : (isEdit ? 'Save Changes' : 'Save Bike')),
          ),
        ],
      );
    }),
  );
}

// ---------- Start / Rollover / End Ride Modal ----------
Future<void> openRideSheet(
  BuildContext context,
  BikeApi api, {
  required Map<String, dynamic> bike,
  required num latestOdoM,
  Map<String, dynamic>? openRide,
  required bool isClose,
  Map<String, dynamic>? prefill,
  required VoidCallback onSaved,
}) async {
  final odoCtrl = TextEditingController(text: prefill?['odo_km']?.toString() ?? '');
  final placeCtrl = TextEditingController(text: prefill?['place']?.toString() ?? '');
  final noteCtrl = TextEditingController(text: prefill?['note']?.toString() ?? '');
  final picker = ImagePicker();
  String? photoKey;
  File? pickedFile;
  String? ocrMsg;
  bool busy = false;
  bool scanning = false;

  await showBikeSheet(
    context,
    isClose ? 'End Ride' : 'Start Ride',
    StatefulBuilder(builder: (ctx, setS) {
      Future<void> capture(ImageSource src) async {
        final x = await picker.pickImage(source: src, maxWidth: 1280, imageQuality: 78);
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
          photoKey = await api.uploadFile(file, 'meter', bikeId: bike['id']?.toString());
        } catch (_) {}
        if (!ctx.mounted) return;
        setS(() {
          scanning = false;
          ocrMsg = ocr.message;
        });
      }

      Future<void> submit({String mode = 'auto'}) async {
        if (odoCtrl.text.trim().isEmpty) {
          showSnack(ctx, 'Enter odometer reading', error: true);
          return;
        }
        setS(() => busy = true);
        final payload = {
          'bike_id': bike['id'],
          'odo_km': odoCtrl.text.trim(),
          'place': placeCtrl.text.trim(),
          'note': noteCtrl.text.trim(),
          'photo_key': photoKey,
          'source': ocrMsg != null ? 'ocr' : 'manual',
          if (!isClose) 'mode': mode,
        };
        final path = isClose ? '/api/rides/${openRide!['id']}/close' : '/api/rides/start';
        final res = await api.send('POST', path, body: payload);
        if (!ctx.mounted) return;

        if (!isClose && res.status == 409 && res.data['needs_rollover_confirm'] == true) {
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
                  'Using ${Fmt.km(info['proposed_odo_m'])} km closes yesterday (${Fmt.km(info['prev_distance_m'])} km) and opens today with zero double-counting.',
                  style: const TextStyle(height: 1.45),
                ),
                const SizedBox(height: 16),
                FilledButton(onPressed: () => Navigator.pop(ctx, 'rollover'), child: const Text('Close Previous & Start New')),
                const SizedBox(height: 8),
                OutlinedButton(onPressed: () => Navigator.pop(ctx, 'keep_open'), child: const Text('Same Ride Still Active (Overnight)')),
              ],
            ),
          );
          if (choice != null) await submit(mode: choice);
          return;
        }

        if (res.ok) {
          HapticFeedback.mediumImpact();
          Navigator.pop(ctx);
          onSaved();
          showSnack(context, isClose ? 'Ride ended (${Fmt.km(res.data['distance_m'])} km)' : 'Ride updated!');
        } else {
          setS(() => busy = false);
          showSnack(ctx, res.error, error: true);
        }
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: scanning ? null : () => capture(ImageSource.camera),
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
              child: Image.file(pickedFile!, height: 120, width: double.infinity, fit: BoxFit.cover),
            ),
          ],
          if (ocrMsg != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: BikeColors.primary.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
              child: Text(ocrMsg!, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: odoCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
            textAlign: TextAlign.center,
            decoration: InputDecoration(labelText: 'Odometer km (Last: ${Fmt.km(latestOdoM)} km)'),
          ),
          const SizedBox(height: 10),
          TextField(controller: placeCtrl, decoration: InputDecoration(labelText: isClose ? 'End Location (optional)' : 'Start / Destination (optional)')),
          const SizedBox(height: 10),
          TextField(controller: noteCtrl, decoration: const InputDecoration(labelText: 'Note (optional)')),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: busy ? null : () => submit(),
            child: Text(busy ? 'Saving...' : (isClose ? 'Confirm & End Ride' : 'Confirm & Start Ride')),
          ),
        ],
      );
    }),
  );
}

// ---------- Add Fuel Modal (3 Photo Slots + Auto Qty * Rate) ----------
Future<void> openFuelSheet(
  BuildContext context,
  BikeApi api, {
  required Map<String, dynamic> bike,
  required num latestOdoM,
  Map<String, dynamic>? prefill,
  required VoidCallback onSaved,
}) async {
  final odoCtrl = TextEditingController(text: prefill?['odo_km']?.toString() ?? (latestOdoM / 1000).toStringAsFixed(1));
  final qtyCtrl = TextEditingController(text: prefill?['qty_l']?.toString() ?? '');
  final rateCtrl = TextEditingController(text: prefill?['rate']?.toString() ?? '');
  final amtCtrl = TextEditingController(text: prefill?['amount']?.toString() ?? '');
  final pumpCtrl = TextEditingController(text: prefill?['place']?.toString() ?? '');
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
    'Add Fuel',
    StatefulBuilder(builder: (ctx, setS) {
      void recalc() {
        final q = double.tryParse(qtyCtrl.text.trim()) ?? 0;
        final r = double.tryParse(rateCtrl.text.trim()) ?? 0;
        if (q > 0 && r > 0) amtCtrl.text = (q * r).toStringAsFixed(2);
      }

      Future<void> pickSlot(String slot, String label) async {
        final x = await picker.pickImage(source: ImageSource.camera, maxWidth: 1280, imageQuality: 78);
        if (x == null) return;
        final f = File(x.path);
        setS(() {
          files[slot] = f;
          statusMsg = 'Scanning $label...';
        });
        try {
          keys[slot] = await api.uploadFile(f, slot, bikeId: bike['id']?.toString());
        } catch (_) {}
        final ocr = slot == 'meter' ? await OcrService.scanMeter(f, api) : await OcrService.scanFuelPhoto(f, api, slot);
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
              height: 82,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: f != null ? BikeColors.success : Colors.grey.withValues(alpha: 0.4), width: 1.4),
                image: f != null ? DecorationImage(image: FileImage(f), fit: BoxFit.cover) : null,
              ),
              child: f == null
                  ? Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      const Icon(Icons.camera_alt_outlined, size: 22),
                      const SizedBox(height: 3),
                      Text(label, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                    ])
                  : Align(
                      alignment: Alignment.bottomCenter,
                      child: Container(
                        width: double.infinity,
                        color: Colors.black54,
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Text(label, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 10.5)),
                      ),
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
            Text(statusMsg!, style: const TextStyle(fontSize: 12, color: BikeColors.primary, fontWeight: FontWeight.w600)),
          ],
          const SizedBox(height: 12),
          TextField(controller: odoCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Odometer (km) *')),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: TextField(controller: qtyCtrl, onChanged: (_) => recalc(), keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Qty (L) *'))),
            const SizedBox(width: 8),
            Expanded(child: TextField(controller: rateCtrl, onChanged: (_) => recalc(), keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Rate (₹/L) *'))),
            const SizedBox(width: 8),
            Expanded(child: TextField(controller: amtCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Amount (₹)'))),
          ]),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Full Tank', style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: const Text('Enables accurate mileage & live tank fuel', style: TextStyle(fontSize: 12)),
            value: isFull,
            onChanged: (v) => setS(() => isFull = v),
          ),
          TextField(controller: pumpCtrl, decoration: const InputDecoration(labelText: 'Petrol Pump Name')),
          if (pumps.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              children: pumps.take(5).map((p) => ActionChip(label: Text('${p['name']}'), onPressed: () => pumpCtrl.text = '${p['name']}')).toList(),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    setS(() => busy = true);
                    final res = await api.send('POST', '/api/fuel', body: {
                      'bike_id': bike['id'],
                      'odo_km': odoCtrl.text.trim(),
                      'qty_l': qtyCtrl.text.trim(),
                      'rate': rateCtrl.text.trim(),
                      'amount': amtCtrl.text.trim(),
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

// ---------- Add Maintenance / Part Sheet (Auto Item & Vendor Lists) ----------
Future<void> openMaintSheet(BuildContext context, BikeApi api, {required Map<String, dynamic> bike, required num latestOdoM, required VoidCallback onSaved}) async {
  final vRes = await api.get('/api/vendors');
  final iRes = await api.get('/api/items');
  final vendors = (vRes.data['vendors'] as List?) ?? [];
  final itemsMaster = (iRes.data['items'] as List?) ?? [];
  final vendorCtrl = TextEditingController();
  final itemCtrl = TextEditingController();
  final qtyCtrl = TextEditingController(text: '1');
  final rateCtrl = TextEditingController();
  final labourCtrl = TextEditingController(text: '0');
  final odoCtrl = TextEditingController(text: (latestOdoM / 1000).toStringAsFixed(1));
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
          TextField(controller: vendorCtrl, decoration: const InputDecoration(labelText: 'Garage / Vendor Name')),
          if (vendors.isNotEmpty)
            Wrap(
              spacing: 6,
              children: vendors.take(5).map((v) => ActionChip(label: Text('${v['name']}'), onPressed: () => vendorCtrl.text = '${v['name']}')).toList(),
            ),
          const SizedBox(height: 10),
          TextField(controller: itemCtrl, decoration: const InputDecoration(labelText: 'Part / Work Item *')),
          if (itemsMaster.isNotEmpty)
            Wrap(
              spacing: 6,
              children: itemsMaster.take(6).map((m) => ActionChip(
                label: Text('${m['name']}'),
                onPressed: () {
                  itemCtrl.text = '${m['name']}';
                  if (m['last_rate_paise'] != null) rateCtrl.text = ((m['last_rate_paise'] as num) / 100).toString();
                },
              )).toList(),
            ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: TextField(controller: qtyCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Qty'))),
            const SizedBox(width: 8),
            Expanded(child: TextField(controller: rateCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Rate (₹)'))),
            const SizedBox(width: 8),
            Expanded(child: TextField(controller: labourCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Labour (₹)'))),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: TextField(controller: odoCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Odometer (km)'))),
            const SizedBox(width: 10),
            Expanded(child: TextField(controller: warCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Warranty (months)'))),
          ]),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    setS(() => busy = true);
                    final res = await api.send('POST', '/api/maintenance', body: {
                      'bike_id': bike['id'],
                      'vendor_name': vendorCtrl.text.trim(),
                      'odo_km': odoCtrl.text.trim(),
                      'labour': labourCtrl.text.trim(),
                      'items': [
                        {
                          'item_name': itemCtrl.text.trim(),
                          'qty': double.tryParse(qtyCtrl.text.trim()) ?? 1,
                          'unit_rate': double.tryParse(rateCtrl.text.trim()) ?? 0,
                          'warranty_months': int.tryParse(warCtrl.text.trim()),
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
Future<void> openVoiceSheet(BuildContext context, BikeApi api, {required Function(Map<String, dynamic>) onParsed}) async {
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
          onResult: (r) => setS(() => textCtrl.text = r.recognizedWords),
        );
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
                  color: listening ? BikeColors.danger : BikeColors.primary,
                ),
                child: Icon(listening ? Icons.stop_rounded : Icons.mic_rounded, color: Colors.white, size: 36),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            listening ? 'Listening... tap to stop' : 'Tap mic & speak (e.g. "2.5 L petrol at 105.40")',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 12),
          TextField(controller: textCtrl, maxLines: 2, decoration: const InputDecoration(hintText: 'Or type quick note here...')),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: parsing
                ? null
                : () async {
                    final txt = textCtrl.text.trim();
                    if (txt.isEmpty) return;
                    setS(() => parsing = true);
                    final res = await api.send('POST', '/api/ai/parse-voice', body: {'transcript': txt});
                    if (!ctx.mounted) return;
                    Navigator.pop(ctx);
                    if (res.ok && res.data['data'] is Map) {
                      onParsed(Map<String, dynamic>.from(res.data['data'] as Map));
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

// ---------- Add Stop Modal (for Ride Active screen) ----------
Future<void> openAddStopSheet(
  BuildContext context,
  BikeApi api, {
  required String rideId,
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
          TextField(controller: nameCtrl, autofocus: true, decoration: const InputDecoration(labelText: 'Stop / Place name *')),
          const SizedBox(height: 10),
          TextField(controller: noteCtrl, decoration: const InputDecoration(labelText: 'Note (optional)')),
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
                    final res = await api.send('POST', '/api/rides/$rideId/stop', body: {
                      'name': nameCtrl.text.trim(),
                      'note': noteCtrl.text.trim(),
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
