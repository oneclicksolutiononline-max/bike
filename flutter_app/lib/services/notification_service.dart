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

  static Future<void> syncAlertSummary(List alerts,
      {String lang = 'mr'}) async {
    if (!_ready) return;
    final urgent = alerts
        .where((a) => a['severity'] == 'error' || a['severity'] == 'warning')
        .toList();
    if (urgent.isEmpty) {
      await _plugin.cancel(1001);
      return;
    }
    final top = urgent.first as Map;
    final isMr = lang == 'mr';
    final title = isMr
        ? '${urgent.length} बाईक सूचना लक्ष आवश्यक'
        : '${urgent.length} bike alert${urgent.length > 1 ? 's' : ''} need attention';
    await _plugin.show(
      1001,
      title,
      '${top['title']} — ${top['subtitle']}',
      NotificationDetails(
        android: AndroidNotificationDetails(
          'bike_alerts',
          isMr ? 'बाईक सूचना' : 'Bike Alerts',
          channelDescription: isMr
              ? 'सर्व्हिस आणि कागदपत्रे मुदत स्मरणपत्रे'
              : 'Service due and document expiry reminders',
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
    );
  }
}
