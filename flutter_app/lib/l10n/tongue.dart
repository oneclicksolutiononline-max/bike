import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_localizations.dart';
import 'app_localizations_en.dart';

typedef Language = ({String code, String own, String english});

/// The language the app speaks.
///
/// Every text is written in English in the code. `assets/lang/en.txt` lists
/// them, one per line, and each other language has the same lines in its own
/// file. `{}` stands for any words and `{#}` for a number. The words change
/// where they are shown (see `words.dart`), so texts made by the server are
/// covered too. `translations_later` holds finished files of more languages: to
/// add one, move its file to `assets/lang` and name it in [languages].
class Tongue {
  static const languages = <Language>[
    (code: 'en', own: 'English', english: 'English'),
    (code: 'mr', own: 'मराठी', english: 'Marathi'),
    (code: 'hi', own: 'हिन्दी', english: 'Hindi'),
    (code: 'ur', own: 'اردو', english: 'Urdu'),
  ];
  static const _key = 'mb_language';

  static const delegates = <LocalizationsDelegate<Object>>[
    EnglishTexts(),
    GlobalMaterialLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ];
  static final locales = [for (final l in languages) Locale(l.code)];

  static final code = ValueNotifier('en');
  static Language get now => languages.firstWhere((l) => l.code == code.value);

  /// For the phone's speech recognition.
  static String get speech => code.value == 'ur' ? 'ur_IN' : '${code.value}_IN';

  static Map<String, String> _exact = const {};
  static List<_Pattern> _patterns = const [];
  static final _done = <String, String>{};

  /// Texts that had no translation, for the tests.
  @visibleForTesting
  static Set<String>? missing;

  static Future<void> init() async {
    final saved = (await SharedPreferences.getInstance()).getString(_key);
    if (saved != null && languages.any((l) => l.code == saved)) {
      await _use(saved);
    }
  }

  /// Nobody has chosen a language on this phone yet.
  static Future<bool> untouched() async =>
      (await SharedPreferences.getInstance()).getString(_key) == null;

  static Future<void> choose(String to) async {
    await _use(to);
    await (await SharedPreferences.getInstance()).setString(_key, to);
  }

  static Future<void> _use(String to) async {
    if (to == code.value) return;
    if (to != 'en') {
      Future<List<String>> lines(String c) async =>
          (await rootBundle.loadString('assets/lang/$c.txt', cache: false))
              .trimRight()
              .split('\n');
      teach(await lines('en'), await lines(to));
      await initializeDateFormatting(to);
      // Everything else in the app has the usual digits as well.
      DateFormat.useNativeDigitsByDefaultFor(to, false);
    }
    Intl.defaultLocale = to;
    code.value = to;
  }

  @visibleForTesting
  static void teach(List<String> english, List<String> other) {
    assert(english.length == other.length);
    final exact = <String, String>{}, patterns = <_Pattern>[];
    for (final (i, e) in english.indexed) {
      e.contains('{')
          ? patterns.add(_Pattern(e, other[i]))
          : exact[e] = other[i];
    }
    // The most exact one first: "{#} km left" before "{} left".
    patterns.sort((a, b) => b.weight.compareTo(a.weight));
    _exact = exact;
    _patterns = patterns;
    _done.clear();
  }

  static final _letters = RegExp('[A-Za-z]{2}');

  /// [text] in the chosen language; as it is when it is someone's own words.
  static String say(String text) {
    if (text.startsWith(_own)) return text.substring(1);
    if (code.value == 'en' || !_letters.hasMatch(text)) return text;
    final known = _done[text];
    if (known != null) return known;
    final said = _find(text) ?? _list(text);
    if (said == null) missing?.add(text);
    if (_done.length > 3000) _done.clear();
    return _done[text] = said ?? text;
  }

  static String? _find(String text) {
    final t = text.trim();
    final hit = _exact[t];
    if (hit != null) return text == t ? hit : text.replaceFirst(t, hit);
    // Two texts in one line.
    for (final by in const [' · ', '\n']) {
      if (t.contains(by)) return text.split(by).map(say).join(by);
    }
    // "Distance: 12 km", where only the name in front is a text of the app.
    final colon = t.indexOf(': ');
    final name = colon < 0 ? null : _exact[t.substring(0, colon)];
    if (name != null) return '$name: ${say(t.substring(colon + 2))}';
    for (final p in _patterns) {
      final m = p.match.firstMatch(t);
      if (m == null) continue;
      final said = p.fill([
        for (var i = 1; i <= m.groupCount; i++) _kept(say(m[i]!)),
      ]);
      return text == t ? said : text.replaceFirst(t, said);
    }
    return null;
  }

  /// Keeps "9:05 AM" in its order inside a line that reads from the right.
  static String _kept(String part) =>
      code.value == 'ur' && part.contains(RegExp('[A-Za-z]'))
          ? '\u2066$part\u2069'
          : part;

  /// "Parking, toll" where every part is a text of the app.
  static String? _list(String text) {
    if (!text.contains(', ')) return null;
    final said = text.split(', ').map(_find);
    return said.contains(null) ? null : said.join(', ');
  }

  static const _own = '\u2060';
}

class _Pattern {
  final RegExp match;
  final int weight;
  final String _to;
  _Pattern(String english, this._to)
      : match = RegExp(
            '^${english.splitMapJoin(_hole, onMatch: (m) => m[0] == '{#}' ? r'([\d,.]+)' : '(.+?)', onNonMatch: RegExp.escape)}\$',
            dotAll: true),
        weight = english.replaceAll('{}', '').length;

  static final _hole = RegExp(r'\{#?\d?\}');

  /// Holes are filled in the order of the English text, or by their number
  /// ({1} is the first) where the other language wants them elsewhere.
  String fill(List<String> parts) {
    var next = 0;
    return _to.replaceAllMapped(_hole, (m) {
      final n = int.tryParse(m[0]!.replaceAll(RegExp(r'\D'), ''));
      final i = n == null ? next++ : n - 1;
      return i < parts.length ? parts[i] : '';
    });
  }
}

/// Short for places that take a plain text, such as a hint in a field.
String tr(String text) => Tongue.say(text);

/// Someone's own words, such as a name or a note, are shown as written.
String own(String text) => '${Tongue._own}$text';

/// The texts of `app_en.arb` in English for every language; they change like
/// all others where they are shown.
class EnglishTexts extends LocalizationsDelegate<AppLocalizations> {
  const EnglishTexts();
  @override
  bool isSupported(Locale locale) => true;
  @override
  Future<AppLocalizations> load(Locale locale) =>
      SynchronousFuture(AppLocalizationsEn());
  @override
  bool shouldReload(EnglishTexts old) => false;
}
