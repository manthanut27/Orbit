# AGENTS.md — Instructions for AI Coding Agents and Contributors

These instructions apply to coding agents working in this repository. Product behavior is defined in `spec.md`; subsystem constraints are defined in `docs/`.

## 1. Before changing code

1. Read `README.md`, `spec.md`, and the document for the subsystem being changed.
2. Inspect the existing repository before proposing or creating files.
3. Identify the current framework/package versions from project manifests. Do not invent versions.
4. Check whether an equivalent feature already exists before adding another implementation.
5. State assumptions and unresolved decisions in the relevant documentation or issue. Do not silently turn proposals into requirements.

## 2. Architecture boundaries

- Windows desktop client: Flutter + Dart.
- Windows-specific operations: isolated behind a native integration/service boundary.
- Backend: Node.js + TypeScript + Fastify, hosted on Render.
- Cloud services: Supabase PostgreSQL, Auth, Storage and selectively Realtime.
- Local persistence: encrypted SQLite cache and pending-write queue only.
- AI: Gemini called by the desktop client using a user-provided key stored in Windows secure credential storage.
- Web search: backend-managed service. Provider credentials remain server-side.
- GitHub is the source-control platform.

Do not move the authoritative data store to SQLite. Do not move the custom Fastify backend into Supabase Edge Functions unless the architecture is explicitly revised.

## 3. Mandatory safety rules

- Never execute arbitrary shell, PowerShell, CMD or script text returned by an AI model.
- Every AI-proposed desktop action must be displayed and explicitly approved by the user before execution.
- Use a finite allowlist of typed desktop tools with schema validation.
- Validate file paths, executable targets, URLs and action arguments at the native boundary.
- Treat webpages, documents, clipboard text and AI output as untrusted data.
- Never put API keys, passwords, refresh tokens or service-role keys in source control.
- Never log secrets, full auth tokens, private note content or clipboard contents.
- Do not disable Supabase RLS to make a feature work.
- Do not trust client-supplied user IDs; derive identity from verified auth claims.
- Ask before introducing telemetry or transmitting local user content to a cloud service.

## 4. Implementation quality

- Prefer small, cohesive modules with explicit interfaces.
- Keep UI widgets separate from persistence, networking and native OS calls.
- Avoid business logic inside large Flutter build methods.
- Use typed request/response models and runtime validation at API boundaries.
- Add database migrations for schema changes; do not rely on manual dashboard edits.
- Make sync operations idempotent and crash-safe.
- Add tests for success, failure, offline, retry and permission-denied paths.
- Handle unavailable hardware metrics honestly; never fabricate readings.
- Do not swallow errors. Surface actionable errors without leaking sensitive details.
- Keep dependencies minimal and justify new native plugins.

## 5. Required workflow for a feature

1. Identify requirements and acceptance criteria.
2. Review architecture and security implications.
3. Write/update API contracts and database migrations if required.
4. Implement domain logic and tests.
5. Implement UI and loading/empty/error/offline states.
6. Implement native integration behind an interface where applicable.
7. Run formatting, static analysis, unit tests and relevant integration tests.
8. Update docs and configuration examples.
9. Summarize changed files, tests run, known limitations and remaining decisions.

## 6. Do not

- Do not implement Android, macOS or Linux targets for this release.
- Do not add an unapproved widget marketplace or third-party executable plugin system.
- Do not assume every machine exposes GPU temperature.
- Do not claim the overlay works over exclusive fullscreen games without testing.
- Do not store Gemini keys in SQLite or ordinary app preferences.
- Do not send the Gemini key to the Fastify backend.
- Do not create a second authentication/password system.
- Do not use local SQLite as the source of truth.
- Do not auto-approve desktop actions.
- Do not make destructive migrations without a backup/rollback plan.

## 7. Definition of done

A change is complete only when:
- It meets documented acceptance criteria.
- It includes appropriate automated tests.
- It handles offline, error and permission-denied states where relevant.
- It preserves data and security boundaries.
- It has no known secret leakage.
- Documentation and configuration examples are updated.
- The agent reports exactly what was and was not tested.

## 8. Phased Implementation Task List (Build Order)

Execute phases in order so backend contracts, design tokens, and native safety boundaries exist before UI features wire into them. Keep `AGENTS.md` concise; detailed contracts live in `spec.md`, `design.md`, and `docs/`.

