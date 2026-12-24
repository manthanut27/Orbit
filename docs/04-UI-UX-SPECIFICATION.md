# 04 — UI/UX Design Specification

## 1. Experience goals
Orbit should be fast to access, visually coherent, and unobtrusive. Its default top-edge overlay and dashboard must not interrupt the user's current work. When the user intentionally launches **Full-Screen Mode**, Orbit transitions into a focused, readable workspace tailored to development and daily routines.

Visual tokens, mood board, frosted-glass blur recipes, magnetic grid drag physics, floating pill island form factor, and the Flutter `FloatingPathsBackground` specification are defined in [design.md](../design.md).

## 2. Main surfaces
- Top-edge hover indicator and quick-access widget strip/panel.
- Dashboard overlay (customizable multi-widget workspace).
- Full-Screen Mode workspace (intentional, user-launched).
- Voice control sheet/modal.
- Wallpaper selector and power-policy settings.
- Agentic Mode hub (IDE-detection banner/prompt, workflow builder & runner, IDE/`/swarm` status view).
- Widget configuration surface.
- Layout manager.
- Settings.
- System tray menu.
- AI action approval dialog.
- Sync/auth status indicators.

## 3. Top-edge widget access and dashboard overlay
The top-edge entry point evolves from a passive indicator into a **quick-access widget strip/panel** anchored at the top edge of the screen:
- Provides immediate glanceable access and quick controls for compact built-in widgets such as computer stats (CPU/RAM/GPU where supported), music/media controls, focus timer peek, voice control trigger, and agentic AI status icons (Antigravity, Claude Code, `/swarm`).
- Allows expanding or switching cleanly into the full customizable **dashboard overlay** where widgets can be freely moved, resized, hidden, and configured.
- The strip and dashboard must support visible loading, empty, error, offline, and permission-denied states. Transparency and backdrop effects must not reduce text or control legibility below acceptable contrast.
- Hover cannot be the only trigger; provide keyboard shortcut and system tray access.
- **Third-party fullscreen behavior:** When a third-party fullscreen app or game is detected, the top-edge indicator, quick-access strip, and dashboard overlay hide automatically.

## 4. Full-Screen Mode workspace
Orbit's **Full-Screen Mode** is a dedicated, user-launched workspace for app/website development and daily-life workflows.

| Mode | Trigger | Behavior |
|---|---|---|
| **Orbit Full-Screen Mode** | Intentional user action (button, hotkey, or tray) | Launches Orbit's full-screen workspace with live wallpaper backdrop, customizable dev/daily-life widgets, timers, and focus tools. Orbit **does not** self-hide this window. |
| **Third-Party Fullscreen Detection** | Another app/game enters fullscreen | Hides Orbit's top-edge indicator, quick-access strip, and dashboard overlay so it does not obstruct the active app or game. |

Design requirements for Orbit Full-Screen Mode:
- **Backdrop:** displays the user's selected static or live wallpaper (subject to power/battery policy). Apply a configurable dim/scrim or subtle blur behind widget layers to guarantee text contrast and readability over animated or high-contrast media.
- **Widgets & layouts:** supports customizable full-screen layouts distinct from overlay layouts, featuring dev/daily-life widgets (timers, Pomodoro/focus widgets, tasks, notes, media, system metrics, Antigravity/Claude Code/`/swarm` status icons).
- **Clean exit/toggle:** always provide a visible exit/minimize control, tray toggle, and keyboard exit option. Exact hotkey/Escape behavior remains an open UX decision.
- **Offline & error resilience:** if the selected live wallpaper fails to load or is paused on battery, fall back cleanly to a readable static frame or solid/gradient token backdrop.

## 5. Voice control system UX
Voice control supports Orbit/Windows task requests (allowlisted typed actions only) and voice-to-text prompt drafting for Antigravity and other agentic IDEs.

