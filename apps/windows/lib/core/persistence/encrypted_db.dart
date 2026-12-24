import 'dart:convert';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

class OutboxMutation {
  final String mutationId;
  final String entityType;
  final String entityId;
  final String operation;
  final String? baseUpdatedAt;
  final Map<String, dynamic> payload;
  final String createdAt;
  final int attemptCount;
  final String? nextRetryAt;
  final String? lastErrorCode;
  final String state;

  const OutboxMutation({
    required this.mutationId,
    required this.entityType,
    required this.entityId,
    required this.operation,
    this.baseUpdatedAt,
    required this.payload,
    required this.createdAt,
    required this.attemptCount,
    this.nextRetryAt,
    this.lastErrorCode,
    required this.state,
  });
}

class OrbitLocalDb {
  static const _uuid = Uuid();
  final Database _db;

  OrbitLocalDb._(this._db);

  static Future<OrbitLocalDb> openEncrypted({required String hexKey}) async {
    final dir = await getApplicationSupportDirectory();
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final dbPath = p.join(dir.path, 'orbit_cache.db');
    final db = sqlite3.open(dbPath);
    db.execute("PRAGMA key = \"x'$hexKey'\";");
    final cipherRows = db.select('PRAGMA cipher;');
    final cipherVersionRows = db.select('PRAGMA cipher_version;');
    final hasCipher = (cipherRows.isNotEmpty &&
            (cipherRows.first.values.first?.toString().isNotEmpty ?? false)) ||
        (cipherVersionRows.isNotEmpty &&
            (cipherVersionRows.first.values.first?.toString().isNotEmpty ?? false));
    if (!hasCipher) {
      db.close();
      throw StateError('SQLite encryption cipher is not active; refusing to store unencrypted local cache.');
    }
    final instance = OrbitLocalDb._(db);
    instance._migrate();
    return instance;
  }

  /// Opens an in-memory SQLite database for unit tests.
  static OrbitLocalDb openInMemory() {
    final db = sqlite3.openInMemory();
    final instance = OrbitLocalDb._(db);
    instance._migrate();
    return instance;
  }

  void _migrate() {
    _db.execute('''
      CREATE TABLE IF NOT EXISTS cache_entities (
        entity_type TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        data_json TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        deleted_at TEXT,
        PRIMARY KEY (entity_type, entity_id)
      );

      CREATE TABLE IF NOT EXISTS sync_outbox (
        mutation_id TEXT PRIMARY KEY,
        entity_type TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        operation TEXT NOT NULL,
        base_updated_at TEXT,
        payload_json TEXT NOT NULL,
        created_at TEXT NOT NULL,
        attempt_count INTEGER NOT NULL DEFAULT 0,
        next_retry_at TEXT,
        last_error_code TEXT,
        state TEXT NOT NULL DEFAULT 'pending'
      );

      CREATE TABLE IF NOT EXISTS sync_state (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      );

      CREATE TABLE IF NOT EXISTS clipboard_history (
        id TEXT PRIMARY KEY,
        content TEXT NOT NULL,
        captured_at TEXT NOT NULL
      );

      CREATE TABLE IF NOT EXISTS local_preferences (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      );
    ''');
  }

  /// Atomically writes an entity to local cache and enqueues an outbox mutation.
  void writeEntityAndEnqueue({
    required String entityType,
    required String entityId,
    required String operation,
    required Map<String, dynamic> entityData,
    String? baseUpdatedAt,
    String? mutationId,
  }) {
    final now = DateTime.now().toUtc().toIso8601String();
    final effectiveMutationId = mutationId ?? _uuid.v4();
    final deletedAt = operation == 'delete' ? now : (entityData['deleted_at'] as String?);
    final updatedData = {
      ...entityData,
      'id': entityId,
      'updated_at': now,
      'deleted_at': ?deletedAt,
    };

    _db.execute('BEGIN IMMEDIATE;');
    try {
      _db.execute(
        '''
        INSERT INTO cache_entities (entity_type, entity_id, data_json, updated_at, deleted_at)
        VALUES (?, ?, ?, ?, ?)
        ON CONFLICT(entity_type, entity_id) DO UPDATE SET
          data_json = excluded.data_json,
          updated_at = excluded.updated_at,
          deleted_at = excluded.deleted_at;
        ''',
        [entityType, entityId, jsonEncode(updatedData), now, deletedAt],
      );

      _db.execute(
        '''
        INSERT INTO sync_outbox (
          mutation_id, entity_type, entity_id, operation, base_updated_at,
          payload_json, created_at, attempt_count, state
        ) VALUES (?, ?, ?, ?, ?, ?, ?, 0, 'pending');
        ''',
        [
          effectiveMutationId,
          entityType,
          entityId,
          operation,
          baseUpdatedAt,
          jsonEncode(entityData),
          now,
        ],
      );
      _db.execute('COMMIT;');
    } catch (e) {
      _db.execute('ROLLBACK;');
      rethrow;
    }
  }

