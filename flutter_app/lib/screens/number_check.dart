import 'dart:async';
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

/// Checks a mobile number as UPI apps do: a message from the person's own SIM
/// to My Bike's number. The message app opens with it written, so My Bike
/// needs no permission for it. Gives true once the number is known.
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

class _NumberCheckScreenState extends State<NumberCheckScreen>
    with WidgetsBindingObserver {
  static const _every = Duration(seconds: 3);
  Timer? _timer;
  DateTime? _until;
  bool _busy = false, _asking = false;
  String? _why, _number;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from the message app.
    if (state == AppLifecycleState.resumed && _until != null)
      unawaited(_look());
  }

  Future<void> _start() async {
    setState(() {
      _busy = true;
      _why = null;
    });
    final r = await widget.api.send('POST', '/api/number', body: const {});
    if (!mounted) return;
    setState(() => _busy = false);
    if (!r.ok) return setState(() => _why = r.error);
    final opened = await UpdaterService.openExternalUrl('smsto:${r.data['to']}',
        text: '${r.data['text']}');
    if (!mounted) return;
    if (!opened) {
      return setState(() => _why = 'No app for messages was found.');
    }
    setState(() => _until = DateTime.now()
        .add(Duration(minutes: (r.data['minutes'] as num?)?.toInt() ?? 10)));
    _timer?.cancel();
    _timer = Timer.periodic(_every, (_) => unawaited(_look()));
  }

  Future<void> _look() async {
    if (_asking || _until == null) return;
    _asking = true;
    final r = await widget.api.get('/api/number');
    _asking = false;
    if (!mounted || _until == null) return;
    final last = r.ok ? r.data['last'] : null;
    if (last == 'proven') {
      _stop();
      unawaited(HapticFeedback.mediumImpact());
      return setState(() => _number = '${r.data['number']}');
    }
    final why = switch (last) {
      'taken' => 'This number belongs to another account of My Bike.',
      'foreign' => 'Only Indian mobile numbers can be checked.',
      _ => last == 'over' || DateTime.now().isAfter(_until!)
          ? 'No message arrived. Send it again.'
          : null,
    };
    if (why == null) return;
    _stop();
    setState(() => _why = why);
  }

  void _stop() {
    _timer?.cancel();
    _until = null;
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
    Widget step(int n, String text) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
                width: 28,
                child: Text(own('$n'),
                    style: TextStyle(
                        fontSize: Type.body,
                        fontWeight: FontWeight.w700,
                        color: p.accent))),
            Expanded(
                child: Text(text,
                    style: const TextStyle(fontSize: Type.body, height: 1.4))),
          ]),
        );
    return AppPage(title: 'Check my number', children: [
      Panel(
        child: Column(children: [
          step(1, 'Your message app opens with a message to My Bike.'),
          step(2, 'Send it as it is, from the SIM with your number.'),
          step(3, 'Come back. My Bike sees by itself that it has arrived.'),
        ]),
      ),
      if (_why != null)
        Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
            child: Text(_why!,
                style: TextStyle(fontSize: Type.body, color: p.danger))),
      if (_until != null) ...[
        const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: CupertinoActivityIndicator(radius: 13)),
        const Text('Waiting for your message',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: Type.body, fontWeight: FontWeight.w600)),
        const SizedBox(height: 14),
        OutlinedButton(
            onPressed: _busy ? null : _start,
            child: const Text('Open the message again')),
      ] else
        FilledButton(
            onPressed: _busy ? null : _start,
            child: _busy
                ? const CupertinoActivityIndicator()
                : const Text('Open the message')),
      const SizedBox(height: 12),
      Text(
          'It costs what one SMS costs in your plan. My Bike cannot read your messages.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: Type.small, height: 1.4, color: p.muted)),
    ]);
  }
}