Required UI states:
- **Idle:** unobtrusive mic trigger button or shortcut cue on the top-edge strip, dashboard, or Full-Screen Mode.
- **Listening:** clear active-microphone indicator, elapsed capture timer/activity cue, explicit Stop and Cancel controls.
- **Transcribing:** progress indicator with Cancel control.
- **Review / Confirm Prompt:** displays the editable transcribed text before anything runs or is dispatched:
  - *Orbit/Windows action:* routes to the standard AI action approval dialog showing the allowlisted tool, target, and parameters.
  - *Agentic IDE prompt draft:* shows target IDE selector (e.g., Antigravity or another configured IDE), editable prompt text, Copy, Send/Approve, and Discard actions.
- **Error / Permission Denied:** concise, actionable error message (e.g., directing the user to check Windows microphone privacy settings) with a retry or keyboard-input fallback.
- **Microphone Unavailable:** honest status when no capture device is detected or the device is in use by another app.

Never auto-execute desktop actions or auto-dispatch drafted prompts directly from raw speech recognition without user confirmation.

## 6. Live wallpaper and power/battery awareness UX
- **Wallpaper selector & settings:** preview built-in/static backdrops and user-selected local live wallpaper files, show validation errors cleanly for unsupported/oversized media, configure scrim opacity for readability, and manage power-policy settings (auto-pause on battery, optional low-battery threshold, resume on AC, manual pause/resume).
- **Visual playback states:**
  - `Live (AC / Charging)` — animated wallpaper playing.
  - `Paused — On Battery` — automatically paused to conserve power, showing a static frame/backdrop.
  - `Paused — Low Battery` — paused due to configured low-battery threshold.
  - `Paused — Manual` — paused by user toggle.
  - `Static Fallback` — user selected a static image or theme backdrop.
  - `Unavailable / Media Error` — honest indicator when the local file is missing, invalid, or cannot decode, with a fallback backdrop.
- **Indicator:** show a subtle, non-blocking unplugged/battery-paused badge in the wallpaper settings and (optionally) as a compact status cue so users understand why animation stopped. Do not fabricate battery state on desktops where Windows reports AC-only or unknown power status.

## 7. Re-thought Agentic Mode UX
- **IDE-detection prompt/banner:** when a supported agentic IDE (such as Antigravity or Claude Code) is detected locally, show a non-intrusive, dismissible banner or top-edge cue offering to enable Agentic Mode or open a matching workflow. Users can also toggle Agentic Mode manually at any time.
- **Workflow builder & runner:** structured UI to create, edit, reorder, duplicate, and run defined workflows. Display per-step status (`pending`, `active`, `awaiting_approval`, `done`, `failed`, `skipped`). Any desktop action step pauses and invokes the explicit AI approval dialog.
- **IDE status icons (home screen / dashboard / top-edge strip):** consistent status icons for **Antigravity** and **Claude Code** showing honest states:
  - `Working` — task currently running.
  - `Done` — last tracked task completed.
  - `Idle` — IDE detected/connected with no active task.
  - `Error` — task failed or needs attention (non-sensitive summary only).
  - `Unknown` — IDE not detected or no status hook configured (never fabricate `Done` or `Working`).
- **Multi-agent `/swarm` status indicator:** dedicated badge/icon displayed when Antigravity `/swarm` activity is reported, clearly distinguishing `Working` (agents active) from `Idle` / `Done` (plus `Unknown` when telemetry/hook is unavailable). Pair color cues with distinct glyphs, labels, and tooltips so color is never the sole indicator.

## 8. Approved Windows productivity, developer, and accessibility widgets
Each new surface/widget must provide clear loading, empty, error, offline, permission-denied, and hardware/OS `unavailable` states without fabricating data:

### 8.1 Windowing & Workspace
- **Window snap presets / zone layouts:** visual zone picker and preset manager (apply, create, edit, delete); show clear feedback if a target window cannot be moved or resized (e.g., elevated/minimized window).
- **Per-app quick-launch profiles:** grouped launch cards showing included apps/targets; confirm or report per-item errors cleanly if an executable path is missing or invalid.
- **Virtual desktop indicator & switcher:** compact pill/grid showing the active desktop and allowing one-click switching; show an honest `Unavailable on this Windows version` state if virtual desktop APIs are unsupported.