### Phase 1 — Database Schema, RLS & Migrations (Supabase)
- **Goal:** Establish authoritative cloud schema, owner-scoped RLS, and explicit local-only exclusions.
- **Tasks:**
  - [ ] Audit `supabase/migrations/0001_initial_schema.sql` and `supabase/migrations/0002_rls_and_triggers.sql` against `docs/05-DATABASE-ARCHITECTURE.md`.
  - [ ] Add migration `supabase/migrations/0003_orbit_features.sql` `(new)` for `dashboard_layouts.mode` (`overlay` | `fullscreen`), `widget_catalog`, `voice_macros`, `wallpapers`, `agentic_workflows`, `ide_integration_preferences`, `window_snap_presets`, `quick_launch_profiles`, `hotkey_profiles`, and `ambient_audio_presets`.
  - [ ] Add owner-scoped RLS policies, triggers, and indexes for all new user-owned tables; configure owner-scoped opt-in Storage bucket policies for wallpaper uploads.
  - [ ] Verify transient/local-only data (live audio, draft transcripts, active IDE/`/swarm` status, battery state, live Git status, localhost ports, network/VPN, clipboard transforms, active audio streams, Focus Assist/brightness live state, idle timers) is excluded from PostgreSQL.
- **Test cases:** Forward/rollback migration dry-run; cross-user RLS read/write/delete isolation; opt-in Storage path isolation; `widget_catalog` read-only for clients.
- **Exit gate:** Clean migrations apply with RLS enabled on every user table and zero unapproved tables/columns for local-only telemetry.

### Phase 2 — Backend API & Contracts (Node + TypeScript + Fastify)
- **Goal:** Expose validated, JWT-scoped `/v1` API routes for all synced Orbit entities.
- **Tasks:**
  - [ ] Extend `apps/backend/src/schemas/common.ts` and add feature schemas for new synced entities, layout `mode` filters, and opt-in wallpaper upload requests.
  - [ ] Update `apps/backend/src/routes/layouts.ts`, `storage.ts`, `sync.ts`, and `apps/backend/src/app.ts`; add routes `(new)` under `apps/backend/src/routes/` for `widgets` (catalog), `voice-macros`, `wallpapers` (metadata + opt-in signed upload URL), `agentic` (workflows + IDE prefs), `window-snap-presets`, `quick-launch-profiles`, `hotkey-profiles`, and `ambient-audio-presets`.
  - [ ] Enforce verified JWT-derived identity in `apps/backend/src/plugins/auth.ts`, runtime validation, bounded rate limits, MIME/size checks on wallpaper uploads, and secret/content log redaction in `apps/backend/src/lib/errors.ts`.
  - [ ] Keep strictly local-only developer/system signals and Gemini BYO key off the backend.
- **Test cases:** Extend `apps/backend/tests/unit.test.ts` and `apps/backend/tests/api.integration.test.ts` (using `apps/backend/tests/helpers/mockSupabase.ts`) for CRUD success, `401`/`403` cross-user rejection, schema validation failures, oversized/disallowed wallpaper MIME rejection, and redacted error logs.
- **Exit gate:** Backend build, lint, unit, and integration tests pass with zero client-supplied `user_id` trust.

### Phase 3 — Flutter Foundation & Obsidian Glass Design System (`design.md`)
- **Goal:** Implement Orbit's dark obsidian glass tokens, adaptive blur, Floating Paths backdrop, and drag physics before feature UIs.
- **Tasks:**
  - [ ] Align `apps/windows/lib/core/theme/orbit_tokens.dart` to `design.md`: obsidian neutrals, electric slate-blue primary accent (`#60A5FA`/`#38BDF8`), semantic status colors paired with glyphs/labels (`Done`, `Paused`/`Awaiting Approval`, `Working`, `Error`, `Idle`/`Unknown`), `Inter` + `JetBrains Mono` with `FontFeature.tabularFigures()`, spacing/radii scales, and Windows high-contrast overrides.
  - [ ] Implement `apps/windows/lib/core/theme/orbit_backdrop.dart` as a native Flutter `CustomPainter` + `AnimationController` translation of 21st.dev `@bundui/components/floating-paths` (`36` cubic Bézier paths, `position` `1`/`-1`, `696 × 316` viewBox, deterministic seeded `20–30s` durations, `PathMetric.extractPath`, `RepaintBoundary`, auto-pause on battery/reduced-motion; no React/Tailwind/shadcn).
  - [ ] Implement adaptive frosted glass container helper (`sigma 16–24` with battery/low-battery/reduced-motion/high-contrast fallback to low-blur or opaque obsidian) and avoid animating blur sigma per frame.
  - [ ] Upgrade `apps/windows/lib/features/dashboard/widget_frame.dart` with magnetic `8px` grid snap guides, `~1.02` drag lift, damped spring settle, resize clamping, `RepaintBoundary` per card, and `0ms` reduced-motion fallback.
