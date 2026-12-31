# Orbit — Honest Implementation & Status Audit

This document summarizes what genuinely works today, what is being cleared in the current hardening pass, what remains partial or stubbed, and the exact manual/environment steps required. It synthesizes audits across `supabase/`, `apps/backend/`, `apps/windows/`, and CI/deployment configuration.

## 1. Executive Summary

Orbit's architecture, Obsidian Glass design system, backend API routes (including all 8 Phase 2 tables in `sync.ts`), CI/CD workflows, Render blueprint, SQL migrations, offline encrypted cache, safety validators, native Win32 bridges (`smtc_bridge`, `hotkey_bridge`, `audio_capture_bridge`), voice pipeline (`GeminiAudioService` + `VoiceController`), 3D-projected Flutter UI components (`OrbitVoiceOrb3D`, `AgentStatus3DDock`), local dev probes, and wallpaper picker UI are implemented in the repository.

**Current pass (in flight across swarm workers — see §3):**
Four targeted bugs and the `awaitingApproval` hook state are being cleared in parallel:
1. `registerGlobalHotkey` / `unregisterGlobalHotkey` wired to the live `MethodChannel('orbit/hotkeys')` (`hotkey_bridge.cpp`).
2. `orbit_shell.dart` voice capture unified onto `VoiceController` / `GeminiAudioService` / `MethodChannelAudioCaptureClient`.
3. `detectAgenticIdes()` made strictly read-only (removed `statusDir.createSync(recursive: true)`).
4. `WALLPAPER_STORAGE_BUCKET` added to `apps/backend/src/config/env.ts` and read by `apps/backend/src/routes/wallpapers.ts`.
5. `AgenticTaskState.awaitingApproval` added to the status hook parser and rendered in `AgentStatus3DDock` and `AgenticModeHub`.

**What still remains pending or honestly `unavailable`:**
- **Live infrastructure:** Docker Desktop is not running locally (so `0001`–`0003` migrations and RLS checks have not run against live PostgreSQL); Render deployment and Supabase Auth require live secrets/provisioning.
- **Media playback & bundled fonts:** `apps/windows/pubspec.yaml` does not yet include a looping video plugin (`video_player_win` / `media_kit`), an ambient audio playback engine, or bundled `Inter` / `JetBrains Mono` `.ttf` font files.
- **Win32 hardware/OS stubs:** Virtual Desktops, Focus Assist/DND, DDC/CI/WMI display brightness, Night Light, GPU temperature, and 3rd-party foreground window snapping remain honest `unavailable` (or Orbit-only) stubs.
- **UX / compliance items:** Sync conflict resolution dialog and account export/deletion flow are not yet built.
- **Tripo `.glb` 3D assets:** Skipped for now (0 credits); Orbit uses GPU-light `CustomPainter` 3D projections (`OrbitVoiceOrb3D`, `AgentStatus3DDock`) instead.

---

## 2. Completed & Working