  void upsertCachedFromServer({
    required String entityType,
    required String entityId,
    required Map<String, dynamic> data,
  }) {
    final incomingUpdatedAt = (data['updated_at'] as String?) ?? DateTime.now().toUtc().toIso8601String();
    final incomingDeletedAt = data['deleted_at'] as String?;

    // Tombstone protection: never resurrect a locally deleted row with an older server payload.
    final existing = _db.select(
      'SELECT updated_at, deleted_at FROM cache_entities WHERE entity_type = ? AND entity_id = ?;',
      [entityType, entityId],
    );
    if (existing.isNotEmpty) {
      final localDeletedAt = existing.first['deleted_at'] as String?;
      final localUpdatedAt = existing.first['updated_at'] as String?;
      if (localDeletedAt != null && incomingDeletedAt == null && localUpdatedAt != null) {
        final localTs = DateTime.tryParse(localUpdatedAt);
        final incomingTs = DateTime.tryParse(incomingUpdatedAt);
        if (localTs != null && incomingTs != null && !incomingTs.isAfter(localTs)) {
          return;
        }
      }
    }

    _db.execute(
      '''
      INSERT INTO cache_entities (entity_type, entity_id, data_json, updated_at, deleted_at)
      VALUES (?, ?, ?, ?, ?)
      ON CONFLICT(entity_type, entity_id) DO UPDATE SET
        data_json = excluded.data_json,
        updated_at = excluded.updated_at,
        deleted_at = excluded.deleted_at;
      ''',
      [entityType, entityId, jsonEncode(data), incomingUpdatedAt, incomingDeletedAt],
    );
  }

  List<Map<String, dynamic>> listEntities(String entityType, {bool includeDeleted = false}) {
    final sql = includeDeleted
        ? 'SELECT data_json FROM cache_entities WHERE entity_type = ? ORDER BY updated_at DESC;'
        : 'SELECT data_json FROM cache_entities WHERE entity_type = ? AND deleted_at IS NULL ORDER BY updated_at DESC;';
    final rows = _db.select(sql, [entityType]);
    return rows.map((r) => jsonDecode(r['data_json'] as String) as Map<String, dynamic>).toList();
  }

  List<OutboxMutation> getPendingOutbox({int limit = 50}) {
    final now = DateTime.now().toUtc().toIso8601String();
    final rows = _db.select(
      '''
      SELECT * FROM sync_outbox
      WHERE state = 'pending' AND (next_retry_at IS NULL OR next_retry_at <= ?)
      ORDER BY created_at ASC
      LIMIT ?;
      ''',
      [now, limit],
    );

    return rows
        .map(
          (r) => OutboxMutation(
            mutationId: r['mutation_id'] as String,
            entityType: r['entity_type'] as String,
            entityId: r['entity_id'] as String,
            operation: r['operation'] as String,
            baseUpdatedAt: r['base_updated_at'] as String?,
            payload: jsonDecode(r['payload_json'] as String) as Map<String, dynamic>,
            createdAt: r['created_at'] as String,
            attemptCount: r['attempt_count'] as int,
            nextRetryAt: r['next_retry_at'] as String?,
            lastErrorCode: r['last_error_code'] as String?,
            state: r['state'] as String,
          ),
        )
        .toList();
  }

  int countPendingOutbox() {
    final rows = _db.select("SELECT COUNT(*) AS cnt FROM sync_outbox WHERE state = 'pending';");
    return (rows.first['cnt'] as int?) ?? 0;
  }