- **Test cases:** Widget tests in `apps/windows/test/widget_test.dart` covering token contrast, tabular numerals, glass battery/accessibility fallback, Floating Paths deterministic painting & pause state, and magnetic snap/resize bounds.
- **Exit gate:** Design tokens, glass fallback, backdrop painter, and drag physics pass static analysis and widget tests.

### Phase 4 — Windows Native Bridge & Core Safety Boundaries
- **Goal:** Isolate all Windows OS capabilities behind typed, testable bridge interfaces with honest unavailable fallbacks.
- **Tasks:**
  - [ ] Expand `apps/windows/lib/platform/windows/windows_native_bridge.dart`, `win32_native_bridge.dart`, and `mock_windows_native_bridge.dart` for:
    - AC/charging vs battery power notifications.
    - Third-party fullscreen detection vs Orbit Full-Screen Mode (`HWND` + `PID` check so Orbit never self-hides).
    - Window snap presets/zones and virtual desktop indicator/switcher (honest `unavailable` on unsupported builds).
    - Global hotkey registration with collision detection and reserved OS shortcut rejection.
    - Focus Assist/DND sync, DDC/CI/WMI display brightness & night light, and idle detection.
    - Microphone capture / STT interface (exact STT engine remains an open decision in `spec.md`).
    - Safe read-only local IDE detection and documented signal/hook observer (no credential/secret reads).
- **Test cases:** Mock-bridge unit tests for every capability covering success, permission-denied, unsupported/unavailable hardware or OS API, hotkey collision, and `HWND`+`PID` self-exclusion; manual Win32 smoke test notes.
- **Exit gate:** Native contracts compile cleanly, never execute arbitrary shell strings, and never fabricate unavailable metrics/status.

### Phase 5 — Frontend Shell: Floating Pill Island, Dashboard Overlay & Full-Screen Mode
- **Goal:** Deliver the top-edge widget access experience, customizable dashboard overlay, and intentional Full-Screen Mode workspace.
- **Tasks:**
  - [ ] Refine `apps/windows/lib/features/overlay/orbit_shell.dart` for the floating pill island state machine (hidden over 3rd-party fullscreen → collapsed pill → expanded top-edge quick-access strip → full dashboard overlay).
  - [ ] Add Orbit Full-Screen Mode workspace `(new)` with layout mode switching (`overlay` vs `fullscreen`), Floating Paths/wallpaper backdrop, timers, and workflow widgets.
  - [ ] Wire layout manager, window snap preset UI, per-app quick-launch profile launcher (validated targets only), virtual desktop switcher widget, and global hotkey settings in `apps/windows/lib/features/settings/settings_dialog.dart` and `apps/windows/lib/app/orbit_providers.dart`.
  - [ ] Bind Windows high-contrast and reduced-motion listeners across all surfaces and test multi-monitor/DPI behavior.
- **Test cases:** Widget/state tests for pill → strip → dashboard transitions, 3rd-party fullscreen suppression vs Orbit Full-Screen Mode persistence, layout recovery on invalid JSON, hotkey conflict UI, and reduced-motion/high-contrast rendering.
- **Exit gate:** Shell transitions, layout switching, and accessibility sync work across overlay and Full-Screen Mode without obstructing 3rd-party fullscreen apps.

### Phase 6 — Productivity, Focus, Environment & Live Wallpaper
- **Goal:** Complete core daily workflows, environment controls, ambient audio, and power-aware live wallpaper playback.
- **Tasks:**
  - [ ] Complete tasks, notes, reminders, habits, planner, timers, and stopwatch in `apps/windows/lib/features/dashboard/productivity_widgets.dart` and `utility_widgets.dart` (loading/empty/error/offline states).
  - [ ] Add Focus Assist/DND sync, display brightness & night-light controls (honest `unavailable` states for unsupported monitors/APIs).
  - [ ] Add local ambient focus audio mixer `(new)` with bundled/validated local audio assets and idle/break posture & hydration nudges (suppressed during 3rd-party fullscreen).
  - [ ] Implement Live Wallpaper controller `(new)`: validate user-selected media (path, allowlisted format + magic bytes, size limit, no executable content), auto-pause/stop on battery, resume on AC, and static obsidian fallback on error/unsupported power state.
- **Test cases:** Unit/widget tests for timer accuracy, Focus Assist/brightness `unavailable` UI, ambient mixer local controls, nudge fullscreen suppression, wallpaper AC↔battery transitions, and invalid media rejection.
- **Exit gate:** Productivity, environment, and live wallpaper features pass automated tests with zero fabricated readings and automatic battery pause verified.

