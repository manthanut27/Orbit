# 12 — Development Roadmap and Testing

## 1. Recommended implementation sequence

The build order below matches the backend-first phased task list in [`../agents.md`](../agents.md) §8 and the visual design system in [`../design.md`](../design.md).

### Phase 1 — Database Schema, RLS & Migrations (Supabase)
- Audit initial migrations (`0001_initial_schema.sql`, `0002_rls_and_triggers.sql`).
- Add migrations for `dashboard_layouts.mode`, `widget_catalog`, `voice_macros`, `wallpapers`, `agentic_workflows`, `ide_integration_preferences`, `window_snap_presets`, `quick_launch_profiles`, `hotkey_profiles` and `ambient_audio_presets`.
- Enable owner-scoped RLS on every user-owned table and owner-scoped opt-in Storage bucket policies (never storing local/transient telemetry or raw voice audio in PostgreSQL).

### Phase 2 — Backend API & Contracts (Node + TypeScript + Fastify)
- Extend Fastify routes and runtime validation schemas for the synced entities above (plus `/v1/widgets/catalog`, `/v1/agentic/*` and opt-in signed wallpaper upload URLs).
- Enforce JWT-derived user identity, payload/size/MIME limits, rate limits and structured log redaction.
- Expand unit and integration tests (including cross-user RLS isolation, `401`/`403`, validation and upload rejection paths).

### Phase 3 — Flutter Foundation & Obsidian Glass Design System
- Align design tokens (`Inter` + `JetBrains Mono` with `FontFeature.tabularFigures()`, obsidian palette, electric slate-blue + semantic status colors paired with glyphs/labels, spacing/radii, high-contrast overrides) per [`../design.md`](../design.md).
- Implement native Flutter `CustomPainter` Floating Paths backdrop (36 seeded cubic Bézier paths, `RepaintBoundary`, pause on battery/reduced-motion).
- Implement adaptive frosted glass (`sigma 16–24` with battery/reduced-motion/high-contrast fallback) and magnetic `8px` grid drag physics (`1.02` lift, damped spring settle).

### Phase 4 — Windows Native Bridge & Core Safety Boundaries
- Build/extend typed Windows native bridge interfaces (with mock implementations for tests) for AC/battery power notifications, third-party fullscreen vs Orbit Full-Screen `HWND`+`PID` checks, window snap presets, virtual desktop switching (honest unavailable fallback on unsupported builds), global hotkeys & collision detection, Focus Assist/DND, DDC/CI/WMI brightness & night light, microphone capture/STT, and safe local IDE detection.
- **Gate:** verify overlay positioning, multi-monitor/DPI behavior and fullscreen suppression on representative Windows systems.

### Phase 5 — Frontend Shell: Floating Pill Island, Dashboard Overlay & Full-Screen Mode
- Build/refine the Floating Pill Island top-edge access flow (collapsed pill → expanded quick-access strip → full dashboard overlay).
- Implement Orbit Full-Screen Mode workspace (customizable widgets, timer presets, layout mode separation from `overlay`, distinct from third-party fullscreen auto-hide).
- Add layout management, quick-launch profiles, window snap preset UI, virtual desktop widget, global hotkey profile settings, and Windows high-contrast & reduced-motion sync.

### Phase 6 — Productivity, Focus, Environment & Live Wallpaper
- Polish tasks, notes, reminders, habits, daily planner, focus timers, stopwatch and countdown.
- Add Do Not Disturb / Focus Assist sync (supported OS APIs only; honest unavailable fallback), display brightness & night-light quick controls, bundled local ambient focus audio mixer, and idle/break posture & hydration nudges (suppressed over third-party fullscreen apps/games).
- Implement Live Wallpaper engine with untrusted media validation, Windows AC/battery/power-saver awareness (auto-pause/stop on battery, resume on AC) and static fallback.

### Phase 7 — Developer & System Utilities (Local-Only)
- Opt-in local Git repo status widget (read-only on explicitly selected folders; never reading `.env`, secrets or source contents).
- Loopback-only localhost port / dev-server monitor widget (read-only; no external probing or unapproved process kills).
- Read-only network throughput & VPN/interface indicator (honest unavailable fallback).
- Deterministic local-only smart clipboard transforms (never logged or sent to backend/Gemini).

