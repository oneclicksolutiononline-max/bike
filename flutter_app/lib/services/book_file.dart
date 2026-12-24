import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// The booklet as an A4 file. Every release has its own six, so what is
/// printed is about the My Bike on this phone.
class BookFile {
  static const _releases =
      'https://github.com/oneclicksolutiononline-max/bike/releases';

  /// Replaced in tests.
  static http.Client Function() newClient = http.Client.new;

  static String name(String lang, {required bool across}) =>
      'MyBike-guide-$lang-${across ? 'landscape' : 'portrait'}.pdf';

  /// Null when it cannot be fetched now. Fetched once for each version.
  static Future<File?> fetch(String lang,
      {required bool across, required String version}) async {
    final file = name(lang, across: across);
    final client = newClient();
    try {
      final dir = Directory(
          '${(await getApplicationSupportDirectory()).path}/book/$version');
      final kept = File('${dir.path}/$file');
      if (await kept.exists()) return kept;
      // The newest one, should this version have none.
      for (final from in ['download/v$version', 'latest/download']) {
        final r = await client
            .get(Uri.parse('$_releases/$from/$file'))
            .timeout(const Duration(seconds: 90));
        if (r.statusCode != 200 ||
            String.fromCharCodes(r.bodyBytes.take(5)) != '%PDF-') {
          continue;
        }
        // Those of earlier versions are of no use any more.
        if (await dir.parent.exists()) {
          await for (final old in dir.parent.list()) {
            if (old.path != dir.path) await old.delete(recursive: true);
          }
        }
        await dir.create(recursive: true);
        return await kept.writeAsBytes(r.bodyBytes, flush: true);
      }
    } catch (_) {
    } finally {
      client.close();
    }
    return null;
  }
}