### Phase 7 — Developer & System Utilities (Local-Only)
- **Goal:** Ship read-only, privacy-safe developer and system widgets strictly on the local client.
- **Tasks:**
  - [ ] Add opt-in local Git repo status widget `(new)`: restricted to user-selected folders, read-only, no arbitrary shell commands, zero `.env`/secret/source reads.
  - [ ] Add loopback-only localhost port / dev-server monitor widget `(new)`: read-only socket enumeration, no external probing, no unapproved process termination.
  - [ ] Add network throughput & VPN/interface indicator `(new)` with honest unavailable states for ambiguous adapters.
  - [ ] Add deterministic local-only smart clipboard transforms `(new)`: zero network calls, zero logging, never sent to Gemini unless user explicitly initiates an approved action.
- **Test cases:** Unit/widget tests for non-opted-in empty state, revoked Git path recovery, loopback-only filtering, unavailable VPN/network UI, and spy/assert confirming zero backend/AI calls and zero logs for clipboard transforms.
- **Exit gate:** All 4 utilities work offline with strict local-only privacy guarantees verified.

### Phase 8 — AI Companion, Voice Control & Re-thought Agentic Mode
- **Goal:** Deliver approval-gated Gemini/voice control, voice-to-prompt drafting, and honest Agentic Mode status indicators.
- **Tasks:**
  - [ ] Wire BYO Gemini API key through `apps/windows/lib/core/security/secure_storage_service.dart` in `apps/windows/lib/features/ai/gemini_service.dart` (never in SQLite, prefs, logs, or backend requests).
  - [ ] Extend `apps/windows/lib/features/ai/desktop_tools.dart` and `action_approval_dialog.dart` with typed allowlisted tools (`apply_window_snap_preset`, `launch_app_profile`, `switch_virtual_desktop`, `set_focus_assist`, `set_display_setting`, `control_ambient_mixer`) requiring schema validation and explicit user approval.
  - [ ] Add Voice Control UI & STT pipeline `(new)`: listening/transcribing/review/confirm/permission-denied/mic-unavailable states; route commands only to approval-gated allowlisted tools OR editable prompt drafts for Antigravity and other agentic IDEs (never auto-dispatch, never persist/log raw audio).
  - [ ] Add Agentic Mode `(new)`: IDE-detection banner/manual toggle, structured workflow builder/runner, Antigravity & Claude Code status icons, and dedicated Antigravity `/swarm` multi-agent indicator using `working`/`idle`/`done`/`error`/`unknown` with stale-signal `unknown` fallback.
- **Test cases:** Schema validation/rejection tests, approval-required gate (reject prevents execution), voice prompt-injection/untrusted-transcript tests, mic permission-denied/unavailable UI, IDE/`/swarm` status transition & staleness tests, and key-redaction checks.
- **Exit gate:** Zero unapproved executions or prompt dispatches; zero raw audio/secret leakage; honest `unknown` status when signals are missing.

### Phase 9 — Offline Sync Hardening, Full Test Suite & Windows Release
- **Goal:** Guarantee crash-safe offline sync, verify performance/security/accessibility gates, and package Orbit for Windows.
- **Tasks:**
  - [ ] Harden `apps/windows/lib/core/persistence/encrypted_db.dart`, `apps/windows/lib/core/networking/api_client.dart`, and `apps/windows/lib/features/sync/sync_engine.dart` for outbox durability, idempotency keys, bounded backoff retries, tombstones, conflict UX, and crash/restart replay.
  - [ ] Execute full test matrix from `docs/12-ROADMAP-TESTING.md` (unit, widget, backend integration, RLS/security, offline/reconnect, multi-monitor/DPI, 3rd-party fullscreen vs Orbit Full-Screen Mode, AC↔battery transitions, voice confirmation gate).
  - [ ] Profile CPU/RAM/GPU footprint (idle tray, overlay, Full-Screen Mode, live wallpaper AC vs battery) and audit WCAG contrast, keyboard navigation, high-contrast, and reduced-motion.
  - [ ] Validate `installer/orbit.iss` clean install, startup toggle, upgrade, and clean uninstall on Windows machines; update `docs/11-DEPLOYMENT-OPERATIONS.md` release checklist with exact tested/untested status.
- **Test cases:** Airplane-mode create/edit/delete → reconnect replay without duplicates, expired-token local preservation, crash-mid-sync recovery, clean-install/upgrade/uninstall smoke test.
- **Exit gate:** All release gates in `docs/12-ROADMAP-TESTING.md` pass with documented known limitations and zero secret leakage.
