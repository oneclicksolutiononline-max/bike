import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '../api_client.dart';
import '../data/local_db.dart';

/// Dependency-ordered transactional outbox processor with idempotency keys,
/// bounded exponential backoff, and truthful sync status reporting.
class SyncEngine extends ChangeNotifier {
  final BikeApi api;
  static const _uuid = Uuid();
  bool _syncing = false;
  int pendingCount = 0;
  int attentionCount = 0;
  String lastStatusText = 'Saved on phone';

  SyncEngine(this.api);

  bool get isSyncing => _syncing;

  Future<void> refreshCounts() async {
    pendingCount = await LocalDb.pendingCount();
    attentionCount = await LocalDb.attentionCount();
    notifyListeners();
  }

  Future<String> enqueue({
    required String entityType,
    String? entityId,
    required String method,
    required String path,
    Map<String, dynamic>? body,
    String? dependsOn,
  }) async {
    final id = 'mut_${_uuid.v4()}';
    await LocalDb.enqueueMutation(
      id: id,
      entityType: entityType,
      entityId: entityId,
      method: method,
      path: path,
      body: body,
      idemKey: id,
      dependsOn: dependsOn,
    );
    await refreshCounts();
    return id;
  }

  Future<void> flush({bool force = false}) async {
    if (_syncing) return;
    _syncing = true;
    notifyListeners();
    try {
      if (force) await LocalDb.resetFailedMutations();
      final queue = await LocalDb.pendingMutations(limit: 40);
      final now = DateTime.now().toUtc();
      for (final item in queue) {
        final nextStr = item['next_retry_at']?.toString();
        if (!force && nextStr != null) {
          final next = DateTime.tryParse(nextStr);
          if (next != null && next.isAfter(now)) continue;
        }

        final id = item['id'].toString();
        final method = item['method'].toString();
        var path = item['path'].toString();
        final rawBody = item['body_json']?.toString();
        final body = rawBody != null
            ? (jsonDecode(rawBody) as Map<String, dynamic>)
            : null;
        final idemKey = item['idem_key']?.toString() ?? id;

        // If a ride_close or job mutation references a local_id without server_id, resolve it.
        if (path.contains('{{RIDE_ID:')) {
          final match = RegExp(r'\{\{RIDE_ID:([^}]+)\}\}').firstMatch(path);
          if (match != null) {
            final localId = match.group(1)!;
            final locals = await LocalDb.listLocalRides(limit: 100);
            final row =
                locals.where((r) => r['local_id'] == localId).firstOrNull;
            final serverId = row?['server_id']?.toString();
            if (serverId == null || serverId.isEmpty) {
              continue; // wait for ride start sync first
            }
            path = path.replaceAll(match.group(0)!, serverId);
          }
        }

        final res = await api.send(method, path, body: body, idemKey: idemKey);
        if (res.ok) {
          if (item['entity_type'] == 'ride_start' &&
              item['entity_id'] != null) {
            final serverId = res.data['ride']?['id']?.toString();
            if (serverId != null) {
              await LocalDb.updateLocalRide(item['entity_id'].toString(), {
                'server_id': serverId,
                'sync_status': 'synced',
              });
            }
          } else if (item['entity_type'] == 'ride_close' &&
              item['entity_id'] != null) {
            await LocalDb.updateLocalRide(
                item['entity_id'].toString(), {'sync_status': 'synced'});
          }
          await LocalDb.markMutationDone(id);
        } else if (res.isOffline) {
          final attempts = ((item['attempts'] as int?) ?? 0) + 1;
          final delaySec = min(900, 15 * pow(2, min(attempts, 6)).toInt());
          await LocalDb.markMutationRetry(
              id, attempts, res.error, now.add(Duration(seconds: delaySec)));
          break; // offline — stop draining further items
        } else if (res.isConflict ||
            res.status == 422 ||
            res.status == 400 ||
            res.status == 409) {
          final attempts = ((item['attempts'] as int?) ?? 0) + 1;
          await LocalDb.markMutationRetry(
              id, attempts, res.error, now.add(const Duration(hours: 1)),
              terminal: true);
        } else {
          final attempts = ((item['attempts'] as int?) ?? 0) + 1;
          final terminal = attempts >= 8;
          final delaySec = min(1800, 20 * pow(2, min(attempts, 6)).toInt());
          await LocalDb.markMutationRetry(
              id, attempts, res.error, now.add(Duration(seconds: delaySec)),
              terminal: terminal);
        }
      }
    } finally {
      _syncing = false;
      await refreshCounts();
    }
  }
}
