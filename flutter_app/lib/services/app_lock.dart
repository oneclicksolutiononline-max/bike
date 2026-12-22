import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme.dart';

/// Optional lock that uses whatever the phone uses: fingerprint, face, or its
/// own PIN or pattern.
class AppLock {
  static const _key = 'mb_app_lock';
  static final enabled = ValueNotifier(false);
  static final _auth = LocalAuthentication();

  static Future<void> init() async {
    enabled.value =
        (await SharedPreferences.getInstance()).getBool(_key) ?? false;
  }

  static Future<bool> available() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  static Future<bool> confirm(String reason) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        options:
            const AuthenticationOptions(biometricOnly: false, stickyAuth: true),
      );
    } catch (_) {
      return false;
    }
  }

  /// Turning it on or off both need the phone's owner. Returns the new state.
  static Future<bool> set(bool on) async {
    if (!await confirm(on ? 'Turn on app lock' : 'Turn off app lock')) {
      return enabled.value;
    }
    await (await SharedPreferences.getInstance()).setBool(_key, on);
    return enabled.value = on;
  }

  static Future<void> reset() async {
    await (await SharedPreferences.getInstance()).remove(_key);
    enabled.value = false;
  }
}

/// Covers the whole app, open pages included, until the phone's owner confirms.
class AppLockGate extends StatefulWidget {
  final bool active;
  final Widget child;
  const AppLockGate({super.key, required this.active, required this.child});

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  // Long enough for a permission dialog or a quick look at another app.
  static const _grace = Duration(seconds: 30);
  late bool _locked = widget.active && AppLock.enabled.value;
  bool _asking = false;
  DateTime? _leftAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_locked) _unlock();
  }

  @override
  void didUpdateWidget(AppLockGate old) {
    super.didUpdateWidget(old);
    // Signing in just now is proof enough.
    if (!widget.active) _locked = false;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _leftAt ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final away =
          _leftAt == null ? Duration.zero : DateTime.now().difference(_leftAt!);
      _leftAt = null;
      if (_asking || !widget.active || !AppLock.enabled.value) return;
      if (away >= _grace && !_locked) setState(() => _locked = true);
      if (_locked) _unlock();
    }
  }

  Future<void> _unlock() async {
    if (_asking) return;
    _asking = true;
    final ok = await AppLock.confirm('Unlock My Bike');
    _asking = false;
    if (ok && mounted) setState(() => _locked = false);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // Kept in place, so nothing being filled in is lost.
        ExcludeSemantics(excluding: _locked, child: widget.child),
        if (_locked)
          Positioned.fill(
            child: PopScope(
              canPop: false,
              child: Material(
                color: context.palette.bg,
                child: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        const Spacer(),
                        Icon(CupertinoIcons.lock_fill,
                            size: 52, color: context.palette.text),
                        const SizedBox(height: 18),
                        const Text('My Bike is locked',
                            style: TextStyle(
                                fontSize: 24,
                                letterSpacing: -0.7,
                                fontWeight: FontWeight.w700)),
                        const Spacer(),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                              onPressed: _unlock, child: const Text('Unlock')),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
