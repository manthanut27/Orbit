# 01 — Software Requirements Specification

## 1. Purpose and scope
This SRS defines the first-release requirements for **Orbit**, a Windows productivity companion. It is subordinate to `../spec.md` only where the latter states product-level decisions; this document expands those decisions into testable requirements.

## 2. User classes
- Primary user: an individual Windows desktop user who wants a persistent productivity workspace.
- Signed-in user: a user who enables cloud sync and account-backed features.
- Offline user: a user working without network access; local cached data remains available.
- Administrator: no separate admin console is required for the first release.

## 3. Functional requirements

### FR-001 Background lifecycle
The app shall support background operation and a system-tray entry. The user shall be able to open the dashboard from the tray and exit the app explicitly.

### FR-002 Startup
The app shall provide a setting to launch at Windows sign-in. The setting shall be reversible and its actual state shall be visible.

### FR-003 Top-edge widget access and hover indicator
The app shall display a compact indicator at the top-center edge of the configured display that evolves into a top-edge widget access system for quick access to selected widgets (such as computer stats, music/media, and agentic AI status) and the full dashboard. Hover timing, quick-access layout, and placement must be configurable or documented after usability testing.

### FR-004 Third-party fullscreen suppression
The top-edge indicator and overlay dashboard shall be suppressed when a third-party fullscreen foreground application is detected. Tests shall include exclusive fullscreen where detectable, borderless fullscreen and ordinary maximized windows. If detection is uncertain, the app should prefer not to obstruct the foreground application. This requirement does not suppress Orbit's own intentional, user-launched Full-Screen Mode (see FR-027).

### FR-005 Dashboard layouts
The user shall be able to create, rename, switch, duplicate and delete saved layouts. A layout shall persist after restart.

### FR-006 Widget management
The user shall be able to add supported built-in widgets, move them, resize them, hide/show them and configure widget-specific settings. Invalid or overlapping layouts shall recover without data loss.

### FR-007 Appearance
The user shall be able to adjust dashboard transparency and supported appearance options. Text and controls must remain legible at configured transparency levels.

### FR-008 Tasks
The user shall be able to create, edit, complete, reopen and delete tasks; set priority and due date; and view overdue/upcoming tasks.

### FR-009 Planner/calendar
The user shall be able to view a daily plan and calendar representation of dated tasks. External calendar synchronization is not assumed until a provider is selected.

### FR-010 Reminders
The user shall be able to create, edit, dismiss and complete reminders. Reminder delivery behavior when the app is not running must be validated and documented.

### FR-011 Notes
The user shall be able to create, edit, search and delete notes. Notes shall be available offline after local creation or synchronization.

### FR-012 Focus timer
The user shall be able to configure focus and break durations, start, pause, resume, skip and stop sessions. Completed sessions shall be recorded.

### FR-013 Stopwatch/countdown
The user shall be able to start, pause, reset and read elapsed time or countdown remaining time. Timer state behavior across sleep/restart must be defined.

### FR-014 Habits
The user shall be able to define habits and record completion by date. Habit history shall be queryable.

### FR-015 Clipboard
The app may maintain a local clipboard history with configurable retention and exclusions. It shall not silently upload clipboard contents. Sensitive-content filtering and clear-history controls are required before release.

### FR-016 Launcher and shortcuts
The user shall be able to configure application, file, folder and website shortcuts. Opening a shortcut shall use validated OS launch mechanisms.

### FR-017 Media controls
The app shall display available media-session information and expose supported playback controls. Unsupported players/actions shall fail gracefully.

### FR-018 System monitoring
The app shall display available CPU, memory and GPU metrics. Temperature readings shall be shown only when available from a reliable supported source.

### FR-019 Screenshot
The user shall be able to invoke a screenshot workflow. The app must clearly show where captures are saved and whether any image is being shared with AI/cloud services.

### FR-020 AI chat and research
The user shall be able to interact with Gemini using their own API key. Research requests shall use the backend-managed search service and return source information.

### FR-021 AI desktop tools
The AI may propose supported desktop actions. Each action shall require explicit approval showing action type and resolved target/arguments. Rejecting an action shall prevent execution.

### FR-022 Offline mode
The user shall be able to read cached tasks/notes/layouts and create/edit supported data offline. Pending changes shall survive application restart.

### FR-023 Synchronization
The app shall sync automatically after connectivity returns and provide manual sync. The UI shall expose pending/error/success state and last successful sync time.

### FR-024 Authentication
The app shall support Supabase Auth with Google OAuth and email/password plus the agreed OTP verification flow. Session expiration and sign-out shall be handled.

### FR-025 Voice control and voice-to-prompt
The app shall support voice-driven control for Orbit and Windows tasks restricted to the finite allowlist of typed desktop actions, requiring explicit user approval before executing any desktop action. The app shall also support voice-to-text conversion to draft prompts for Antigravity and other agentic AI IDEs, displaying the transcript/prompt for user review and explicit confirmation before dispatching. Arbitrary shell execution from voice input is prohibited. Active listening state and microphone permissions shall be surfaced clearly.

### FR-026 Live wallpaper with power/battery awareness
The app shall support an optional live wallpaper rendered behind or inside Orbit. It shall detect AC plugged-in/charging versus battery power via supported Windows power APIs and automatically pause or stop live wallpaper playback when on battery power to conserve power. When power/battery state is unavailable or unsupported, the app shall report status honestly and avoid fabricating readings.

### FR-027 Orbit Full-Screen Mode
The app shall provide an intentional, customizable user-launched Full-Screen Mode workspace displaying widgets over the optional live wallpaper, timers, and workflow views tailored for app/website development and daily workflows. Users shall be able to enter and exit Full-Screen Mode reliably without terminating the background process. Orbit Full-Screen Mode is explicitly distinct from third-party fullscreen overlay suppression (FR-004).

