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
  static const version = 30900;
  static const seenKey = 'mb_guide_seen';

  static const lines = [
    'A clear map during a trip, with petrol, food, hospitals and help one tap away',
    'Updates run by themselves in one popup, with live progress',
    'The number on the bell goes away once you have read the alerts',
    'Share My Bike with a link that downloads by itself',
  ];
  static const adminLines = ['Admin: costs, income, people, plans and keys'];

  static List<GuideStep> steps({required bool admin}) => [
        const GuideStep('home_alerts', 'Alerts',
            'Service and papers that are due show up here. The number counts only what you have not read, and goes away once you open it.',
            tab: 0),
        const GuideStep('tab_profile', 'Your page',
            'Your details, your bike and all settings are here. Tap it.',
            tap: true),
        const GuideStep('row_phones', 'Signed-in phones',
            'See every phone that uses your account, and sign one out from here, also when it is lost.'),
        const GuideStep('row_updates', 'App updates',
            'Press Update once and My Bike does the rest. The popup shows the download and the installation live.'),
        const GuideStep('row_share', 'Share My Bike',
            'Send a friend the link: the download starts by itself. Or send the app itself to a phone next to you.'),
        const GuideStep('row_double', 'Find double entries',
            'Finds bills and petrol that were saved twice, so that you can remove them.'),
        const GuideStep('row_backup', 'Backup and restore',
            'Puts all records and photos in one file, locked with your password. You can bring them back on any phone.'),
        if (admin) ...const [
          GuideStep('row_admin', 'Admin',
              'Only you see this. Tap it to see what My Bike costs and earns.',
              tap: true),
          GuideStep('admin_money', 'Income and costs',
              'What Cloudflare, Google Maps and Claude cost day by day, and what is left over.'),
          GuideStep('admin_bills', 'Costs and bills',
              'Enter the dollar rate here first. Costs in dollars are then counted in rupees.'),
          GuideStep('admin_limits', 'Limits and warnings',
              'Set the most you want to spend. You are warned in time, and what costs money can be stopped.'),
          GuideStep('admin_people', 'People',
              'Everyone who uses My Bike, with their plan, their use and what they cost.'),
          GuideStep('admin_plans', 'Plans and prices',
              'Enter your own prices for Basic, Plus and Premium. Nothing is sold until you switch it on.'),
          GuideStep('admin_keys', 'API keys',
              'The keys of Google, Claude and Cashfree are kept here, locked. Nobody else sees them.'),
        ],
        GuideStep('row_guide', 'What is new',
            'You can open this guide again here whenever you like.',
            tab: admin ? 4 : null),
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