### Phase 8 — AI Companion, Voice Control & Re-thought Agentic Mode
- Wire BYO Gemini key in Windows secure credential storage and backend research service.
- Voice Control System (STT integration behind native interface, intent parsing, review/confirmation gate before allowlisted tool execution OR prompt-drafting handoff to Antigravity/other agentic IDEs).
- Allowlisted typed desktop tools (including `apply_window_snap_preset`, `launch_app_profile`, `switch_virtual_desktop`, `set_focus_assist`, `set_display_setting` and `control_ambient_mixer`) with explicit approval dialog and audit metadata.
- Re-thought Agentic Mode (safe IDE detection banner, structured workflows, Antigravity & Claude Code status icons, Antigravity `/swarm` multi-agent indicator using `working`/`idle`/`done`/`error`/`unknown` with no fabricated status).
- Prompt-injection and privacy tests.

### Phase 9 — Offline Sync Hardening, Full Test Suite & Windows Release
- Harden encrypted SQLite cache and transactional outbox (idempotency keys, retries/backoff, tombstones, conflict UX, crash/restart recovery).
- Run the full unit, widget, integration, security and Windows system test matrix below.
- Profile CPU/RAM/GPU (including Live Wallpaper on AC vs battery), audit accessibility (high-contrast & reduced-motion), and run a hotkey collision/compatibility sweep.
- Verify Windows installer clean install, upgrade, rollback and uninstall behavior, and complete the release checklist.

## 2. Test strategy

### Unit tests
Domain rules, timers, task status, layout validation (`overlay` vs `fullscreen` modes), widget catalog validation, voice macro schema validation, wallpaper power-policy state machine, agentic workflow template parsing, sync state machine, conflict policy, request validation and AI tool schemas.

### Widget tests
Dashboard states, Top-Edge Widget Access quick cards (stats, music, agentic AI), Full-Screen Mode layout/timer controls, widget resizing constraints, settings, approval dialogs (desktop actions and voice prompt-dispatch confirmation), offline indicators, missing-media fallback states and error states.

### Integration tests
Supabase auth, RLS (across all user-owned tables including `voice_macros`, `wallpapers`, `agentic_workflows`, `ide_integration_preferences`), Fastify endpoints, migrations, outbox replay, duplicate prevention, reconnect sync and opt-in Storage upload validation/rejection (size limit, disallowed MIME type, missing consent).

### Windows system tests
Overlay position, hover, focus, z-order, tray, startup, DPI scaling, display changes, sleep/resume, clipboard, media controls and notifications—plus dedicated coverage for the 5 core Orbit features below.

### Security tests
Cross-user access, token expiry, key leakage, arbitrary command rejection (AI and voice), path validation (wallpaper media and shortcuts), prompt injection (including transcribed speech), SSRF, replay protection and verification that raw voice audio and IDE credentials are never logged or transmitted to the backend.

## 3. Feature-specific test coverage matrix

