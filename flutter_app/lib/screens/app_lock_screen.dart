import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../services/app_lock.dart';
import '../theme.dart';
import '../widgets/ios_ui.dart';

/// Turning the lock on, and how soon it closes again.
class AppLockScreen extends StatelessWidget {
  const AppLockScreen({super.key});

  static String label(int minutes) => switch (minutes) {
        0 => 'Immediately',
        1 => 'After 1 minute',
        _ => 'After $minutes minutes',
      };

  /// Shown behind "App lock" in Profile.
  static String get summary =>
      AppLock.enabled.value ? label(AppLock.after.value) : 'Off';

  Future<void> _turn(BuildContext context, bool on) async {
    if (on && !await AppLock.available()) {
      if (context.mounted) {
        showSnack(context,
            'Set a PIN, pattern, fingerprint or face on your phone first.',
            error: true);
      }
      return;
    }
    await AppLock.set(on);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([AppLock.enabled, AppLock.after]),
        builder: (context, _) {
          final p = context.palette;
          final on = AppLock.enabled.value;
          return AppPage(title: 'App lock', children: [
            Section(
              footer: on
                  ? null
                  : 'My Bike then opens only with your fingerprint, face or phone PIN.',
              children: [
                RowTile(
                    icon: CupertinoIcons.lock,
                    title: 'App lock',
                    subtitle: 'Fingerprint, face or phone PIN',
                    trailing: CupertinoSwitch(
                        value: on,
                        activeTrackColor: BikeColors.activeGreen,
                        onChanged: (v) => _turn(context, v))),
              ],
            ),
            if (on)
              Section(
                header: 'Lock again',
                footer:
                    'Trip tracking and directions keep running while the app is locked.',
                children: [
                  for (final m in AppLock.choices)
                    RowTile(
                        title: label(m),
                        subtitle:
                            m == 0 ? 'As soon as you leave the app' : null,
                        trailing: m == AppLock.after.value
                            ? Icon(CupertinoIcons.checkmark_alt,
                                size: 21, color: p.accent)
                            : null,
                        onTap: () => AppLock.setAfter(m)),
                ],
              ),
          ]);
        },
      );
}
