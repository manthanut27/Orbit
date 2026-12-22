# Product Specification — Windows Productivity Companion

**Status:** Baseline specification  
**Platform:** Windows desktop only  
**Primary objective:** A customizable, always-available productivity workspace that stays unobtrusive and can work offline.

## 1. Product vision

Build a Windows productivity companion that behaves like a lightweight productivity layer over the desktop. A small indicator sits at the middle of the top screen edge. Hovering over it opens a dashboard containing user-arranged widgets. The application remains available in the background and system tray without requiring a permanently open main window.

The product should combine personal productivity tools, desktop utilities, system information and an AI assistant. It must be fast, predictable, privacy-conscious and non-disruptive.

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
| Fullscreen behavior | Hide the overlay over fullscreen apps and games |
| Startup | Start automatically with Windows; configurable setting should be provided |
| Background behavior | System tray and background operation |
| Android | Out of scope for initial product |

## 3. Primary interaction model

1. The application starts in the background after Windows sign-in, if the user has enabled startup.
2. A compact hover indicator is positioned at the center of the top edge of the primary display. Multi-monitor behavior must be designed and tested.
3. Hovering over the indicator opens the dashboard.
4. The dashboard presents one selected layout composed of widgets.
5. Widgets can be moved and resized within the dashboard workspace, hidden, configured and restored.
6. Users can save multiple layouts for different contexts.
7. The user can dismiss or minimize the dashboard without terminating the background process.
8. If a fullscreen application or game is detected, the indicator and dashboard are hidden.
9. The application remains available through the system tray.

**Open interaction decisions:** exact hover delay, dashboard dimensions, animation, pin-open behavior, Escape behavior, multi-monitor placement policy and whether the indicator can be repositioned. Do not hard-code these as product facts before UX validation.

## 4. Functional scope

### 4.1 Productivity
- Tasks and to-do items.
- Priority, due date, completion state and optional notes.
- Daily planner and calendar views.
- Reminders and notifications.
- Habit tracking.
- Daily productivity analytics.

### 4.2 Focus
- Pomodoro timer with configurable work and break durations.
- Focus sessions and session history.
- Stopwatch.
- Countdown timer.
- Focus statistics.

### 4.3 Personal workspace
- Notes and quick capture.
- Clipboard history.
- Website bookmarks and shortcuts.
- File and folder shortcuts.
- Quick application launcher.

### 4.4 System and media
- CPU, RAM and GPU monitoring where reliable Windows interfaces permit.
- Temperature monitoring only when supported by hardware/driver APIs; missing values must be shown as unavailable, not fabricated.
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

### 4.6 Dashboard and widgets
- Multiple saved layouts.
- Draggable and freely resizable widgets.
- Widget visibility and per-widget configuration.
- Adjustable dashboard transparency and appearance.
- Restore layout after restart and sync layouts across signed-in devices only if a future supported client exists; do not build Android now.
- Initial release should use a controlled built-in widget catalog. A third-party widget marketplace is not a confirmed requirement.

## 5. Offline requirements

The app must remain useful when disconnected.

Available offline:
- Previously synchronized tasks and notes.
- Dashboard layouts and widget configuration.
- Focus timer and stopwatch.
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
- Arbitrary shell, PowerShell or command-string execution from model output.
- Hidden actions or execution without approval.
- Treating webpage/file contents as trusted instructions.
- Reading broad file-system areas without user selection and clear scope.
- Storing Gemini API keys in source code, ordinary preferences, logs or backend requests.

## 8. Non-functional requirements

- **Responsiveness:** dashboard interactions should feel immediate; expensive work must not block the UI thread.
- **Resource use:** background footprint should be measured and minimized. Do not promise numerical limits until profiled.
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
- The top-edge hover indicator opens the dashboard reliably.
- Fullscreen detection hides the overlay in tested fullscreen scenarios.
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
