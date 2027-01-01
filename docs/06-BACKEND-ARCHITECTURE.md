# 06 — Backend Architecture

## 1. Runtime
Node.js + TypeScript + Fastify, deployed on Render. Use a modular monolith. Exact runtime and dependency versions must be pinned in project manifests after compatibility testing.

## 2. Suggested modules
- `auth`: token verification and request identity.
- `tasks`, `notes`, `reminders`, `habits`, `focus`, `bookmarks`: core productivity domain APIs.
- `layouts`: dashboard layouts for both Top-Edge Widget Access (`overlay`) and Full-Screen Mode (`fullscreen`), plus built-in widget catalog metadata and timer presets.
- `voice-macros`: safe sync of user-defined voice macros and IDE prompt templates (metadata only; never raw audio).
- `wallpapers`: wallpaper metadata, content-hash references and power-policy preferences; optional opt-in Storage upload signing.
- `agentic`: structured agentic workflow templates/definitions and IDE integration preferences (e.g., Antigravity, Claude Code, `/swarm` indicator preferences).
- `window-snap-presets`: CRUD for normalized window snap / zone layout presets.
- `quick-launch-profiles`: CRUD for ordered allowlisted app/folder/URL quick-launch profiles (metadata only; validated locally on launch).
- `hotkey-profiles`: CRUD for customizable global hotkey profiles (rejects reserved OS combos).
- `ambient-audio-presets`: CRUD for local ambient focus audio mix presets (metadata only; no audio uploads).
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
- `GET /v1/widgets/catalog` (read-only built-in widget catalog & placement capabilities)
- `GET/POST/PATCH/DELETE /v1/layouts` (supports filtering by `mode=overlay|fullscreen`, widget placements and Full-Screen Mode timer presets)
- `GET/POST/PATCH/DELETE /v1/voice-macros` (macro/preset CRUD; rejects audio blobs)
- `GET/POST/PATCH/DELETE /v1/wallpapers` (wallpaper metadata & power-policy preferences)
- `POST /v1/wallpapers/upload-url` (opt-in only; returns constrained signed upload URL after consent flag, MIME allowlist and size-limit checks)
- `GET /v1/wallpapers/:id/download-url` (owner-scoped; returns short-lived signed download URL for an uploaded wallpaper, `expiresInSeconds` 30–3600, default 300)
- `GET/POST/PATCH/DELETE /v1/agentic/workflows` (structured workflow template CRUD)
- `GET/PUT /v1/agentic/ide-preferences` (IDE integration & status icon preferences, e.g., Antigravity, Claude Code, `/swarm`)
- `GET/POST/PATCH/DELETE /v1/window-snap-presets` (normalized zone layout presets)
- `GET/POST/PATCH/DELETE /v1/quick-launch-profiles` (allowlisted app/folder/URL launch profiles; rejects arbitrary shell commands)
- `GET/POST/PATCH/DELETE /v1/hotkey-profiles` (action-to-shortcut profiles; rejects reserved OS combos)
- `GET/POST/PATCH/DELETE /v1/ambient-audio-presets` (local mix levels referencing built-in track IDs; rejects audio blobs)
- `POST /v1/sync/push`
- `GET /v1/sync/pull`
- `POST /v1/research/search`
- `GET /health`

These are proposed route shapes; finalize request/response schemas before coding.

### Ephemeral and strictly local-only desktop signals
Transient live task/swarm status (e.g., Antigravity task active/done, Claude Code task active/done, `/swarm` working/idle/done/unknown) is handled **locally on the desktop** by default. Likewise, strictly local-only developer and system signals—live Git repository status, localhost port / dev-server lists, live network throughput and VPN/interface state, clipboard contents and smart transforms, Focus Assist / Do Not Disturb live state, display brightness / night-light live state, active ambient audio streams, idle/break timers, and live virtual desktop lists—stay strictly on the Windows client and are **not** routed through the Fastify backend or stored in PostgreSQL. If cross-device ephemeral status sync is ever approved later, evaluate an opt-in Supabase Realtime broadcast channel with strict authorization rather than persisting status noise in PostgreSQL.

## 6. Voice and Gemini boundaries
- **Gemini BYO key** stays strictly on the Windows client in secure credential storage; never accept, store or proxy it in Fastify.
- **Raw voice audio** is **never** sent to the Fastify backend unless a future, separately approved cloud STT feature is explicitly designed and consented to.
- `/v1/voice-macros` validates macro payloads against the finite allowlist of tool types or prompt-template shapes and rejects arbitrary shell/PowerShell/CMD/script execution payloads.

## 7. Supabase access
Use server-side Supabase client configuration. Never expose service-role credentials. Verify the caller's JWT before accessing user data. Scope all queries to the verified user and keep RLS enabled. Consider passing user-scoped auth context to Supabase where feasible.

## 8. Research service
The research endpoint should:
- Validate and normalize query parameters.
- Enforce provider timeout, result count and rate limits.
- Return title, URL, snippet, source domain and publication/crawl timestamp when available.
- Preserve provenance and avoid fabricating dates or source metadata.
- Handle provider errors and empty results explicitly.
- Apply safe URL handling and avoid server-side request forgery if the service fetches arbitrary URLs.

## 9. Storage safeguards (wallpapers)
- By default, live wallpapers remain local (`local_only`) and only metadata/power-policy settings sync.
- Cloud upload via signed URL requires an explicit user consent indicator, strict allowed-format checks (no executable content), maximum file-size limits, per-user storage quota checks and short URL expiration.
- Never allow arbitrary remote URLs to be fetched server-side for wallpaper previews (SSRF risk).

## 10. Operations
Provide health checks, structured logs, request IDs, metrics for latency/error rates and dependency status. Redact tokens, secrets, note bodies, clipboard contents and transforms, voice transcripts/audio, IDE workspace contents, local repository paths/contents, network/VPN identifiers and user file contents.
