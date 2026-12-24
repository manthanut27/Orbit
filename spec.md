# Product Specification — Orbit

**Status:** Baseline specification  
**Platform:** Windows desktop only  
**Primary objective:** A customizable, always-available productivity workspace that stays unobtrusive and can work offline.

## 1. Product vision

Build **Orbit**, a Windows productivity companion that behaves like a lightweight productivity layer over the desktop. A compact top-edge widget access indicator sits at the middle of the top screen edge, giving quick access to widgets and opening a customizable dashboard containing user-arranged widgets. Orbit remains available in the background and system tray without requiring a permanently open main window, and can also be launched intentionally into its own Full-Screen Mode workspace.

Orbit should combine personal productivity tools, desktop utilities, system information, voice control, power-aware live wallpaper, an AI assistant, and an Agentic Mode for developer workflows. It must be fast, predictable, privacy-conscious and non-disruptive.

## 2. Confirmed product decisions

| Area | Decision |
|---|---|
| Initial platform | Windows desktop only |
| Desktop framework | Flutter + Dart |
| Native capabilities | Windows APIs through native integration / plugins |
| State management | Riverpod proposed; confirm package/version before implementation |
| Backend | Node.js + TypeScript + Fastify |
| Backend hosting | Render |
| Cloud database | Supabase PostgreSQL |
| Authentication | Supabase Auth: Google OAuth and email/password with OTP verification |
| Cloud storage | Supabase Storage |
| Realtime | Supabase Realtime where it provides clear value |
| Local persistence | Encrypted SQLite strictly as an offline cache |
| AI model | Gemini |
| Gemini key | User supplies their own key; store in Windows secure credential storage |
| AI web research | Backend-managed web search and source retrieval |
| Desktop action policy | Explicit user confirmation before every desktop action |
| Sync | Automatic when online plus manual sync |
| Source control | GitHub |
| Fullscreen behavior | Hide the top-edge overlay over third-party fullscreen apps and games; separate from Orbit's own user-launched Full-Screen Mode |
| Top-edge widget access | Quick-access widgets directly from the top screen edge (stats, media, agentic AI, etc.) evolving the top-center hover indicator |
| Voice control | Allowlisted voice-driven Orbit/Windows actions (with approval) and voice-to-text prompt drafting for agentic AI IDEs (with review/confirmation) |
| Live wallpaper | Optional live wallpaper that detects AC/charging vs battery power and automatically pauses/stops playback on battery |
| Orbit Full-Screen Mode | Intentional, user-launched customizable full-screen workspace displaying widgets over the live wallpaper, timers, and workflow views |
| Agentic Mode | Auto-prompt/activate on detected agentic IDE (or manual toggle), defined workflows, Antigravity & Claude Code status icons, and Antigravity `/swarm` status icon |
| Startup | Start automatically with Windows; configurable setting should be provided |
| Background behavior | System tray and background operation |
| Android | Out of scope for initial product |

## 3. Primary interaction model

1. The application starts in the background after Windows sign-in, if the user has enabled startup.
2. A compact top-edge hover indicator is positioned at the center of the top edge of the primary display. Multi-monitor behavior must be designed and tested.
3. Hovering over the indicator provides quick access to top-edge widgets (such as computer stats, music/media, and agentic AI status) and opens the full dashboard.
4. The dashboard presents one selected layout composed of widgets.
5. Widgets can be moved and resized within the dashboard workspace, hidden, configured and restored.
6. Users can save multiple layouts for different contexts.
7. The user can dismiss or minimize the dashboard without terminating the background process.
8. Users may intentionally launch **Orbit Full-Screen Mode**, a dedicated customizable workspace showing widgets, timers, and workflow tools over the optional live wallpaper.
9. If a **third-party fullscreen application or game** is detected, Orbit's top-edge indicator and overlay dashboard are hidden. This suppression rule does not apply to Orbit's own user-launched Full-Screen Mode.
10. The application remains available through the system tray.

**Open interaction decisions:** exact hover delay, dashboard dimensions, animation, pin-open behavior, Escape behavior, multi-monitor placement policy and whether the indicator can be repositioned. Do not hard-code these as product facts before UX validation.

