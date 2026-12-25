# Orbit — Honest Implementation & Status Audit

This document summarizes what genuinely works today, what is partial, stubbed, or hardcoded UI demo data, what is not yet implemented, and the exact manual/environment steps required. It synthesizes the three read-only audits across `supabase/`, `apps/backend/`, and `apps/windows/`.

## 1. Executive Summary

Orbit's architecture, design system, backend API routes, SQL migrations, offline encrypted cache, safety validators, and automated test suites are solid (`flutter analyze`: `No issues found!`, `68/68` Flutter tests passing, `21/21` backend Vitest tests passing).

**Why several features appear "not working" when running the Windows app right now:**
- **Honest `unavailable` stubs in Win32:** GPU %, GPU temp, virtual desktops, Focus Assist/DND, DDC/CI/WMI brightness & night light, system-wide `RegisterHotKey` message pump, microphone capture/STT, and Antigravity/Claude Code/`/swarm` detection currently return `unavailable` or offline/unknown placeholders instead of fabricating data.
- **No media playback plugins:** `apps/windows/pubspec.yaml` has no audio or video playback package yet, so `AmbientMixerWidget` (no sound) and `WallpaperController` (no `.mp4`/`.webm` video rendering) are state/UI only.
- **Hardcoded demo labels & unwired widgets:** `orbit_shell.dart` still shows `'Midnight Drift'`, `'24:18'`, empty `optedInRepos: []` / `entries: []`, a visual-only command bar, and no-op Voice Control callbacks.
- **Native Windows runner gaps:** `apps/windows/windows/runner/main.cpp` uses `SetQuitOnClose(true)`, and `flutter_window.cpp` lacks DWM/layered per-pixel transparency and a `WM_HOTKEY` handler (causing black corners/backgrounds behind rounded glass surfaces and no global `Ctrl+Space`).
- **Missing live infrastructure:** Docker Desktop is not running locally (so `0001`–`0003` migrations and RLS checks have not run against live PostgreSQL), `apps/backend/.env` / Render deployment / Supabase Auth need live configuration, and `apps/backend/src/routes/sync.ts` does not yet include the 8 new Phase 2 tables.

---

## 2. Completed & Working

