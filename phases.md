# Orbit — Phased Implementation Tracker

This tracker mirrors the build order defined in [`AGENTS.md`](AGENTS.md) §8 and [`docs/12-ROADMAP-TESTING.md`](docs/12-ROADMAP-TESTING.md) §1. Detailed product and engineering contracts live in [`spec.md`](spec.md), [`design.md`](design.md), and `docs/`. For the candid runtime/stub audit, see [`STATUS_AUDIT.md`](STATUS_AUDIT.md).

## Phase summary

| Phase | Name | Status | Exit Gate |
|---|---|---|---|
| **Phase 1** | Database Schema, RLS & Migrations (Supabase) | `In Progress (SQL ready; live DB pending Docker)` | Clean migrations apply with RLS enabled on every user table and zero unapproved tables/columns for local-only telemetry. |
| **Phase 2** | Backend API & Contracts (Node + TypeScript + Fastify) | `Complete (mock-tested; live DB/Render deploy pending)` | Backend build, lint, unit, and integration tests pass with zero client-supplied `user_id` trust. |
| **Phase 3** | Flutter Foundation & Obsidian Glass Design System | `Complete (bundled fonts pending)` | Design tokens, glass fallback, backdrop painter, and drag physics pass static analysis and widget tests. |
| **Phase 4** | Windows Native Bridge & Core Safety Boundaries | `In Progress (hotkey/read-only fixes landing; hardware stubs remain)` | Native contracts compile cleanly, never execute arbitrary shell strings, and never fabricate unavailable metrics/status. |
| **Phase 5** | Frontend Shell: Floating Pill Island, Dashboard Overlay & Full-Screen Mode | `Complete` | Shell transitions, layout switching, and accessibility sync work across overlay and Full-Screen Mode without obstructing 3rd-party fullscreen apps. |
| **Phase 6** | Productivity, Focus, Environment & Live Wallpaper | `In Progress (UI/controllers ready; media playback plugins & hardware controls pending)` | Productivity, environment, and live wallpaper features pass automated tests with zero fabricated readings and automatic battery pause verified. |
| **Phase 7** | Developer & System Utilities (Local-Only) | `Complete` | All 4 utilities work offline with strict local-only privacy guarantees verified. |
| **Phase 8** | AI Companion, Voice Control & Re-thought Agentic Mode | `In Progress (voice unification & awaitingApproval landing; STT/IDE decisions open)` | Zero unapproved executions or prompt dispatches; zero raw audio/secret leakage; honest `unknown` status when signals are missing. |
| **Phase 9** | Offline Sync Hardening, Full Test Suite & Windows Release | `In Progress (CI/CD & render.yaml ready; live DB/hardware/conflict UX pending)` | All release gates in [`docs/12-ROADMAP-TESTING.md`](docs/12-ROADMAP-TESTING.md) pass with documented known limitations and zero secret leakage. |

## How to update this file

1. Check off individual task items (`- [ ]` → `- [x]`) only after the change is implemented and verified.
2. Update the phase `Status` in the summary table above (`Pending` → `In Progress` → `Complete`) when a phase starts and when it passes its **Exit gate**.
3. Keep `phases.md` aligned with [`AGENTS.md`](AGENTS.md) §8 and [`docs/12-ROADMAP-TESTING.md`](docs/12-ROADMAP-TESTING.md) §1 if phase scope or ordering changes.

---

## Phase 1 — Database Schema, RLS & Migrations (Supabase)

- **Status:** `In Progress`
- **Goal:** Establish authoritative cloud schema, owner-scoped RLS, and explicit local-only exclusions.
- **Tasks:**
  - [x] Audit `supabase/migrations/0001_initial_schema.sql` and `supabase/migrations/0002_rls_and_triggers.sql` against [`docs/05-DATABASE-ARCHITECTURE.md`](docs/05-DATABASE-ARCHITECTURE.md).
  - [x] Add migration `supabase/migrations/0003_orbit_features.sql` for `dashboard_layouts.mode` (`overlay` | `fullscreen`), `widget_catalog`, `voice_macros`, `wallpapers`, `agentic_workflows`, `ide_integration_preferences`, `window_snap_presets`, `quick_launch_profiles`, `hotkey_profiles`, and `ambient_audio_presets`.
  - [x] Add owner-scoped RLS policies, triggers, and indexes for all new user-owned tables; configure owner-scoped opt-in Storage bucket policies for wallpaper uploads (`orbit-wallpapers`).
  - [x] Verify transient/local-only data (live audio, draft transcripts, active IDE/`/swarm` status, battery state, live Git status, localhost ports, network/VPN, clipboard transforms, active audio streams, Focus Assist/brightness live state, idle timers) is excluded from PostgreSQL.
  - [x] Add SQL verification script `supabase/tests/0003_orbit_features_rls_check.sql` for RLS isolation, `widget_catalog` read-only enforcement, and constraint checks.
  - [ ] Execute `0001`–`0003` and `0003_orbit_features_rls_check.sql` against live PostgreSQL (pending Docker Desktop / hosted Supabase).
