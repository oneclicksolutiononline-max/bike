import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:my_bike/l10n/tongue.dart';
import 'package:my_bike/theme.dart';
import 'package:my_bike/widgets/words.dart';

/// The home screen of a phone with the widget of My Bike on it, as Android
/// draws it (android/app/src/main/res/layout/bike_widget.xml).
class WidgetPicture extends StatelessWidget {
  final Locale locale;
  const WidgetPicture({super.key, required this.locale});

  @override
  Widget build(BuildContext context) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: BikeTheme.light(),
      locale: locale,
      supportedLocales: Tongue.locales,
      localizationsDelegates: Tongue.delegates,
      home: Scaffold(
        body: DecoratedBox(
          decoration: const BoxDecoration(
              gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                Color(0xFF22343F),
                Color(0xFF3E5A66),
                Color(0xFFB8653C)
              ])),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Column(children: [
                const SizedBox(height: 60),
                const Text('9:41',
                    style: TextStyle(
                        fontSize: 72,
                        height: 1,
                        fontWeight: FontWeight.w300,
                        color: Colors.white)),
                const SizedBox(height: 46),
                _card(),
                const Spacer(),
                Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      for (final c in const [
                        Color(0xFF4CB963),
                        Color(0xFF4A90D9),
                        Color(0xFFE8E8EC)
                      ])
                        _tile(c),
                      ClipRRect(
                          borderRadius: BorderRadius.circular(17),
                          child: Image.asset('assets/bike/icon.webp',
                              width: 62, height: 62)),
                    ]),
                const SizedBox(height: 26),
              ]),
            ),
          ),
        ),
      ));

  Widget _tile(Color c) => Container(
      width: 62,
      height: 62,
      decoration:
          BoxDecoration(color: c, borderRadius: BorderRadius.circular(17)));

  Widget _card() {
    const quiet = TextStyle(fontSize: 13, color: Color(0xFF5B616A));
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
      decoration: BoxDecoration(
          color: Colors.white, borderRadius: BorderRadius.circular(24)),
      child: Row(children: [
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Shine 125', style: quiet),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              const Text('370',
                  style: TextStyle(
                      fontSize: 38,
                      height: 1.15,
                      letterSpacing: -1.6,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF111315))),
              const SizedBox(width: 6),
              Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text('km left', style: quiet.copyWith(fontSize: 14))),
            ]),
            const SizedBox(height: 6),
            const ClipRRect(
                borderRadius: BorderRadius.all(Radius.circular(3)),
                child: LinearProgressIndicator(
                    value: .64,
                    minHeight: 6,
                    color: Color(0xFFFF5A1F),
                    backgroundColor: Color(0xFFE1E5E9))),
            const SizedBox(height: 7),
            const Text('6.70 L in the tank', style: quiet),
            const Text('42.6 km today', style: quiet),
          ]),
        ),
        const SizedBox(width: 12),
        Container(
          height: 52,
          constraints: const BoxConstraints(minWidth: 86, maxWidth: 124),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          alignment: Alignment.center,
          decoration: BoxDecoration(
              color: const Color(0xFFFF5A1F),
              borderRadius: BorderRadius.circular(26)),
          child: const Text('Start trip',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF111315))),
        ),
      ]),
    );
  }
}