### 8.2 Focus, Power & Environment
- **Do Not Disturb / Focus Assist sync:** clear toggle and current status badge reflecting Windows Focus Assist/DND; display `Unavailable / Read-only` when Windows does not permit programmatic changes.
- **Display brightness & night-light quick controls:** per-display sliders/toggles where supported; gracefully show `Not supported on this display` on external/unsupported monitors instead of non-functional sliders.
- **Local ambient focus audio mixer:** multi-track local volume sliders, mute toggles, master play/pause, and preset save/load; surface clear validation errors for missing or unsupported local audio files.
- **Idle/break posture & hydration nudges:** configurable interval schedule, snooze/dismiss controls, and gentle non-blocking notifications that respect Focus Assist / Do Not Disturb preferences.

### 8.3 Developer & System Utilities
- **Opt-in local Git repo status widget:** explicit **empty state** inviting the user to pick local repo folders (nothing is scanned by default). Shows branch, clean/dirty counts, and ahead/behind only when readable; reports missing path, permission-denied, or non-repo errors honestly.
- **Localhost port / dev-server monitor:** read-only list of listening localhost ports with process/port labels and copy-URL action; clearly distinguishes empty (no dev servers running) from error/permission-denied states. Does not silently kill processes.
- **Network throughput & VPN/interface indicator:** compact upload/download rate, active interface name, and VPN connection indicator; reports `Unavailable` when Windows cannot expose adapter or VPN state.
- **Local-only smart clipboard transforms:** quick transform actions (e.g., trim, case change, JSON pretty-print, URL encode/decode) with inline preview and copy/apply controls. Clearly label transforms as **Local-only** and show non-destructive errors for invalid input (e.g., malformed JSON).

### 8.4 Accessibility & Input
- **Customizable global hotkey profiles:** profile switcher and key-capture editor displaying live **conflict/collision feedback** (already bound by Orbit, reserved OS combo, or failed registration) with an easy reset-to-default option.
- **System high-contrast & reduced-motion sync:** automatically mirrors Windows high-contrast palettes and disables/reduces decorative animations (including live wallpaper motion cues) when system reduced-motion is enabled, with an accessible status indicator in Settings.

## 9. Widget interaction
Each built-in widget should define:
- Title and optional compact mode (including top-edge strip representation if supported).
- Minimum and preferred dimensions.
- Resize behavior.
- Drag handle or clear draggable region.
- Configuration entry point.
- Empty, loading, error, offline, and permission-denied states.
- Keyboard focus order.
- Persisted settings.

Dragging a widget should not accidentally activate controls inside it. Resizing should preserve minimum supported dimensions and avoid clipping essential controls. Avoid using a single generic layout that makes every widget look and behave identically when their content needs differ.

## 10. Layout management
Users should be able to create, rename, switch, duplicate, and delete layouts separately for overlay/top-edge contexts and Orbit Full-Screen Mode contexts. Confirm destructive deletion. Provide a safe default layout and a reset/recovery path.

## 11. Visual design system
Create design tokens for:
- Color roles and semantic states (including power-paused and IDE/`/swarm` status roles).
- Typography scale.
- Spacing.
- Corner radii.
- Elevation/shadow.
- Backdrop scrim/opacity tokens for readability over live wallpapers.
- Motion durations/easing (respecting system reduced-motion preferences).
- Focus and hover states.

Do not hard-code styling separately in every widget. Support light/dark or theme options only after defining a consistent token system.

## 12. AI approval UX
The approval dialog must state:
- What will happen.
- Which app/file/URL/device target is involved.
- Exact parameters that matter.
- Whether the action changes data or captures content.
- Approve and reject controls.

Do not disguise approval as a generic “Continue” prompt. No action runs merely because the dialog was opened.

## 13. Accessibility
Support keyboard navigation, visible focus, scalable text, adequate contrast (including over live wallpapers via scrims), Windows high-contrast and reduced-motion sync, and accessible labels. Hover and voice cannot be the only ways to operate Orbit; provide keyboard and tray alternatives, and ensure status icons communicate state through shape/text/tooltips in addition to color.
