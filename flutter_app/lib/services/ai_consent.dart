import 'package:flutter/widgets.dart';
import '../api_client.dart';
import 'consents.dart';

/// Whether records may go to Claude AI. One of the approvals (consents.dart).
class AiConsent {
  /// Null when they were never asked.
  static Future<bool?> get() async =>
      Consents.has('ai') ? true : (Consents.of('ai') == null ? null : false);

  static Future<void> set(bool ok, BikeApi api) async =>
      ok ? await Consents.need('ai') : await Consents.takeBack('ai', api);

  /// Asks the first time only.
  static Future<bool> ask(BuildContext context) async =>
      await get() ?? await Consents.need('ai');
}
