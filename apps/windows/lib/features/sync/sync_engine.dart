import '../../core/errors/orbit_error.dart';
import '../../core/networking/api_client.dart';
import '../../core/persistence/encrypted_db.dart';

class SyncConflict {
  final String mutationId;
  final String entityType;
  final String entityId;
  final Map<String, dynamic> serverRecord;

  const SyncConflict({
    required this.mutationId,
    required this.entityType,
    required this.entityId,
    required this.serverRecord,
  });
}

class SyncRunResult {
  final int pushedCount;
  final int pulledCount;
  final List<SyncConflict> conflicts;
  final String? errorMessage;
  final DateTime syncedAt;

  const SyncRunResult({
    required this.pushedCount,
    required this.pulledCount,
    required this.conflicts,
    this.errorMessage,
    required this.syncedAt,
  });
}

class SyncEngine {
  final OrbitLocalDb _db;
  final OrbitApiClient _api;

  SyncEngine({required OrbitLocalDb db, required OrbitApiClient api})
      : _db = db,
        _api = api;

  static const _tableToEntityType = <String, String>{
    'tasks': 'task',
    'notes': 'note',
    'reminders': 'reminder',
    'habits': 'habit',
    'habit_entries': 'habit_entry',
    'focus_sessions': 'focus_session',
    'dashboard_layouts': 'layout',
    'shortcuts': 'shortcut',
    'bookmarks': 'bookmark',
    'user_settings': 'settings',
  };

  Future<SyncRunResult> syncNow() async {
    int pushed = 0;
    int pulled = 0;
    final conflicts = <SyncConflict>[];

    // 1. Push pending outbox mutations
    final pending = _db.getPendingOutbox(limit: 50);
    if (pending.isNotEmpty) {
      try {
        final res = await _api.post('/v1/sync/push', body: {
          'mutations': pending
              .map((m) => {
                    'mutationId': m.mutationId,
                    'entityType': m.entityType,
                    'entityId': m.entityId,
                    'operation': m.operation,
                    if (m.baseUpdatedAt != null) 'baseUpdatedAt': m.baseUpdatedAt,
                    'payload': m.payload,
                  })
              .toList(),
        });

        final results = (res['results'] as List<dynamic>? ?? []);
        for (final raw in results) {
          final r = raw as Map<String, dynamic>;
          final mutationId = r['mutationId'] as String;
          final status = r['status'] as String;
          if (status == 'applied') {
            _db.markOutboxAcknowledged(mutationId);
            final record = r['record'] as Map<String, dynamic>?;
            if (record != null) {
              _db.upsertCachedFromServer(
                entityType: r['entityType'] as String,
                entityId: (record['id'] ?? r['entityId']) as String,
                data: record,
              );
            }
            pushed++;
          } else if (status == 'conflict') {
            _db.markOutboxConflict(mutationId);
            conflicts.add(SyncConflict(
              mutationId: mutationId,
              entityType: r['entityType'] as String,
              entityId: r['entityId'] as String,
              serverRecord: (r['serverRecord'] as Map<String, dynamic>?) ?? {},
            ));
          } else {
            _db.markOutboxRejected(mutationId, (r['reason'] as String?) ?? 'rejected');
          }
        }
      } on OrbitError catch (e) {
        if (e.code == 'NETWORK_ERROR' || (e.statusCode != null && e.statusCode! >= 500)) {
          for (final m in pending) {
            _db.scheduleOutboxRetry(m.mutationId, m.attemptCount + 1, e.code);
          }
        }
        return SyncRunResult(
          pushedCount: pushed,
          pulledCount: pulled,
          conflicts: conflicts,
          errorMessage: e.message,
          syncedAt: DateTime.now(),
        );
      }
    }

    // 2. Pull incremental server changes
    try {
      final since = _db.getSyncState('last_pull_at') ?? '1970-01-01T00:00:00.000Z';
      final pullRes = await _api.get('/v1/sync/pull?since=${Uri.encodeComponent(since)}');
      final serverTime = pullRes['serverTime'] as String?;
      final changes = (pullRes['changes'] as Map<String, dynamic>?) ?? {};

      for (final entry in changes.entries) {
        final entityType = _tableToEntityType[entry.key];
        if (entityType == null) continue;
        final list = (entry.value as List<dynamic>? ?? []);
        for (final item in list) {
          final map = item as Map<String, dynamic>;
          final entityId = (map['id'] ?? map['user_id'] ?? '') as String;
          if (entityId.isEmpty) continue;
          _db.upsertCachedFromServer(entityType: entityType, entityId: entityId, data: map);
          pulled++;
        }
      }

      if (serverTime != null) {
        _db.setSyncState('last_pull_at', serverTime);
      }
    } on OrbitError catch (e) {
      return SyncRunResult(
        pushedCount: pushed,
        pulledCount: pulled,
        conflicts: conflicts,
        errorMessage: e.message,
        syncedAt: DateTime.now(),
      );
    }

    return SyncRunResult(
      pushedCount: pushed,
      pulledCount: pulled,
      conflicts: conflicts,
      syncedAt: DateTime.now(),
    );
  }
}
