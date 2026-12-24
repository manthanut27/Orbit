# 05 — Database Architecture

## 1. Authority
Supabase PostgreSQL is the authoritative cloud database for Orbit. Encrypted SQLite is a local cache and outbox. Do not treat local data as authoritative after successful cloud synchronization.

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
- `mode` (e.g., `overlay` for the top-edge widget access overlay vs `fullscreen` for Orbit Full-Screen Mode workspace layouts).
- Layout JSON stores widget placements, sizes, visibility, per-widget configuration and optional Full-Screen Mode timer presets (e.g., work/break durations and linked wallpaper reference).
- Validate JSON shape, widget catalog types and mode-specific constraints in the application and, where practical, database constraints.

### widget_catalog (reference or versioned config)
- Canonical built-in widget type registry (e.g., `system_stats`, `music_controls`, `agentic_ai_status`, `tasks`, `notes`, `focus_timer`, `bookmarks`, `clipboard`, `voice_quick_action`, `virtual_desktop_switcher`, `display_controls`, `ambient_audio_mixer`, `git_repo_status`, `localhost_port_monitor`, `network_indicator`).
- Distinguishes placement compatibility (e.g., `top_edge_overlay`, `fullscreen`, or both) and schema version for widget configuration payloads.
- Keeps Orbit on a controlled built-in catalog; does not model arbitrary third-party executable widget plugins.

### voice_macros
- `id`, `user_id`, name, trigger phrase/alias, action category (`allowlisted_tool` or `ide_prompt_template`), structured payload/parameters JSON, target IDE (optional, e.g., `antigravity`, `claude_code`), confirmation required flag (default `true`; never bypasses mandatory safety approval for desktop actions or prompt dispatch), enabled state.
- Created/updated timestamps and deletion marker.
- Stores only reusable macros/presets and safe prompt templates—**never** raw audio recordings or unapproved transcripts.

### wallpapers
- `id`, `user_id`, display name, media type (e.g., `static_image`, `video_loop`), source kind (`local_only` or `cloud_synced`), optional local content hash (SHA-256) and non-sensitive format/resolution metadata, optional Supabase Storage object key (only populated when the user explicitly consents to uploading media).
- Power-policy preference reference (or JSON): e.g., `pause_on_battery`, `resume_on_ac`, `pause_on_power_saver`, fallback static image ID/reference.
- Created/updated timestamps and deletion marker.
- Do not store machine-specific absolute paths as authoritative cloud fields; map local file paths inside local SQLite `local_wallpaper_bindings` keyed by wallpaper ID and content hash so missing local files degrade cleanly on other machines.
- Never automatically upload large video files to Supabase Storage without explicit user consent and quota/size validation.

### agentic_workflows
- `id`, `user_id`, name, description, trigger IDE scope (e.g., `antigravity`, `claude_code`, `any_supported`), structured workflow definition JSON (ordered checklist/steps, prompt templates, allowlisted helper actions), enabled state, schema version.
- Created/updated timestamps and deletion marker.
- Definitions describe structured workflows offered to the user upon IDE detection; they must not store arbitrary shell scripts, credentials or auto-execute instructions.

### ide_integration_preferences
- `id`, `user_id`, `ide_key` (e.g., `antigravity`, `claude_code`), detection enabled flag, status icon enabled flag, `swarm_indicator_enabled` flag (for Antigravity `/swarm` multi-agent working state), prompt-handoff confirmation preference (cannot disable mandatory review gate), visual icon/badge mapping preferences, optional non-secret hook mode metadata.
- Unique constraint on (`user_id`, `ide_key`).
- Do **not** store IDE auth tokens, API keys, workspace source code or sensitive conversation transcripts.
- Transient live task/swarm status (working, idle, done, unknown) stays **local in memory** by default (or optional short-lived ephemeral cache/channel only if explicitly enabled later); it does not require persistent historical rows in PostgreSQL.

### window_snap_presets
- `id`, `user_id`, name, zone layout JSON (normalized relative coordinates/ratios per monitor slot), optional monitor-count tag, enabled flag.
- Created/updated timestamps and deletion marker.
- Do not store machine-specific Windows monitor handles as authoritative cloud fields; bind presets to physical displays locally on each Windows machine.

### quick_launch_profiles
- `id`, `user_id`, name, ordered allowlisted items JSON (type: `app` | `folder` | `url`, label, target metadata), optional linked Focus or Full-Screen Mode preset ID, enabled flag.
- Created/updated timestamps and deletion marker.
- Validate all launch targets and executable paths locally on the Windows client before execution.

### hotkey_profiles
- `id`, `user_id`, name, bindings JSON (mapping Orbit action IDs to key combinations), active flag.
- Created/updated timestamps and deletion marker.
- Reject reserved OS key combinations in application validation; resolve local runtime collisions on the desktop without silently overriding another app's shortcut.

### ambient_audio_presets
- `id`, `user_id`, name, mix JSON (built-in local track IDs and per-track volume levels, master volume, mute state).
- Created/updated timestamps and deletion marker.
- Stores mix metadata only; ambient audio loops remain bundled/local on Windows rather than uploaded to cloud storage.

### shortcuts
- `id`, `user_id`, type, label, target, icon metadata, sort order.
- Validate launch targets on the client before execution.

