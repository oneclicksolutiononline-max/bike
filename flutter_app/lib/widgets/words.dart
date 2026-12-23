import 'package:flutter/material.dart' as m;
import 'package:flutter/widgets.dart' hide Text;
import '../l10n/tongue.dart';

/// Flutter's own `Text`, in the language of the app. Files of the app hide
/// Flutter's and use this one, so nothing has to be marked for translation.
class Text extends StatelessWidget {
  final String? data;
  final InlineSpan? textSpan;
  final TextStyle? style;
  final TextAlign? textAlign;
  final bool? softWrap;
  final TextOverflow? overflow;
  final TextScaler? textScaler;
  final int? maxLines;
  final String? semanticsLabel;

  const Text(String this.data,
      {super.key,
      this.style,
      this.textAlign,
      this.softWrap,
      this.overflow,
      this.textScaler,
      this.maxLines,
      this.semanticsLabel})
      : textSpan = null;

  const Text.rich(InlineSpan this.textSpan,
      {super.key,
      this.style,
      this.textAlign,
      this.softWrap,
      this.overflow,
      this.textScaler,
      this.maxLines,
      this.semanticsLabel})
      : data = null;

  @override
  Widget build(BuildContext context) {
    // Built again when the language changes, also where it is const.
    Localizations.maybeLocaleOf(context);
    final said = data == null ? null : Tongue.say(data!);
    final span = data != null
        ? null
        : Tongue.code.value == 'en'
            ? textSpan!
            : _said(textSpan!);
    final style = _otherScript.hasMatch(said ?? span!.toPlainText())
        ? _roomy(this.style)
        : this.style;
    // A name or a time in Latin letters reads from the left also on a page
    // that reads from the right, but stays on that page's side.
    final arabic = _arabic.hasMatch(said ?? span!.toPlainText());
    final mirrored = !arabic && Directionality.of(context) == TextDirection.rtl;
    final align = !mirrored
        ? textAlign
        : switch (textAlign) {
            null || TextAlign.start => TextAlign.right,
            TextAlign.end => TextAlign.left,
            final other => other,
          };
    final direction = arabic
        ? TextDirection.rtl
        : mirrored
            ? TextDirection.ltr
            : null;
    return said != null
        ? m.Text(said,
            style: style,
            textAlign: align,
            textDirection: direction,
            softWrap: softWrap,
            overflow: overflow,
            textScaler: textScaler,
            maxLines: maxLines,
            semanticsLabel: semanticsLabel == null ? null : tr(semanticsLabel!))
        : m.Text.rich(span!,
            style: style,
            textAlign: align,
            textDirection: direction,
            softWrap: softWrap,
            overflow: overflow,
            textScaler: textScaler,
            maxLines: maxLines,
            semanticsLabel: semanticsLabel);
  }

  static final _otherScript = RegExp('[\u0600-\u06FF\u0900-\u0D7F]');
  static final _arabic = RegExp('[\u0600-\u06FF]');

  /// Signs above and below the letters need height, and joined letters must
  /// not be pushed together.
  static TextStyle _roomy(TextStyle? s) {
    final least = Tongue.code.value == 'ur' ? 1.45 : 1.3;
    final h = s?.height;
    return (s ?? const TextStyle()).copyWith(
        letterSpacing: 0,
        // Some phones draw Urdu in a very tall script.
        height: h == null
            ? (Tongue.code.value == 'ur' ? least : null)
            : (h < least ? least : h));
  }

  static InlineSpan _said(InlineSpan s) {
    if (s is! TextSpan) return s;
    final said = s.text == null ? null : Tongue.say(s.text!);
    return TextSpan(
        text: said,
        style: s.style != null && said != null && _otherScript.hasMatch(said)
            ? _roomy(s.style)
            : s.style,
        recognizer: s.recognizer,
        children: [for (final c in s.children ?? const []) _said(c)]);
  }
}
