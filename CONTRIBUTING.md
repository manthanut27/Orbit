# Contributing to Orbit

Thanks for helping improve Orbit. Please also read our [Code of Conduct](CODE_OF_CONDUCT.md) before opening an issue or pull request.

## What Orbit is

Orbit is a Windows desktop productivity companion built with Flutter and Dart. It lives quietly in the background, opens from a top-edge floating pill into a customizable widget dashboard, and includes an optional Full-Screen Mode, voice control, Agentic Mode indicators, and Windows workspace utilities.

Optional cloud sync uses a Node.js + TypeScript + Fastify backend (`apps/backend`) backed by Supabase PostgreSQL, Auth, and Storage. Local SQLite is an encrypted cache and pending-write queue only.

## Before you start

Read the docs that match your change:

- [README.md](README.md) — project overview and document map
- [spec.md](spec.md) — product scope and requirements
- [design.md](design.md) — visual design system, glass tokens, and motion rules
- [agents.md](agents.md) — architecture boundaries and safety rules
- [phases.md](phases.md) — phased build order and checklists

## Quick start

### Windows Flutter app (required)

Prerequisites: Windows, Flutter SDK compatible with Dart `^3.14.2` (see [apps/windows/pubspec.yaml](apps/windows/pubspec.yaml)), and Visual Studio desktop C++ build tools for Windows builds.

```powershell
cd apps/windows
flutter pub get
flutter run -d windows
```

Checks:

```powershell
flutter analyze
flutter test
```

### Backend API (optional)

Only needed if you are working on synced API routes, auth, or storage.

Prerequisites: Node.js `>=22.0.0` (see [apps/backend/package.json](apps/backend/package.json)).

```powershell
cd apps/backend
npm install
npm run dev
```

Checks:

```powershell
npm run typecheck
npm run build
npm test
```

## Safety rules summary

These rules are mandatory for every PR (full details in [agents.md](agents.md) and [docs/10-SECURITY-PRIVACY.md](docs/10-SECURITY-PRIVACY.md)):

- **No secrets in git or logs.** Never commit API keys, passwords, refresh tokens, or service-role keys. Never log secrets, auth tokens, private notes, or clipboard contents.
- **No arbitrary AI shell commands.** Never execute shell, PowerShell, CMD, or script text returned by an AI model. Use the typed, allowlisted desktop tools with schema validation.
- **Explicit user approval.** Every AI-proposed or voice-initiated desktop action—and every voice-to-prompt draft for agentic IDEs—must be shown to the user and explicitly approved before running.
- **Windows-only target.** Do not add Android, macOS, or Linux targets for this release.
- **Keep boundaries intact.** Store Gemini API keys only in Windows secure credential storage (never in SQLite or sent to the Fastify backend). Do not disable Supabase RLS or trust client-supplied user IDs.

## Pull request checklist

1. Keep changes small and focused on one task or bug fix.
2. Add or update tests for success, failure, offline, and permission-denied paths where relevant.
3. Run the relevant checks (`flutter analyze`, `flutter test`, and/or backend `npm test`).
4. Include screenshots or a short GIF for UI changes.
5. Update docs if behavior, APIs, or configuration changed.
6. Confirm no secrets, keys, or unapproved external calls were added.

## Good areas for first-time contributors

- **UI polish and accessibility** — contrast checks, keyboard navigation, high-contrast and reduced-motion states following [design.md](design.md).
- **Dashboard widgets** — empty, loading, error, and offline states inside `apps/windows/lib/features/dashboard/`.
- **Tests** — unit and widget tests under `apps/windows/test/` or backend tests under `apps/backend/tests/` (see [docs/12-ROADMAP-TESTING.md](docs/12-ROADMAP-TESTING.md)).
- **Documentation** — clearer examples, fixing broken links, or tightening guides in `docs/`.
- **Mock-bridge edge cases** — tests for unavailable hardware metrics and permission-denied paths using `apps/windows/lib/platform/windows/`.