| Area | File Path(s) | What Actually Works |
|---|---|---|
| **SQL Migrations & RLS Check (SQL ready)** | [`supabase/migrations/0001_initial_schema.sql`](supabase/migrations/0001_initial_schema.sql), [`0002_rls_and_triggers.sql`](supabase/migrations/0002_rls_and_triggers.sql), [`0003_orbit_features.sql`](supabase/migrations/0003_orbit_features.sql), [`supabase/tests/0003_orbit_features_rls_check.sql`](supabase/tests/0003_orbit_features_rls_check.sql) | Additive schema with `dashboard_layouts.mode`, read-only `widget_catalog` (23 seeded widgets), 8 owner-scoped RLS tables, private `orbit-wallpapers` bucket (50 MiB, MIME allowlist), rollback plan, and rolled-back RLS verification script. |
| **Fastify API & Auth** | [`apps/backend/src/app.ts`](apps/backend/src/app.ts), [`plugins/auth.ts`](apps/backend/src/plugins/auth.ts), [`lib/errors.ts`](apps/backend/src/lib/errors.ts), `apps/backend/src/routes/{me,tasks,notes,reminders,habits,focus,layouts,shortcuts,bookmarks,storage,health}.ts` | Bearer JWT verification via `supabase.auth.getUser`, RLS-forwarded user-scoped Supabase client, sensitive log redaction, CRUD routes, and mode-scoped layout defaults. |
| **Phase 2 Orbit Routes & Sync** | [`apps/backend/src/schemas/orbitFeatures.ts`](apps/backend/src/schemas/orbitFeatures.ts), [`apps/backend/src/routes/sync.ts`](apps/backend/src/routes/sync.ts), `apps/backend/src/routes/{widgets,voiceMacros,wallpapers,agentic,windowSnapPresets,quickLaunchProfiles,hotkeyProfiles,ambientAudioPresets}.ts` | Typed validation and owner-scoped CRUD routes (`GET /v1/widgets/catalog` read-only, opt-in `POST /v1/wallpapers/upload-url`, `GET /v1/wallpapers/:id/download-url`). `sync.ts` includes all 8 Phase 2 tables in both `push` and `pull` (`22/22` Vitest backend tests passing against mock Supabase). |
| **Web Research Adapter** | [`apps/backend/src/routes/research.ts`](apps/backend/src/routes/research.ts) | Brave/Tavily/Serper adapters, SSRF host filtering (`isSafePublicHttpUrl`), timeouts, and 30 req/min rate limit (returns `503` when disabled/unconfigured). |
| **Render Blueprint & CI/CD Workflows** | [`render.yaml`](render.yaml), [`.github/workflows/ci-backend.yml`](.github/workflows/ci-backend.yml), [`.github/workflows/ci-supabase.yml`](.github/workflows/ci-supabase.yml), [`.github/workflows/ci-windows.yml`](.github/workflows/ci-windows.yml), [`.github/workflows/cd-release.yml`](.github/workflows/cd-release.yml) | Declarative Render backend blueprint plus GitHub Actions CI workflows for backend, Supabase migrations, and Windows Flutter checks, and release CD workflow. |
| **Win32 Native Capabilities** | [`apps/windows/lib/platform/windows/win32_native_bridge.dart`](apps/windows/lib/platform/windows/win32_native_bridge.dart), [`apps/windows/windows/runner/main.cpp`](apps/windows/windows/runner/main.cpp), [`win32_window.cpp`](apps/windows/windows/runner/win32_window.cpp) | Overlay sizing/DPR (`window_manager 0.7.2`), monitor bounds & cursor pos, `checkThirdPartyFullscreen` (`HWND`+`PID` self-exclusion), startup registry (`HKCU\...\Run`), `GetSystemPowerStatus`, real-time CPU (`pdh.dll` `% Processor Utility`), exact RAM %, GPU (`pdh.dll` 3D Engine), 750ms spike guard, `1s` refresh, media keys (`SendInput`), clipboard read/write, Orbit-only window snap, `GetLastInputInfo` idle seconds, validated `launchTarget`, approved-folder `searchFilesInApprovedFolder`, GDI `captureScreenshot`, frameless `WS_POPUP` (no white/silver inactive titlebar), and `WM_CLOSE` hide-to-tray. |
| **SMTC Media Bridge & Thumbnail Art** | [`apps/windows/windows/runner/smtc_bridge.cpp`](apps/windows/windows/runner/smtc_bridge.cpp), [`smtc_bridge.h`](apps/windows/windows/runner/smtc_bridge.h), [`apps/windows/lib/platform/windows/smtc_service.dart`](apps/windows/lib/platform/windows/smtc_service.dart) | Live Windows System Media Transport Controls metadata and album thumbnail artwork surfaced to the Orbit shell. |
| **Global Hotkey Native Bridge** | [`apps/windows/windows/runner/hotkey_bridge.cpp`](apps/windows/windows/runner/hotkey_bridge.cpp), [`hotkey_bridge.h`](apps/windows/windows/runner/hotkey_bridge.h) | Native Win32 `RegisterHotKey` / `WM_HOTKEY` channel (`orbit/hotkeys`) implemented in the Windows runner (Dart-side wiring being finalized in §3). |
| **Audio Capture Native Bridge** | [`apps/windows/windows/runner/audio_capture_bridge.cpp`](apps/windows/windows/runner/audio_capture_bridge.cpp), [`audio_capture_bridge.h`](apps/windows/windows/runner/audio_capture_bridge.h) | Native Windows microphone capture bridge (`orbit/audio_capture`) with transient in-memory buffers (never logs or persists raw audio). |
| **Voice Pipeline (`GeminiAudioService` & `VoiceController`)** | [`apps/windows/lib/features/voice/gemini_audio_service.dart`](apps/windows/lib/features/voice/gemini_audio_service.dart), [`voice_controller.dart`](apps/windows/lib/features/voice/voice_controller.dart), [`voice_control_sheet.dart`](apps/windows/lib/features/voice/voice_control_sheet.dart) | Shared voice capture & BYO Gemini audio transcription controller with listening/transcribing/review/confirm/permission-denied/error/mic-unavailable states and approval-gated routing. |
| **3D-Projected Voice & Agentic UIs** | [`apps/windows/lib/features/voice/orbit_voice_orb_3d.dart`](apps/windows/lib/features/voice/orbit_voice_orb_3d.dart), [`apps/windows/lib/features/fullscreen/agent_status_3d_dock.dart`](apps/windows/lib/features/fullscreen/agent_status_3d_dock.dart) | GPU-light `CustomPainter` 3D projections (`OrbitVoiceOrb3D`: 96 Fibonacci lattice points + rings, sonar pulse while listening, hover tilt, reduced-motion pause; `AgentStatus3DDock`: embedded in `FullscreenWorkspace`). Both pass `flutter analyze` with 0 issues. |
| **Local Dev Probe (IPv4/IPv6 Ports & Git Repos)** | [`apps/windows/lib/platform/windows/local_dev_probe.dart`](apps/windows/lib/platform/windows/local_dev_probe.dart), [`apps/windows/lib/features/dev_utilities/dev_utilities_widgets.dart`](apps/windows/lib/features/dev_utilities/dev_utilities_widgets.dart) | Read-only loopback IPv4/IPv6 port enumeration, recency-ordered opted-in Git repository probing, all 10 deterministic local clipboard transforms (`applyLocalClipboardTransform`), `isValidOptInGitPath()`, and `filterLoopbackPorts()`. |
| **AI Tool Safety & `draft_whatsapp_message`** | [`apps/windows/lib/features/ai/desktop_tools.dart`](apps/windows/lib/features/ai/desktop_tools.dart), [`gemini_service.dart`](apps/windows/lib/features/ai/gemini_service.dart), [`action_approval_dialog.dart`](apps/windows/lib/features/ai/action_approval_dialog.dart) | Finite allowlist including all Phase 8 tools plus `draft_whatsapp_message` declared in `gemini_service.dart`, schema validation, blocked shell executables/traversal, TOCTOU revalidation, direct Gemini HTTPS call with `redactApiKey()`, and modal approval dialog (`Reject` cancels, never executes on open). |
| **Wallpaper Picker UI & Power Controller** | [`apps/windows/lib/features/wallpaper/wallpaper_picker_sheet.dart`](apps/windows/lib/features/wallpaper/wallpaper_picker_sheet.dart), [`wallpaper_controller.dart`](apps/windows/lib/features/wallpaper/wallpaper_controller.dart) | User-facing wallpaper selector UI, `WallpaperMediaValidator` (path/format/magic-byte/size checks), and AC↔battery auto-pause state controller (looping video decoder plugin still pending). |
| **Credential Storage** | [`apps/windows/lib/core/security/secure_storage_service.dart`](apps/windows/lib/core/security/secure_storage_service.dart) | Win32 Credential Manager (`CredRead`/`CredWrite`/`CredDelete`) for BYO Gemini key and SQLite cipher key. |
| **Design System & Backdrop** | [`apps/windows/lib/core/theme/orbit_tokens.dart`](apps/windows/lib/core/theme/orbit_tokens.dart), [`orbit_glass.dart`](apps/windows/lib/core/theme/orbit_glass.dart), [`orbit_backdrop.dart`](apps/windows/lib/core/theme/orbit_backdrop.dart) | Dark Obsidian Glass palette, `OrbitStatusTone`, `tabularStyle`, `highContrastTheme`, adaptive `OrbitGlassSurface`, and 36 seeded Bézier Floating Paths (`RepaintBoundary`, auto-pause on battery/reduced-motion). |
| **Shell, Command Palette & Full-Screen Mode** | [`apps/windows/lib/app/orbit_providers.dart`](apps/windows/lib/app/orbit_providers.dart), [`apps/windows/lib/features/overlay/orbit_shell.dart`](apps/windows/lib/features/overlay/orbit_shell.dart), [`apps/windows/lib/features/fullscreen/fullscreen_workspace.dart`](apps/windows/lib/features/fullscreen/fullscreen_workspace.dart) | 5-state `OrbitShellMode`, top-edge hover expansion + grace-period collapse, `380×52` pill, interactive Command Palette, 3rd-party fullscreen hiding vs Orbit Full-Screen Mode (`rcWork`, taskbar visible, `isAlwaysOnTop = false`), and `safeParseWidgets` JSON recovery. |
| **Offline Cache & Sync Engine** | [`apps/windows/lib/core/persistence/encrypted_db.dart`](apps/windows/lib/core/persistence/encrypted_db.dart), [`apps/windows/lib/features/sync/sync_engine.dart`](apps/windows/lib/features/sync/sync_engine.dart) | `sqlite3mc` encrypted SQLite + atomic outbox, `401`/`403` outbox preservation, idempotency keys, bounded backoff + jitter, and tombstone protection. |
| **Core Productivity UI & Pure Controllers** | [`apps/windows/lib/features/dashboard/productivity_widgets.dart`](apps/windows/lib/features/dashboard/productivity_widgets.dart), [`utility_widgets.dart`](apps/windows/lib/features/dashboard/utility_widgets.dart), [`widget_frame.dart`](apps/windows/lib/features/dashboard/widget_frame.dart), [`ambient_mixer_widget.dart`](apps/windows/lib/features/ambient_audio/ambient_mixer_widget.dart) | Real offline SQLite `TasksWidget`/`NotesWidget`, local `FocusWidget` timer, attached `onUpdateTask` / `onAmbientMixerAction` callbacks, `AmbientMixerNotifier`, `IdleNudgePolicy` (fullscreen suppression), and `8px` magnetic snap/resize `WidgetFrame`. |

