import 'package:flutter/services.dart';
import '../l10n/tongue.dart';

/// The booklet: every part of the app, step by step, in three languages. Its
/// text is in assets/book; the PDF of it (scripts/book/make_pdf.mjs) is made
/// from the same files.
class Book {
  static const languages = {
    'en': 'English',
    'hi': 'हिन्दी',
    'mr': 'मराठी',
  };

  final String lang;
  final Map<String, String> names;
  final List<BookChapter> chapters;
  final Map<String, String> _words;
  Book._(this.lang, this.names, this.chapters, this._words);

  /// The booklet in the language of the app, or in the nearest there is.
  static String get usual => switch (Tongue.code.value) {
        'ur' => 'hi',
        final l when languages.containsKey(l) => l,
        _ => 'en'
      };

  late final List<BookTopic> topics = [for (final c in chapters) ...c.topics];

  /// A text of the app in the language of the booklet.
  String word(String text) => _words[text] ?? text;

  /// [text] in pieces; the marked ones are words from the app itself, as they
  /// are on its buttons in this language.
  List<({String text, bool key})> pieces(String text) {
    final out = <({String text, bool key})>[];
    var at = 0;
    for (final m in RegExp(r'\{([^}]+)\}').allMatches(text)) {
      if (m.start > at)
        out.add((text: text.substring(at, m.start), key: false));
      out.add((text: _words[m[1]] ?? m[1]!, key: true));
      at = m.end;
    }
    if (at < text.length) out.add((text: text.substring(at), key: false));
    return out;
  }

  static Future<Book> load(String lang, [AssetBundle? from]) async {
    final files = from ?? rootBundle;
    Future<List<String>> lines(String path) async =>
        (await files.loadString(path)).trimRight().split('\n');
    final [said, order, en, own] = await Future.wait([
      lines('assets/book/$lang.txt'),
      lines('assets/book/topics.txt'),
      lines('assets/lang/en.txt'),
      lines('assets/lang/$lang.txt'),
    ]);
    return parse(lang, said, order, {
      for (final (i, w) in en.indexed)
        if (i < own.length) w: own[i]
    });
  }

  static Book parse(String lang, List<String> said, List<String> order,
      Map<String, String> words) {
    final pictures = {
      for (final l in order)
        if (l.contains('|') && !l.startsWith('#'))
          l.split('|')[0].trim(): [
            for (final x in l.split('|')[1].split(','))
              if (x.trim().isNotEmpty && x.trim() != '-')
                'assets/book/$lang/${x.trim()}.webp'
          ]
    };
    final names = <String, String>{};
    final chapters = <BookChapter>[];
    for (final line in said) {
      if (line.length < 3) continue;
      final rest = line.substring(2), space = rest.indexOf(' ');
      final id = space < 0 ? rest : rest.substring(0, space);
      final after = space < 0 ? '' : rest.substring(space + 1);
      switch (line.substring(0, 2)) {
        case '@ ':
          names[id] = after;
        case '= ':
          chapters.add(BookChapter(after, []));
        case '# ':
          chapters.last.topics.add(
              BookTopic(id, after, chapters.last.title, pictures[id] ?? []));
        case '- ':
          chapters.last.topics.last.steps.add(rest);
        case '! ':
          chapters.last.topics.last.tip = rest;
        default:
          chapters.last.topics.last.about = line;
      }
    }
    return Book._(lang, names, chapters, words);
  }

  /// Over the steps of [t]: not everything is something to do.
  String over(BookTopic t) => names[t.id == 'about'
      ? 'can'
      : t.id.startsWith('fix_')
          ? 'check'
          : 'steps']!;
}

class BookChapter {
  final String title;
  final List<BookTopic> topics;
  BookChapter(this.title, this.topics);
}

class BookTopic {
  final String id, title, chapter;
  final List<String> pictures;
  final List<String> steps = [];
  String about = '', tip = '';
  BookTopic(this.id, this.title, this.chapter, this.pictures);
}