| Area | File Path(s) | What Actually Works |
|---|---|---|
| **SQL Migrations & RLS Check (SQL ready)** | `supabase/migrations/0001_initial_schema.sql`, `0002_rls_and_triggers.sql`, `0003_orbit_features.sql`, `supabase/tests/0003_orbit_features_rls_check.sql` | Additive schema with `dashboard_layouts.mode`, read-only `widget_catalog` (23 seeded widgets), 8 owner-scoped RLS tables, private `orbit-wallpapers` bucket (50 MiB, MIME allowlist), rollback plan, and rolled-back RLS verification script. |
| **Fastify API & Auth** | `apps/backend/src/app.ts`, `plugins/auth.ts`, `lib/errors.ts`, `routes/{me,tasks,notes,reminders,habits,focus,layouts,shortcuts,bookmarks,storage,health}.ts` | Bearer JWT verification via `supabase.auth.getUser`, RLS-forwarded user-scoped Supabase client, sensitive log redaction, CRUD routes, and mode-scoped layout defaults. |
| **Phase 2 Orbit Routes & Zod Schemas** | `apps/backend/src/schemas/orbitFeatures.ts`, `routes/{widgets,voiceMacros,wallpapers,agentic,windowSnapPresets,quickLaunchProfiles,hotkeyProfiles,ambientAudioPresets}.ts` | Typed validation and owner-scoped CRUD routes (`GET /v1/widgets/catalog` read-only, opt-in `POST /v1/wallpapers/upload-url`). |
| **Web Research Adapter** | `apps/backend/src/routes/research.ts` | Brave/Tavily/Serper adapters, SSRF host filtering (`isSafePublicHttpUrl`), timeouts, and 30 req/min rate limit (returns `503` when disabled/unconfigured). |
| **Backend Tests** | `apps/backend/tests/{unit.test.ts,api.integration.test.ts}` | `npm run typecheck`, `npm run build`, and `npm test` (`21/21` Vitest tests passing against in-memory mock). |
| **Win32 Native Capabilities** | `apps/windows/lib/platform/windows/win32_native_bridge.dart` | Overlay sizing/DPR (`window_manager 0.7.2`), monitor bounds & cursor pos, `checkThirdPartyFullscreen` (`HWND`+`PID` self-exclusion), startup registry (`HKCU\...\Run`), `GetSystemPowerStatus` (AC/charging/battery %), **CPU %** (`GetSystemTimes`), **RAM** (`GlobalMemoryStatusEx`), media keys (`SendInput`), clipboard read/write, Orbit-only window snap, `GetLastInputInfo` idle seconds, validated `launchTarget`, approved-folder `searchFilesInApprovedFolder`, GDI `captureScreenshot` (`.bmp`). |
| **Credential Storage** | `apps/windows/lib/core/security/secure_storage_service.dart` | Win32 Credential Manager (`CredRead`/`CredWrite`/`CredDelete`) for BYO Gemini key and SQLite cipher key. |
| **AI Tool Safety & Approval Gate** | `apps/windows/lib/features/ai/{desktop_tools,gemini_service,action_approval_dialog}.dart` | 15-tool finite allowlist, schema validation, blocked shell executables/traversal, TOCTOU revalidation, direct Gemini HTTPS call with `redactApiKey()`, modal approval dialog (`Reject` cancels, never executes on open). |
| **Local Clipboard Transforms & Validators** | `apps/windows/lib/features/dev_utilities/dev_utilities_widgets.dart` | All 10 deterministic local transforms (`applyLocalClipboardTransform`), `isValidOptInGitPath()`, and `filterLoopbackPorts()`. |
| **Design System & Backdrop** | `apps/windows/lib/core/theme/{orbit_tokens,orbit_glass,orbit_backdrop}.dart` | Dark Obsidian Glass palette, `OrbitStatusTone`, `tabularStyle`, `highContrastTheme`, adaptive `OrbitGlassSurface` (AC/battery/low-battery/high-contrast blur fallback), 36 seeded Bézier Floating Paths (`RepaintBoundary`, auto-pause on battery/reduced-motion). |
| **Shell State Machine & Layout Recovery** | `apps/windows/lib/app/orbit_providers.dart`, `apps/windows/lib/features/overlay/orbit_shell.dart` | 5-state `OrbitShellMode`, top-edge hover expansion + grace-period collapse, `380×52` pill with zero clipping, 3rd-party fullscreen hiding vs Orbit Full-Screen Mode self-protection, `safeParseWidgets` JSON recovery. |
| **Offline Cache & Sync Engine** | `apps/windows/lib/core/persistence/encrypted_db.dart`, `apps/windows/lib/features/sync/sync_engine.dart` | `sqlite3mc` encrypted SQLite + atomic outbox, `401`/`403` outbox preservation, idempotency keys, bounded backoff + jitter, tombstone protection. |
| **Core Productivity UI & Pure Controllers** | `apps/windows/lib/features/dashboard/{productivity_widgets,utility_widgets,widget_frame}.dart`, `wallpaper/wallpaper_controller.dart`, `ambient_audio/ambient_mixer_widget.dart` | Real offline SQLite `TasksWidget`/`NotesWidget`, local `FocusWidget` timer, `WallpaperMediaValidator` + power-state controller, `AmbientMixerNotifier`, `IdleNudgePolicy` (fullscreen suppression), `8px` magnetic snap/resize `WidgetFrame`. |
| **Flutter Static Analysis & Tests** | `apps/windows/test/*.dart` | `flutter analyze`: `No issues found!`; `68/68` automated tests passing. |

---

## 3. Partial / UI-Only / Stubbed (Why It Doesn't Work Yet)

