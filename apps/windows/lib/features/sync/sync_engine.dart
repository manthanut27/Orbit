import '../../core/errors/orbit_error.dart';
import '../../core/networking/api_client.dart';
import '../../core/persistence/encrypted_db.dart';

enum SyncErrorKind {
  transient,
  authExpired,
  permanent,
}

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

class SyncConflictAssessment {
  final bool hasConflict;
  final bool localIsTombstone;
  final bool serverIsTombstone;
  final String? localUpdatedAt;
  final String? serverUpdatedAt;
  final String reason;

  const SyncConflictAssessment({
    required this.hasConflict,
    required this.localIsTombstone,
    required this.serverIsTombstone,
    this.localUpdatedAt,
    this.serverUpdatedAt,
    required this.reason,
  });
}

class SyncRunResult {
  final int pushedCount;
  final int pulledCount;
  final List<SyncConflict> conflicts;
  final String? errorMessage;
  final SyncErrorKind? errorKind;
  final DateTime syncedAt;

  const SyncRunResult({
    required this.pushedCount,
    required this.pulledCount,
    required this.conflicts,
    this.errorMessage,
    this.errorKind,
    required this.syncedAt,
  });
}

/// Classifies an [OrbitError] so auth failures preserve pending local writes
/// without wiping or failing outbox mutations.
SyncErrorKind classifySyncError(OrbitError error) {
  final status = error.statusCode;
  if (status == 401 ||
      status == 403 ||
      error.code == 'UNAUTHORIZED' ||
      error.code == 'FORBIDDEN') {
    return SyncErrorKind.authExpired;
  }
  if (error.code == 'NETWORK_ERROR' ||
      error.code == 'RATE_LIMITED' ||
      status == 429 ||
      (status != null && status >= 500)) {
    return SyncErrorKind.transient;
  }
  return SyncErrorKind.permanent;
}

/// Computes a bounded exponential backoff delay in seconds with optional jitter.
Duration computeSyncBackoffDelay(
  int attempt, {
  int baseSeconds = 2,
  int maxSeconds = 300,
  int jitterSeconds = 0,
}) {
  final safeAttempt = attempt.clamp(1, 10);
  final raw = baseSeconds * (1 << (safeAttempt - 1));
  final bounded = raw.clamp(baseSeconds, maxSeconds);
  final withJitter = (bounded + jitterSeconds.clamp(0, maxSeconds)).clamp(baseSeconds, maxSeconds);
  return Duration(seconds: withJitter);
}

/// Honest conflict detection comparing local and server versions without
/// silently overwriting divergent edits or resurrecting tombstones.
SyncConflictAssessment resolveSyncConflict({
  required Map<String, dynamic> localRecord,
  required Map<String, dynamic> serverRecord,
  String? baseUpdatedAt,
}) {
  final localUpdatedStr = localRecord['updated_at'] as String?;
  final serverUpdatedStr = serverRecord['updated_at'] as String?;
  final localDeleted = localRecord['deleted_at'] != null;
  final serverDeleted = serverRecord['deleted_at'] != null;

  final localTs = localUpdatedStr != null ? DateTime.tryParse(localUpdatedStr) : null;
  final serverTs = serverUpdatedStr != null ? DateTime.tryParse(serverUpdatedStr) : null;
  final baseTs = baseUpdatedAt != null ? DateTime.tryParse(baseUpdatedAt) : null;

  final serverChangedSinceBase =
      baseTs != null && serverTs != null && serverTs.isAfter(baseTs);
  final localChangedSinceBase =
      baseTs != null && localTs != null && localTs.isAfter(baseTs);

  if (serverDeleted && !localDeleted && serverChangedSinceBase) {
    return SyncConflictAssessment(
      hasConflict: true,
      localIsTombstone: false,
      serverIsTombstone: true,
      localUpdatedAt: localUpdatedStr,
      serverUpdatedAt: serverUpdatedStr,
      reason: 'Server deleted this item after your local base version.',
    );
  }

  if (localDeleted && !serverDeleted && serverChangedSinceBase) {
    return SyncConflictAssessment(
      hasConflict: true,
      localIsTombstone: true,
      serverIsTombstone: false,
      localUpdatedAt: localUpdatedStr,
      serverUpdatedAt: serverUpdatedStr,
      reason: 'Local deletion conflicts with a newer server edit.',
    );
  }

  if ((serverChangedSinceBase && localChangedSinceBase) ||
      (baseTs == null &&
          localTs != null &&
          serverTs != null &&
          serverTs.isAfter(localTs))) {
    return SyncConflictAssessment(
      hasConflict: true,
      localIsTombstone: localDeleted,
      serverIsTombstone: serverDeleted,
      localUpdatedAt: localUpdatedStr,
      serverUpdatedAt: serverUpdatedStr,
      reason: 'Both local and server copies changed since the last sync.',
    );
  }

  return SyncConflictAssessment(
    hasConflict: false,
    localIsTombstone: localDeleted,
    serverIsTombstone: serverDeleted,
    localUpdatedAt: localUpdatedStr,
    serverUpdatedAt: serverUpdatedStr,
    reason: 'No conflicting edit detected.',
  );
}

class SyncEngine {
  static const int maxRetryAttempts = 8;

  final OrbitLocalDb _db;
  final OrbitApiClient _api;

  SyncEngine({required this._db, required this._api});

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
    'voice_macros': 'voice_macro',
    'wallpapers': 'wallpaper',
    'agentic_workflows': 'agentic_workflow',
    'ide_integration_preferences': 'ide_preference',
    'window_snap_presets': 'window_snap_preset',
    'quick_launch_profiles': 'quick_launch_profile',
    'hotkey_profiles': 'hotkey_profile',
    'ambient_audio_presets': 'ambient_audio_preset',
  };

  Future<SyncRunResult> syncNow() async {
    int pushed = 0;
    int pulled = 0;
    final conflicts = <SyncConflict>[];

    // 1. Push pending outbox mutations (preserving mutationId idempotency keys)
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
        final kind = classifySyncError(e);
        if (kind == SyncErrorKind.transient) {
          for (final m in pending) {
            final nextAttempt = m.attemptCount + 1;
            if (nextAttempt >= maxRetryAttempts) {
              _db.markOutboxRejected(m.mutationId, 'MAX_RETRIES_EXCEEDED');
            } else {
              _db.scheduleOutboxRetry(m.mutationId, nextAttempt, e.code);
            }
          }
        }
        // On authExpired (401/403), intentionally leave pending outbox rows intact.
        return SyncRunResult(
          pushedCount: pushed,
          pulledCount: pulled,
          conflicts: conflicts,
          errorMessage: kind == SyncErrorKind.authExpired
              ? 'Session expired. Local changes are preserved; sign in to resume sync.'
              : e.message,
          errorKind: kind,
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
      final kind = classifySyncError(e);
      return SyncRunResult(
        pushedCount: pushed,
        pulledCount: pulled,
        conflicts: conflicts,
        errorMessage: kind == SyncErrorKind.authExpired
            ? 'Session expired. Local changes are preserved; sign in to resume sync.'
            : e.message,
        errorKind: kind,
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
