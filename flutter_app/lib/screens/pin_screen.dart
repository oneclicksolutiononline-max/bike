import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import '../api_client.dart';
import '../services/secure_session.dart';
import '../theme.dart';

class PinUnlockScreen extends StatefulWidget {
  final BikeApi api;
  final bool pinSet;
  final bool offlineMode;
  final bool enrolledLocally;
  final VoidCallback onUnlocked;
  final VoidCallback onRetryOnline;

  const PinUnlockScreen({
    super.key,
    required this.api,
    required this.pinSet,
    this.offlineMode = false,
    this.enrolledLocally = false,
    required this.onUnlocked,
    required this.onRetryOnline,
  });

  @override
  State<PinUnlockScreen> createState() => _PinUnlockScreenState();
}

class _PinUnlockScreenState extends State<PinUnlockScreen> {
  final _auth = LocalAuthentication();
  String _pin = '';
  String _firstPin = '';
  int _step = 1;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.pinSet || widget.enrolledLocally) _tryBiometric();
  }

  Future<void> _tryBiometric() async {
    try {
      final can = await _auth.canCheckBiometrics;
      if (!can) return;
      final ok = await _auth.authenticate(
        localizedReason: 'Unlock My Bike',
        options:
            const AuthenticationOptions(biometricOnly: false, stickyAuth: true),
      );
      if (!ok || !mounted) return;
      if (widget.enrolledLocally && widget.offlineMode) {
        widget.onUnlocked();
        return;
      }
      final status = await widget.api.get('/api/auth/status');
      if (status.ok && status.data['authenticated'] == true) {
        widget.onUnlocked();
      } else if (status.isOffline && widget.enrolledLocally) {
        widget.onUnlocked();
      }
    } catch (_) {}
  }

  Future<void> _tapKey(String k) async {
    if (_busy) return;
    // Never turn an unreachable auth endpoint into PIN setup on an unknown device.
    if (widget.offlineMode && !widget.enrolledLocally) {
      setState(
          () => _error = 'Connect to internet once to set up this device.');
      return;
    }

    HapticFeedback.lightImpact();
    setState(() => _error = null);
    if (k == 'back') {
      if (_pin.isNotEmpty)
        setState(() => _pin = _pin.substring(0, _pin.length - 1));
      return;
    }
    if (_pin.length >= 4) return;
    setState(() => _pin += k);
    if (_pin.length < 4) return;

    final entered = _pin;
    setState(() {
      _pin = '';
      _busy = true;
    });

    // Offline unlock on previously enrolled device
    if (widget.offlineMode && widget.enrolledLocally) {
      final ok = await SecureSession.verifyOfflinePin(entered);
      if (ok) {
        widget.onUnlocked();
      } else {
        HapticFeedback.heavyImpact();
        setState(() {
          _busy = false;
          _error = 'Incorrect PIN.';
        });
      }
      return;
    }

    if (!widget.pinSet) {
      if (_step == 1) {
        setState(() {
          _firstPin = entered;
          _step = 2;
          _busy = false;
        });
        return;
      }
      if (entered != _firstPin) {
        setState(() {
          _step = 1;
          _firstPin = '';
          _busy = false;
          _error = 'PINs did not match. Try again.';
        });
        return;
      }
      final res = await widget.api
          .send('POST', '/api/auth/setup', body: {'pin': entered});
      if (res.ok) {
        await SecureSession.saveOfflinePinVerifier(entered);
        widget.onUnlocked();
      } else {
        setState(() {
          _step = 1;
          _busy = false;
          _error = res.error;
        });
      }
      return;
    }

    final res = await widget.api
        .send('POST', '/api/auth/login', body: {'pin': entered});
    if (res.ok) {
      await SecureSession.saveOfflinePinVerifier(entered);
      widget.onUnlocked();
    } else if (res.isOffline && widget.enrolledLocally) {
      final localOk = await SecureSession.verifyOfflinePin(entered);
      if (localOk) {
        widget.onUnlocked();
      } else {
        HapticFeedback.heavyImpact();
        setState(() {
          _busy = false;
          _error = 'Offline — incorrect PIN.';
        });
      }
    } else {
      HapticFeedback.heavyImpact();
      setState(() {
        _busy = false;
        _error = res.error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final needsOnlineSetup = widget.offlineMode && !widget.enrolledLocally;
    final title = needsOnlineSetup
        ? 'Offline'
        : (!widget.pinSet && !widget.offlineMode
            ? (_step == 1 ? 'Create your 4-digit PIN' : 'Confirm your PIN')
            : 'Welcome back');
    final sub = needsOnlineSetup
        ? 'Cannot reach server. Retry when online.'
        : (widget.offlineMode
            ? 'Unlock offline with your enrolled PIN'
            : (!widget.pinSet
                ? 'Protects your rides, fuel logs, RC & PUC photos.'
                : 'Enter your PIN to unlock My Bike'));

    return Scaffold(
      backgroundColor: isDark ? BikeColors.darkBg : BikeColors.cockpit,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
          child: Column(
            children: [
              const Spacer(),
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: BikeColors.primary,
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: [
                    BoxShadow(
                      color: BikeColors.primary.withValues(alpha: 0.4),
                      blurRadius: 24,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: const Icon(Icons.two_wheeler_rounded,
                    color: Colors.white, size: 38),
              ),
              const SizedBox(height: 20),
              Text(title,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text(sub,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, fontSize: 14)),
              if (needsOnlineSetup) ...[
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: widget.onRetryOnline,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Retry connection'),
                ),
              ],
              const SizedBox(height: 28),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(4, (i) {
                  final filled = i < _pin.length;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    margin: const EdgeInsets.symmetric(horizontal: 10),
                    width: filled ? 16 : 14,
                    height: filled ? 16 : 14,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color:
                          filled ? BikeColors.primaryDark : Colors.transparent,
                      border: Border.all(
                        color: filled ? BikeColors.primaryDark : Colors.white38,
                        width: 2,
                      ),
                    ),
                  );
                }),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 24,
                child: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : (_error != null
                        ? Text(_error!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                color: Color(0xFFFF8590),
                                fontWeight: FontWeight.w600))
                        : null),
              ),
              const Spacer(),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 300),
                child: GridView.count(
                  crossAxisCount: 3,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 1.35,
                  children: [
                    for (final k in [
                      '1',
                      '2',
                      '3',
                      '4',
                      '5',
                      '6',
                      '7',
                      '8',
                      '9'
                    ])
                      _KeyButton(label: k, onTap: () => _tapKey(k)),
                    (widget.pinSet || widget.enrolledLocally)
                        ? _KeyIconButton(
                            icon: Icons.fingerprint_rounded,
                            onTap: _tryBiometric)
                        : const SizedBox.shrink(),
                    _KeyButton(label: '0', onTap: () => _tapKey('0')),
                    _KeyIconButton(
                        icon: Icons.backspace_outlined,
                        onTap: () => _tapKey('back')),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }
}

class _KeyButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _KeyButton({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Center(
            child: Text(label,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.w700))),
      ),
    );
  }
}

class _KeyIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const _KeyIconButton({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Center(child: Icon(icon, color: Colors.white70, size: 26)),
      ),
    );
  }
}