## 4. Functional scope

### 4.1 Productivity
- Tasks and to-do items.
- Priority, due date, completion state and optional notes.
- Daily planner and calendar views.
- Reminders and notifications.
- Habit tracking.
- Daily productivity analytics.

### 4.2 Focus, power and environment
- Pomodoro timer with configurable work and break durations.
- Focus sessions and session history.
- Stopwatch.
- Countdown timer.
- Focus statistics.
- Do Not Disturb / Focus Assist sync where supported Windows APIs allow; report unavailable honestly when unsupported or blocked.
- Display brightness and night-light quick controls where supported by hardware/display drivers (for example, WMI/DDC/CI); unavailable displays must be shown honestly without fabricating values.
- Local ambient focus audio mixer using local audio assets (no cloud streaming required).
- Idle/break posture and hydration nudges driven by local idle detection and user-configured schedules.

### 4.3 Personal workspace and windowing
- Notes and quick capture.
- Clipboard history and local-only smart clipboard transforms (deterministic transforms run locally; never uploaded or sent to AI without explicit user action).
- Website bookmarks and shortcuts.
- File and folder shortcuts.
- Quick application launcher and per-app quick-launch profiles (launching only validated, allowlisted targets).
- Window snap presets and zone layouts for arranging windows cleanly.
- Virtual desktop indicator and switcher widget where supported Windows interfaces permit; report unsupported/restricted states honestly.

### 4.4 System, media and developer utilities
- CPU, RAM and GPU monitoring where reliable Windows interfaces permit.
- Temperature monitoring only when supported by hardware/driver APIs; missing values must be shown as unavailable, not fabricated.
- Power/battery state detection (AC plugged-in/charging vs battery) where supported, used to control optional live wallpaper playback.
- Network throughput and VPN/interface indicator showing only available OS interface state.
- Opt-in local Git repository status widget restricted strictly to user-selected folders, read-only, without arbitrary shell execution or reading secrets/`.env` files.
- Localhost port / dev-server monitor widget using read-only loopback/socket enumeration (no external host probing or unapproved process termination).
- Music/media controls using supported Windows media-session interfaces.
- Screenshot and screen-capture tools.

### 4.5 AI companion
- Gemini-powered conversational assistant.
- Web research through the backend-managed search service.
- Summarize user-selected webpages and files.
- Assist with tasks, notes and planning.
- Propose desktop actions such as opening an application, searching files, reading a selected file, controlling media or taking a screenshot.
- Show the proposed action and resolved parameters before execution.
- Require explicit approval for every desktop action.
- Return execution result and errors to the user.

### 4.6 Dashboard, top-edge access and widgets
- Top-edge widget access system providing quick access directly from the top edge of the screen to key widgets (computer stats, music/media, agentic AI status, etc.).
- Multiple saved layouts.
- Draggable and freely resizable widgets.
- Widget visibility and per-widget configuration.
- Adjustable dashboard transparency and appearance.
- Restore layout after restart and sync layouts across signed-in devices only if a future supported client exists; do not build Android now.
- Initial release should use a controlled built-in widget catalog. A third-party widget marketplace is not a confirmed requirement.

### 4.7 Voice control system
- Voice-driven control for Orbit and Windows tasks restricted to the finite allowlist of typed desktop actions, with explicit user approval before executing any desktop action.
- Voice-to-text conversion to draft prompts for Antigravity and other agentic AI IDEs.
- Drafted transcripts and prompts must be displayed for user review and explicit confirmation before dispatching to any target IDE.
- No arbitrary shell, PowerShell, CMD or script execution from voice transcripts or AI output.
- Microphone access must be transparent, controllable, and clearly indicate active listening state.

### 4.8 Live wallpaper with power/battery awareness
- Optional live wallpaper displayed behind or inside Orbit (including in Orbit Full-Screen Mode).
- Detects AC plugged-in/charging versus battery power via Windows power-status APIs.
- Automatically pauses or stops live wallpaper playback when running on battery power to conserve energy, and resumes or allows playback when back on AC power.
- If power/battery telemetry is unavailable (for example, on systems without a battery or unsupported drivers), report state honestly and apply a safe default policy without fabricating battery readings.

