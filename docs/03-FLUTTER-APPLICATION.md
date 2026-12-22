# 03 — Flutter Application Architecture

## 1. Structure
Use a feature-first layout. Suggested starting point:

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
      tasks/
      planner/
      notes/
      reminders/
      focus/
      habits/
      clipboard/
      launcher/
      media/
      system_monitor/
      screenshots/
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
- UI state: selected tab, open panels, hover state.
- Domain state: tasks, notes, focus sessions, habits.
- Persistence state: local cache and pending changes.
- Network state: connectivity, authentication and sync status.
- Platform state: overlay, tray and native capability status.

Do not make widgets directly own long-lived synchronization or native OS logic.

## 3. Service interfaces
Define interfaces for:
- AuthRepository
- TaskRepository / NoteRepository / HabitRepository
- LayoutRepository
- LocalCache
- SyncCoordinator
- GeminiClient
- ResearchRepository
- DesktopActionExecutor
- ClipboardService
- MediaSessionService
- SystemMetricsService
- ScreenshotService
- OverlayController
- StartupService
- TrayService
- FullscreenDetector

Implement Windows-specific behavior behind platform adapters. Provide mock implementations for tests.

## 4. Widget host
A widget definition should include:
- Stable widget type identifier.
- Instance identifier.
- Schema version.
- Position and size.
- Visibility.
- User configuration.
- Optional per-widget state.

Persist layout geometry independently of transient UI state. Validate widget configuration when loading older or corrupted layouts. Migrate widget configuration by schema version.

## 5. Performance
- Use isolates or background work for parsing and expensive computations where appropriate.
- Avoid rebuilding the entire dashboard when one widget changes.
- Throttle system metric polling.
- Pause or reduce polling when dashboard is closed.
- Bound clipboard history and analytics queries.
- Measure startup, dashboard-open latency, memory and idle CPU before release.

## 6. Testing
Unit-test domain logic and repositories. Widget-test loading/empty/error states. Integration-test database adapters, sync and platform channels. Native Windows behaviors require manual or automated Windows-hosted tests; mocks alone do not prove OS behavior.
