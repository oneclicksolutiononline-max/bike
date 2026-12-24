import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import '../l10n/tongue.dart';
import '../layout.dart';
import '../theme.dart';
import '../widgets/ios_ui.dart';
import '../widgets/words.dart';

/// What is kept, who gets it, how it is deleted, and the terms. The same text
/// is on the website (app/scripts/build-legal.mjs).
class LegalScreen extends StatelessWidget {
  const LegalScreen({super.key});

  static Future<List<String>> text(String lang) async => [
        for (final l in (await rootBundle.loadString('assets/legal/$lang.txt'))
            .split('\n'))
          if (l.trim().isNotEmpty) l
      ];

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
      valueListenable: Tongue.code,
      builder: (context, lang, _) => FutureBuilder(
          key: ValueKey(lang),
          future: text(lang),
          builder: (context, s) => AppPage(
              title: 'Privacy and terms',
              children: s.data == null
                  ? const [LoadingBlock()]
                  : _page(context, s.data!))));

  List<Widget> _page(BuildContext context, List<String> lines) {
    final p = context.palette;
    const body = TextStyle(fontSize: Type.body, height: 1.55);
    final out = <Widget>[];
    var part = <Widget>[];
    void end() {
      if (part.isEmpty) return;
      out.add(Panel(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: part)));
      part = [];
    }

    for (final l in lines) {
      final rest = l.length > 2 ? l.substring(2) : '';
      switch (l.substring(0, 2)) {
        case '@ ':
          if (rest.startsWith('since ')) {
            out.add(Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(own(rest.substring(6)),
                    style: TextStyle(fontSize: Type.small, color: p.muted))));
          }
        case '# ':
          end();
          out.add(Padding(
              padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
              child: Semantics(
                  header: true,
                  child: Text(own(rest),
                      style: const TextStyle(
                          fontSize: Type.large,
                          letterSpacing: -.6,
                          fontWeight: FontWeight.w700)))));
        case '= ':
          end();
          part.add(Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Text(own(rest),
                  style: const TextStyle(
                      fontSize: Type.section,
                      height: 1.3,
                      fontWeight: FontWeight.w700))));
        case '- ':
          part.add(Padding(
              padding: const EdgeInsets.only(top: 6),
              child:
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(
                    padding: const EdgeInsetsDirectional.only(top: 9, end: 11),
                    child: SizedBox.square(
                        dimension: 6,
                        child: DecoratedBox(
                            decoration: BoxDecoration(
                                color: p.accent, shape: BoxShape.circle)))),
                Expanded(child: Text(own(rest), style: body)),
              ])));
        default:
          part.add(Text(own(l), style: body));
      }
    }
    end();
    return out;
  }
}
