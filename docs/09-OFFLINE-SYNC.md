# 09 — Offline Cache and Synchronization

## 1. Responsibilities
SQLite stores cached cloud entities and pending local mutations. Supabase PostgreSQL remains authoritative after synchronization. Local-only data such as clipboard history should remain local unless a separate opt-in sync design is approved.

## 2. Local write path
1. Validate input in the feature/domain layer.
2. Commit the local entity update and outbox mutation in one SQLite transaction.
3. Update UI from local state immediately.
4. Sync worker sends queued mutation when authenticated and online.
5. Server validates and applies idempotently.
6. Client records acknowledgement and updates sync metadata.

A crash must not leave a local change committed without its corresponding outbox entry.

## 3. Outbox fields
Suggested fields:
- mutation ID (UUID)
- entity type and entity ID
- operation type
- serialized payload and schema version
- local creation timestamp
- attempt count
- next retry timestamp
- last error code
- state (pending, in-flight, acknowledged, conflict, failed)

Avoid storing auth tokens or API keys in outbox payloads.

## 4. Retry and idempotency
Use bounded exponential backoff with jitter for transient errors. Permanent validation errors should stop retrying and surface an actionable message. Each mutation needs a stable idempotency key so replay does not duplicate records.

## 5. Pull synchronization
Use a server-issued cursor or stable updated-at pagination. Handle records changed while paging. Include deletion tombstones so deleted records do not reappear. Do not rely only on client wall-clock time for ordering.

## 6. Conflict handling
Classify fields/entities:
- Low-risk preferences: last-write-wins may be acceptable.
- Tasks: merge independent fields when safe; surface conflicting edits to important fields.
- Notes: avoid silently overwriting concurrent content; preserve versions or show conflict resolution.
- Layouts: consider per-layout revision and conflict prompt.
- Habit entries: use uniqueness constraints and deterministic merge rules.

The exact user-facing conflict workflow remains an open decision and must be specified before release.

## 7. Encryption and key handling
Use a vetted encrypted SQLite implementation with verified Windows support. Protect encryption keys using Windows secure credential storage. Do not invent a custom encryption scheme. Decide how database key recovery behaves after reinstall, Windows profile reset or credential loss.

## 8. Offline limits
Clearly indicate when a feature requires internet, such as web research or cloud authentication. Cached content should remain readable after token expiry, but cloud writes remain queued until re-authentication. Do not promise reminder delivery while the process is terminated until a Windows-native scheduling approach is proven.
