# 11 — Deployment and Operations

## 1. Environments
Maintain separate development, staging and production configurations. Prefer separate Supabase projects for staging and production. Never use production secrets in local development.

## 2. Backend on Render
- Deploy Fastify service from GitHub.
- Configure environment variables through Render secret management.
- Add health/readiness endpoints.
- Configure start/build commands based on actual package scripts.
- Set resource limits, timeouts and health checks.
- Keep provider keys server-side.
- Apply database migrations through a controlled release step.
- Verify payload size limits and rate limits cover new routes (`/v1/voice-macros`, `/v1/wallpapers`, `/v1/agentic/...`, `/v1/window-snap-presets`, `/v1/quick-launch-profiles`, `/v1/hotkey-profiles`, `/v1/ambient-audio-presets`).

## 3. Supabase
Configure Auth providers, redirect URLs, database migrations, RLS policies, Storage buckets and optional Realtime subscriptions. Keep service-role keys server-side. Review Auth redirect configuration for desktop OAuth callback behavior before release.

If opt-in cloud wallpaper sync is enabled in an environment, configure the dedicated Supabase Storage bucket with:
- Owner-based access policies matching `auth.uid()`.
- Strict MIME/type allowlist and maximum object size limit.
- Lifecycle/cleanup strategy for orphaned or deleted wallpaper objects.

## 4. Desktop build
Build Windows release artifacts on a Windows-compatible CI runner or controlled Windows build machine. Pin Flutter/Dart and native toolchain versions. Sign release binaries when a certificate and release process are established.

### Native capability packaging considerations
- **Microphone permission (Voice Control System):** verify Windows privacy capability declarations (if packaged via MSIX) and handle OS-level microphone denial/revocation gracefully at runtime. Document whether any offline STT runtime/model assets are bundled, downloaded on demand, or rely on built-in Windows speech APIs (exact STT engine remains an open decision).
- **Power-state transitions (Live Wallpaper):** ensure native power-notification listeners (AC/battery/power-saver) compile cleanly on the target Windows SDK version and release handles properly on exit, sleep/resume and tray shutdown.
- **Live wallpaper media handling:** bundle or link only vetted video/image playback dependencies for Windows; verify codec availability on clean Windows installations (avoid assuming third-party codecs exist). Keep user-selected local wallpaper files outside the application install directory so upgrades/uninstalls never break or delete user media.
- **Multi-monitor and DPI scaling:** test packaging across mixed-DPI multi-monitor setups for both Top-Edge Widget Access overlays and Orbit Full-Screen Mode windows. Validate window-class/process identification so Orbit distinguishes its own Full-Screen Mode window from third-party fullscreen apps/games.
- **IDE detection hooks (Agentic Mode):** ensure optional status-file/local-IPC or process-detection components use least-privilege read-only access, require no elevated administrator privileges, and fail cleanly when Antigravity or Claude Code are absent or upgraded. Document how optional user-configured hooks are installed/removed cleanly without leaving stale IDE configuration entries.
- **Global hotkey registration:** verify runtime conflict detection against Windows and third-party shortcuts, disallow reserved OS combinations, and guarantee all registered hotkeys are released cleanly on exit, crash recovery and uninstall.
- **Ambient audio assets:** bundle only properly licensed, lightweight local loopable audio files; verify offline playback requires no network dependency or third-party codecs, and track asset bundle size impact in CI.
- **Display brightness and night light (DDC/CI / WMI):** test across both laptop internal panels and external desktop monitors; handle unsupported monitors/drivers honestly as unavailable without crashing or fabricating values.
- **Virtual desktop compatibility:** verify Windows 10/11 build compatibility (noting that undocumented COM interfaces can change across Windows updates) and ensure Orbit degrades cleanly to an unavailable state if the OS interface is unsupported.
- **Local developer utilities (Git, localhost ports, network/VPN):** run strictly read-only without elevated administrator privileges, avoid triggering unexpected Windows Firewall prompts, and degrade gracefully when Git is absent or an opted-in repo folder is moved/deleted.
- **Accessibility (high-contrast & reduced-motion):** verify packaged release builds under Windows high-contrast themes and reduced-motion preferences across overlay, Top-Edge Widget Access, live wallpapers and Full-Screen Mode.