---

## 3. Fixes Being Cleared in This Pass

| Item | Target File(s) | Change |
|---|---|---|
| **Global Hotkey Channel Wiring** | [`apps/windows/lib/platform/windows/win32_native_bridge.dart`](apps/windows/lib/platform/windows/win32_native_bridge.dart) | Wire `registerGlobalHotkey()` and `unregisterGlobalHotkey()` to the live `MethodChannel('orbit/hotkeys')` (`hotkey_bridge.cpp`), parse modifier chords + virtual keys, track `_registeredHotkeys` (`id` → int), map `registered`/`conflict`/`error`, and keep `MissingPluginException` fallback returning `HotkeyStatus.unavailable`. |
| **Unified Voice Controller in Shell** | [`apps/windows/lib/features/overlay/orbit_shell.dart`](apps/windows/lib/features/overlay/orbit_shell.dart) | Unify `_VoiceCaptureDialogBody` onto `MethodChannelAudioCaptureClient`, `VoiceController`, and `GeminiAudioService` (removing duplicate standalone `_audioCaptureChannel` and raw HTTP transcription logic so overlay and fullscreen share one source of truth). |
| **Read-Only `detectAgenticIdes()`** | [`apps/windows/lib/platform/windows/win32_native_bridge.dart`](apps/windows/lib/platform/windows/win32_native_bridge.dart) | Remove `statusDir.createSync(recursive: true)` side effect inside `detectAgenticIdes()`; return early when `!statusDir.existsSync()`. |
| **`WALLPAPER_STORAGE_BUCKET` Env Config** | [`apps/backend/src/config/env.ts`](apps/backend/src/config/env.ts), [`apps/backend/src/routes/wallpapers.ts`](apps/backend/src/routes/wallpapers.ts) | Add optional `WALLPAPER_STORAGE_BUCKET` (default `'orbit-wallpapers'`) to `envSchema` and read it in `wallpapers.ts` instead of hardcoding the bucket name. |
| **`awaitingApproval` Hook State** | [`apps/windows/lib/platform/windows/windows_native_bridge.dart`](apps/windows/lib/platform/windows/windows_native_bridge.dart), [`win32_native_bridge.dart`](apps/windows/lib/platform/windows/win32_native_bridge.dart), [`agent_status_3d_dock.dart`](apps/windows/lib/features/fullscreen/agent_status_3d_dock.dart), [`agentic_mode_hub.dart`](apps/windows/lib/features/agentic/agentic_mode_hub.dart) | Add `AgenticTaskState.awaitingApproval`; parse `"awaiting_approval"`, `"needs_input"`, `"approval"`, `"paused"` from status hooks; render amber `Awaiting Approval` label/icon in `AgentStatus3DDock` and `OrbitStatusTone.paused` / `'Awaiting Approval'` in `AgenticModeHub`. |

