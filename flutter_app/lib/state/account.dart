import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../api_client.dart';
import '../data/local_db.dart';
import '../data/photo_store.dart';

/// Labels of the profile items that count towards completion.
const profileLabels = {
  'first_name': 'Name',
  'surname': 'Surname',
  'birth_date': 'Date of birth',
  'country': 'Country',
  'phone': 'Mobile number',
  'photo_key': 'Photo',
  'city': 'City',
  'blood_group': 'Blood group',
  'emergency_name': 'Emergency contact',
  'emergency_phone': 'Emergency number',
  'licence_number': 'Licence number',
};

/// The signed-in person. A copy is kept on the phone for offline starts.
class Account extends ChangeNotifier {
  static const _key = 'mb_account';
  final BikeApi api;
  Account(this.api);

  Map<String, dynamic>? _user;
  bool get signedIn => _user != null;
  String get id => '${_user?['id'] ?? ''}';
  String get email => '${_user?['email'] ?? ''}';
  String? operator [](String field) => _user?[field]?.toString();

  String get name {
    final n = [this['first_name'], this['surname']].whereType<String>();
    return n.isEmpty ? 'My profile' : n.join(' ');
  }

  String get initials {
    final n = [this['first_name'], this['surname']]
        .whereType<String>()
        .where((x) => x.isNotEmpty)
        .map((x) => x[0].toUpperCase());
    return n.isEmpty
        ? (email.isEmpty ? '?' : email[0].toUpperCase())
        : n.join();
  }

  /// The one who runs My Bike. The server checks it for every request; this
  /// only decides what is shown.
  bool get isAdmin => _user?['super_admin'] == true;

  int get completion => (_user?['completion'] as num?)?.toInt() ?? 0;
  List<String> get missing => [
        for (final m in (_user?['missing'] as List?) ?? const [])
          if (profileLabels.containsKey(m)) '$m'
      ];

  Future<bool> restore() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_key);
    if (saved == null) return false;
    _user = jsonDecode(saved) as Map<String, dynamic>;
    LocalDb.owner = id;
    await LocalDb.claim(id);
    notifyListeners();
    return true;
  }

  Future<void> set(Map<String, dynamic> user) async {
    final prefs = await SharedPreferences.getInstance();
    final before = prefs.getString(_key);
    final last = before == null ? null : (jsonDecode(before) as Map)['id'];
    if (last != null && last != user['id']) {
      // Another person used this phone last; nothing of theirs may be seen.
      await _forgetPhoneData(prefs, '$last');
    }
    _user = user;
    LocalDb.owner = id;
    await LocalDb.claim(id);
    await prefs.setString(_key, jsonEncode(user));
    notifyListeners();
  }

  /// Returns an error text, or null when saved.
  Future<String?> save(Map<String, dynamic> changes) async {
    final r = await api.send('PUT', '/api/profile', body: changes);
    if (!r.ok) return r.error;
    await set(Map<String, dynamic>.from(r.data['profile'] as Map));
    return null;
  }

  Future<void> clear() async {
    await _forgetPhoneData(await SharedPreferences.getInstance(), id);
    _user = null;
    LocalDb.owner = 'owner';
    notifyListeners();
  }

  /// Their records are deleted, or are back: nothing older stays on the phone.
  Future<void> afresh() async {
    await LocalDb.wipe(id);
    await PhotoStore.wipe();
    api.forgetAnswers();
    final prefs = await SharedPreferences.getInstance();
    for (final k in _aboutRecords) {
      await prefs.remove(k);
    }
  }

  static const _aboutRecords = [
    'mb_selected_bike',
    'mb_last_purpose',
    'mb_last_mode',
    'mb_recent_searches',
    'mb_parked',
  ];

  static Future<void> _forgetPhoneData(
      SharedPreferences prefs, String person) async {
    await LocalDb.claim(person);
    await LocalDb.forget(person);
    await PhotoStore.wipe();
    for (final k in [_key, ..._aboutRecords]) {
      await prefs.remove(k);
    }
  }
}