- **Test cases:** Forward/rollback migration dry-run; cross-user RLS read/write/delete isolation; opt-in Storage path isolation; `widget_catalog` read-only for clients.
- **Exit gate:** Clean migrations apply with RLS enabled on every user table and zero unapproved tables/columns for local-only telemetry.

---

## Phase 2 — Backend API & Contracts (Node + TypeScript + Fastify)

- **Status:** `Complete`
- **Goal:** Expose validated, JWT-scoped `/v1` API routes for all synced Orbit entities.
- **Tasks:**
  - [x] Extend `apps/backend/src/schemas/common.ts` and add feature schemas (`apps/backend/src/schemas/orbitFeatures.ts`) for new synced entities, layout `mode` filters, and opt-in wallpaper upload requests.
  - [x] Update `apps/backend/src/routes/layouts.ts`, `apps/backend/src/routes/storage.ts`, `apps/backend/src/routes/sync.ts` (all 8 Phase 2 tables in `push` + `pull`), and `apps/backend/src/app.ts`; add routes for `widgets`, `voiceMacros`, `wallpapers` (including `GET /v1/wallpapers/:id/download-url`), `agentic`, `windowSnapPresets`, `quickLaunchProfiles`, `hotkeyProfiles`, and `ambientAudioPresets`.
  - [x] Enforce verified JWT-derived identity in `apps/backend/src/plugins/auth.ts`, runtime validation, bounded rate limits, MIME/size checks on wallpaper uploads, and secret/content log redaction in `apps/backend/src/lib/errors.ts`.
  - [x] Keep strictly local-only developer/system signals and Gemini BYO key off the backend.
  - [x] Add Render deployment blueprint (`render.yaml`) and CI workflow (`.github/workflows/ci-backend.yml`).
  - [ ] Add env-configured `WALLPAPER_STORAGE_BUCKET` in `apps/backend/src/config/env.ts` & `routes/wallpapers.ts` *(in flight in current pass)*.
  - [ ] Deploy to live Render & configure production `.env` secrets.
- **Test cases:** Extend `apps/backend/tests/unit.test.ts` and `apps/backend/tests/api.integration.test.ts` (using `apps/backend/tests/helpers/mockSupabase.ts`) for CRUD success, `401`/`403` cross-user rejection, schema validation failures, oversized/disallowed wallpaper MIME rejection, and redacted error logs.
- **Exit gate:** Backend build, lint, unit, and integration tests pass with zero client-supplied `user_id` trust.

---

## Phase 3 — Flutter Foundation & Obsidian Glass Design System (`design.md`)

