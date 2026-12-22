import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Native Android notifications for due/overdue service & expiring RC/PUC/Insurance.
class NotificationService {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  static Future<void> init() async {
    if (_ready) return;
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    await _plugin.initialize(const InitializationSettings(android: android));
    await _plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
    _ready = true;
  }

  static Future<void> syncAlertSummary(List alerts) async {
    if (!_ready) return;
    final urgent = alerts
        .where((a) => a['severity'] == 'error' || a['severity'] == 'warning')
        .toList();
    if (urgent.isEmpty) {
      await _plugin.cancel(1001);
      return;
    }
    final top = urgent.first as Map;
    await _plugin.show(
      1001,
      urgent.length == 1
          ? '1 bike alert needs attention'
          : '${urgent.length} bike alerts need attention',
      '${top['title']} — ${top['subtitle']}',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'bike_alerts',
          'Bike Alerts',
          channelDescription: 'Service due and document expiry reminders',
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
    );
  }
}
