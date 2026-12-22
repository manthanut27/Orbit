# 12 — Development Roadmap and Testing

## 1. Recommended implementation sequence

### Phase 0 — Technical risk prototype
- Flutter Windows shell.
- Top-edge indicator and hover.
- Native window positioning/z-order.
- Fullscreen detection.
- Tray and startup.
- DPI and multi-monitor tests.

**Gate:** prove overlay behavior on representative Windows systems before committing to the full widget UI.

### Phase 1 — Foundation
- Repository structure and build pipeline.
- Theme/design tokens.
- Logging and error handling.
- Native service interfaces.
- Local encrypted storage feasibility spike.

### Phase 2 — Dashboard and layouts
- Dashboard shell.
- Widget host and built-in widget registry.
- Drag, resize, hide/show and configuration.
- Multiple saved layouts and recovery.

### Phase 3 — Core productivity
- Tasks, notes, reminders and daily planner.
- Focus timer, stopwatch and countdown.
- Habits and basic analytics.

### Phase 4 — Desktop utilities
- Launcher and shortcuts.
- Clipboard history and retention controls.
- Media controls.
- System metrics.
- Screenshot workflow.

### Phase 5 — Cloud and identity
- Supabase Auth.
- PostgreSQL migrations and RLS.
- Fastify API.
- Storage where needed.
- API contracts and integration tests.

### Phase 6 — Offline and sync
- Encrypted SQLite.
- Transactional outbox.
- Pull/push protocol.
- Retry, idempotency, tombstones and conflict UX.
- Crash/restart tests.

### Phase 7 — AI
- Gemini key setup and secure storage.
- Chat and structured outputs.
- Backend research service.
- Allowlisted desktop tools.
- Approval dialog and audit metadata.
- Prompt-injection and privacy tests.

### Phase 8 — Hardening and release
- Performance profiling.
- Security testing.
- Installer and update workflow.
- Clean install/upgrade/uninstall testing.
- Documentation and release checklist.

## 2. Test strategy

### Unit tests
Domain rules, timers, task status, layout validation, sync state machine, conflict policy, request validation and AI tool schemas.

### Widget tests
Dashboard states, widget resizing constraints, settings, approval dialogs, offline indicators and error states.

### Integration tests
Supabase auth, RLS, Fastify endpoints, migrations, outbox replay, duplicate prevention and reconnect sync.

### Windows system tests
Overlay position, hover, focus, z-order, tray, startup, fullscreen suppression, DPI scaling, display changes, sleep/resume, clipboard, media controls and notifications.

### Security tests
Cross-user access, token expiry, key leakage, arbitrary command rejection, path validation, prompt injection, SSRF and replay protection.

## 3. Release gates
Do not release until:
- Fullscreen suppression has passed documented tests.
- No data loss occurs during offline edits/restart/reconnect tests.
- RLS isolation is verified.
- AI desktop actions cannot execute without explicit approval.
- No arbitrary command execution path exists.
- Secrets are absent from client bundles and logs.
- Installer upgrade/uninstall behavior is verified.
- Known hardware limitations are documented.