### FR-028 Agentic Mode and workflows
The app shall provide an Agentic Mode that can be manually toggled and that activates or prompts the user when a supported agentic IDE is detected via safe, documented local signals or hooks. Agentic Mode shall support structured, defined workflows for app/website development and daily tasks.

### FR-029 Agentic IDE and `/swarm` status indicators
The app shall display home screen and dashboard status icons for Antigravity and Claude Code indicating whether tasks are active or done. When Antigravity `/swarm` is running, the app shall display a dedicated multi-agent `/swarm` status icon distinguishing working from idle/done states. Detection shall use only safe, documented local signals or hooks; unavailable or ambiguous states shall be shown as unknown/unavailable rather than fabricated, and secrets shall never be read.

### FR-030 Window snap presets and zone layouts
The app shall allow users to define, save, and apply window snap presets and zone layouts using validated Windows window-management APIs without arbitrary shell execution.

### FR-031 Per-app quick-launch profiles
The app shall allow users to create and invoke per-app quick-launch profiles containing validated, user-configured application, folder, or URL targets.

### FR-032 Virtual desktop indicator and switcher widget
The app shall provide a virtual desktop indicator and switcher widget where supported by the running Windows version. Unsupported or restricted environments shall be reported honestly as unavailable.

### FR-033 Do Not Disturb / Focus Assist sync
The app shall support synchronizing or toggling Windows Do Not Disturb / Focus Assist state where supported APIs permit. Unsupported or blocked states shall be surfaced honestly without fabricating status.

### FR-034 Display brightness and night-light quick controls
The app shall provide display brightness and night-light quick controls for displays/drivers that support them. Unsupported external monitors or unavailable APIs shall display an unavailable state rather than fabricated values.

### FR-035 Local ambient focus audio mixer
The app shall provide a local ambient focus audio mixer with per-channel volume controls and playback state, operating locally without requiring cloud streaming.

### FR-036 Idle/break posture and hydration nudges
The app shall support configurable idle/break posture and hydration nudges driven by local idle detection and user schedules.

### FR-037 Opt-in local Git repository status widget
The app shall provide a read-only local Git repository status widget strictly for user-selected, opted-in folders. It shall not execute arbitrary shell commands, scan unselected directories, or read secrets/credentials/`.env` files.

### FR-038 Localhost port / dev-server monitor widget
The app shall provide a read-only localhost port / dev-server monitor widget using loopback/socket enumeration. It shall not probe external hosts or terminate processes without explicit user approval.

### FR-039 Network throughput and VPN/interface indicator
The app shall display available network throughput and VPN/interface indicator data reported by Windows OS interfaces. Unavailable metrics shall be shown as unavailable.

### FR-040 Local-only smart clipboard transforms
The app shall support deterministic, local-only smart clipboard transforms. Clipboard content and transform outputs shall never be logged or uploaded to cloud/AI services unless the user explicitly initiates an approved action.

### FR-041 Customizable global hotkey profiles
The app shall support customizable global hotkey profiles with conflict/collision detection and safeguards against overriding reserved OS shortcuts.

### FR-042 System high-contrast and reduced-motion sync
The app shall detect and honor Windows high-contrast and reduced-motion accessibility settings across Orbit surfaces, including the overlay, dashboard, and Full-Screen Mode.

## 4. Data integrity requirements
- Every cloud-owned record shall have a stable identifier.
- Client mutations shall include idempotency identifiers where retry could duplicate an operation.
- Deletes shall be represented in a way that allows offline synchronization (tombstone/soft-delete strategy).
- Server timestamps shall be authoritative for cloud synchronization.
- Conflict policy shall be documented per entity.
- The app shall not silently discard pending local mutations.

## 5. Error and edge cases
- No internet: operate from cache and queue writes.
- Expired session: preserve local work; request re-authentication before cloud sync.
- API outage: retry with bounded backoff and show sync failure.
- Invalid Gemini key: explain validation failure without logging the key.
- Search provider outage: return a clear unavailable state; do not fabricate sources.
- Unsupported system metric: show unavailable.
- Fullscreen detection failure: suppress top-edge overlay conservatively where possible without affecting Orbit's own Full-Screen Mode.
- Microphone denied or unavailable: disable voice capture gracefully and show actionable permission guidance.
- Speech-to-text failure or ambiguity: leave transcript editable/reviewable; never auto-execute or auto-dispatch.
- Unknown power/battery state: report state honestly and fall back to a safe power-conserving wallpaper policy.
- Unsupported live wallpaper media: reject cleanly with a clear message and keep the workspace usable.
- Agentic IDE or `/swarm` signal unavailable/stale: display unknown/unavailable status rather than fabricating active or done state.
- Unsupported Windows hardware/OS API (brightness, night light, Focus Assist, virtual desktop, VPN/network): show honest unavailable state and keep remaining widgets functional.
- Global hotkey collision or reserved OS shortcut: reject registration cleanly with actionable conflict feedback.
- Git repo path revoked/deleted or not opted in: display empty/unavailable state; never fall back to scanning parent directories.
- Invalid saved layout: recover to a safe layout and preserve recoverable widget settings.
- App crash during sync: replay idempotently after restart.

## 6. Acceptance criteria
Each FR must have automated or documented manual test coverage. A release candidate must pass offline/reconnect, auth/RLS, third-party fullscreen suppression, Orbit Full-Screen Mode entry/exit, widget persistence, approval-gated AI and voice actions, voice-to-prompt confirmation, live wallpaper battery pause/resume, honest Agentic IDE/`/swarm` status reporting, and clean-install tests.
