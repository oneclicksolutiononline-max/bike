import 'package:flutter/foundation.dart';
import '../api_client.dart';
import '../services/gps_warmup.dart';
import 'account.dart';
import 'bike_store.dart';
import '../l10n/tongue.dart';

typedef SufiFigures = ({
  String? title,
  List<({String label, String value})> rows
});

/// An entry Sufi prepared. It is saved only when the person agrees.
class SufiEntry {
  final String id, title, path;
  final Map<String, dynamic> body;
  final List<({String label, String value})> rows;
  bool saved, busy = false;
  SufiEntry._(Map j)
      : id = '${j['id']}',
        title = '${j['title']}',
        path = '${j['path']}',
        body = Map<String, dynamic>.from(j['body'] as Map),
        rows = _rows(j['rows']),
        saved = j['saved'] == true;
}

/// A button to a page of the app, or to the way to a place.
typedef SufiButtonTo = ({
  String label,
  String? page,
  ({String name, double lat, double lng})? place
});

List<({String label, String value})> _rows(Object? l) => [
      for (final r in (l as List?) ?? const [])
        (label: '${(r as Map)['label']}', value: '${r['value']}')
    ];

class SufiMessage {
  final String id, text;
  final bool mine;
  final List<SufiFigures> figures;
  final List<SufiEntry> entries;
  final List<SufiButtonTo> buttons;
  final List<String> remembered;

  /// What went wrong with a question of the person, who may ask it again.
  String? problem;

  SufiMessage.mine(this.text, {this.id = ''})
      : mine = true,
        figures = const [],
        entries = const [],
        buttons = const [],
        remembered = const [];

  SufiMessage.fromJson(Map j)
      : id = '${j['id']}',
        text = '${j['text'] ?? ''}',
        mine = j['role'] == 'user',
        figures = [
          for (final c in (j['cards'] as List?) ?? const [])
            (title: (c as Map)['title']?.toString(), rows: _rows(c['rows']))
        ],
        entries = [
          for (final e in (j['entries'] as List?) ?? const [])
            SufiEntry._(e as Map)
        ],
        buttons = [
          for (final b in ((j['buttons'] as List?) ?? const []).cast<Map>())
            (
              label: '${b['label']}',
              page: b['page']?.toString(),
              place: switch (b['directions']) {
                {
                  'name': final Object name,
                  'lat': final num lat,
                  'lng': final num lng
                } =>
                  (name: '$name', lat: lat.toDouble(), lng: lng.toDouble()),
                _ => null,
              }
            )
        ],
        remembered = [
          for (final r in (j['remembered'] as List?) ?? const []) '$r'
        ];
}

/// The talk with Sufi. It lives as long as the app's pages, so an answer
/// still arrives when her page was closed meanwhile.
class SufiChat extends ChangeNotifier {
  final BikeStore store;
  final Account account;
  SufiChat({required this.store, required this.account});

  /// An older talk is left in the list and a blank one begins.
  static const fresh = Duration(minutes: 30);
  static const _mayWrite = {
    '/api/fuel',
    '/api/income',
    '/api/expenses',
    '/api/services'
  };

  final List<SufiMessage> messages = [];
  String? _id;
  bool thinking = false;
  bool opening = false;
  DateTime? _last;

  /// Rises with each talk; an answer to an earlier one is not shown in it.
  int _talk = 0;
  bool _gone = false;

  List<({String id, String title})> chats = const [];
  List<({String id, String fact})> memory = const [];

  BikeApi get _api => store.api;
  bool get blank => messages.isEmpty;

  /// Called when her page opens.
  void arrive() {
    final last = _last;
    if (!thinking && last != null && DateTime.now().difference(last) > fresh) {
      begin();
    }
  }

  void begin() {
    _talk++;
    messages.clear();
    _id = null;
    thinking = opening = false;
    _tell();
  }

  Future<void> ask(String text) async {
    final q = text.trim();
    if (q.isEmpty || thinking) return;
    messages.removeWhere((m) => m.problem != null && m.text == q);
    final mine = SufiMessage.mine(q);
    messages.add(mine);
    thinking = true;
    _last = DateTime.now();
    _tell();
    final talk = _talk;
    final at = GpsWarmup.position.value;
    final r = await _api.send('POST', '/api/sufi/ask',
        timeout: const Duration(seconds: 120),
        body: {
          'text': q,
          if (_id != null) 'chat_id': _id,
          'bike_id': store.bikeId,
          'name': account['first_name'],
          'language': Tongue.now.english,
          if (at != null) 'here': {'lat': at.latitude, 'lng': at.longitude},
        });
    if (_gone || talk != _talk) return;
    thinking = false;
    _last = DateTime.now();
    if (r.ok && r.data['message'] is Map) {
      _id = (r.data['chat'] as Map?)?['id']?.toString();
      messages.add(SufiMessage.fromJson(r.data['message'] as Map));
    } else if (r.needsAuth) {
      store.onSessionExpired?.call();
    } else {
      mine.problem = r.isOffline
          ? 'No internet connection. Sufi needs it to answer.'
          : r.error;
    }
    _tell();
  }

  /// Saves a prepared entry the way its own form would. Returns an error text,
  /// or null.
  Future<String?> save(SufiMessage m, SufiEntry e) async {
    if (e.saved || e.busy) return null;
    if (!_mayWrite.contains(e.path)) return 'This cannot be saved from here.';
    e.busy = true;
    _tell();
    final r = await store.sync.submit(
        id: e.id,
        type: e.path.split('/').last,
        path: e.path,
        body: {...e.body, 'client_id': e.id});
    e.busy = false;
    e.saved = r.ok;
    _tell();
    if (!r.ok) return r.error;
    await Future.wait([
      _api.send('POST', '/api/sufi/saved',
          body: {'message_id': m.id, 'entry_id': e.id}),
      store.refresh(),
    ]);
    return null;
  }

  // ---------- Earlier talks and what she remembers ----------
  Future<String?> loadList() async {
    final r = await _api.get('/api/sufi');
    if (!r.ok) return r.error;
    chats = [
      for (final c in (r.data['chats'] as List).cast<Map>())
        (id: '${c['id']}', title: '${c['title']}')
    ];
    memory = [
      for (final m in (r.data['memory'] as List).cast<Map>())
        (id: '${m['id']}', fact: '${m['fact']}')
    ];
    _tell();
    return null;
  }

  Future<String?> open(String id) async {
    begin();
    opening = true;
    _tell();
    final talk = _talk;
    final r = await _api.get('/api/sufi/chats/$id');
    if (_gone || talk != _talk) return null;
    opening = false;
    if (r.ok) {
      _id = id;
      _last = DateTime.now();
      messages.addAll([
        for (final m in (r.data['messages'] as List).cast<Map>())
          SufiMessage.fromJson(m)
      ]);
    }
    _tell();
    return r.ok ? null : r.error;
  }

  Future<String?> deleteChat(String id) async {
    final r = await _api.send('DELETE', '/api/sufi/chats/$id');
    if (!r.ok) return r.error;
    if (id == _id) begin();
    chats = [
      for (final c in chats)
        if (c.id != id) c
    ];
    _tell();
    return null;
  }

  Future<String?> forget(String id) async {
    final r = await _api.send('DELETE', '/api/sufi/memory/$id');
    if (!r.ok) return r.error;
    memory = [
      for (final m in memory)
        if (m.id != id) m
    ];
    _tell();
    return null;
  }

  void _tell() {
    if (!_gone) notifyListeners();
  }

  @override
  void dispose() {
    _gone = true;
    super.dispose();
  }
}
