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
  static const version = 31600;
  static const seenKey = 'mb_guide_seen';

  static const lines = [
    'Forgot to start a trip? Tap one of your usual ways, and the kilometres are filled in',
    'Your data is yours: start afresh or delete your account, and take it back within days',
    'A booklet about the whole app: every part step by step, with pictures, in English, Hindi and Marathi. Read it here or print it on A4',
    'Everything that is due for your bike is in sight on Home, without sliding',
    'The map on Home is clear: its look is in a small list, and the kilometres of today stand below it',
  ];
  static const adminLines = <String>[];

  static List<GuideStep> steps({required bool admin}) => [
        const GuideStep(
            'tab_profile', 'Your page', 'What is new is on your page. Tap it.',
            tab: 0, tap: true),
        const GuideStep('row_about', 'About My Bike',
            'How everything in the app works, step by step and with pictures. You can print it too.'),
        const GuideStep('row_delete', 'Delete my data',
            'Start afresh with no records, or delete your account. Both can be taken back for some days.'),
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
