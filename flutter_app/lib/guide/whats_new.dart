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
  static const version = 32100;
  static const seenKey = 'mb_guide_seen';

  static const lines = [
    'The meter morning and evening: type it or take a photo, and My Bike finds the kilometres that are in no trip',
    'A new insurance or PUC puts the old one away, and Home no longer says expired',
    'Trips the phone noticed by itself: how many there are, and what each one was',
    'A trip is drawn whole: where the GPS was silent, the road of your earlier trips closes the gap',
    'Saved at once, also where the internet is weak: photos follow by themselves',
    'Your own bike stands in the studio on Home, without what was behind it',
    'The story of your month, page by page',
    'After an accident your family gets the place by SMS too, without internet: Profile, Help after a crash',
  ];
  static const adminLines = <String>[];

  static List<GuideStep> steps({required bool admin}) => [
        const GuideStep(
            'tab_profile', 'Your page', 'What is new is on your page. Tap it.',
            tab: 0, tap: true),
        const GuideStep('row_help', 'Help after a crash',
            'Your family gets the place by SMS too, also without internet. Open it once and allow SMS.'),
        const GuideStep('row_report', 'Report a problem',
            'Write what is wrong or what you wish for. Photos help. The answer comes back here.'),
        const GuideStep('row_backup', 'Backup and restore',
            'Switch on the weekly backup, and it is made by itself.'),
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