- **Status:** `Complete`
- **Goal:** Implement Orbit's dark obsidian glass tokens, adaptive blur, Floating Paths backdrop, and drag physics before feature UIs.
- **Tasks:**
  - [x] Align `apps/windows/lib/core/theme/orbit_tokens.dart` to [`design.md`](design.md): obsidian neutrals, electric slate-blue primary accent (`#60A5FA`/`#38BDF8`), semantic status colors paired with glyphs/labels (`Done`, `Paused`/`Awaiting Approval`, `Working`, `Error`, `Idle`/`Unknown`), `FontFeature.tabularFigures()`, spacing/radii scales, and Windows high-contrast overrides.
  - [x] Implement `apps/windows/lib/core/theme/orbit_backdrop.dart` as a native Flutter `CustomPainter` + `AnimationController` translation of 21st.dev `@bundui/components/floating-paths` (`36` cubic Bézier paths, `position` `1`/`-1`, `696 × 316` viewBox, deterministic seeded `20–30s` durations, `PathMetric.extractPath`, `RepaintBoundary`, auto-pause on battery/reduced-motion).
  - [x] Implement adaptive frosted glass container helper (`orbit_glass.dart`, `sigma 16–24` with battery/low-battery/reduced-motion/high-contrast fallback to low-blur or opaque obsidian) and avoid animating blur sigma per frame.
  - [x] Upgrade `apps/windows/lib/features/dashboard/widget_frame.dart` with magnetic `8px` grid snap guides, `~1.02` drag lift, damped spring settle, resize clamping, `RepaintBoundary` per card, and `0ms` reduced-motion fallback.
  - [ ] Bundle `Inter` and `JetBrains Mono` `.ttf` fonts in `apps/windows/pubspec.yaml` and `assets/fonts/`.
- **Test cases:** Widget tests in `apps/windows/test/widget_test.dart` covering token contrast, tabular numerals, glass battery/accessibility fallback, Floating Paths deterministic painting & pause state, and magnetic snap/resize bounds.
- **Exit gate:** Design tokens, glass fallback, backdrop painter, and drag physics pass static analysis and widget tests.

---

## Phase 4 — Windows Native Bridge & Core Safety Boundaries

- **Status:** `In Progress`
- **Goal:** Isolate all Windows OS capabilities behind typed, testable bridge interfaces with honest unavailable fallbacks.
- **Tasks:**
  - [x] Expand `apps/windows/lib/platform/windows/windows_native_bridge.dart`, `win32_native_bridge.dart`, and `mock_windows_native_bridge.dart` with AC/charging vs battery power notifications, 3rd-party fullscreen detection (`HWND`+`PID` self-exclusion), CPU (`pdh.dll`), RAM, GPU (`pdh.dll` 3D Engine), idle detection, and safe launch/search/screenshot boundaries.
  - [x] Add native Windows C++ runner bridges: `hotkey_bridge.cpp`/`h`, `smtc_bridge.cpp`/`h` (with album thumbnail art via `smtc_service.dart`), and `audio_capture_bridge.cpp`/`h`.
  - [x] Fix frameless `WS_POPUP` window chrome and `WM_CLOSE` hide-to-tray in `win32_window.cpp` / `main.cpp`.
  - [ ] Wire `registerGlobalHotkey()` / `unregisterGlobalHotkey()` in `win32_native_bridge.dart` to `MethodChannel('orbit/hotkeys')` *(in flight in current pass)*.
  - [ ] Make `detectAgenticIdes()` strictly read-only (remove `statusDir.createSync`) *(in flight in current pass)*.
  - [ ] Implement real native adapters (currently honest `unavailable` stubs) for Virtual Desktops, Focus Assist/DND, DDC/CI/WMI display brightness, Night Light, GPU temperature, and 3rd-party foreground window snapping.
- **Test cases:** Mock-bridge unit tests for every capability covering success, permission-denied, unsupported/unavailable hardware or OS API, hotkey collision, and `HWND`+`PID` self-exclusion; manual Win32 smoke test notes.
- **Exit gate:** Native contracts compile cleanly, never execute arbitrary shell strings, and never fabricate unavailable metrics/status.

---

## Phase 5 — Frontend Shell: Floating Pill Island, Dashboard Overlay & Full-Screen Mode

- **Status:** `Complete`
- **Goal:** Deliver the top-edge widget access experience, customizable dashboard overlay, and intentional Full-Screen Mode workspace.
- **Tasks:**
  - [x] Refine `apps/windows/lib/features/overlay/orbit_shell.dart` for the floating pill island state machine (hidden over 3rd-party fullscreen → collapsed pill → expanded top-edge quick-access strip → full dashboard overlay), live SMTC media info, and interactive Command Palette.
  - [x] Add Orbit Full-Screen Mode workspace (`apps/windows/lib/features/fullscreen/fullscreen_workspace.dart`) using monitor work area (`rcWork`, taskbar visible, `isAlwaysOnTop = false`) with layout mode switching (`overlay` vs `fullscreen`), Floating Paths/wallpaper backdrop, timers, workflow widgets, and `AgentStatus3DDock`.
  - [x] Wire layout manager, window snap preset UI, per-app quick-launch profile launcher (validated targets only), virtual desktop switcher widget, and global hotkey settings in `apps/windows/lib/features/settings/settings_dialog.dart` and `apps/windows/lib/app/orbit_providers.dart`.
  - [x] Bind Windows high-contrast and reduced-motion listeners across all surfaces.
  - [ ] Manual multi-monitor / mixed-DPI (100%/125%/150%) verification on physical Windows hardware.
