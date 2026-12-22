import 'package:flutter/material.dart';
import '../theme.dart';

/// First-launch language selector defaulting to Marathi (mr).
class LanguagePickerScreen extends StatefulWidget {
  final String initialLang;
  final ValueChanged<String> onSelected;

  const LanguagePickerScreen({
    super.key,
    this.initialLang = 'mr',
    required this.onSelected,
  });

  @override
  State<LanguagePickerScreen> createState() => _LanguagePickerScreenState();
}

class _LanguagePickerScreenState extends State<LanguagePickerScreen> {
  late String _lang = widget.initialLang;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              Center(
                child: Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    color: BikeColors.primary,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Icon(Icons.two_wheeler_rounded,
                      color: Colors.white, size: 38),
                ),
              ),
              const SizedBox(height: 22),
              Text(
                _lang == 'mr' ? 'भाषा निवडा' : 'Choose Language',
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 26, fontWeight: FontWeight.w800, height: 1.35),
              ),
              const SizedBox(height: 8),
              Text(
                _lang == 'mr'
                    ? 'तुम्ही ही भाषा नंतर सेटिंग्ज > भाषा मधून कधीही बदलू शकता.'
                    : 'You can switch anytime from Settings > Language.',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 15,
                    color:
                        isDark ? BikeColors.darkMuted : BikeColors.lightMuted,
                    height: 1.45),
              ),
              const SizedBox(height: 28),
              _LangCard(
                title: 'मराठी (Marathi)',
                subtitle: 'डीफॉल्ट भाषा • संपूर्ण अ‍ॅप मराठीत',
                selected: _lang == 'mr',
                onTap: () => setState(() => _lang = 'mr'),
              ),
              const SizedBox(height: 12),
              _LangCard(
                title: 'English',
                subtitle: 'Full app in professional English',
                selected: _lang == 'en',
                onTap: () => setState(() => _lang = 'en'),
              ),
              const Spacer(),
              SizedBox(
                height: 56,
                child: FilledButton(
                  onPressed: () => widget.onSelected(_lang),
                  child: Text(
                    _lang == 'mr' ? 'पुढे जा' : 'Continue',
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LangCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  const _LangCard({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
            color: selected
                ? BikeColors.primary
                : (isDark ? BikeColors.darkBorder : BikeColors.lightBorder),
            width: selected ? 2.2 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            height: 1.35)),
                    const SizedBox(height: 3),
                    Text(subtitle,
                        style: TextStyle(
                            fontSize: 13.5,
                            color: isDark
                                ? BikeColors.darkMuted
                                : BikeColors.lightMuted)),
                  ],
                ),
              ),
              Icon(
                selected ? Icons.check_circle_rounded : Icons.circle_outlined,
                color: selected
                    ? BikeColors.primary
                    : (isDark ? BikeColors.darkMuted : BikeColors.lightMuted),
                size: 26,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
