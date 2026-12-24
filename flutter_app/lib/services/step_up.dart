import 'package:flutter/widgets.dart';
import '../api_client.dart';
import '../widgets/ios_ui.dart';
import 'google_auth.dart';

/// A fresh proof of who is asking, for what costs money or concerns others. It
/// lasts a few minutes and is only kept in memory.
abstract final class StepUp {
  static String? _token;
  static DateTime _until = DateTime(2000);
  static void forget() => _token = null;

  @visibleForTesting
  static void use(String token) {
    _token = token;
    _until = DateTime.now().add(const Duration(minutes: 4));
  }

  static Future<String?> token(BuildContext context, BikeApi api,
      {String why =
          'This can cost money or concern others, so choose your Google account once more.'}) async {
    if (_token != null && _until.isAfter(DateTime.now())) return _token;
    if (!await confirmDialog(context,
        title: 'Confirm it is you', message: why, action: 'Continue')) {
      return null;
    }
    String error;
    try {
      final id = await googleIdToken();
      if (id == null) return null;
      final r = await api
          .send('POST', '/api/auth/step-up/verify', body: {'id_token': id});
      if (r.ok) {
        use('${r.data['step_up_token']}');
        return _token;
      }
      error = r.isOffline ? 'No internet connection. Try again.' : r.error;
    } catch (_) {
      error = 'Google could not confirm it is you. Try again.';
    }
    if (context.mounted) showSnack(context, error, error: true);
    return null;
  }

  /// Sends a change with the proof. Null when the person did not go on.
  static Future<ApiResult?> send(
      BuildContext context, BikeApi api, String method, String path,
      [Map<String, dynamic>? body]) async {
    for (var again = false;; again = true) {
      final t = await token(context, api);
      if (t == null) return null;
      final r = await api.sendWithExtraHeaders(method, path,
          body: body, extraHeaders: {'X-Step-Up-Token': t});
      if (r.data['needs_step_up'] != true || again || !context.mounted) {
        return r;
      }
      forget();
    }
  }
}
