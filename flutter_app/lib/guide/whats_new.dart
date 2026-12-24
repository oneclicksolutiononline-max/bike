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
  static const version = 31800;
  static const seenKey = 'mb_guide_seen';

  static const lines = [
    'You decide: every permission in plain words, and taken back with one tap',
    'Home, Trips, Transactions and Reports look calmer',
    'Something wrong or missing? Write to My Bike and get the answer in the app',
    'A backup every week by itself, kept on your phone',
    'What is kept, who gets it and how you delete it: read it under Privacy and terms',
    'Forgot to start a trip? Tap one of your usual ways, and the kilometres are filled in',
    'Your data is yours: start afresh or delete your account, and take it back within days',
    'A booklet about the whole app: every part step by step, with pictures, in English, Hindi and Marathi. Read it here or print it on A4',
  ];
  static const adminLines = <String>[];

  static List<GuideStep> steps({required bool admin}) => [
        const GuideStep(
            'tab_profile', 'Your page', 'What is new is on your page. Tap it.',
            tab: 0, tap: true),
        const GuideStep('row_approvals', 'My approvals',
            'Everything you agreed to stands here, with the day. Read it, take it back, or save it as a PDF.'),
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
