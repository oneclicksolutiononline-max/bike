import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import '../layout.dart';
import '../theme.dart';
import '../widgets/update_sheet.dart';
import '../widgets/words.dart';
import 'guide.dart';

/// What the guide after an update shows. With a new version that brings
/// something to show: raise [version] and replace the steps.
class WhatsNew {
  static const version = 31100;
  static const seenKey = 'mb_guide_seen';

  static const lines = [
    'A shared vehicle is followed with the phone locked too, when that phone has My Bike',
    'Share your vehicle with a link: see on the map where it is, and only you end the trip',
    'The petrol that is left goes down during the trip and after every trip',
    'Petrol filled into a nearly full tank is now counted correctly',
    'The app opens with a short ride through the town to your pin',
  ];
  static const adminLines = ['Admin: also on the computer, as My Bike Studio'];

  static List<GuideStep> steps({required bool admin}) => [
        const GuideStep('home_range', 'Petrol left',
            'How far the petrol in the tank should last. It goes down while you ride, and below it you see what the last trip took.',
            tab: 0),
        const GuideStep('home_lend', 'Share vehicle',
            'Someone takes your bike? Send them a link. They start the trip in My Bike or in their browser, you see it live here, and only you can end it.'),
        const GuideStep('tab_profile', 'Your page',
            'Your details, your bike and all settings are here. Tap it.',
            tap: true),
        if (admin)
          const GuideStep('row_admin', 'Admin',
              'All of this is on the computer too. Open studio.oneclicksolution.online there and sign in with the same Google account.'),
        const GuideStep('row_guide', 'What is new',
            'You can open this guide again here whenever you like.'),
      ];
}

/// Asks whether to be shown around. True for yes.
Future<bool> askForGuide(BuildContext context,
        {required String version, required bool admin}) async =>
    await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: const Color(0x8A080C10),
      builder: (c) {
        final p = c.palette;
        return SafeArea(
          child: Centred(
            most: 520,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Material(
                color: p.isDark
                    ? const Color(0xFF1B1E22)
                    : const Color(0xFFF6F7F9),
                borderRadius: BorderRadius.circular(34),
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Flexible(
                        child: SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text('What is new in My Bike $version',
                                  style: const TextStyle(
                                      fontSize: Type.large,
                                      letterSpacing: -.8,
                                      fontWeight: FontWeight.w700)),
                              const SizedBox(height: 14),
                              NewsLines(lines: [
                                ...WhatsNew.lines,
                                if (admin) ...WhatsNew.adminLines
                              ], color: p.surface),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                          onPressed: () => Navigator.pop(c, true),
                          child: const Text('Show me where')),
                      TextButton(
                          onPressed: () => Navigator.pop(c, false),
                          child: Text('Skip',
                              style: TextStyle(
                                  fontSize: Type.body,
                                  fontWeight: FontWeight.w600,
                                  color: p.text))),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ) ??
    false;
