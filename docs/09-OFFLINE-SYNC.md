# 09 — Offline Cache and Synchronization

## 1. Responsibilities
Orbit uses encrypted SQLite to store cached cloud entities and pending local mutations (the outbox). **Supabase PostgreSQL remains the authoritative cloud source of truth** after synchronization. Transient, hardware-bound, sensitive, or large local-only data remains local unless a separate opt-in sync design is explicitly approved.

## 2. Data classification: cached/synced vs local-only

| Data / Entity | Storage & Sync Tier | Notes |
|---|---|---|
| Tasks, notes, habits, focus sessions, reminders metadata | Cached locally + synced (Supabase authoritative) | Existing core productivity entities. |
| Dashboard overlay & top-edge strip layouts | Cached locally + synced (Supabase authoritative) | Widget placements, visibility, and per-widget config. |
| Full-Screen Mode workspace layouts | Cached locally + synced (Supabase authoritative) | Layout mode distinguishes overlay vs full-screen layouts; includes widget configs and timer presets. |
| Wallpaper preferences & metadata | Cached locally + synced (Supabase authoritative) | Selected preset/ID, scrim/contrast settings, mute/playback preference — not large raw video files. |
| Power-policy settings | Cached locally + synced (Supabase authoritative) | Pause-on-battery toggle, low-battery pause threshold, resume-on-AC preference. |
| Agentic workflow definitions & templates | Cached locally + synced (Supabase authoritative) | Structured step definitions, IDE association metadata, and ordering. |
| Voice command presets / macros | Cached locally + synced (Supabase authoritative) | User-authored presets mapping to allowlisted typed tool templates or IDE prompt templates; never bypasses confirmation. |
| Agentic UI preferences | Cached locally + synced (Supabase authoritative) | Visible IDE status icons, prompt-on-detect toggle, preferred default target IDE. |
| Window snap presets / zone layouts | Cached locally + synced (Supabase authoritative) | Named zone definitions and layout rules. |
| Per-app quick-launch profiles | Cached locally + synced (Supabase authoritative) | Profile names and app metadata/references (validated locally before launch). |
| Focus audio mix presets | Cached locally + synced (Supabase authoritative) | Track volumes, mute states, and preset labels (not raw local audio files). |
| Idle/break posture & hydration nudge schedules | Cached locally + synced (Supabase authoritative) | Intervals, active hours, and enabled nudge types. |
| Customizable global hotkey profiles | Cached locally + synced (Supabase authoritative) | User keybindings and profile names (conflict checks run locally on registration). |
| Opted-in Git repo alias metadata | Cached locally + synced (Supabase authoritative) | Display aliases/labels and widget config only — no file contents, diffs, or secrets. |
| Smart clipboard transform preferences | Cached locally + synced (Supabase authoritative) | Enabled/pinned transform list and order only (no clipboard text). |
| Focus Assist / display / accessibility sync prefs | Cached locally + synced (Supabase authoritative) | User opt-in preferences (e.g., whether to sync with Windows Focus Assist, high-contrast, reduced-motion). |
| Clipboard history & transform inputs/outputs | Local-only | Remains local unless a separate opt-in sync design is approved; never logged or synced. |
| Live Git repo status, branches & diffs | Transient local-only (memory) | Read-only status of explicitly opted-in local paths; never synced or logged. |
| Localhost port / dev-server list | Transient local-only (memory) | Ephemeral loopback-only runtime enumeration. |
| Live network throughput, interface & VPN state | Transient local-only (memory) | Ephemeral local hardware/OS state. |
| Active ambient focus audio streams & local audio files | Local-only (memory/disk) | Validated local files played client-side; never forced into cloud storage. |
| Focus Assist / DND, brightness & night-light live state | Transient local-only (memory) | Ephemeral OS/display hardware state. |
| Active idle/break timer state | Transient local-only (memory) | Local session timer used to fire posture/hydration nudges. |
| Gemini API key | Windows secure credential storage | Never stored in SQLite, outbox payloads, logs, or sent to the backend. |
| Live audio buffers / raw voice recordings | Transient local-only (memory) | Never persisted to SQLite, outbox, logs, or Supabase. |
| Draft voice transcripts (in review) | Transient local-only | Not synced unless explicitly saved as a note, task, or preset. |
| Live wallpaper video / media files | Local-only (disk) | Validated locally and referenced by local path/hash; never forced into Supabase Storage without explicit user opt-in. |
| Active IDE detection & Antigravity / Claude Code / `/swarm` telemetry | Transient local-only (memory) | Ephemeral read-only runtime status snapshots. |
| Battery / AC power state & live pause state | Transient local-only (memory) | Ephemeral OS/hardware state evaluated locally against synced power-policy preferences. |

