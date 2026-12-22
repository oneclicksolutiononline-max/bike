import 'dart:collection';
import 'dart:math';

/// Date in India, by which the server decides what "today" is.
String indiaToday() => DateTime.now()
    .toUtc()
    .add(const Duration(hours: 5, minutes: 30))
    .toIso8601String()
    .substring(0, 10);

/// One answer of the server.
class Answer {
  /// Says to the server which answer this is.
  final String tag;

  /// Number of the newest change that was known when it was made.
  final int rev;

  /// What it was made from, as "bike|module|month"; "*" is any.
  final List<String> deps;
  final Map<String, dynamic> data;

  /// Rough length of the answer as text.
  final int size;
  Answer(this.tag, this.rev, this.deps, this.data, this.size);

  List<String> get _parts => tag.split('.');
  String get version => _parts.last;

  /// The day it belongs to, for answers that depend on the date.
  String? get day => deps.contains('@day') ? _parts[1] : null;

  Map<String, dynamic> toJson() =>
      {'tag': tag, 'rev': rev, 'deps': deps, 'size': size, 'data': data};

  static Answer? fromJson(Map<String, dynamic> j) => switch (j) {
        {
          'tag': final String tag,
          'rev': final int rev,
          'deps': final List deps,
          'data': final Map<String, dynamic> data
        } =>
          Answer(tag, rev, deps.cast<String>(), data, j['size'] as int? ?? 0),
        _ => null,
      };
}

/// A message of the server about what changed. [changed] is null when it
/// cannot say, and everything has to be checked.
class News {
  final int rev;
  final int? from;
  final String version;
  final List<String>? changed;
  const News(this.rev, this.from, this.version, this.changed);

  static News? fromJson(Object? j) => switch (j) {
        {'rev': final int rev, 'version': final String version} => News(
            rev,
            j['from'] as int?,
            version,
            (j['changed'] as List?)?.cast<String>()),
        _ => null,
      };
}

/// Answers in memory, and which of them are known to be right still.
class AnswerCache {
  final int maxEntries, maxChars;
  AnswerCache({this.maxEntries = 48, this.maxChars = 6000000});

  // Least recently used first.
  final _kept = LinkedHashMap<String, Answer>();
  final _changes = <String, int>{};
  int _chars = 0;

  /// All changes after [_base] and up to [rev] are in [_changes].
  int _base = 0;
  int? rev;
  String? version;

  int get length => _kept.length;
  int get chars => _chars;

  Answer? operator [](String path) {
    final a = _kept.remove(path);
    if (a != null) _kept[path] = a;
    return a;
  }

  /// Keeps [a] unless a newer answer is there already. Returns the one to use.
  Answer put(String path, Answer a) {
    final old = _kept.remove(path);
    final use =
        old != null && old.version == a.version && old.rev > a.rev ? old : a;
    _chars += use.size - (old?.size ?? 0);
    _kept[path] = use;
    while (
        _kept.length > maxEntries || (_chars > maxChars && _kept.length > 1)) {
      _chars -= _kept.remove(_kept.keys.first)!.size;
    }
    return use;
  }

  void clear() {
    _kept.clear();
    _changes.clear();
    _chars = _base = 0;
    rev = version = null;
  }

  /// Takes in what changed. Returns whether anything new was in it, and
  /// whether a message before this one is missing.
  ({bool news, bool gap}) hear(News n) {
    final changed = n.changed;
    if (changed == null || n.version != version || rev == null) {
      final same = n.version == version && n.rev == rev;
      _changes.clear();
      _base = rev = n.rev;
      version = n.version;
      return (news: !same, gap: false);
    }
    var news = false;
    for (final s in changed) {
      if ((_changes[s] ?? 0) >= n.rev) continue;
      _changes[s] = n.rev;
      news = true;
    }
    final gap = (n.from ?? 0) > rev!;
    if (!gap) rev = max(rev!, n.rev);
    if (_changes.length > 600) {
      // Long enough in use: what is older gets checked once.
      _changes.clear();
      _base = rev!;
    }
    return (news: news, gap: gap);
  }

  /// Whether nothing it was made from has changed, as far as is known.
  bool isCurrent(Answer a) {
    if (a.version != version || a.rev < _base) return false;
    final day = a.day;
    if (day != null && day != indiaToday()) return false;
    for (final MapEntry(key: scope, value: at) in _changes.entries) {
      if (at > a.rev && a.deps.any((d) => _touches(d, scope))) return false;
    }
    return true;
  }

  /// A change is known that this answer does not have yet.
  bool isOutdated(Answer a) =>
      a.version == version && a.rev >= _base && !isCurrent(a);

  static bool _touches(String dep, String scope) {
    final d = dep.split('|'), s = scope.split('|');
    if (d.length != 3 || s.length != 3) return false;
    for (var i = 0; i < 3; i++) {
      if (d[i] != '*' && d[i] != s[i]) return false;
    }
    return true;
  }
}

/// Makes the new answer out of the old one and what differs (see
/// `difference` in app/sync.js). Parts that did not change stay the same
/// objects.
Object? applyChange(Object? old, Map<String, dynamic> change) {
  if (change.containsKey('v')) return change['v'];
  final ops = change['l'];
  if (ops is List) {
    final from = old as List;
    return [
      for (final op in ops)
        if (op is List)
          ...from.sublist(op[0] as int, (op[0] as int) + (op[1] as int))
        else if ((op as Map)['p'] case [final int at, final Map c])
          applyChange(from[at], c.cast())
        else
          op['v'],
    ];
  }
  final out = <String, dynamic>{...(old as Map).cast<String, dynamic>()};
  for (final k in (change['d'] as List?) ?? const []) {
    out.remove(k);
  }
  for (final MapEntry(:key, :value) in (change['o'] as Map).entries) {
    out['$key'] = applyChange(out[key], (value as Map).cast());
  }
  return out;
}
