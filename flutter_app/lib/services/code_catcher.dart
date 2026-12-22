import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Picks up an emailed code without typing: from the button in the email, or
/// from the clipboard after the rider copied it.
class CodeCatcher with WidgetsBindingObserver {
  static const _channel = MethodChannel('com.mybike.my_bike/gps');

  /// Which codes to take: `login` or `step_up`.
  final String purpose;

  /// Whether a copied number may be used now.
  final bool Function() wantsCopied;

  /// [email] is set when the code came from the button.
  final void Function(String code, String? email) onCode;
  String? _lastCopied;

  CodeCatcher(
      {required this.purpose, required this.wantsCopied, required this.onCode});

  void start() {
    WidgetsBinding.instance.addObserver(this);
    unawaited(_look());
  }

  void stop() => WidgetsBinding.instance.removeObserver(this);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_look());
  }

  Future<void> _look() async {
    String? link;
    try {
      link = await _channel.invokeMethod<String>('takeCodeLink');
    } catch (_) {}
    if (link != null) {
      final q = Uri.splitQueryString(link);
      final code = q['code'] ?? '';
      if (q['for'] == purpose && _isCode(code)) return onCode(code, q['email']);
    }
    if (!wantsCopied()) return;
    // Android lets an app read the clipboard only once it is in front.
    await Future<void>.delayed(const Duration(milliseconds: 350));
    final copied =
        (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim() ?? '';
    if (!_isCode(copied) || copied == _lastCopied || !wantsCopied()) return;
    _lastCopied = copied;
    onCode(copied, null);
  }

  static bool _isCode(String s) => RegExp(r'^\d{6}$').hasMatch(s);
}
