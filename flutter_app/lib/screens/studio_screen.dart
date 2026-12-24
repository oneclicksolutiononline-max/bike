import 'dart:async';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import '../api_client.dart';
import '../services/studio.dart';
import '../theme.dart';
import '../widgets/bike_hero.dart';
import '../widgets/ios_ui.dart';
import '../widgets/media_image.dart';
import '../widgets/words.dart';

/// The person's own vehicle without its background, before it goes on Home.
class StudioScreen extends StatefulWidget {
  final BikeApi api;
  final String photo;
  const StudioScreen({super.key, required this.api, required this.photo});

  @override
  State<StudioScreen> createState() => _StudioScreenState();
}

class _StudioScreenState extends State<StudioScreen> {
  ({Cut? cut, String why})? _made;

  @override
  void initState() {
    super.initState();
    unawaited(_make());
  }

  Future<void> _make() async {
    setState(() => _made = null);
    final r = await Studio.make(widget.api, widget.photo);
    if (mounted) setState(() => _made = r);
  }

  Future<void> _use() async {
    final m = _made!;
    try {
      await Studio.use(widget.photo, m.cut!, m.why);
    } catch (_) {
      if (mounted) {
        showSnack(context, 'There is no room left on this phone.', error: true);
      }
      return;
    }
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette, m = _made, cut = m?.cut;
    return AppPage(title: 'Your bike in the studio', children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: AspectRatio(
          aspectRatio: 1.06,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 500),
            child: cut != null
                ? DecoratedBox(
                    key: const ValueKey('cut'),
                    decoration: BoxDecoration(gradient: BikeHero.floor(p)),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: LayoutBuilder(
                          builder: (_, box) => StudioStage(
                              cut: cut,
                              figure: '233',
                              size: Size(box.maxWidth, box.maxHeight))),
                    ),
                  )
                : Stack(
                    fit: StackFit.expand,
                    key: const ValueKey('photo'),
                    children: [
                        Image(
                            image: MediaImage(widget.api, widget.photo),
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) =>
                                ColoredBox(color: p.surface)),
                        if (m == null)
                          const ColoredBox(
                              color: Color(0x66000000),
                              child: Center(
                                  child: CupertinoActivityIndicator(
                                      radius: 16, color: Colors.white))),
                      ]),
          ),
        ),
      ),
      const SizedBox(height: 16),
      Text(
          m == null
              ? 'Taking the background away. This happens on your phone; the photo is sent nowhere.'
              : cut != null
                  ? 'This is how it stands on Home. The number shows your kilometres there. Your photo stays as it is.'
                  : switch (m.why) {
                      'none' =>
                        'The bike could not be told from what is behind it. Take the photo from the side, in good light, with the whole bike in view.',
                      'module' =>
                        'Google Play services have to bring what is needed for this first. Check the internet and try again.',
                      _ => 'That did not work. Try again.',
                    },
          style: TextStyle(height: 1.45, color: p.muted)),
      const SizedBox(height: 18),
      if (cut != null) ...[
        FilledButton(
            onPressed: () => unawaited(_use()),
            child: const Text('Show it on Home')),
        const SizedBox(height: 10),
        OutlinedButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep the photo as it is')),
      ] else if (m != null) ...[
        FilledButton(
            onPressed: () => unawaited(_make()),
            child: const Text('Try again')),
        const SizedBox(height: 10),
        OutlinedButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep the photo as it is')),
      ],
    ]);
  }
}
