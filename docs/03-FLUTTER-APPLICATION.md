# 03 — Flutter Application Architecture

## 1. Structure
Orbit uses a feature-first layout for the Windows desktop client (Flutter + Dart). Suggested starting point:

```text
apps/windows/
  lib/
    app/
    core/
      config/
      errors/
      logging/
      networking/
      persistence/
      security/
      theme/
    features/
      overlay/
      dashboard/
      layouts/
      fullscreen_workspace/
      tasks/
      planner/
      notes/
      reminders/
      focus/
      habits/
      clipboard/
      launcher/
      windowing/
      media/
      ambient_audio/
      system_monitor/
      dev_utilities/
      screenshots/
      wallpaper/
      voice_control/
      agentic/
      ai/
      analytics/
      auth/
      sync/
      settings/
    platform/
      windows/
        channels/
        services/
    shared/
      models/
      widgets/
```

Keep the repository layout consistent with the actual Flutter project. This is a recommended organization, not a requirement to create every folder immediately.

## 2. State management
Riverpod is the proposed standard. Confirm the exact package and version before adding dependencies. State should be separated into:
- **UI state:** selected tab, open panels, hover state, top-edge quick-access strip expansion, active voice control modal state, Orbit Full-Screen Mode toggle, active workflow runner view step, active ambient audio mixer drawer, and clipboard transform preview.
- **Domain state:** tasks, notes, focus sessions, habits, full-screen workspace layouts, wallpaper metadata and power-policy preferences, voice command presets, agentic workflow definitions, window snap presets/zone layouts, per-app quick-launch profiles, focus audio mix presets, idle/break posture & hydration nudge schedules, customizable global hotkey profiles, opted-in Git repo alias metadata (no file contents or secrets), and clipboard transform preferences.
- **Persistence state:** encrypted local SQLite cache and pending outbox changes.
- **Network state:** connectivity, authentication, and sync status.
- **Platform state:** overlay, tray, native capability status, microphone permission/availability, AC/battery power state, live wallpaper playback state (`live`, `paused_battery`, `paused_low_battery`, `paused_manual`, `static_fallback`, `unavailable`), third-party fullscreen detection state, read-only IDE/swarm detection snapshots, virtual desktop list/active desktop, Do Not Disturb / Focus Assist state, display brightness & night-light state, idle timer duration, live Git repo status, localhost listening ports, live network throughput/VPN/interface status, hotkey registration/conflict status, and Windows high-contrast & reduced-motion system flags.

Do not make widgets directly own long-lived synchronization, persistence, or native OS logic.