## 3. Local write path
1. Validate input in the feature/domain layer.
2. Commit the local entity update and outbox mutation in one SQLite transaction.
3. Update UI from local state immediately.
4. Sync worker sends queued mutation when authenticated and online.
5. Server validates and applies idempotently.
6. Client records acknowledgement and updates sync metadata.

A crash must not leave a local change committed without its corresponding outbox entry.

## 4. Outbox fields
Suggested fields:
- mutation ID (UUID)
- entity type and entity ID
- operation type
- serialized payload and schema version
- local creation timestamp
- attempt count
- next retry timestamp
- last error code
- state (`pending`, `in-flight`, `acknowledged`, `conflict`, `failed`)

Never store auth tokens, Gemini API keys, raw audio, or live IDE credentials in outbox payloads.

## 5. Retry and idempotency
Use bounded exponential backoff with jitter for transient errors. Permanent validation errors should stop retrying and surface an actionable message. Each mutation needs a stable idempotency key so replay does not duplicate records.

## 6. Pull synchronization
Use a server-issued cursor or stable `updated_at` pagination. Handle records changed while paging. Include deletion tombstones so deleted records do not reappear. Do not rely only on client wall-clock time for ordering.

## 7. Conflict handling
Classify fields/entities:
- **Low-risk preferences** (wallpaper preferences, power-policy settings, agentic UI preferences, focus audio mix presets, nudge schedules, clipboard transform preferences, Focus Assist/display/accessibility sync prefs): last-write-wins may be acceptable.
- **Tasks:** merge independent fields when safe; surface conflicting edits to important fields.
- **Notes:** avoid silently overwriting concurrent content; preserve versions or show conflict resolution.
- **Layouts (overlay/top-edge, Full-Screen Mode, and window snap presets):** per-layout/preset revision and conflict prompt.
- **Quick-launch profiles & global hotkey profiles:** merge by ID and flag conflicting edits (hotkey collisions are re-validated locally upon registration).
- **Opted-in Git repo alias metadata:** merge by alias ID; never transmit local absolute paths containing sensitive user info unless explicitly consented.
- **Agentic workflow definitions:** avoid silently overwriting concurrent step edits; preserve revision or show conflict resolution.
- **Voice command presets:** merge by preset ID and prompt on concurrent edits to the same preset so allowlisted tool mappings are never silently altered.
- **Habit entries:** use uniqueness constraints and deterministic merge rules.

The exact user-facing conflict workflow remains an open decision and must be specified before release.

## 8. Encryption and key handling
Use a vetted encrypted SQLite implementation with verified Windows support. Protect encryption keys using Windows secure credential storage. Do not invent a custom encryption scheme. Decide how database key recovery behaves after reinstall, Windows profile reset, or credential loss.

## 9. Offline limits
Clearly indicate when a feature requires internet or re-authentication:
- **Cloud research & Gemini AI:** require internet connectivity (and valid credentials).
- **Voice control:** online STT (if selected) requires connectivity; offline STT depends on the unresolved STT engine decision. Voice confirmation rules apply in both modes.
- **Live wallpapers:** locally present, validated media files play offline when power policy permits; fetching any optional remote/cloud wallpaper assets requires internet.
- **Full-Screen Mode:** works offline using cached full-screen layouts, local wallpaper/static fallback, timers, focus tools, tasks, and notes.
- **Agentic Mode:** local IDE detection, local status icons (Antigravity, Claude Code, `/swarm`), and workflows executing local allowlisted steps work offline; Gemini assistance or syncing workflow updates requires connectivity.
- **Windowing, focus, dev utilities & accessibility:** window snap presets, quick-launch profiles, virtual desktop switching, Focus Assist sync, brightness/night-light controls, local ambient focus audio mixer, idle/break/hydration nudges, opted-in local Git status, localhost port monitor, network throughput/VPN indicator, local-only smart clipboard transforms, global hotkey profiles, and high-contrast/reduced-motion sync all operate offline using local OS APIs and cached preferences.
- **Auth expiry:** cached content remains readable after token expiry, but cloud writes remain queued in the encrypted outbox until re-authentication.
- **Reminders:** do not promise reminder delivery while the process is terminated until a Windows-native scheduling approach is proven.