---

## 4. Honestly Pending / Stubbed / Skipped

| Category | Item | Current Status |
|---|---|---|
| **Infrastructure & Deploy** | Live PostgreSQL, Docker Desktop, Render deploy | `0001`–`0003` migrations and `0003_orbit_features_rls_check.sql` have not run against live PostgreSQL; backend tests run against in-memory mock; `render.yaml` has not been deployed to live Render; Supabase Auth / Search keys need live `.env` values. |
| **Media Playback Plugins** | Looping video (`video_player_win` / `media_kit`) & ambient audio engine | `apps/windows/pubspec.yaml` has no video or audio playback dependency yet. `WallpaperController` / `WallpaperPickerSheet` manage state and validation without live `.mp4`/`.webm` video decoding; `AmbientMixerWidget` has no real sound output or bundled tracks yet. |
| **Bundled Fonts** | `Inter` & `JetBrains Mono` `.ttf` assets | Not yet bundled in `apps/windows/pubspec.yaml` (`fonts:` section absent); app falls back to OS default fonts. |
| **Sync & Account UX** | Sync conflict resolution dialog & account export/deletion | Conflict state is badge-only (no interactive resolution dialog yet). Account export/deletion workflow remains an open item. |
| **3D Assets** | Tripo `.glb` models | **Skipped for now (0 credits).** Orbit uses procedural `CustomPainter` 3D projections (`OrbitVoiceOrb3D`, `AgentStatus3DDock`). |
| **Win32 Hardware / OS Stubs** | Virtual Desktops, Focus Assist, DDC/CI brightness, Night Light, 3rd-party window snap, GPU temp | Remain honest `unavailable` stubs (or Orbit-only for `applyWindowSnapPreset`). No readings are fabricated. |
| **Backend Ops** | Per-table sync cursor pagination & orphan Storage cleanup | `/v1/sync/pull` uses a single `since` cursor (`limit=100` per table); automated cleanup for orphaned `orbit-wallpapers` / `user-files` objects is not implemented. |
| **Voice / IDE Test Gap** | `flutter test` hang in shell | `OrbitVoiceOrb3D` and `AgentStatus3DDock` pass `flutter analyze` with 0 issues; `flutter test --no-pub test/voice_gemini_test.dart test/ai_voice_agentic_test.dart` previously stalled >60s in the agent shell and should be re-run cleanly. |