- **Test cases:** Widget/state tests for pill → strip → dashboard transitions, 3rd-party fullscreen suppression vs Orbit Full-Screen Mode persistence, layout recovery on invalid JSON, hotkey conflict UI, and reduced-motion/high-contrast rendering.
- **Exit gate:** Shell transitions, layout switching, and accessibility sync work across overlay and Full-Screen Mode without obstructing 3rd-party fullscreen apps.

---

## Phase 6 — Productivity, Focus, Environment & Live Wallpaper

- **Status:** `In Progress`
- **Goal:** Complete core daily workflows, environment controls, ambient audio, and power-aware live wallpaper playback.
- **Tasks:**
  - [x] Complete tasks, notes, reminders, habits, planner, timers, and stopwatch in `apps/windows/lib/features/dashboard/productivity_widgets.dart` and `apps/windows/lib/features/dashboard/utility_widgets.dart` (loading/empty/error/offline states, `onUpdateTask` and `onAmbientMixerAction` attached).
  - [x] Add Focus Assist/DND, display brightness & night-light UI controls with honest `unavailable` states for unsupported monitors/APIs.
  - [x] Add local ambient focus audio mixer state/UI (`ambient_mixer_widget.dart`) and idle/break posture & hydration nudges (suppressed during 3rd-party fullscreen).
  - [x] Implement Live Wallpaper controller (`wallpaper_controller.dart`) and `WallpaperPickerSheet` (`wallpaper_picker_sheet.dart`) with media validation (path, allowlisted format + magic bytes, size limit, no executable content), auto-pause on battery, resume on AC, and static obsidian fallback.
  - [ ] Add looping video playback plugin (`video_player_win` or `media_kit`) to `apps/windows/pubspec.yaml` for real `.mp4`/`.webm` rendering.
  - [ ] Add ambient audio playback plugin and bundled royalty-free audio assets.
- **Test cases:** Unit/widget tests for timer accuracy, Focus Assist/brightness `unavailable` UI, ambient mixer local controls, nudge fullscreen suppression, wallpaper AC↔battery transitions, and invalid media rejection.
- **Exit gate:** Productivity, environment, and live wallpaper features pass automated tests with zero fabricated readings and automatic battery pause verified.

---

## Phase 7 — Developer & System Utilities (Local-Only)

- **Status:** `Complete`
- **Goal:** Ship read-only, privacy-safe developer and system widgets strictly on the local client.
- **Tasks:**
  - [x] Add opt-in local Git repo status widget backed by `apps/windows/lib/platform/windows/local_dev_probe.dart` (recency-ordered opted-in folders, read-only, no arbitrary shell commands, zero `.env`/secret/source reads).
  - [x] Add loopback-only IPv4/IPv6 localhost port / dev-server monitor (`local_dev_probe.dart` + `filterLoopbackPorts()`), read-only socket enumeration, no external probing, no unapproved process termination.
  - [x] Add network throughput & VPN/interface indicator with honest unavailable states for ambiguous adapters.
  - [x] Add deterministic local-only smart clipboard transforms (`applyLocalClipboardTransform`), zero network calls, zero logging, never sent to Gemini unless user explicitly initiates an approved action.
- **Test cases:** Unit/widget tests for non-opted-in empty state, revoked Git path recovery, loopback-only filtering, unavailable VPN/network UI, and spy/assert confirming zero backend/AI calls and zero logs for clipboard transforms.
- **Exit gate:** All 4 utilities work offline with strict local-only privacy guarantees verified.

---

## Phase 8 — AI Companion, Voice Control & Re-thought Agentic Mode