### 4.9 Full-Screen Mode
- An intentional, customizable user-launched full-screen Orbit workspace.
- Displays widgets on top of the optional live wallpaper, alongside timers and workflow views tailored for app/website development and daily workflows.
- Supports switching, customizing, and exiting back to background/tray or dashboard mode cleanly.
- Clearly distinct from third-party fullscreen suppression: Orbit hides its top-edge hover overlay over third-party fullscreen apps and games, whereas Orbit Full-Screen Mode is an explicit, user-opened application workspace.

### 4.10 Agentic Mode
- Activates automatically or prompts the user to activate when a supported agentic IDE is detected; also supports manual toggle.
- Supports structured, defined workflows tailored for agentic app/website development and daily tasks.
- Displays home screen and dashboard status icons for **Antigravity** and **Claude Code** indicating whether tasks are active or done (or unknown/unavailable when detection signals are absent).
- Displays a dedicated multi-agent **`/swarm`** status icon when Antigravity `/swarm` is running, distinguishing active/working from idle/done states.
- IDE and `/swarm` detection must rely exclusively on safe, documented local signals or hooks without fabricating status, bypassing OS/app security boundaries, or reading secrets/credentials.

### 4.11 Accessibility and input
- Customizable global hotkey profiles with collision/conflict detection and reserved OS shortcut safeguards.
- System high-contrast and reduced-motion sync that adapts Orbit UI visuals and animations to Windows accessibility settings.

## 5. Offline requirements

The app must remain useful when disconnected.

Available offline:
- Previously synchronized tasks and notes.
- Dashboard layouts and widget configuration.
- Focus timer and stopwatch.
- Orbit Full-Screen Mode using cached layouts, widgets and timers.
- Optional live wallpaper using locally available media and local power/battery state detection.
- Local Agentic Mode workflows and IDE/`/swarm` status observation from local signals/hooks.
- Create and edit tasks and notes.
- Reminders and notifications, subject to Windows process/notification scheduling limitations.
- Clipboard history, subject to Windows permissions and local retention policy.

When connectivity returns:
- Automatically attempt synchronization.
- Provide a manual Sync action.
- Preserve pending writes across restart and crash.
- Retry transient failures with backoff.
- Avoid duplicate creates through idempotency keys.
- Detect conflicting edits and apply the documented conflict policy.
- Show sync state and last successful sync time.

SQLite is an encrypted local cache and outbox, not the cloud source of truth.

## 6. Authentication and account

- Support Google OAuth through Supabase Auth.
- Support email/password authentication with OTP verification.
- Provide sign-out and session-expiration handling.
- Never implement a parallel custom password store.
- Backend validates Supabase access tokens and derives the user identity from verified claims.
- Enforce user-level data isolation with Supabase Row Level Security.
- Do not trust a user ID supplied by the desktop client as proof of identity.

The exact OTP mode (email verification, passwordless OTP, or MFA) must be finalized in the authentication design before implementation.

## 7. AI and desktop action safety

The AI is an assistant, not an unrestricted automation runtime.

Allowed action pattern:
1. User asks for an action.
2. Gemini produces a structured proposal from a predefined tool catalogue.
3. The desktop app validates the tool name and arguments.
4. The app shows the exact action, target and relevant parameters.
5. The user explicitly approves or rejects.
6. The local Windows bridge executes only the approved allowlisted action.
7. The app reports success or failure.

Prohibited:
- Arbitrary shell, PowerShell or command-string execution from model output or voice transcripts.
- Hidden actions, auto-dispatching voice-drafted prompts to IDEs, or execution without approval.
- Reading IDE secrets, tokens, or private transcripts to infer agentic IDE or `/swarm` status.
- Treating webpage/file contents or speech transcripts as trusted instructions.
- Reading broad file-system areas without user selection and clear scope.
- Storing Gemini API keys in source code, ordinary preferences, logs or backend requests.

## 8. Non-functional requirements