## 3. Service interfaces
Define explicit interfaces for domain, sync, and native operations:
- `AuthRepository`
- `TaskRepository` / `NoteRepository` / `HabitRepository`
- `LayoutRepository` (supports both overlay/top-edge and full-screen workspace layout modes)
- `LocalCache`
- `SyncCoordinator`
- `GeminiClient`
- `ResearchRepository`
- `DesktopActionExecutor` (finite allowlist of typed tools with schema validation and explicit approval)
- `ClipboardService`
- `MediaSessionService`
- `SystemMetricsService` (reports unavailable hardware metrics honestly; never fabricates readings)
- `ScreenshotService`
- `OverlayController` (top-edge hover indicator, quick-access strip, and dashboard overlay)
- `FullscreenWorkspaceController` (manages Orbit's user-launched Full-Screen Mode window)
- `FullscreenDetector` (detects third-party fullscreen apps/games; separate from Orbit Full-Screen Mode)
- `StartupService`
- `TrayService`
- `VoiceCaptureService` (microphone availability, permission state, audio capture stream, cancel; raw audio is never persisted or logged)
- `SpeechToTextService` (transcribes in-memory audio buffers; exact offline/online STT engine remains an open decision)
- `VoiceIntentRouter` (maps transcripts to either an allowlisted `DesktopActionExecutor` proposal or a prompt draft for Antigravity/other agentic IDEs; never produces arbitrary shell/script commands)
- `PowerStatusService` (AC plugged-in/charging vs battery power and optional battery percentage; reports unknown/unavailable on desktops without battery interfaces)
- `WallpaperController` (manages wallpaper selection, media validation handshake, playback lifecycle, and automatic pause/stop on battery per power policy)
- `IdeDetectionService` (detects supported agentic IDEs such as Antigravity and Claude Code via safe local signals behind the native boundary)
- `AgenticStatusService` (read-only status snapshots for Antigravity, Claude Code, and Antigravity `/swarm` activity: `working`, `idle`, `done`, `error`, `unknown`; never fabricates status or reads IDE credentials)
- `AgenticWorkflowRunner` (executes structured, user-defined workflow steps; any desktop action step routes through `DesktopActionExecutor` with explicit approval)
- `WindowSnapService` (applies allowlisted window snap presets and zone layouts behind the native boundary)
- `QuickLaunchProfileService` (launches validated, user-configured per-app profiles; no arbitrary shell strings)
- `VirtualDesktopService` (lists and switches Windows virtual desktops where supported; reports unavailable if the OS interface is unsupported)
- `FocusAssistService` (reads/syncs Windows Do Not Disturb / Focus Assist state where supported; reports unavailable honestly)
- `DisplayControlService` (reads/adjusts display brightness and night-light controls via supported APIs; reports unavailable on unsupported monitors/drivers)
- `AmbientAudioMixerService` (plays and mixes validated local ambient focus audio tracks entirely client-side)
- `IdleNudgeService` (tracks local user idle/active duration to trigger break, posture, and hydration nudges)
- `LocalGitStatusService` (read-only Git status for explicitly opted-in local repository paths only; never reads `.env`, secrets, or source contents)
- `LocalPortMonitorService` (read-only enumeration of localhost listening ports / dev servers)
- `NetworkInterfaceService` (read-only network throughput, active interface, and VPN status where supported; never fabricates metrics)
- `ClipboardTransformService` (applies deterministic, local-only smart transforms to clipboard items; never logs or transmits clipboard text)
- `GlobalHotkeyService` (registers customizable global hotkey profiles, checks reserved OS shortcuts, and surfaces conflicts)
- `AccessibilitySettingsService` (listens to Windows high-contrast and reduced-motion preferences so Orbit theme tokens and motion adapt automatically)

Implement Windows-specific behavior behind platform adapters. Provide mock implementations for tests.

## 4. Widget host
A widget definition should include:
- Stable widget type identifier.
- Instance identifier.
- Schema version.
- Supported surface mode(s): `overlay`, `top_edge_strip`, and/or `fullscreen_workspace`.
- Position and size (for workspace canvases) or slot order (for the top-edge quick-access strip).
- Visibility.
- User configuration.
- Optional per-widget state.

Built-in widget types may include productivity/focus widgets, computer stats, music/media controls, ambient focus audio mixer, voice trigger, window snap presets, quick-launch profiles, virtual desktop switcher, Focus Assist / DND toggle, brightness & night-light controls, idle/break/hydration nudge card, opted-in local Git repo status, localhost port monitor, network throughput/VPN indicator, local clipboard transforms, and read-only status widgets for Antigravity, Claude Code, and Antigravity `/swarm`.

Persist layout geometry independently of transient UI state. Validate widget configuration when loading older or corrupted layouts. Migrate widget configuration by schema version.

## 5. Feature module boundaries
Keep UI widgets separate from business logic, networking, persistence, and native calls:

- **Voice Control (`voice_control/`):** Manages a strict state machine (`idle` → `listening` → `transcribing` → `review` → `approved_dispatch` / `cancelled` / `error` / `mic_unavailable`). Routes transcripts through `VoiceIntentRouter` into either an allowlisted action approval dialog or an editable IDE prompt draft confirmation step. Releases audio buffers immediately after transcription or cancellation.
- **Top-Edge Widget Access (`overlay/` + `dashboard/`):** Coordinates the compact top-edge indicator, expandable quick-access widget strip/panel (stats, music, agentic AI status, etc.), and full dashboard overlay using shared widget state. Defers to `FullscreenDetector` to hide over third-party fullscreen apps/games.
- **Live Wallpaper & Power Awareness (`wallpaper/`):** Subscribes to `PowerStatusService` and user power-policy preferences. Automatically pauses/stops live video decoding on battery (or below a configured low-battery threshold) and switches to a static frame/backdrop. Rejects unvalidated or unsupported media files returned by the native boundary.
- **Full-Screen Mode (`fullscreen_workspace/`):** Hosts Orbit's intentional, user-launched full-screen workspace (live wallpaper backdrop, customizable dev/daily-life widgets, timer/focus widgets). Kept explicitly distinct from `FullscreenDetector` so Orbit does not self-hide its own Full-Screen Mode window.
- **Agentic Mode (`agentic/`):** Handles non-intrusive IDE-detection prompts/banners, workflow builder/runner state, and read-only status adapters for Antigravity, Claude Code, and `/swarm` (`working`, `idle`, `done`, `error`, `unknown`). Any workflow step involving a desktop action requires explicit user approval.
- **Windowing & Quick Launch (`windowing/` + `launcher/`):** Keeps window snap preset math/zone definitions, per-app quick-launch profile validation, and virtual desktop switching behind explicit service interfaces with graceful unavailable fallbacks.
- **Focus, Power & Environment (`focus/` + `ambient_audio/` + `settings/`):** Coordinates Focus Assist / DND sync, display brightness & night-light controls, client-side ambient audio mixing, idle/break posture & hydration nudge timers, global hotkey profile registration/conflict handling, and Windows high-contrast / reduced-motion listeners.
- **Developer & System Utilities (`dev_utilities/` + `clipboard/` + `system_monitor/`):** Isolates opt-in read-only local Git repo status, loopback-only localhost port monitoring, read-only network throughput/VPN/interface stats, and deterministic local-only smart clipboard transforms from UI widgets and cloud networking.

## 6. Performance
- Use isolates or background work for parsing and expensive computations where appropriate.
- Avoid rebuilding the entire dashboard, top-edge strip, or full-screen workspace when a single widget or status icon updates.
- Throttle system metric and IDE/swarm status polling; pause or reduce polling when surfaces are hidden unless an explicit user-enabled alert requires it.
- Pause/stop live wallpaper video decoding automatically on battery, when occluded/hidden, or when manually paused.
- Release voice capture buffers immediately after transcription or cancellation.
- Bound clipboard history and analytics queries.
- Measure startup, dashboard-open latency, Full-Screen Mode transition latency, memory, and idle CPU before release.

## 7. Testing
Unit-test domain logic, state machines, and repositories:
- Voice control state machine (listening, transcribing, review/confirm gate, cancel, permission-denied, mic unavailable, error).
- Wallpaper power-policy transitions (AC → battery pause, battery → AC resume, low-battery threshold, manual pause, unavailable battery info).
- Separation between Orbit Full-Screen Mode and third-party `FullscreenDetector` (no self-hide).
- Agentic workflow runner (step progression, approval gating, failure/skip paths).
- Agentic status mapping for Antigravity, Claude Code, and `/swarm` (`working`, `idle`, `done`, `error`, `unknown` — verifying no fabricated defaults).
- Window snap preset application, quick-launch profile validation, and virtual desktop switching (including unsupported OS interface fallback).
- Focus Assist / DND sync, display brightness / night-light unavailable states, ambient audio mixer mute/volume/error paths, and idle/break/hydration nudge scheduling.
- Developer & system utilities: opted-in Git repo status (no secrets read, unconfigured empty state), localhost port monitor (loopback-only), network throughput/VPN indicator (unavailable state), and deterministic local-only smart clipboard transforms.
- Global hotkey profile registration, conflict/collision detection, reserved-combo rejection, and high-contrast / reduced-motion theme adaptation.

Widget-test loading, empty, error, offline, and permission-denied states across the top-edge strip, dashboard overlay, Full-Screen Mode, voice modal, wallpaper selector, and agentic views. Integration-test database adapters, sync outbox, and platform channels. Native Windows behaviors require manual or automated Windows-hosted tests; mocks alone do not prove OS behavior.
