# AGENTS.md — Instructions for AI Coding Agents and Contributors

These instructions apply to coding agents working in this repository. Product behavior is defined in `spec.md`; subsystem constraints are defined in `docs/`.

## 1. Before changing code

1. Read `README.md`, `spec.md`, and the document for the subsystem being changed.
2. Inspect the existing repository before proposing or creating files.
3. Identify the current framework/package versions from project manifests. Do not invent versions.
4. Check whether an equivalent feature already exists before adding another implementation.
5. State assumptions and unresolved decisions in the relevant documentation or issue. Do not silently turn proposals into requirements.

## 2. Architecture boundaries

- Windows desktop client: Flutter + Dart.
- Windows-specific operations: isolated behind a native integration/service boundary.
- Backend: Node.js + TypeScript + Fastify, hosted on Render.
- Cloud services: Supabase PostgreSQL, Auth, Storage and selectively Realtime.
- Local persistence: encrypted SQLite cache and pending-write queue only.
- AI: Gemini called by the desktop client using a user-provided key stored in Windows secure credential storage.
- Web search: backend-managed service. Provider credentials remain server-side.
- GitHub is the source-control platform.

Do not move the authoritative data store to SQLite. Do not move the custom Fastify backend into Supabase Edge Functions unless the architecture is explicitly revised.

## 3. Mandatory safety rules

- Never execute arbitrary shell, PowerShell, CMD or script text returned by an AI model.
- Every AI-proposed desktop action must be displayed and explicitly approved by the user before execution.
- Use a finite allowlist of typed desktop tools with schema validation.
- Validate file paths, executable targets, URLs and action arguments at the native boundary.
- Treat webpages, documents, clipboard text and AI output as untrusted data.
- Never put API keys, passwords, refresh tokens or service-role keys in source control.
- Never log secrets, full auth tokens, private note content or clipboard contents.
- Do not disable Supabase RLS to make a feature work.
- Do not trust client-supplied user IDs; derive identity from verified auth claims.
- Ask before introducing telemetry or transmitting local user content to a cloud service.

## 4. Implementation quality

- Prefer small, cohesive modules with explicit interfaces.
- Keep UI widgets separate from persistence, networking and native OS calls.
- Avoid business logic inside large Flutter build methods.
- Use typed request/response models and runtime validation at API boundaries.
- Add database migrations for schema changes; do not rely on manual dashboard edits.
- Make sync operations idempotent and crash-safe.
- Add tests for success, failure, offline, retry and permission-denied paths.
- Handle unavailable hardware metrics honestly; never fabricate readings.
- Do not swallow errors. Surface actionable errors without leaking sensitive details.
- Keep dependencies minimal and justify new native plugins.

## 5. Required workflow for a feature

1. Identify requirements and acceptance criteria.
2. Review architecture and security implications.
3. Write/update API contracts and database migrations if required.
4. Implement domain logic and tests.
5. Implement UI and loading/empty/error/offline states.
6. Implement native integration behind an interface where applicable.
7. Run formatting, static analysis, unit tests and relevant integration tests.
8. Update docs and configuration examples.
9. Summarize changed files, tests run, known limitations and remaining decisions.

## 6. Do not

- Do not implement Android, macOS or Linux targets for this release.
- Do not add an unapproved widget marketplace or third-party executable plugin system.
- Do not assume every machine exposes GPU temperature.
- Do not claim the overlay works over exclusive fullscreen games without testing.
- Do not store Gemini keys in SQLite or ordinary app preferences.
- Do not send the Gemini key to the Fastify backend.
- Do not create a second authentication/password system.
- Do not use local SQLite as the source of truth.
- Do not auto-approve desktop actions.
- Do not make destructive migrations without a backup/rollback plan.

## 7. Definition of done

A change is complete only when:
- It meets documented acceptance criteria.
- It includes appropriate automated tests.
- It handles offline, error and permission-denied states where relevant.
- It preserves data and security boundaries.
- It has no known secret leakage.
- Documentation and configuration examples are updated.
- The agent reports exactly what was and was not tested.
