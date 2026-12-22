import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import '../api_client.dart';
import '../l10n/app_localizations.dart';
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
      if (!can || !mounted) return;
      final ok = await _auth.authenticate(
        localizedReason: AppLocalizations.of(context).unlockMyBike,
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
      } else if (mounted) {
        setState(() => _error = 'Enter your PIN to sign in again.');
      }
    } catch (_) {}
  }

  Future<void> _tapKey(String k) async {
    if (_busy) return;
    final l = AppLocalizations.of(context);
    // Never turn an unreachable auth endpoint into PIN setup on an unknown device.
    if (widget.offlineMode && !widget.enrolledLocally) {
      setState(() => _error = l.pinConnectOnce);
      return;
    }

    HapticFeedback.lightImpact();
    setState(() => _error = null);
    if (k == 'back') {
      if (_pin.isNotEmpty) {
        setState(() => _pin = _pin.substring(0, _pin.length - 1));
      }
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
          _error = l.pinIncorrect;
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
          _error = l.pinMismatch;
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
          _error = l.pinOfflineIncorrect;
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
    final l = AppLocalizations.of(context);
    final p = context.palette;
    final shortScreen = MediaQuery.sizeOf(context).height < 700;
    final needsOnlineSetup = widget.offlineMode && !widget.enrolledLocally;
    final title = needsOnlineSetup
        ? l.offlineMode
        : (!widget.pinSet && !widget.offlineMode
            ? (_step == 1 ? l.pinCreateTitle : l.pinConfirmTitle)
            : l.pinWelcomeBack);
    final sub = needsOnlineSetup
        ? l.pinOfflineServerSubtitle
        : (widget.offlineMode
            ? l.pinOfflineUnlockSubtitle
            : (!widget.pinSet ? l.pinSetupSubtitle : l.pinUnlockSubtitle));

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const SizedBox(height: 16),
                  Container(
                    width: 68,
                    height: 68,
                    decoration: BoxDecoration(
                        color: BikeColors.primary,
                        borderRadius: BorderRadius.circular(16)),
                    child: const Icon(Icons.two_wheeler_rounded,
                        color: Colors.white, size: 40),
                  ),
                  const SizedBox(height: 18),
                  Text(title,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 26,
                          letterSpacing: -0.8,
                          fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Text(sub,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color: p.muted, fontSize: 15, height: 1.35)),
                  if (needsOnlineSetup) ...[
                    const SizedBox(height: 24),
                    FilledButton(
                        onPressed: widget.onRetryOnline,
                        child: Text(l.retryConnection)),
                  ] else ...[
                    SizedBox(height: shortScreen ? 20 : 34),
                    Semantics(
                      label: '${_pin.length} of 4 digits entered',
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: List.generate(
                          4,
                          (i) => AnimatedContainer(
                            duration: const Duration(milliseconds: 140),
                            margin: const EdgeInsets.symmetric(horizontal: 12),
                            width: 14,
                            height: 14,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: i < _pin.length
                                  ? p.accent
                                  : Colors.transparent,
                              border: Border.all(
                                  color: i < _pin.length ? p.accent : p.muted,
                                  width: 1.4),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 40),
                      child: Center(
                        child: _busy
                            ? const CupertinoActivityIndicator()
                            : Text(_error ?? '',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    color: p.danger,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500)),
                      ),
                    ),
                    SizedBox(height: shortScreen ? 6 : 18),
                    _keypad(p, shortScreen ? 64 : 76),
                  ],
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _keypad(BikePalette p, double size) {
    Widget digit(String k) => _Key(
        size: size,
        color: p.isDark ? p.surface : Colors.white,
        label: k,
        onTap: () => _tapKey(k),
        child: Text(k,
            textScaler: TextScaler.noScaling,
            style: TextStyle(
                fontSize: 30, fontWeight: FontWeight.w400, color: p.text)));
    Widget row(List<Widget> keys) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (final k in keys)
            Padding(
                padding: const EdgeInsets.symmetric(horizontal: 11), child: k)
        ]));
    return Column(children: [
      row([digit('1'), digit('2'), digit('3')]),
      row([digit('4'), digit('5'), digit('6')]),
      row([digit('7'), digit('8'), digit('9')]),
      row([
        widget.pinSet || widget.enrolledLocally
            ? _Key(
                size: size,
                label: 'Use fingerprint',
                onTap: _tryBiometric,
                child:
                    Icon(Icons.fingerprint_rounded, size: 32, color: p.accent))
            : SizedBox(width: size, height: size),
        digit('0'),
        _Key(
            size: size,
            label: 'Delete',
            onTap: () => _tapKey('back'),
            child: Icon(CupertinoIcons.delete_left, size: 27, color: p.text)),
      ]),
    ]);
  }
}

class _Key extends StatelessWidget {
  final double size;
  final Color color;
  final String label;
  final VoidCallback onTap;
  final Widget child;
  const _Key(
      {required this.size,
      this.color = Colors.transparent,
      required this.label,
      required this.onTap,
      required this.child});

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: Material(
          color: color,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            highlightColor: context.palette.fill,
            onTap: onTap,
            child: SizedBox(
                width: size, height: size, child: Center(child: child)),
          ),
        ),
      );
}
