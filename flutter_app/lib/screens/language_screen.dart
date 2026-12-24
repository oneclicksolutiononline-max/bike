import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import '../l10n/tongue.dart';
import '../theme.dart';
import '../widgets/ios_ui.dart';
import '../layout.dart';

/// Every language under its own name. The app changes at once.
class LanguageScreen extends StatefulWidget {
  const LanguageScreen({super.key});
  @override
  State<LanguageScreen> createState() => _LanguageScreenState();
}

class _LanguageScreenState extends State<LanguageScreen> {
  String _find = '';

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final f = _find.trim().toLowerCase();
    final found = [
      for (final l in Tongue.languages)
        if (l.own.toLowerCase().contains(f) ||
            l.english.toLowerCase().contains(f))
          l
    ];
    return AppPage(title: 'Language', children: [
      CupertinoSearchTextField(
        placeholder: tr('Search a language'),
        backgroundColor: p.surface,
        borderRadius: BorderRadius.circular(14),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 13),
        style: TextStyle(
            fontFamily: BikeTheme.fontFamily,
            fontFamilyFallback: BikeTheme.fontFamilyFallback,
            fontSize: Type.heading,
            color: p.text),
        onChanged: (v) => setState(() => _find = v),
      ),
      const SizedBox(height: 14),
      Section(
        footer:
            'The whole app changes to it. You can change it any time. Sufi speaks it too.',
        children: [
          for (final l in found)
            Semantics(
              selected: l.code == Tongue.code.value,
              child: RowTile(
                title: own(l.own),
                subtitle: l.own == l.english ? null : own(l.english),
                trailing: l.code == Tongue.code.value
                    ? Icon(CupertinoIcons.checkmark_alt,
                        size: 21, color: p.accent)
                    : null,
                onTap: () => Tongue.choose(l.code),
              ),
            ),
          if (found.isEmpty) const RowTile(title: 'Nothing found.'),
        ],
      ),
    ]);
  }
}