  void markOutboxAcknowledged(String mutationId) {
    _db.execute("UPDATE sync_outbox SET state = 'acknowledged' WHERE mutation_id = ?;", [mutationId]);
  }

  void markOutboxConflict(String mutationId) {
    _db.execute("UPDATE sync_outbox SET state = 'conflict' WHERE mutation_id = ?;", [mutationId]);
  }

  void markOutboxRejected(String mutationId, String reason) {
    _db.execute(
      "UPDATE sync_outbox SET state = 'failed', last_error_code = ? WHERE mutation_id = ?;",
      [reason, mutationId],
    );
  }

  OutboxMutation? getOutboxMutation(String mutationId) {
    final rows = _db.select(
      'SELECT * FROM sync_outbox WHERE mutation_id = ? LIMIT 1;',
      [mutationId],
    );
    if (rows.isEmpty) return null;
    final r = rows.first;
    return OutboxMutation(
      mutationId: r['mutation_id'] as String,
      entityType: r['entity_type'] as String,
      entityId: r['entity_id'] as String,
      operation: r['operation'] as String,
      baseUpdatedAt: r['base_updated_at'] as String?,
      payload: jsonDecode(r['payload_json'] as String) as Map<String, dynamic>,
      createdAt: r['created_at'] as String,
      attemptCount: r['attempt_count'] as int,
      nextRetryAt: r['next_retry_at'] as String?,
      lastErrorCode: r['last_error_code'] as String?,
      state: r['state'] as String,
    );
  }

  void scheduleOutboxRetry(
    String mutationId,
    int nextAttempt,
    String errorCode, {
    int maxBackoffSeconds = 300,
  }) {
    final rawBackoff = 2 * (1 << (nextAttempt.clamp(1, 10) - 1));
    final backoffSeconds = rawBackoff.clamp(2, maxBackoffSeconds);
    final nextRetry = DateTime.now().toUtc().add(Duration(seconds: backoffSeconds)).toIso8601String();
    _db.execute(
      '''
      UPDATE sync_outbox
      SET attempt_count = ?, next_retry_at = ?, last_error_code = ?
      WHERE mutation_id = ?;
      ''',
      [nextAttempt, nextRetry, errorCode, mutationId],
    );
  }

  String? getSyncState(String key) {
    final rows = _db.select('SELECT value FROM sync_state WHERE key = ?;', [key]);
    if (rows.isEmpty) return null;
    return rows.first['value'] as String;
  }

  void setSyncState(String key, String value) {
    _db.execute(
      '''
      INSERT INTO sync_state (key, value) VALUES (?, ?)
      ON CONFLICT(key) DO UPDATE SET value = excluded.value;
      ''',
      [key, value],
    );
  }

  // Clipboard history (local-only, bounded)
  void addClipboardEntry(String content, {int maxEntries = 50}) {
    final id = _uuid.v4();
    final now = DateTime.now().toUtc().toIso8601String();
    _db.execute(
      'INSERT INTO clipboard_history (id, content, captured_at) VALUES (?, ?, ?);',
      [id, content, now],
    );
    _db.execute(
      '''
      DELETE FROM clipboard_history WHERE id NOT IN (
        SELECT id FROM clipboard_history ORDER BY captured_at DESC LIMIT ?
      );
      ''',
      [maxEntries],
    );
  }

  List<Map<String, dynamic>> listClipboardHistory() {
    final rows = _db.select('SELECT id, content, captured_at FROM clipboard_history ORDER BY captured_at DESC;');
    return rows
        .map((r) => {'id': r['id'], 'content': r['content'], 'captured_at': r['captured_at']})
        .toList();
  }

  void clearClipboardHistory() {
    _db.execute('DELETE FROM clipboard_history;');
  }

  String? getPreference(String key) {
    final rows = _db.select('SELECT value FROM local_preferences WHERE key = ?;', [key]);
    if (rows.isEmpty) return null;
    return rows.first['value'] as String;
  }

  void setPreference(String key, String value) {
    _db.execute(
      '''
      INSERT INTO local_preferences (key, value) VALUES (?, ?)
      ON CONFLICT(key) DO UPDATE SET value = excluded.value;
      ''',
      [key, value],
    );
  }

  void close() {
    _db.close();
  }
}
