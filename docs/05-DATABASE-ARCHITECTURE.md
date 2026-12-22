# 05 — Database Architecture

## 1. Authority
Supabase PostgreSQL is the authoritative cloud database. Encrypted SQLite is a local cache and outbox. Do not treat local data as authoritative after successful cloud synchronization.

## 2. Initial entity model
The following is a logical starting model. Final column types, constraints and indexes must be created through reviewed SQL migrations.

### profiles
- `id` UUID, same identity as Supabase Auth user.
- Display preferences and account-level settings.
- Created/updated timestamps.

### tasks
- `id` UUID.
- `user_id` UUID.
- Title, description, priority, status, due date, completed timestamp.
- Created/updated timestamps, deleted timestamp or tombstone.

### notes
- `id`, `user_id`, title, body, optional tags.
- Created/updated timestamps and deletion marker.

### reminders
- `id`, `user_id`, title, scheduled timestamp, recurrence metadata if supported, status.
- Delivery metadata and timestamps.

### habits
- `id`, `user_id`, title, schedule/configuration, active state.
- Created/updated timestamps.

### habit_entries
- `id`, `user_id`, `habit_id`, local-calendar date, completion state.
- Unique constraint preventing duplicate entry for the same habit/date/user.

### focus_sessions
- `id`, `user_id`, planned duration, actual duration, session type, start/end timestamps, completion state.

### dashboard_layouts
- `id`, `user_id`, name, selected/default state, schema version, layout JSON.
- Validate JSON shape in the application and, where practical, database constraints.

### shortcuts
- `id`, `user_id`, type, label, target, icon metadata, sort order.
- Validate launch targets on the client before execution.

### bookmarks
- `id`, `user_id`, title, URL, tags, sort order.

### user_settings
- `user_id`, versioned settings JSON or normalized settings tables.
- Do not store secrets such as Gemini API keys here.

## 3. Local SQLite
Local tables should include cached entity data, sync metadata and an outbox. Example logical tables:
- `cache_tasks`, `cache_notes`, etc.
- `sync_outbox` with mutation ID, entity type/id, operation, payload, created time, attempt count and last error code.
- `sync_state` with last successful cursor/time and schema version.
- `local_preferences` for non-secret preferences.
- Clipboard content table with retention and exclusion metadata, stored locally only unless the user explicitly enables a separately designed sync feature.

Use a vetted encrypted SQLite approach. Confirm Windows Flutter support, maintenance status, key management and recovery behavior before selecting a package. Protect the encryption key using Windows secure storage.

## 4. Row Level Security
Enable RLS for every user-owned table. Typical policy shape:
- SELECT: `auth.uid() = user_id`
- INSERT: `auth.uid() = user_id`
- UPDATE: existing and resulting row belong to `auth.uid()`
- DELETE: user owns the row, if hard delete is permitted.

For profiles, constrain access to the matching auth user. Storage buckets need equivalent owner-based policies. Never rely only on client-side filtering.

If Fastify uses a Supabase service-role key, it bypasses RLS; therefore every query must be scoped using the verified user ID and tested. Prefer user-scoped access where practical.

## 5. Indexes and constraints
Add indexes for `user_id`, due dates, status, updated timestamps and common query filters. Add uniqueness constraints for natural idempotency keys and habit/date combinations. Use foreign keys with deliberate delete behavior.

## 6. Migration policy
- All schema changes use versioned SQL migrations in Git.
- Never edit an already-applied production migration.
- Test migrations against a clean database and an upgraded database.
- Include rollback/recovery notes for risky changes.
- Seed only non-sensitive development data.
- Do not use production user data in local fixtures.

## 7. Conflict strategy
Define per entity before implementation. A reasonable initial policy is field-aware merge where safe, otherwise surface a conflict rather than silently overwriting. Last-write-wins may be acceptable for low-risk preference fields but should not be applied blindly to notes or task edits. Use server timestamps and mutation IDs.
