import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:share_plus/share_plus.dart';
import '../l10n/tongue.dart';
import '../layout.dart';
import '../services/gps_tracker.dart';
import '../services/maps_service.dart';
import '../services/updater_service.dart';
import '../state/account.dart';
import '../theme.dart';
import '../widgets/ios_ui.dart';
import '../widgets/near_by.dart';
import '../widgets/words.dart';
import 'modals.dart' show showBikeSheet;

/// Opens the dialler with [number]. The rider presses call.
Future<void> callNumber(BuildContext context, String number) async {
  final digits = number.replaceAll(RegExp(r'[^0-9+]'), '');
  if (!await UpdaterService.openExternalUrl('tel:$digits') && context.mounted) {
    showSnack(context, 'This phone cannot call. The number is ${own(number)}.',
        error: true);
  }
}

/// Help on the way. Free, without a plan, and the calls work without internet.
/// Gives back what to look for on the map.
Future<NearBy?> showTripHelp(
        BuildContext context, Account account, GpsTracker gps) =>
    showBikeSheet<NearBy>(context, 'Help', _Help(account: account, gps: gps));

class _Help extends StatelessWidget {
  final Account account;
  final GpsTracker gps;
  const _Help({required this.account, required this.gps});

  Future<void> _send(BuildContext context, String? phone) async {
    var lat = gps.lastLat, lng = gps.lastLng;
    if (lat == null || lng == null) {
      final at = await MapsService.whereAmI();
      lat = at?.latitude;
      lng = at?.longitude;
    }
    if (!context.mounted) return;
    if (lat == null || lng == null) {
      return showSnack(context, 'Waiting for GPS. Try again in a moment.',
          error: true);
    }
    final text =
        '${tr('I need help. I am here:')} https://www.google.com/maps/search/?api=1&query=${lat.toStringAsFixed(6)},${lng.toStringAsFixed(6)}';
    if (phone != null &&
        await UpdaterService.openExternalUrl('smsto:$phone', text: text)) {
      return;
    }
    await Share.share(text);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final digits =
        (account['emergency_phone'] ?? '').replaceAll(RegExp(r'[^0-9+]'), '');
    final phone = digits.length < 5 ? null : digits;
    final name = account['emergency_name']?.trim() ?? '';
    Widget row(IconData icon, String title, String text, VoidCallback go,
            {bool call = false, bool person = false}) =>
        Semantics(
          button: true,
          child: InkWell(
            onTap: go,
            borderRadius: BorderRadius.circular(20),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Row(children: [
                CircleAvatar(
                    radius: 25,
                    backgroundColor: call ? BikeColors.danger : p.surface,
                    child: Icon(icon,
                        size: 24, color: call ? Colors.white : p.text)),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            style: const TextStyle(
                                fontSize: Type.section,
                                letterSpacing: -.3,
                                fontWeight: FontWeight.w700)),
                        Text(text,
                            style: TextStyle(
                                fontSize: Type.label,
                                height: 1.3,
                                color: p.muted)),
                      ]),
                ),
                const SizedBox(width: 8),
                Icon(
                    call || person
                        ? CupertinoIcons.phone_fill
                        : CupertinoIcons.chevron_forward,
                    size: call || person ? 23 : 18,
                    color: call || person ? p.success : p.muted),
              ]),
            ),
          ),
        );
    void look(NearBy kind) => Navigator.pop(context, kind);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      row(CupertinoIcons.phone_fill, 'Call 112', 'Police, fire and ambulance',
          () => callNumber(context, '112'),
          call: true),
      row(Icons.medical_services_rounded, 'Call 108', 'Ambulance',
          () => callNumber(context, '108'),
          call: true),
      row(
          CupertinoIcons.location_fill,
          'Send where I am',
          phone == null
              ? 'Choose who gets it. You can add an emergency contact in your profile.'
              : name.isEmpty
                  ? 'As a message to your emergency contact'
                  : 'As a message to ${own(name)}',
          () => _send(context, phone)),
      if (phone != null)
        row(
            CupertinoIcons.person_fill,
            name.isEmpty ? 'Call your emergency contact' : 'Call ${own(name)}',
            own(phone),
            () => callNumber(context, phone),
            person: true),
      row(NearBy.hospital.icon, 'Nearest hospital', 'Shown on the map',
          () => look(NearBy.hospital)),
      row(NearBy.police.icon, 'Nearest police station', 'Shown on the map',
          () => look(NearBy.police)),
      row(NearBy.garage.icon, 'Puncture or breakdown', 'Garages near you',
          () => look(NearBy.garage)),
      const SizedBox(height: 10),
      Text('Nothing is called or sent until you press it yourself.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: Type.small, color: p.muted)),
    ]);
  }
}
