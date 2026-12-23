import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import '../l10n/tongue.dart';

/// Native Android notifications for due/overdue service & expiring RC/PUC/Insurance.
class NotificationService {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  /// Rises when the notification about alerts was tapped.
  static final tapped = ValueNotifier(0);

  static Future<void> init() async {
    if (_ready) return;
    const android = AndroidInitializationSettings('@drawable/ic_stat_bike');
    await _plugin.initialize(const InitializationSettings(android: android),
        onDidReceiveNotificationResponse: (r) {
      if (r.id == _alerts) tapped.value++;
    });
    _ready = true;
    // My Bike was opened by that tap.
    final by = await _plugin.getNotificationAppLaunchDetails();
    if (by?.didNotificationLaunchApp == true &&
        by?.notificationResponse?.id == _alerts) {
      tapped.value++;
    }
  }

  static const _alerts = 1001;

  /// Takes the notification away, and with it the dot on the app's icon.
  static Future<void> clearAlerts() async {
    if (_ready) await _plugin.cancel(_alerts);
  }

  /// Tells about [unread] alerts that need something soon.
  static Future<void> syncAlertSummary(List<Map> unread) async {
    if (!_ready) return;
    final urgent = unread
        .where((a) => a['severity'] == 'error' || a['severity'] == 'warning')
        .toList();
    if (urgent.isEmpty) return clearAlerts();
    final top = urgent.first;
    await _plugin.show(
      _alerts,
      tr(urgent.length == 1
          ? '1 bike alert needs attention'
          : '${urgent.length} bike alerts need attention'),
      '${tr('${top['title']}')} — ${tr('${top['subtitle']}')}',
      NotificationDetails(
        android: AndroidNotificationDetails(
          'bike_alerts',
          tr('Bike Alerts'),
          channelDescription: tr('Service due and document expiry reminders'),
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
    );
  }
}
