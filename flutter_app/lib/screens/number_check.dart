import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import '../api_client.dart';
import '../l10n/tongue.dart';
import '../layout.dart';
import '../services/updater_service.dart';
import '../theme.dart';
import '../widgets/ios_ui.dart';
import '../widgets/words.dart';

/// The phone shows the numbers of its own SIMs, the person taps one, and the
/// server keeps it. Nothing is sent by SMS and My Bike needs no permission.
/// Gives true once the number is known.
class NumberCheckScreen extends StatefulWidget {
  final BikeApi api;
  const NumberCheckScreen({super.key, required this.api});

  static Future<bool> open(BuildContext context, BikeApi api) async =>
      await Navigator.of(context).push<bool>(CupertinoPageRoute(
          title: 'Check my number',
          builder: (_) => NumberCheckScreen(api: api))) ??
      false;

  @override
  State<NumberCheckScreen> createState() => _NumberCheckScreenState();
}

class _NumberCheckScreenState extends State<NumberCheckScreen> {
  bool _busy = false;
  String? _why, _number;

  Future<void> _start() async {
    setState(() {
      _busy = true;
      _why = null;
    });
    final (:number, :shown) = await UpdaterService.simNumber();
    String? why, known;
    if (number != null) {
      final r = await widget.api
          .send('POST', '/api/number', body: {'number': number});
      r.ok ? known = '${r.data['number']}' : why = r.error;
    } else if (!shown) {
      why = 'This phone does not show the number of its SIM.';
    }
    if (!mounted) return;
    if (known != null) HapticFeedback.mediumImpact();
    setState(() {
      _busy = false;
      _why = why;
      _number = known;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (_number case final n?) {
      return AppPage(title: 'Check my number', children: [
        EmptyState(
            icon: CupertinoIcons.checkmark_seal,
            title: 'Your number is checked',
            message: own('+91 $n')),
        FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Done')),
      ]);
    }
    return AppPage(title: 'Check my number', children: [
      const EmptyState(
          icon: CupertinoIcons.device_phone_portrait,
          title: 'One tap, and it is done',
          message:
              'Your phone shows the number of its SIM. Tap it, and My Bike does the rest. No SMS and no code.'),
      if (_why != null)
        Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
            child: Text(_why!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: Type.body, color: p.danger))),
      FilledButton(
          onPressed: _busy ? null : _start,
          child: _busy
              ? const CupertinoActivityIndicator()
              : const Text('Show my number')),
    ]);
  }
}