### bookmarks
- `id`, `user_id`, title, URL, tags, sort order.

### user_settings
- `user_id`, versioned settings JSON or normalized settings tables.
- Includes non-secret preferences for Top-Edge Widget Access behavior, Full-Screen Mode defaults, live wallpaper global power policy, voice capture/STT preferences, Agentic Mode defaults, Focus Assist / Do Not Disturb sync toggle, idle/break posture & hydration nudge schedules, local smart clipboard transform preferences, and accessibility sync preferences (high-contrast / reduced-motion).
- Do not store secrets such as Gemini API keys here.

## 3. Local SQLite
Local tables should include cached entity data, sync metadata and an outbox. Example logical tables:
- `cache_tasks`, `cache_notes`, `cache_layouts`, `cache_voice_macros`, `cache_wallpapers`, `cache_agentic_workflows`, `cache_ide_preferences`, `cache_window_snap_presets`, `cache_quick_launch_profiles`, `cache_hotkey_profiles`, `cache_ambient_audio_presets`, etc.
- `sync_outbox` with mutation ID, entity type/id, operation, payload, created time, attempt count and last error code.
- `sync_state` with last successful cursor/time and schema version.
- `local_preferences` for non-secret machine-local preferences (e.g., display/monitor ID mapping, microphone device selection, last-used virtual desktop display options).
- `local_wallpaper_bindings` mapping synced `wallpaper_id` to local validated file path, content hash, validation status and cached static fallback frame—never synced blindly to the cloud.
- `local_git_repos` storing explicitly user-opted-in local repository folder paths and display aliases for the Git status widget. Never sync raw repo paths, contents, diffs, `.env` files or Git credentials.
- Clipboard content table with retention and exclusion metadata, stored locally only unless the user explicitly enables a separately designed sync feature.
- Strictly **local-only / transient** data that must **never** be persisted to PostgreSQL (or synced): live Git repo status, localhost port / dev-server lists, live network throughput & VPN/interface state, clipboard text & smart transforms, active ambient audio streams, Focus Assist / Do Not Disturb live state, display brightness / night-light live state, idle/break timer counters, virtual desktop live list, raw voice audio recordings, voice transcripts (unless explicitly saved by the user as a note/macro), and IDE secrets.

Use a vetted encrypted SQLite approach. Confirm Windows Flutter support, maintenance status, key management and recovery behavior before selecting a package. Protect the encryption key using Windows secure storage.

## 4. Row Level Security
Enable RLS for every user-owned table—including `dashboard_layouts`, `voice_macros`, `wallpapers`, `agentic_workflows`, `ide_integration_preferences`, `window_snap_presets`, `quick_launch_profiles`, `hotkey_profiles`, `ambient_audio_presets` and any future synced preset tables. Typical policy shape:
- SELECT: `auth.uid() = user_id`
- INSERT: `auth.uid() = user_id`
- UPDATE: existing and resulting row belong to `auth.uid()`
- DELETE: user owns the row, if hard delete is permitted.

For `widget_catalog` (if stored in PostgreSQL as read-only reference data), allow authenticated SELECT only and restrict writes to controlled migration/service processes.

For `profiles`, constrain access to the matching auth user. Storage buckets (including any opt-in wallpaper media bucket) need equivalent owner-based policies (`owner` / path prefix matching `auth.uid()`) plus file-type and size limits. Never rely only on client-side filtering.

If Fastify uses a Supabase service-role key, it bypasses RLS; therefore every query must be scoped using the verified user ID and tested. Prefer user-scoped access where practical.

## 5. Indexes and constraints
Add indexes for `user_id`, due dates, status, updated timestamps and common query filters:
- `dashboard_layouts`: index on (`user_id`, `mode`, `updated_at`).
- `voice_macros`: index on (`user_id`, `enabled`, `updated_at`).
- `wallpapers`: index on (`user_id`, `source_kind`, `updated_at`).
- `agentic_workflows`: index on (`user_id`, `enabled`, `updated_at`).
- `ide_integration_preferences`: unique constraint on (`user_id`, `ide_key`).
- `window_snap_presets`, `quick_launch_profiles`, `hotkey_profiles`, `ambient_audio_presets`: index on (`user_id`, `updated_at`).
Add uniqueness constraints for natural idempotency keys and habit/date combinations. Use foreign keys with deliberate delete behavior.

## 6. Migration policy
- All schema changes use versioned SQL migrations in Git.
- Never edit an already-applied production migration.
- Test migrations against a clean database and an upgraded database.
- Include rollback/recovery notes for risky changes.
- Seed only non-sensitive development data.
- Do not use production user data in local fixtures.

## 7. Conflict strategy
Define per entity before implementation. A reasonable initial policy is field-aware merge where safe, otherwise surface a conflict rather than silently overwriting. Last-write-wins may be acceptable for low-risk preference fields (such as simple `ide_integration_preferences` toggles or wallpaper power-policy flags) but should not be applied blindly to notes, task edits, `voice_macros`, `agentic_workflows`, `window_snap_presets`, `quick_launch_profiles`, `hotkey_profiles` or `ambient_audio_presets`. Use server timestamps and mutation IDs.
