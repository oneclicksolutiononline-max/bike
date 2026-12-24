import 'dart:async';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:permission_handler/permission_handler.dart';
import '../api_client.dart';
import '../services/app_lock.dart';
import '../services/consents.dart';
import '../services/gps_tracker.dart';
import '../theme.dart';
import 'modals.dart';
import '../widgets/words.dart';
import '../layout.dart';

typedef _GuideStep = ({
  IconData icon,
  String title,
  String text,
  String action,
  Future<bool> Function() isDone,
  Future<void> Function() run,
});

/// First-run guide: one permission or choice at a time, each can be skipped.
class SetupGuide extends StatefulWidget {
  final BikeApi api;
  final VoidCallback onDone;
  const SetupGuide({super.key, required this.api, required this.onDone});

  @override
  State<SetupGuide> createState() => _SetupGuideState();
}

class _SetupGuideState extends State<SetupGuide> with WidgetsBindingObserver {
  int _at = 0;
  bool _done = false;
  bool _busy = false;

  late final List<_GuideStep> _steps = [
    (
      icon: CupertinoIcons.location_fill,
      title: 'Track your trips',
      text:
          'My Bike uses location only between Start and End, to draw your route and count kilometres.',
      action: 'Allow location',
      isDone: () async =>
          Consents.has('location') &&
          await _granted(Permission.locationWhenInUse),
      run: () async {
        if (await Consents.need('location')) {
          await _ask(Permission.locationWhenInUse);
        }
      },
    ),
    (
      icon: CupertinoIcons.bell_fill,
      title: 'See the trip on your lock screen',
      text:
          'A notification shows distance and time while you ride, and reminds you about service and documents.',
      action: 'Allow notifications',
      isDone: () => _granted(Permission.notification),
      run: () => _ask(Permission.notification),
    ),
    (
      icon: CupertinoIcons.battery_full,
      title: 'Keep tracking with the screen off',
      text:
          'Some phones stop apps to save battery. Let My Bike run in the background so that no part of a trip is missed.',
      action: 'Allow in background',
      isDone: GpsTracker.batteryUnrestricted,
      run: GpsTracker.askBatteryUnrestricted,
    ),
    (
      icon: CupertinoIcons.camera_fill,
      title: 'Read bills from a photo',
      text:
          'Take a photo of a petrol slip or garage bill and the form fills itself.',
      action: 'Allow camera',
      isDone: () async =>
          Consents.has('photos') && await _granted(Permission.camera),
      run: () async {
        if (await Consents.need('photos')) await _ask(Permission.camera);
      },
    ),
    (
      icon: CupertinoIcons.lock_fill,
      title: 'Lock the app',
      text:
          'Open My Bike with your fingerprint, face or phone PIN. You can change this any time in Profile.',
      action: 'Turn on app lock',
      isDone: () async => AppLock.enabled.value,
      run: () => AppLock.set(true),
    ),
    (
      icon: Icons.two_wheeler_rounded,
      title: 'Add your bike',
      text: 'Name, tank size and mileage are enough to start.',
      action: 'Add bike',
      isDone: () async {
        final r = await widget.api.get('/api/bikes');
        return ((r.data['bikes'] as List?) ?? const []).isNotEmpty;
      },
      run: () => openBikeSheet(context, widget.api, onSaved: () {}),
    ),
  ];

  static Future<bool> _granted(Permission p) async {
    try {
      return await p.isGranted;
    } catch (_) {
      return false;
    }
  }

  static Future<void> _ask(Permission p) async {
    try {
      final s = await p.request();
      if (s.isPermanentlyDenied) await openAppSettings();
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The answer may have been given in Android settings.
    if (state == AppLifecycleState.resumed) unawaited(_check());
  }

  Future<void> _check() async {
    final at = _at;
    final done = await _steps[at].isDone();
    if (mounted && at == _at) setState(() => _done = done);
  }

  Future<void> _run() async {
    if (_done) return _next();
    setState(() => _busy = true);
    await _steps[_at].run();
    if (!mounted) return;
    setState(() => _busy = false);
    await _check();
    if (_done && mounted) {
      await Future<void>.delayed(const Duration(milliseconds: 450));
      if (mounted) _next();
    }
  }

  void _next() {
    if (_at == _steps.length - 1) return widget.onDone();
    setState(() {
      _at++;
      _done = false;
    });
    unawaited(_check());
  }

  void _previous() => setState(() {
        _at--;
        _done = false;
        unawaited(_check());
      });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = _steps[_at];
    return PopScope(
      canPop: _at == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _previous();
      },
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 8, 22, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Expanded(
                    child: Text('Step ${_at + 1} of ${_steps.length}',
                        style: TextStyle(fontSize: Type.label, color: p.muted)),
                  ),
                  TextButton(
                      onPressed: widget.onDone, child: const Text('Skip all')),
                ]),
                const SizedBox(height: 6),
                Row(children: [
                  for (int i = 0; i < _steps.length; i++) ...[
                    if (i > 0) const SizedBox(width: 6),
                    Expanded(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        height: 4,
                        decoration: BoxDecoration(
                            color: i <= _at ? BikeColors.primary : p.track,
                            borderRadius: BorderRadius.circular(2)),
                      ),
                    ),
                  ],
                ]),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 260),
                    child: Center(
                      key: ValueKey(_at),
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                                _done
                                    ? CupertinoIcons.checkmark_circle_fill
                                    : s.icon,
                                size: 76,
                                color: _done ? p.success : p.text),
                            const SizedBox(height: 20),
                            Text(s.title,
                                style: const TextStyle(
                                    fontSize: Type.title,
                                    height: 1.12,
                                    letterSpacing: -1.1,
                                    fontWeight: FontWeight.w700)),
                            const SizedBox(height: 10),
                            Text(s.text,
                                style: TextStyle(
                                    fontSize: Type.heading,
                                    height: 1.45,
                                    color: p.muted)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                FilledButton(
                    onPressed: _busy ? null : _run,
                    child: Text(!_done
                        ? s.action
                        : _at == _steps.length - 1
                            ? 'Start using My Bike'
                            : 'Continue')),
                const SizedBox(height: 6),
                Visibility(
                  visible: !_done,
                  maintainSize: true,
                  maintainAnimation: true,
                  maintainState: true,
                  child: TextButton(
                      onPressed: _busy ? null : _next,
                      child: const Text('Not now')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
