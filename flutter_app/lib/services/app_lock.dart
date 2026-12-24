import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme.dart';
import '../widgets/words.dart';
import '../layout.dart';

/// Optional lock that uses whatever the phone uses: fingerprint, face, or its
/// own PIN or pattern.
class AppLock {
  static const _key = 'mb_app_lock', _afterKey = 'mb_app_lock_after';

  /// Minutes away before it locks again; 0 is at once.
  static const choices = [0, 1, 3, 5, 30];
  static final enabled = ValueNotifier(false);
  static final after = ValueNotifier(1);
  static DateTime? _excused;

  /// The app is covered until its owner confirms.
  static bool covered = false;

  /// Call before the app itself opens something outside, such as the photo
  /// gallery: coming back from there does not ask again.
  static void excuseOnce() => _excused = DateTime.now();
  static bool _takeExcuse(DateTime leftAt) {
    final e = _excused;
    _excused = null;
    return e != null && leftAt.difference(e).inSeconds.abs() < 8;
  }

  static final _auth = LocalAuthentication();

  static Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    enabled.value = prefs.getBool(_key) ?? false;
    final m = prefs.getInt(_afterKey);
    after.value = choices.contains(m) ? m! : 1;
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

  static Future<void> setAfter(int minutes) async {
    after.value = minutes;
    await (await SharedPreferences.getInstance()).setInt(_afterKey, minutes);
  }

  static Future<void> reset() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
    await prefs.remove(_afterKey);
    enabled.value = false;
    after.value = 1;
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
  late bool _locked = widget.active && AppLock.enabled.value;
  bool _asking = false;
  DateTime? _leftAt;
  bool _excused = false;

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
      if (_asking || !widget.active || !AppLock.enabled.value) return;
      // Closed before the phone takes its picture for the list of open apps.
      _excused = AppLock._takeExcuse(_leftAt!);
      if (AppLock.after.value == 0 && !_excused) {
        setState(() => _locked = true);
      }
    } else if (state == AppLifecycleState.resumed) {
      final away =
          _leftAt == null ? Duration.zero : DateTime.now().difference(_leftAt!);
      _leftAt = null;
      if (_asking || !widget.active || !AppLock.enabled.value) return;
      if (!_excused &&
          !_locked &&
          away >= Duration(minutes: AppLock.after.value)) {
        setState(() => _locked = true);
      }
      _excused = false;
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
    AppLock.covered = _locked;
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
                                fontSize: Type.large,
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
