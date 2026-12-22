# 11 — Deployment and Operations

## 1. Environments
Maintain separate development, staging and production configurations. Prefer separate Supabase projects for staging and production. Never use production secrets in local development.

## 2. Backend on Render
- Deploy Fastify service from GitHub.
- Configure environment variables through Render secret management.
- Add health/readiness endpoints.
- Configure start/build commands based on actual package scripts.
- Set resource limits, timeouts and health checks.
- Keep provider keys server-side.
- Apply database migrations through a controlled release step.

## 3. Supabase
Configure Auth providers, redirect URLs, database migrations, RLS policies, Storage buckets and optional Realtime subscriptions. Keep service-role keys server-side. Review Auth redirect configuration for desktop OAuth callback behavior before release.

## 4. Desktop build
Build Windows release artifacts on a Windows-compatible CI runner or controlled Windows build machine. Pin Flutter/Dart and native toolchain versions. Sign release binaries when a certificate and release process are established.

## 5. Installer and updates
Installer technology and auto-update mechanism are open decisions. Evaluate install scope, upgrade behavior, rollback, uninstall cleanup, startup registration and preservation of user data. Never delete user data during ordinary uninstall without clear consent.

## 6. CI pipeline
Suggested stages:
1. Formatting and lint/static analysis.
2. Unit tests.
3. Backend tests.
4. Migration validation.
5. Flutter Windows build.
6. Integration tests in staging.
7. Artifact scan and release approval.

## 7. Operations
Monitor API uptime, latency, error rate, search-provider failures and sync failures. Logs must be structured and redacted. Define backup/restore procedures for Supabase and test recovery. Document incident response for leaked keys or unauthorized data access.
