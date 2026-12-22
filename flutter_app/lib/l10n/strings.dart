/// Number input helpers. Devanagari and Arabic digits typed on a phone keyboard
/// are accepted and converted, although the app itself is in English.
abstract final class AppStrings {
  static String normalizeDigits(String input) {
    final buf = StringBuffer();
    for (final rune in input.runes) {
      if (rune >= 0x0966 && rune <= 0x096F) {
        buf.writeCharCode(0x30 + (rune - 0x0966));
      } else if (rune >= 0x0660 && rune <= 0x0669) {
        buf.writeCharCode(0x30 + (rune - 0x0660));
      } else {
        buf.writeCharCode(rune);
      }
    }
    return buf.toString();
  }

  static double? parseNum(String raw) {
    final cleaned = normalizeDigits(raw).replaceAll(',', '').trim();
    if (cleaned.isEmpty) return null;
    return double.tryParse(cleaned);
  }
}
