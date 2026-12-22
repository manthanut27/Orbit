# 02 — System Architecture

## 1. Logical components

### Windows desktop client
Flutter UI, dashboard, widget host, local domain services, encrypted SQLite cache, sync engine, Gemini client and Windows-native adapter.

### Fastify backend on Render
REST API, Supabase token verification, authorization checks, synchronization endpoints, validation, web-search orchestration and source normalization.

### Supabase
PostgreSQL is the cloud source of truth. Supabase Auth handles identity. Storage holds user files only where required. Realtime is optional and should be used selectively.

### External services
Gemini API is called directly from the desktop client with the user's key. Search provider is called by the backend using server-side credentials.

## 2. Trust boundaries
1. Desktop process and local machine.
2. Render backend.
3. Supabase project.
4. Gemini and search provider.

The desktop is not trusted merely because it is the official client. Backend authorization and database RLS remain mandatory. Model output and external content are untrusted.

## 3. Main data flows

### Authentication
Desktop -> Supabase Auth -> access/refresh session -> desktop. For API calls, desktop sends access token to Fastify. Fastify verifies the token using supported Supabase verification methods and derives the user subject.

### Cloud data
Desktop -> Fastify API -> validated service layer -> Supabase PostgreSQL. RLS remains enabled. Where the backend uses privileged credentials, it must explicitly scope every query to the verified user and never expose the service-role key to the client.

### Offline data
Desktop feature service -> encrypted SQLite cache/outbox. Sync worker -> Fastify -> Supabase. Successful acknowledgements update local sync metadata.

### Web research
Desktop sends research query to Fastify. Backend calls configured search provider, retrieves/normalizes source metadata and returns results. Gemini can use those results as grounded context. Source URLs and timestamps should be retained where available.

### AI desktop actions
Gemini returns a structured proposed tool call. Desktop validates against a fixed tool schema, asks the user, then invokes a local native adapter. The backend is not an executor of local desktop actions.

## 4. Architectural principles
- Modular monolith for the backend; do not introduce microservices without measured need.
- Feature-first Flutter structure.
- Explicit interfaces around OS-specific capabilities.
- Versioned API contracts.
- Database migrations in source control.
- Idempotent sync operations.
- Least privilege and defense in depth.
- No network call or heavy computation on the Flutter UI thread.

## 5. Deployment topology
- GitHub repository.
- Flutter Windows build produced by CI or controlled release workflow.
- Fastify API deployed to Render.
- Supabase managed project for Auth, PostgreSQL, Storage and selected Realtime.
- Separate development, staging and production environments/projects.
- Secrets managed in Render/Supabase secret configuration, never committed.

## 6. Resilience
Backend health endpoint, structured redacted logs, bounded retries, timeouts, database migration checks and provider outage handling are required. The desktop must remain usable when backend or Supabase is unavailable.
