# 06 — Backend Architecture

## 1. Runtime
Node.js + TypeScript + Fastify, deployed on Render. Use a modular monolith. Exact runtime and dependency versions must be pinned in project manifests after compatibility testing.

## 2. Suggested modules
- `auth`: token verification and request identity.
- `tasks`, `notes`, `reminders`, `habits`, `focus`, `layouts`, `bookmarks`: domain APIs.
- `sync`: batch pull/push, idempotency and conflict responses.
- `research`: search provider orchestration and source normalization.
- `storage`: signed upload/download workflows where required.
- `health`: readiness/liveness and dependency status.
- `audit`: security-relevant event metadata without sensitive content.

## 3. Request pipeline
1. Parse request.
2. Validate schema.
3. Authenticate bearer token.
4. Derive user identity from verified token.
5. Authorize resource ownership.
6. Execute domain service.
7. Persist through Supabase.
8. Return typed response and correlation ID.

All endpoints must validate inputs and bound payload sizes. Use rate limits for auth-sensitive and provider-costly endpoints.

## 4. API conventions
- Version routes, e.g. `/v1/...`.
- Use consistent error envelopes with stable machine-readable codes.
- Use ISO 8601 timestamps in UTC for transport.
- Use cursor pagination for growing collections.
- Support idempotency keys for retryable writes.
- Do not expose raw database errors or stack traces.
- Document endpoints using OpenAPI.

## 5. Endpoint families (initial proposal)
- `GET /v1/me`
- `GET/POST/PATCH/DELETE /v1/tasks`
- `GET/POST/PATCH/DELETE /v1/notes`
- `GET/POST/PATCH/DELETE /v1/reminders`
- `GET/POST/PATCH/DELETE /v1/habits`
- `GET/POST/PATCH/DELETE /v1/layouts`
- `POST /v1/sync/push`
- `GET /v1/sync/pull`
- `POST /v1/research/search`
- `GET /health`
These are proposed route shapes; finalize request/response schemas before coding.

## 6. Supabase access
Use server-side Supabase client configuration. Never expose service-role credentials. Verify the caller's JWT before accessing user data. Scope all queries to the verified user and keep RLS enabled. Consider passing user-scoped auth context to Supabase where feasible.

## 7. Research service
The research endpoint should:
- Validate and normalize query parameters.
- Enforce provider timeout, result count and rate limits.
- Return title, URL, snippet, source domain and publication/crawl timestamp when available.
- Preserve provenance and avoid fabricating dates or source metadata.
- Handle provider errors and empty results explicitly.
- Apply safe URL handling and avoid server-side request forgery if the service fetches arbitrary URLs.

## 8. Operations
Provide health checks, structured logs, request IDs, metrics for latency/error rates and dependency status. Redact tokens, secrets, note bodies, clipboard contents and user file contents.
