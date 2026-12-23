import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data/local_db.dart';
import '../widgets/ios_ui.dart';

/// Whether this person lets Claude read their photos and records. Nothing is
/// sent to it before they have said yes.
class AiConsent {
  static String get _key => 'mb_ai_ok_${LocalDb.owner}';

  /// Null when they were never asked.
  static Future<bool?> get() async =>
      (await SharedPreferences.getInstance()).getBool(_key);

  static Future<void> set(bool ok) async =>
      (await SharedPreferences.getInstance()).setBool(_key, ok);

  /// Asks the first time only.
  static Future<bool> ask(BuildContext context) async {
    final before = await get();
    if (before != null || !context.mounted) return before ?? false;
    final ok = await confirmDialog(context,
        title: 'Let Claude AI help?',
        message:
            'To read bills and papers and to answer as Sufi, the photo or question and the records needed for it are sent to Claude, an AI service by Anthropic. Without it petrol slips are still read on this phone. You can change this in Profile.',
        action: 'Allow');
    await set(ok);
    return ok;
  }
}
