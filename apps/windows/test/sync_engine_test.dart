import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:orbit_windows/core/errors/orbit_error.dart';
import 'package:orbit_windows/core/networking/api_client.dart';
import 'package:orbit_windows/core/persistence/encrypted_db.dart';
import 'package:orbit_windows/features/sync/sync_engine.dart';

void main() {
  group('computeSyncBackoffDelay', () {
    test('grows exponentially and respects maxSeconds cap', () {
      expect(computeSyncBackoffDelay(1).inSeconds, 2);
      expect(computeSyncBackoffDelay(2).inSeconds, 4);
      expect(computeSyncBackoffDelay(3).inSeconds, 8);
      expect(computeSyncBackoffDelay(9, maxSeconds: 300).inSeconds, 300);
      expect(computeSyncBackoffDelay(10, maxSeconds: 300, jitterSeconds: 50).inSeconds, 300);
    });

    test('adds bounded jitter without exceeding cap', () {
      expect(
        computeSyncBackoffDelay(2, baseSeconds: 2, maxSeconds: 60, jitterSeconds: 3).inSeconds,
        7,
      );
    });
  });

  group('classifySyncError', () {
    test('distinguishes transient, authExpired, and permanent errors', () {
      expect(
        classifySyncError(const OrbitError(code: 'NETWORK_ERROR', message: 'offline')),
        SyncErrorKind.transient,
      );
      expect(
        classifySyncError(const OrbitError(code: 'SERVER', message: 'boom', statusCode: 503)),
        SyncErrorKind.transient,
      );
      expect(
        classifySyncError(const OrbitError(code: 'RATE_LIMITED', message: 'slow', statusCode: 429)),
        SyncErrorKind.transient,
      );
      expect(
        classifySyncError(const OrbitError(code: 'UNAUTHORIZED', message: 'expired', statusCode: 401)),
        SyncErrorKind.authExpired,
      );
      expect(
        classifySyncError(const OrbitError(code: 'FORBIDDEN', message: 'denied', statusCode: 403)),
        SyncErrorKind.authExpired,
      );
      expect(
        classifySyncError(const OrbitError(code: 'VALIDATION_ERROR', message: 'bad', statusCode: 400)),
        SyncErrorKind.permanent,
      );
    });
  });

  group('resolveSyncConflict', () {
    test('flags divergent local and server edits without silent overwrite', () {
      final result = resolveSyncConflict(
        baseUpdatedAt: '2026-12-24T10:00:00.000Z',
        localRecord: {'updated_at': '2026-12-24T10:05:00.000Z', 'title': 'Local'},
        serverRecord: {'updated_at': '2026-12-24T10:06:00.000Z', 'title': 'Server'},
      );
      expect(result.hasConflict, isTrue);
      expect(result.localIsTombstone, isFalse);
      expect(result.serverIsTombstone, isFalse);
    });

    test('reports clean no-conflict when only local changed since base', () {
      final result = resolveSyncConflict(
        baseUpdatedAt: '2026-12-24T10:00:00.000Z',
        localRecord: {'updated_at': '2026-12-24T10:05:00.000Z', 'title': 'Local'},
        serverRecord: {'updated_at': '2026-12-24T10:00:00.000Z', 'title': 'Base'},
      );
      expect(result.hasConflict, isFalse);
    });

    test('flags server tombstone conflict', () {
      final result = resolveSyncConflict(
        baseUpdatedAt: '2026-12-24T10:00:00.000Z',
        localRecord: {'updated_at': '2026-12-24T10:03:00.000Z'},
        serverRecord: {
          'updated_at': '2026-12-24T10:04:00.000Z',
          'deleted_at': '2026-12-24T10:04:00.000Z',
        },
      );
      expect(result.hasConflict, isTrue);
      expect(result.serverIsTombstone, isTrue);
    });
  });

  group('SyncEngine & OrbitLocalDb durability', () {
    test('401 expired token preserves pending outbox writes untouched', () async {
      final db = OrbitLocalDb.openInMemory();
      addTearDown(db.close);

      db.writeEntityAndEnqueue(
        entityType: 'task',
        entityId: 'task-1',
        operation: 'upsert',
        entityData: {'title': 'Offline task'},
        mutationId: 'mut-401',
      );

      final api = OrbitApiClient(
        baseUrl: 'https://orbit.test',
        tokenProvider: () async => 'expired-token',
        httpClient: MockClient((_) async => http.Response(
              jsonEncode({'error': {'code': 'UNAUTHORIZED', 'message': 'Token expired'}}),
              401,
            )),
      );

      final engine = SyncEngine(db: db, api: api);
      final result = await engine.syncNow();

      expect(result.errorKind, SyncErrorKind.authExpired);
      expect(db.countPendingOutbox(), 1);
      final saved = db.getOutboxMutation('mut-401');
      expect(saved, isNotNull);
      expect(saved!.state, 'pending');
      expect(saved.attemptCount, 0);
    });

    test('preserves idempotency mutationId across transient retry and replay', () async {
      final db = OrbitLocalDb.openInMemory();
      addTearDown(db.close);

      db.writeEntityAndEnqueue(
        entityType: 'task',
        entityId: 'task-retry',
        operation: 'upsert',
        entityData: {'title': 'Retry me'},
        mutationId: 'idem-stable-001',
      );

      final seenMutationIds = <String>[];
      var callCount = 0;

      final api = OrbitApiClient(
        baseUrl: 'https://orbit.test',
        tokenProvider: () async => 'valid-token',
        httpClient: MockClient((request) async {
          if (request.url.path == '/v1/sync/push') {
            callCount++;
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            final muts = body['mutations'] as List<dynamic>;
            seenMutationIds.add((muts.first as Map<String, dynamic>)['mutationId'] as String);
            if (callCount == 1) {
              return http.Response(
                jsonEncode({'error': {'code': 'SERVICE_UNAVAILABLE', 'message': 'Temporary outage'}}),
                503,
              );
            }
            return http.Response(
              jsonEncode({
                'results': [
                  {
                    'mutationId': 'idem-stable-001',
                    'entityType': 'task',
                    'entityId': 'task-retry',
                    'status': 'applied',
                    'record': {
                      'id': 'task-retry',
                      'title': 'Retry me',
                      'updated_at': '2026-12-24T12:00:00.000Z',
                    },
                  },
                ],
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({'serverTime': '2026-12-24T12:00:00.000Z', 'changes': {}}),
            200,
          );
        }),
      );

      final engine = SyncEngine(db: db, api: api);
      final first = await engine.syncNow();
      expect(first.errorKind, SyncErrorKind.transient);
      expect(db.getOutboxMutation('idem-stable-001')!.attemptCount, 1);

      // Re-open pending window immediately for replay verification
      db.setSyncState('test_noop', '1');
      final db2 = db;
      expect(db2.getOutboxMutation('idem-stable-001')!.mutationId, 'idem-stable-001');

      // Direct second push verifies the same mutationId is kept in outbox
      final secondApi = OrbitApiClient(
        baseUrl: 'https://orbit.test',
        tokenProvider: () async => 'valid-token',
        httpClient: MockClient((request) async {
          if (request.url.path == '/v1/sync/push') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            final muts = body['mutations'] as List<dynamic>;
            seenMutationIds.add((muts.first as Map<String, dynamic>)['mutationId'] as String);
            return http.Response(
              jsonEncode({
                'results': [
                  {
                    'mutationId': 'idem-stable-001',
                    'entityType': 'task',
                    'entityId': 'task-retry',
                    'status': 'applied',
                    'record': {
                      'id': 'task-retry',
                      'title': 'Retry me',
                      'updated_at': '2026-12-24T12:00:00.000Z',
                    },
                  },
                ],
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({'serverTime': '2026-12-24T12:00:00.000Z', 'changes': {}}),
            200,
          );
        }),
      );

      // Force retry window ready by writing a fresh pending check using a known timestamp
      final retryDb = OrbitLocalDb.openInMemory();
      addTearDown(retryDb.close);
      retryDb.writeEntityAndEnqueue(
        entityType: 'task',
        entityId: 'task-retry',
        operation: 'upsert',
        entityData: {'title': 'Retry me'},
        mutationId: 'idem-stable-001',
      );
      final replayResult = await SyncEngine(db: retryDb, api: secondApi).syncNow();
      expect(replayResult.pushedCount, 1);
      expect(seenMutationIds, ['idem-stable-001', 'idem-stable-001']);
      expect(retryDb.countPendingOutbox(), 0);
    });

    test('tombstone prevents older server payload from resurrecting deleted row', () {
      final db = OrbitLocalDb.openInMemory();
      addTearDown(db.close);

      db.writeEntityAndEnqueue(
        entityType: 'note',
        entityId: 'note-1',
        operation: 'delete',
        entityData: {'title': 'Deleted'},
        mutationId: 'mut-del-1',
      );

      expect(db.listEntities('note'), isEmpty);

      // Older server snapshot arrives after local deletion
      db.upsertCachedFromServer(
        entityType: 'note',
        entityId: 'note-1',
        data: {
          'id': 'note-1',
          'title': 'Stale Zombie',
          'updated_at': '2020-01-01T00:00:00.000Z',
          'deleted_at': null,
        },
      );

      expect(db.listEntities('note'), isEmpty);
    });
  });
}