| Feature | Required test scenarios |
|---|---|
| **Voice Control System** | Success (macro match, allowlisted tool proposal, prompt draft generation); failure (STT timeout/error, unrecognized intent, malformed tool payload rejected); offline (behavior with offline vs online STT); permission-denied (Windows microphone denied/revoked mid-session); **confirmation gate** (desktop action and IDE prompt handoff **cannot** execute/send without explicit user approval); privacy (audio never persisted/logged/sent to Fastify by default; prompt-injection phrasing in speech treated as untrusted data). |
| **Top-Edge Widget Access System** | Success (hover open/dismiss, quick-access stats/music/agentic AI widgets render); failure (missing hardware sensor reported honestly as unavailable, no media session active); offline (cached widgets render normally); multi-monitor/mixed-DPI positioning; display connect/disconnect; z-order and focus behavior; **third-party fullscreen suppression** (indicator and overlay hide over fullscreen apps/games). |
| **Live Wallpaper with Power/Battery Awareness** | Success (valid local image/video loop plays when plugged in); failure (corrupt/missing/unsupported codec media falls back cleanly to static background, disallowed executable/oversized file rejected); offline (local wallpaper works without network); **battery-unplugged / plugged-in transitions** (auto-pause/stop on battery, resume on AC, power-saver override, sleep/resume recovery); desktop PCs with no battery treated cleanly; sync (metadata/policy syncs without forcing video upload to Supabase Storage). |
| **Full-Screen Mode** | Success (launch/exit workspace, custom widget arrangement, timer presets, linked wallpaper); **distinction from third-party fullscreen** (Orbit Full-Screen Mode does **not** trigger Orbit's own fullscreen auto-hide, while third-party fullscreen apps/games still suppress the top-edge overlay); offline (Full-Screen Mode workspace, widgets and timers work offline); restart persistence; multi-monitor launch target handling. |
| **Re-thought Agentic Mode** | Success (IDE detection prompts/offers defined workflows); failure (malformed/stale status file or missing IDE process fails gracefully without crashing); offline (local workflow templates and cached preferences still available); permission-denied (restricted hook/IPC path handled cleanly with actionable message); **status states** (Antigravity task `unknown`/`active`/`done`, Claude Code task `unknown`/`active`/`done`, Antigravity `/swarm` multi-agent `unknown`/`working`/`idle`/`done`—never fabricating status); privacy (no IDE auth tokens, secrets or private source code read or logged). |
| **Windowing & Workspace** (snap presets, quick-launch profiles, virtual desktop switcher) | Success (apply zone snap preset, launch allowlisted profile, list/switch virtual desktop); failure/unavailable (missing executable target rejected cleanly, undocumented virtual desktop COM interface unavailable on unsupported Windows build degrades honestly); offline (cached presets and local switching work offline); permission-denied (restricted app/folder path fails gracefully); privacy/safety (no arbitrary shell execution for profile launches, executable/path validation enforced). |
| **Focus, Power & Environment** (Focus Assist/DND sync, brightness/night light, ambient audio mixer, idle/break nudges) | Success (toggle Focus Assist where supported, adjust brightness/night light on supported monitor, play/mix bundled offline audio loops, trigger/snooze break nudges); failure/unavailable (external monitor lacking DDC/CI or unsupported Focus Assist/night-light OS API reported honestly as unavailable, corrupt/missing audio loop fails gracefully); offline (ambient mixer and idle nudges work with zero network); permission-denied (notification/system setting access denied surfaced clearly); fullscreen interaction (idle/break nudges suppressed during third-party fullscreen apps/games). |
| **Developer & System Utilities** (opt-in Git status, localhost ports, network/VPN indicator, local smart clipboard transforms) | Success (read-only branch/dirty summary on opted-in folder, loopback-only listening port list, read-only network throughput & VPN/interface state, deterministic local JSON/format/URL clipboard transforms); failure/unavailable (Git not installed, removed repo folder, unavailable VPN/interface metric handled cleanly); offline (all 4 work offline); permission-denied (unreadable repo directory or OS restriction handled gracefully); **privacy/local-only** (no `.env`/secrets/source contents read, no external host probing or unapproved process kills, clipboard text & transforms never logged or sent to backend/Gemini). |
| **Accessibility & Input** (global hotkey profiles, high-contrast & reduced-motion sync) | Success (register/trigger custom hotkey, switch profiles, mirror Windows high-contrast and reduced-motion preferences across overlay/live wallpaper/Full-Screen Mode); **conflict/collision** (reserved OS shortcut rejected, collision with another app surfaced clearly without overriding); offline (local registration and accessibility listeners work offline); lifecycle (hotkeys cleanly released on exit/uninstall). |

## 4. Release gates
Do not release until:
- Third-party fullscreen suppression and Orbit Full-Screen Mode coexistence pass documented tests.
- No data loss occurs during offline edits/restart/reconnect tests.
- RLS isolation is verified on all user-owned tables and opt-in Storage buckets.
- AI and voice desktop actions (and IDE prompt handoffs) cannot execute/send without explicit user approval.
- No arbitrary command execution path exists.
- Live Wallpaper battery/AC transitions and invalid-media fallbacks pass on laptop and desktop test hardware.
- Agentic Mode status icons accurately reflect `unknown` when no reliable signal exists (no fabricated status).
- Secrets, raw voice audio and IDE credentials are absent from client bundles, backend requests and logs.
- Installer upgrade/uninstall behavior is verified.
- Known hardware limitations (e.g., GPU temperature sensors, codec support) are documented.

## 5. Previously Proposed Windows Features
All 13 previously proposed Windows features (Windowing & Workspace, Focus/Power & Environment, Developer & System Utilities, and Accessibility & Input) have been approved by the user and promoted into Orbit's documented scope in Sections 1–3 above. There are currently no unapproved future feature proposals listed in this document.
