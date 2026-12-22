# 01 — Software Requirements Specification

## 1. Purpose and scope
This SRS defines the first-release requirements for a Windows productivity companion. It is subordinate to `../spec.md` only where the latter states product-level decisions; this document expands those decisions into testable requirements.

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

### FR-003 Hover indicator
The app shall display a compact indicator at the top-center edge of the configured display. Hover shall open the dashboard. Hover timing and placement must be configurable or documented after usability testing.

### FR-004 Fullscreen suppression
The overlay shall be suppressed when a fullscreen foreground application is detected. Tests shall include exclusive fullscreen where detectable, borderless fullscreen and ordinary maximized windows. If detection is uncertain, the app should prefer not to obstruct the foreground application.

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
- Fullscreen detection failure: suppress overlay conservatively where possible.
- Invalid saved layout: recover to a safe layout and preserve recoverable widget settings.
- App crash during sync: replay idempotently after restart.

## 6. Acceptance criteria
Each FR must have automated or documented manual test coverage. A release candidate must pass offline/reconnect, auth/RLS, fullscreen, widget persistence, approval-gated AI actions and clean-install tests.
