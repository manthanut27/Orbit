# Windows Productivity Companion — Project Documentation

This repository contains the product specification, architecture, engineering rules, security model, delivery plan, and agent instructions for the Windows-only productivity companion.

## Document map

- `spec.md` — canonical product specification and scope.
- `agents.md` — operating instructions for coding agents and contributors.
- `docs/01-SRS.md` — software requirements, user stories, acceptance criteria.
- `docs/02-SYSTEM-ARCHITECTURE.md` — component boundaries and data flows.
- `docs/03-FLUTTER-APPLICATION.md` — Flutter desktop structure and state management.
- `docs/04-UI-UX-SPECIFICATION.md` — overlay, dashboard, widget and interaction rules.
- `docs/05-DATABASE-ARCHITECTURE.md` — Supabase schema direction, RLS and migrations.
- `docs/06-BACKEND-ARCHITECTURE.md` — Fastify API structure and contracts.
- `docs/07-AI-ARCHITECTURE.md` — Gemini, web research and approved desktop actions.
- `docs/08-WINDOWS-NATIVE-INTEGRATION.md` — Windows overlay, tray, startup and OS features.
- `docs/09-OFFLINE-SYNC.md` — encrypted SQLite cache and synchronization.
- `docs/10-SECURITY-PRIVACY.md` — threat model and security requirements.
- `docs/11-DEPLOYMENT-OPERATIONS.md` — environments, CI/CD and release.
- `docs/12-ROADMAP-TESTING.md` — milestones, test strategy and release gates.

## Product summary

A Windows desktop productivity companion that stays in the background, exposes a small hover target at the top-center edge of the display, and opens a customizable dashboard containing draggable and resizable productivity widgets. It supports offline work through an encrypted local cache and synchronizes with Supabase when connectivity returns.

## Architecture at a glance

- Desktop: Flutter + Dart for Windows.
- Desktop state: Riverpod is the proposed state-management standard; confirm package/version during implementation.
- Local cache: encrypted SQLite, cache and pending-write queue only.
- Backend: Node.js + TypeScript + Fastify, hosted on Render.
- Cloud: Supabase PostgreSQL, Auth, Storage and selective Realtime.
- AI: Gemini called directly by the desktop app using the user's own API key, stored in Windows secure credential storage.
- Web research: backend-managed search and source retrieval.
- Source control: GitHub.

## Important scope boundaries

- Windows desktop is the only target for the first release. Android APK is out of scope.
- Supabase PostgreSQL is the cloud source of truth. SQLite is not a second authoritative database.
- Every AI-proposed desktop action requires explicit user approval in the first release.
- Arbitrary shell execution is prohibited.
- The overlay must not display over fullscreen applications or games.
- Marketplace/custom third-party executable widgets are not part of the initial release unless separately approved.

## How to use these documents

Read `spec.md` and `agents.md` first. Then read the relevant technical document before implementing a subsystem. If two documents conflict, `spec.md` defines product intent, while the more specific technical document defines implementation constraints. Record and resolve contradictions rather than silently choosing.