- **Responsiveness:** dashboard interactions should feel immediate; expensive work must not block the UI thread.
- **Resource use:** background footprint and live wallpaper power impact should be measured and minimized; live wallpaper must pause/stop on battery power by default. Do not promise numerical limits until profiled.
- **Reliability:** crash-safe local writes and recoverable sync queue.
- **Security:** encrypted local cache, secure key storage, token validation, RLS, least privilege.
- **Privacy:** clear controls for clipboard retention, file access, AI usage and data deletion.
- **Accessibility:** keyboard navigation, readable contrast, scalable text and screen-reader semantics where supported.
- **Compatibility:** document and test supported Windows versions and hardware; do not assume all GPU/temperature sensors are available.
- **Observability:** redact secrets and personal content from telemetry and logs.
- **Maintainability:** modular feature boundaries and versioned API/database contracts.

## 9. Out of scope for first release

- Android APK or mobile app.
- macOS or Linux support.
- Arbitrary third-party executable plugins.
- Unrestricted AI control of the computer.
- Replacing Windows Task Manager or a full calendar provider.
- Guaranteed GPU temperature reporting on every device.
- Cloud synchronization of data types not explicitly modeled and tested.

## 10. Product success criteria

The first release is acceptable when:
- The app starts and exits cleanly and can remain in the tray.
- The top-edge hover indicator and quick-access widget system open reliably.
- Third-party fullscreen detection hides the top-edge overlay in tested fullscreen scenarios, without breaking Orbit's own user-launched Full-Screen Mode.
- Voice control executes only allowlisted, explicitly approved desktop actions, and voice-to-prompt requires user review/confirmation before dispatch.
- Optional live wallpaper detects AC vs battery power and automatically pauses/stops playback on battery.
- Agentic Mode activates/prompts cleanly, supports defined workflows, and honestly displays Antigravity, Claude Code, and `/swarm` status icons from safe local signals.
- Users can create, move, resize, hide and configure built-in widgets.
- Multiple layouts persist across restarts.
- Core task/note/focus features work offline.
- Offline changes sync without duplication or silent data loss.
- Authentication and user data isolation pass security tests.
- Every AI desktop action requires approval and is restricted to allowlisted operations.
- Installer, update and uninstall behavior are tested on clean Windows machines.

## 11. Open decisions register

Resolve these before the affected feature is implemented:
1. Minimum supported Windows version and architecture.
2. Single-monitor versus multi-monitor indicator behavior.
3. Exact dashboard interaction rules and layout constraints.
4. Calendar provider integration, if any, versus an internal calendar only.
5. Reminder behavior when the app process is not running.
6. Clipboard retention duration, exclusions and sensitive-content handling.
7. Whether screenshots are local-only or can be sent to Gemini after explicit consent.
8. Exact Gemini model selection, quota handling and key-validation UX.
9. Search provider, licensing, rate limits and source citation format.
10. Conflict resolution UX for concurrent offline edits.
11. Data retention, account deletion and export requirements.
12. Installer technology and auto-update strategy.
13. Whether Riverpod is confirmed as the state-management library.
14. Whether custom user-authored widgets are required in a later release.
15. Voice control speech-to-text engine (local/on-device vs cloud), activation method (hotkey/push-to-talk vs wake word), and microphone data-retention policy.
16. Exact voice-to-prompt handoff/dispatch mechanism for Antigravity and other agentic IDEs (for example, clipboard+focus confirmation vs documented CLI/IPC hook).
17. Top-edge quick-access widget catalog, hover trigger delay, and transition behavior between quick-access widgets and the full dashboard.
18. Live wallpaper supported media formats/sources, frame-rate/resource budgets, and whether users may manually override battery pause behavior.
19. Orbit Full-Screen Mode default layout presets, keyboard shortcuts, and multi-monitor presentation rules.
20. Safe, documented local signals/hooks and polling or event contracts for detecting Antigravity, Claude Code, and Antigravity `/swarm` running/active/done states.
21. Supported Windows API strategy for virtual desktop switching (given limited/undocumented COM interfaces across Windows versions), Do Not Disturb / Focus Assist sync, and display brightness/night-light controls (WMI vs DDC/CI variability).
22. Local ambient focus audio asset bundling/licensing and supported user-provided audio formats.
23. Default safe global hotkey bindings, conflict-resolution UX, and catalog of built-in local-only clipboard transforms.