---

## 5. Manual Setup & Environment Tasks Required

- [ ] Start **Docker Desktop** and run `supabase start` / `supabase db reset` (or apply to the linked hosted Supabase project), executing `0001`–`0003` and [`supabase/tests/0003_orbit_features_rls_check.sql`](supabase/tests/0003_orbit_features_rls_check.sql) against real PostgreSQL.
- [ ] Verify Supabase Auth providers (Google OAuth redirect URLs, email/password OTP mode), RLS policies, and the private `orbit-wallpapers` bucket in the Supabase dashboard.
- [ ] Populate `apps/backend/.env` (and Render production secrets): `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `CORS_ORIGINS`, optional `WALLPAPER_STORAGE_BUCKET`, and optional `SEARCH_PROVIDER` + `SEARCH_API_KEY`.
- [ ] Deploy `apps/backend/` using [`render.yaml`](render.yaml) and verify `/health` and `/documentation/json`.
- [ ] Configure Supabase URL/publishable key dart-defines for Windows auth & sync testing.
- [ ] Configure BYO **Gemini API key** in Settings (stored in Windows Credential Manager).
- [ ] Finalize open decisions in [`spec.md`](spec.md) §11: STT engine/provider (#15), IDE prompt dispatch (#16), and Antigravity/Claude Code/`/swarm` signal contract (#20).
- [ ] Enable **Windows Microphone privacy permission** for live `audio_capture_bridge` testing.
- [ ] Rebuild with `flutter run -d windows` after C++ runner (`hotkey_bridge.cpp`, `smtc_bridge.cpp`, `audio_capture_bridge.cpp`, `main.cpp`, `win32_window.cpp`) or `pubspec.yaml` changes.
- [ ] Test on physical Windows 10/11 hardware: laptop AC↔battery transitions, multi-monitor mixed DPI (100%/125%/150%), exclusive/borderless fullscreen games, global `Ctrl+Space` hotkey, High-Contrast/Reduced-Motion toggles, and `installer/orbit.iss` clean install/upgrade/uninstall.

---

## 6. Prioritized Remaining Task List

### P0 — Environment & Live Database (Manual / Requires Docker)
- [ ] Start Docker Desktop and execute `supabase/migrations/0001`–`0003` plus `supabase/tests/0003_orbit_features_rls_check.sql` against real PostgreSQL.
- [ ] Provision Render service from [`render.yaml`](render.yaml), configure `apps/backend/.env` / secrets, Supabase Auth, and optional search provider keys.

### P1 — Real Media Playback & Fonts
- [ ] Bundle `Inter` and `JetBrains Mono` `.ttf` fonts in [`apps/windows/pubspec.yaml`](apps/windows/pubspec.yaml) and `assets/fonts/`.
- [ ] Integrate a looping video plugin (`video_player_win` or `media_kit`) for `WallpaperController` / `WallpaperPickerSheet` bound to AC↔battery events.
- [ ] Integrate an ambient audio playback plugin + bundled royalty-free tracks for `AmbientMixerWidget`.

### P2 — Win32 Hardware & OS Controls (Currently Honest Stubs)
- [ ] Implement native adapters (where Windows APIs safely permit) for Virtual Desktops, Focus Assist/DND, DDC/CI/WMI display brightness, Night Light, GPU temperature, and 3rd-party foreground window snapping.
- [ ] Finalize approved IDE prompt dispatch (`spec.md` §11 #16) beyond clipboard draft copy and full workflow step runner execution.

### P3 — UX Polish, Ops & Release Verification
- [ ] Build interactive sync conflict resolution dialog.
- [ ] Implement account export / deletion flow and orphan Storage cleanup job.
- [ ] Add per-table cursor pagination in `/v1/sync/pull`.
- [ ] Re-run full Flutter & backend test suites cleanly after §3 fixes land.
- [ ] Complete hardware/DPI/fullscreen/installer manual smoke tests (`installer/orbit.iss`) and update [`docs/11-DEPLOYMENT-OPERATIONS.md`](docs/11-DEPLOYMENT-OPERATIONS.md) release checklist.
- [ ] *(Deferred)* Tripo `.glb` 3D models (skipped — 0 credits).
