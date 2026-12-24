import 'dart:async';
import 'package:flutter/foundation.dart';
import '../api_client.dart';

/// What this person's plan opens. The server decides and refuses by itself;
/// this copy lets the app say so before something is typed, also offline.
class Plans extends ChangeNotifier {
  /// For small parts of the app that have no way to be given it.
  static Plans? now;

  final BikeApi api;
  Plans(this.api) {
    now = this;
    api.plansChanged.addListener(load);
  }

  Map<String, dynamic> _data = const {};
  bool _loaded = false;
  ApiResult? failed;
  bool get loaded => _loaded;

  Map? get current => _over ? null : _data['current'] as Map?;
  Map? get next => _data['next'] as Map?;
  List<Map> get autopays => [...?(_data['autopays'] as List?)?.cast<Map>()];
  List<Map> get offers => [...?(_data['plans'] as List?)?.cast<Map>()];
  Map? get trial => _data['trial'] as Map?;
  List<Map> get payments => [...?(_data['payments'] as List?)?.cast<Map>()];
  List<Map> get features => [...?(_data['features'] as List?)?.cast<Map>()];
  bool get enforced => _data['enforced'] == true;
  bool get canBuy => _data['can_buy'] == true && offers.isNotEmpty;
  bool get testing => _data['test_mode'] == true;

  /// Something worth a line in the profile.
  bool get worthShowing =>
      canBuy || current != null || next != null || payments.isNotEmpty;

  /// The plan ended while the phone could not ask.
  bool get _over {
    final until = DateTime.tryParse('${_data['valid_until']}');
    return until != null && until.isBefore(DateTime.now());
  }

  bool may(String feature) {
    // Google's free directions of this month are used up; its own app is free.
    if (feature == 'navigation' &&
        ((_data['stopped'] as List?)?.contains('google.navigation') ?? false)) {
      return false;
    }
    if (!enforced) return true;
    if (_over) {
      return (_data['without'] as List?)?.contains(feature) ?? true;
    }
    final f = this[feature];
    return f == null || f['on'] == true;
  }

  Map? operator [](String feature) =>
      features.where((f) => f['id'] == feature).firstOrNull;

  /// How many are left of [feature], or null without a limit.
  int? left(String feature) {
    final limit = (this[feature]?['limit'] as num?)?.toInt();
    if (!enforced || limit == null) return null;
    final used = (this[feature]?['used'] as num?)?.toInt() ?? 0;
    return limit > used ? limit - used : 0;
  }

  /// Tells the server that the phone itself used something Google counts.
  static void used(String what) =>
      unawaited(now?.api.send('POST', '/api/maps/used', body: {'what': what}) ??
          Future<void>.value());

  Future<void> load() async {
    final r = await api.get('/api/plan', cacheKey: 'plan');
    failed = r.ok ? null : r;
    if (r.ok) {
      _data = r.data;
      _loaded = true;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    api.plansChanged.removeListener(load);
    if (now == this) now = null;
    super.dispose();
  }
}
