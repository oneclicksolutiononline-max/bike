import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import '../l10n/tongue.dart';
import '../layout.dart';
import '../services/consents.dart';
import '../theme.dart';
import '../widgets/ios_ui.dart';
import '../widgets/words.dart';
import 'modals.dart' show showBikeSheet;

/// Asks for one approval. True and false are answers; null is none.
Future<bool?> askApproval(BuildContext context, String purpose,
        {String? hint}) =>
    showBikeSheet<bool>(
        context,
        'Do you agree?',
        Builder(
            builder: (c) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      NoticeView(purpose: purpose),
                      if (hint != null) ...[
                        Text(hint,
                            style: TextStyle(
                                fontSize: Type.label,
                                height: 1.45,
                                color: c.palette.muted)),
                        const SizedBox(height: 14),
                      ],
                      // The same size and one tap each.
                      FilledButton(
                          onPressed: () => Navigator.pop(c, true),
                          child: const Text('I agree')),
                      const SizedBox(height: 10),
                      OutlinedButton(
                          onPressed: () => Navigator.pop(c, false),
                          child: const Text('I do not agree')),
                    ])));

/// The whole notice: what, what for, who else, what without it, and how it is
/// taken back.
class NoticeView extends StatelessWidget {
  final String purpose;
  const NoticeView({super.key, required this.purpose});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
      valueListenable: Tongue.code,
      builder: (context, lang, _) => FutureBuilder(
          key: ValueKey('$lang $purpose'),
          initialData: Consents.ready(purpose, lang),
          future: Consents.notice(purpose, lang: lang),
          builder: (context, s) {
            final n = s.data;
            if (n == null) return const LoadingBlock();
            final p = context.palette;
            return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(own(n.title),
                      style: const TextStyle(
                          fontSize: Type.large,
                          height: 1.25,
                          letterSpacing: -.5,
                          fontWeight: FontWeight.w700)),
                  const SizedBox(height: 12),
                  Panel(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final (i, x) in n.parts.indexed) ...[
                            if (i > 0) const SizedBox(height: 13),
                            Text(own(x.head),
                                style: TextStyle(
                                    fontSize: Type.small,
                                    fontWeight: FontWeight.w700,
                                    color: p.accent)),
                            const SizedBox(height: 2),
                            Text(own(x.text),
                                style: const TextStyle(
                                    fontSize: Type.body, height: 1.45)),
                          ],
                        ]),
                  ),
                  for (final x in [n.rights, n.complain])
                    Padding(
                        padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                        child: Text(own(x),
                            style: TextStyle(
                                fontSize: Type.label,
                                height: 1.45,
                                color: p.muted))),
                  const SizedBox(height: 4),
                ]);
          }));
}