| Component | Exact Path(s) | Current Gap |
|---|---|---|
| **Sync Route Mismatch (Critical)** | `apps/backend/src/routes/sync.ts` (`syncEntityTypeSchema` L7–18, `ENTITY_TABLE_MAP` L22–33, `GET /v1/sync/pull` L297–347) | Does **not** include the 8 new Phase 2 tables (`voice_macros`, `wallpapers`, `agentic_workflows`, `ide_integration_preferences`, `window_snap_presets`, `quick_launch_profiles`, `hotkey_profiles`, `ambient_audio_presets`), even though `sync_engine.dart` already maps them. |
| **Mock-Only Backend Tests** | `apps/backend/tests/api.integration.test.ts`, `tests/helpers/mockSupabase.ts` | Tested against in-memory mock only; `0003_orbit_features.sql` and `0003_orbit_features_rls_check.sql` have not run on live PostgreSQL. |
| **Web Search & Storage Env Gaps** | `apps/backend/src/routes/research.ts`, `routes/wallpapers.ts`, `config/env.ts` | Search returns `503` without `SEARCH_PROVIDER` + `SEARCH_API_KEY`. `WALLPAPER_BUCKET = 'orbit-wallpapers'` is hardcoded while `config/env.ts` only defines `SUPABASE_STORAGE_BUCKET`. No `download-url` route for `orbit-wallpapers`. Single `since` cursor with `limit=100` per table on `/v1/sync/pull`. |
| **Win32 GPU / OS / Hardware Stubs** | `apps/windows/lib/platform/windows/win32_native_bridge.dart` | **Always returns `unavailable` / hardcoded:** GPU % & GPU temp, `getVirtualDesktops`/`switchVirtualDesktop`, `registerGlobalHotkey` (no `RegisterHotKey` + WndProc loop, doesn't store entries so `unregisterGlobalHotkey` returns `false`), `getFocusAssist`/`setFocusAssist`, `getDisplayControls`/`setDisplayBrightness`/`setNightLight`, mic capture/STT methods, and `detectAgenticIdes` (hardcoded `isRunning: false, state: unknown`). |
| **Orbit-Only Window Snap** | `apps/windows/lib/platform/windows/win32_native_bridge.dart` | `applyWindowSnapPreset()` repositions Orbit's own `window_manager` window only, not arbitrary 3rd-party foreground windows. |
| **Gemini Tool Declarations** | `apps/windows/lib/features/ai/gemini_service.dart` | Only declares **5** tools (`create_task`, `search_web`, `open_application`, `media_control`, `capture_screenshot`); the other **10** allowlisted tools in `DesktopToolName` (including all 6 Phase 8 tools) are not declared to Gemini yet. |
| **Desktop Tool Handlers** | `apps/windows/lib/features/ai/desktop_tools.dart`, `features/dashboard/utility_widgets.dart` | `control_ambient_mixer` returns `'Ambient mixer handler is not attached.'` unless wired; `utility_widgets.dart` passes empty `onUpdateTask: (args) async {}` and no ambient mixer callback. |
| **Voice Control & Agentic Mode UIs** | `apps/windows/lib/features/voice/voice_control_sheet.dart`, `agentic/agentic_mode_hub.dart`, `overlay/orbit_shell.dart` (L246–247), `fullscreen/fullscreen_workspace.dart` (L251–252) | Pure UI shells with no-op `onDiscard`/`onConfirmSend` callbacks, always opening `VoiceControlUiState.idle`. No live mic/STT stream, IDE file/IPC watcher, workflow step runner, or prompt dispatch beyond `Copy Prompt`. |
| **Hardcoded Demo Data in Shell** | `apps/windows/lib/features/overlay/orbit_shell.dart` (L426, L460, L1039, L1054), `fullscreen/fullscreen_workspace.dart` | Hardcoded `'Midnight Drift'` track title, `'24:18'` focus timer peek, empty `GitRepoStatusWidget(optedInRepos: [])` & `LocalhostPortMonitorWidget(entries: [])`, visual-only `Search commands, files, ports...` bar, static `Dev Snapshot` / `Ambient & Media` text. |
| **No Audio / Video Playback Plugins** | `apps/windows/pubspec.yaml`, `wallpaper/wallpaper_controller.dart`, `ambient_audio/ambient_mixer_widget.dart` | No audio plugin (`just_audio`/`audioplayers`) or video plugin (`media_kit`/`video_player`) installed; zero real sound output or MP4/WEBM decoding. |
| **Missing Bundled Fonts** | `apps/windows/pubspec.yaml` | No `fonts:` section or bundled `Inter` / `JetBrains Mono` `.ttf` assets (falls back to OS default fonts). |
| **Windows C++ Runner Limitations** | `apps/windows/windows/runner/main.cpp` (L33), `flutter_window.cpp` | `window.SetQuitOnClose(true)` exits instead of hiding to tray; no DWM/layered per-pixel transparency (causes black corners/background behind rounded glass) and no `WM_HOTKEY` handler. |
| **Phase 2 Client Sync & Settings** | `apps/windows/lib/features/settings/settings_dialog.dart`, `core/networking/api_client.dart` | New Phase 2 entities aren't actively pushed/pulled in `OrbitApiClient` / `SyncEngine` against the backend yet. `Exit Full-Screen · Esc` only triggers when focus is inside the Flutter tree. |

---

## 4. Incomplete / Not Implemented

- Live **staging/production Render deployment** config (`render.yaml` / `Dockerfile` / CI workflow).
- Automated **orphan cleanup job** for `orbit-wallpapers` / `user-files` Storage objects.
- **Account export / deletion** workflow (open decision in `spec.md`).
- **Audio capture / STT engine** (open decision in `spec.md` §11 #15).
- **Safe process/window inspection & status-file/IPC watcher** for Antigravity, Claude Code, and `/swarm`.
- **Native read-only providers** for opt-in Git status, loopback ports (`GetExtendedTcpTable`), and network throughput/VPN (`GetIfTable2`).
- **System-wide `RegisterHotKey` + `WM_HOTKEY`** message pump for `Ctrl+Space`.
- **Window snapping for arbitrary 3rd-party foreground windows**.
- **GPU % / GPU temperature** telemetry (NVML/PDH/DXGI/WMI).
- **DDC/CI / WMI brightness**, **Night Light**, **Focus Assist / DND**, and **Virtual Desktop** native adapters.
- **Real local ambient audio playback engine** & bundled royalty-free audio assets.
- **Real live wallpaper video decoder/renderer** bound to AC↔battery events.
- **Interactive Command Palette (`Ctrl+Space`)** searching commands/files/ports.
- **Bundled `Inter` & `JetBrains Mono` fonts** in `pubspec.yaml` / `assets/fonts/`.
- **Wallpaper Selector & Power Policy UI** inside `SettingsDialog`.
- **Conflict resolution UX dialog** (currently badge-only).
- **Folder picker UI** for opted-in Git repos.
- **Voice-to-IDE prompt dispatch** (beyond `Copy Prompt`) and **workflow runner execution engine**.

---

## 5. Manual Setup & Environment Tasks Required

- [ ] Start **Docker Desktop** and run `supabase start` / `supabase db reset` (or apply to the linked hosted Supabase project), executing `0001`–`0003` and `supabase/tests/0003_orbit_features_rls_check.sql` against real PostgreSQL.
- [ ] Verify Supabase Auth providers (Google OAuth redirect URLs, email/password OTP mode), RLS policies, and the private `orbit-wallpapers` bucket in the Supabase dashboard.
- [ ] Populate `apps/backend/.env` (and Render production secrets): `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `CORS_ORIGINS`, and optional `SEARCH_PROVIDER` + `SEARCH_API_KEY`.
- [ ] Deploy `apps/backend/` to Render and verify `/health` and `/documentation/json`.
- [ ] Configure Supabase URL/publishable key dart-defines for Windows auth & sync testing.
- [ ] Configure BYO **Gemini API key** in Settings (stored in Windows Credential Manager).
- [ ] Finalize open decisions in [`spec.md`](spec.md) §11: STT engine/provider (#15), IDE prompt dispatch (#16), and Antigravity/Claude Code/`/swarm` signal contract (#20).
- [ ] Enable **Windows Microphone privacy permission** once STT is wired.
- [ ] Rebuild with `flutter run -d windows` after C++ runner (`main.cpp` / `flutter_window.cpp`) or `pubspec.yaml` changes.
- [ ] Test on physical Windows 10/11 hardware: laptop AC↔battery transitions, multi-monitor mixed DPI (100%/125%/150%), exclusive/borderless fullscreen games, DDC/CI monitors, High-Contrast/Reduced-Motion toggles, and `installer/orbit.iss` clean install/upgrade/uninstall.

---

## 6. Updated Fix Status (Completed Since Initial Audit)

- [x] Added all 8 Phase 2 tables to `apps/backend/src/routes/sync.ts` (`push` + `pull`) + `GET /v1/wallpapers/:id/download-url` (`22/22` backend tests passing).
- [x] Declared all 15 allowlisted tools in `apps/windows/lib/features/ai/gemini_service.dart` and attached `onUpdateTask` / `onAmbientMixerAction` in `utility_widgets.dart`.
- [x] Replaced hardcoded `'Midnight Drift'` / `'24:18'`, wired interactive `Ctrl+Space` Command Palette, and wired `VoiceControlSheet` to `checkMicrophoneAvailability()` + clipboard prompt copy.
- [x] Fixed frameless `WS_POPUP` + `WM_NCCALCSIZE` / `WM_NCPAINT` / `WM_NCACTIVATE` (no white/silver inactive titlebar) and `WM_CLOSE` hide-to-tray in `win32_window.cpp` / `main.cpp`.
- [x] Fixed Orbit Full-Screen Mode to use monitor work area (`rcWork`), keep taskbar visible, `isAlwaysOnTop = false`, and `isVisibleInTaskbar = true`.
- [x] Fixed real-time CPU (`pdh.dll` `% Processor Utility`), exact RAM %, GPU (`pdh.dll` 3D Engine), 750ms spike guard, and `1s` refresh in `win32_native_bridge.dart` / `orbit_shell.dart`.

## 7. Prioritized Remaining Task List

### P0 — Environment & Live Database (Manual / Requires Docker)
- [ ] Start Docker Desktop and execute `supabase/migrations/0001`–`0003` plus `supabase/tests/0003_orbit_features_rls_check.sql` against real PostgreSQL.
- [ ] Populate `apps/backend/.env` (and Render production secrets), Supabase Auth (Google OAuth / OTP), and optional web search provider key (`SEARCH_PROVIDER` + `SEARCH_API_KEY`).

### P1 — Real Media, Fonts & Native Read-Only Providers (Not Started)
- [ ] Bundle `Inter` and `JetBrains Mono` `.ttf` fonts in `apps/windows/pubspec.yaml` and `assets/fonts/`.
- [ ] Add approved audio playback plugin + bundled royalty-free tracks for `AmbientMixerWidget` and video playback plugin for `WallpaperController` (bound to AC↔battery events).
- [ ] Implement real read-only Win32 providers for opt-in Git repo status, loopback ports (`GetExtendedTcpTable`), and network throughput/VPN (`GetIfTable2`), plus folder picker UI.
- [ ] Attach live Windows media session metadata (replace `'No active media'`) and share live `FocusWidget` timer state with the expanded strip.
- [ ] Wire `RegisterHotKey` + `WM_HOTKEY` message pump and `_registeredHotkeys` tracking for system-wide `Ctrl+Space` & custom hotkeys.

### P2 — Voice, Agentic Mode & Hardware OS Controls (Not Started / Open Decisions)
- [ ] Finalize STT engine (`spec.md` §11 #15), wire `VoiceControlSheet` to real `startVoiceCapture()`/`stopVoiceCapture()`, and implement approved IDE prompt dispatch (`spec.md` §11 #16).
- [ ] Implement safe read-only process/status-file watcher for Antigravity, Claude Code, and `/swarm` (`spec.md` §11 #20) and workflow step runner engine.
- [ ] Add native DDC/CI/WMI brightness & night light, Focus Assist/DND, virtual desktop switcher, GPU temperature (where driver exposes it), and 3rd-party foreground window snapping where Windows APIs safely permit.

### P3 — Polish, Cloud Ops & Release Readiness (Not Started)
- [ ] Add `Wallpaper Selector` & power-policy UI to `SettingsDialog` and an interactive sync conflict resolution dialog.
- [ ] Add env-configured bucket name for `orbit-wallpapers`, per-table cursor pagination in `/v1/sync/pull`, Render deployment config/CI, orphan Storage cleanup job, and account export/deletion flow.
- [ ] Complete hardware/DPI/fullscreen/installer manual smoke tests (`installer/orbit.iss`) and update [`docs/11-DEPLOYMENT-OPERATIONS.md`](docs/11-DEPLOYMENT-OPERATIONS.md) release checklist.