## 5. Installer and updates
Installer technology and auto-update mechanism are open decisions. Evaluate install scope, upgrade behavior, rollback, uninstall cleanup, startup registration and preservation of user data.
- Preserve encrypted SQLite cache, user-selected local wallpaper references and preferences across upgrades.
- Cleanly unregister startup entries, global hotkeys/listeners and optional microphone/power hooks on uninstall.
- Remind users or provide an explicit option regarding any optional IDE integration hooks added outside Orbit's own directory.
- Never delete user data (including user media files) during ordinary uninstall without clear consent.

## 6. CI pipeline
Suggested stages:
1. Formatting and lint/static analysis.
2. Unit tests.
3. Backend tests.
4. Migration validation (including RLS checks for all user-owned tables and preset tables).
5. Flutter Windows build (including bundled audio asset license/size check).
6. Integration tests in staging.
7. Artifact scan (ensure no secrets, bundled API keys or unexpected media binaries) and release approval.

## 7. Operations
Monitor API uptime, latency, error rate, search-provider failures, Storage quota/upload rejections (if wallpaper upload is enabled) and sync failures. Logs must be structured and redacted—never log secrets, auth tokens, private notes, clipboard contents, raw voice audio/transcripts or IDE workspace contents. Define backup/restore procedures for Supabase and test recovery. Document incident response for leaked keys or unauthorized data access.

## 8. Release Readiness Checklist (Current Status)

Per `AGENTS.md` §7, this checklist records **exact** tested vs not-yet-tested status:

| Area | Status | Notes |
|---|---|---|
| Phase 1 — Supabase migration `0003_orbit_features.sql` & RLS check script | **SQL Ready / Live DB Pending** | Statically verified against `0001`/`0002` conventions; live execution blocked locally because Docker Desktop daemon is not running (`psql` not installed). |
| Phase 2 — Fastify Backend API (`apps/backend/`) | **Tested & Passing** | `npm run typecheck`, `npm run build`, and `npm test` passed (`21/21` tests including cross-user isolation, `mode` filtering, read-only `widget_catalog`, wallpaper consent/MIME/size checks, and error redaction). |
| Phase 3 — Obsidian Glass Design System & Floating Paths | **Tested & Passing** | Automated widget/unit tests passed (`orbit_tokens`, `orbit_glass`, `orbit_backdrop`, `widget_frame`). |
| Phases 4–7 — Native Bridge, Shell, Productivity, Live Wallpaper & Dev Utilities | **Unit/Widget Tested** | Automated tests pass against `MockWindowsNativeBridge`; real Win32 hardware behavior still requires manual Windows smoke tests below. |
| Phase 8 — AI Companion, Voice Control & Agentic Mode | **Unit/Widget Tested** | Automated tests verify allowlisted tools, approval gates, key redaction, voice review gate, and honest `unknown` IDE/`/swarm` fallbacks. Live Gemini calls and exact STT engine choice remain pending. |
| Phase 9 — Offline Sync Hardening (`sync_engine.dart`, `encrypted_db.dart`) | **Unit Tested** | Automated tests cover bounded backoff, `401`/`403` outbox preservation, idempotency key stability, conflict detection, and tombstone protection. |
| Live Supabase staging deployment & RLS check | **Not Yet Tested** | Run `0003_orbit_features.sql` and `0003_orbit_features_rls_check.sql` against Docker/staging Supabase. |
| Real Windows installer (`installer/orbit.iss`) clean install, upgrade & uninstall | **Not Yet Tested** | Requires manual execution on a clean Windows machine. |
| Multi-monitor, mixed-DPI, 3rd-party fullscreen games & Orbit Full-Screen Mode | **Not Yet Tested** | Requires manual verification across physical display setups and exclusive fullscreen apps. |
| Hardware metrics (GPU temperature, DDC/CI brightness, night light, AC↔battery) | **Not Yet Tested** | Requires testing on physical laptop and desktop hardware; unsupported readings must remain `unavailable`. |
| Production STT engine selection & microphone hardware verification | **Open Decision** | Local vs cloud STT engine remains an open decision in `spec.md` §11. |