- **Status:** `In Progress`
- **Goal:** Deliver approval-gated Gemini/voice control, voice-to-prompt drafting, and honest Agentic Mode status indicators.
- **Tasks:**
  - [x] Wire BYO Gemini API key through `apps/windows/lib/core/security/secure_storage_service.dart` in `apps/windows/lib/features/ai/gemini_service.dart` (never in SQLite, prefs, logs, or backend requests).
  - [x] Extend `apps/windows/lib/features/ai/desktop_tools.dart` and `action_approval_dialog.dart` with all allowlisted tools (including the 6 Phase 8 tools + `draft_whatsapp_message`), all declared in `gemini_service.dart`, requiring schema validation and explicit user approval.
  - [x] Implement `GeminiAudioService`, `VoiceController`, `VoiceControlSheet`, and GPU-light `OrbitVoiceOrb3D` (`orbit_voice_orb_3d.dart`) with listening/transcribing/review/confirm/permission-denied/error/mic-unavailable states and approval-gated routing (never auto-dispatch, never persist/log raw audio).
  - [x] Implement `AgenticModeHub` and `AgentStatus3DDock` (`agent_status_3d_dock.dart`) with Antigravity, Claude Code, and `/swarm` status indicators using `working`/`idle`/`done`/`error`/`unknown` with stale-signal `unknown` fallback.
  - [ ] Unify `orbit_shell.dart` `_VoiceCaptureDialogBody` onto `VoiceController` / `GeminiAudioService` *(in flight in current pass)*.
  - [ ] Add `AgenticTaskState.awaitingApproval` hook parsing and amber `Awaiting Approval` rendering in `AgentStatus3DDock` & `AgenticModeHub` *(in flight in current pass)*.
  - [ ] Finalize open decisions in [`spec.md`](spec.md) §11: STT engine/provider (#15), IDE prompt dispatch (#16), and Antigravity/Claude Code/`/swarm` signal contract (#20).
  - [ ] *(Deferred)* Tripo `.glb` 3D models (skipped for now — 0 credits).
- **Test cases:** Schema validation/rejection tests, approval-required gate (reject prevents execution), voice prompt-injection/untrusted-transcript tests, mic permission-denied/unavailable UI, IDE/`/swarm` status transition & staleness tests, and key-redaction checks.
- **Exit gate:** Zero unapproved executions or prompt dispatches; zero raw audio/secret leakage; honest `unknown` status when signals are missing.

---

## Phase 9 — Offline Sync Hardening, Full Test Suite & Windows Release

- **Status:** `In Progress`
- **Goal:** Guarantee crash-safe offline sync, verify performance/security/accessibility gates, and package Orbit for Windows.
- **Tasks:**
  - [x] Harden `apps/windows/lib/core/persistence/encrypted_db.dart`, `apps/windows/lib/core/networking/api_client.dart`, and `apps/windows/lib/features/sync/sync_engine.dart` for outbox durability, idempotency keys, bounded backoff retries, tombstones, and crash/restart replay.
  - [x] Add GitHub Actions workflows (`.github/workflows/ci-backend.yml`, `ci-supabase.yml`, `ci-windows.yml`, `cd-release.yml`) and `render.yaml`.
  - [ ] Build interactive sync conflict resolution dialog and account export/deletion flow.
  - [ ] Execute full test matrix from [`docs/12-ROADMAP-TESTING.md`](docs/12-ROADMAP-TESTING.md) on live PostgreSQL + physical Windows hardware (including re-running `voice_gemini_test.dart` / `ai_voice_agentic_test.dart` cleanly).
  - [ ] Profile CPU/RAM/GPU footprint (idle tray, overlay, Full-Screen Mode, live wallpaper AC vs battery) and audit WCAG contrast, keyboard navigation, high-contrast, and reduced-motion.
  - [ ] Validate `installer/orbit.iss` clean install, startup toggle, upgrade, and clean uninstall on Windows machines; update [`docs/11-DEPLOYMENT-OPERATIONS.md`](docs/11-DEPLOYMENT-OPERATIONS.md) release checklist with exact tested/untested status.
- **Test cases:** Airplane-mode create/edit/delete → reconnect replay without duplicates, expired-token local preservation, crash-mid-sync recovery, clean-install/upgrade/uninstall smoke test.
- **Exit gate:** All release gates in [`docs/12-ROADMAP-TESTING.md`](docs/12-ROADMAP-TESTING.md) pass with documented known limitations and zero secret leakage.
