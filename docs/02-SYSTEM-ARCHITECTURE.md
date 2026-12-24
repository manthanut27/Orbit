# 02 — System Architecture

Orbit uses a Windows desktop client backed by a Fastify API on Render and Supabase cloud services.

## 1. Logical components

### Windows desktop client
Flutter UI, top-edge quick-access widget overlay host, customizable dashboard, Orbit Full-Screen Mode workspace host, widget host, live wallpaper controller (bound to Windows power/battery notifications), local ambient audio mixer, local-only clipboard transform engine, local domain services, encrypted SQLite cache, sync engine, Gemini client, voice input/STT adapter, Agentic Mode coordinator with safe local IDE/`/swarm` status observer, and Windows-native adapter (covering window snap/zones, virtual desktops, Focus Assist/DND, brightness/night light, idle detection, read-only opt-in Git status, loopback localhost port enumeration, network/VPN interface stats, global hotkeys, and high-contrast/reduced-motion listeners).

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
4. Gemini, search provider, and any configured speech-to-text service.
5. Microphone input and local agentic IDE signal/hook interfaces (untrusted external input; read-only documented signals only, no reading IDE secrets/tokens).

The desktop is not trusted merely because it is the official client. Backend authorization and database RLS remain mandatory. Model output, speech transcripts and external content are untrusted.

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

### Voice control and voice-to-prompt
Microphone audio -> configured speech-to-text adapter -> editable transcript. For Orbit/Windows tasks, intent resolves only to a finite allowlisted typed tool proposal and requires explicit user approval before native execution. For agentic IDE prompts (Antigravity and others), the drafted prompt is displayed for user review and explicit confirmation before dispatch through the chosen documented handoff mechanism.

### Live wallpaper and power awareness
Windows power-status adapter -> live wallpaper controller. On transition to battery power, the controller pauses or stops playback automatically to conserve energy; on AC/charging, playback may resume per user configuration. In Orbit Full-Screen Mode, widgets and timers render as layers over the wallpaper surface.

### Agentic Mode and IDE/`/swarm` status
Safe, documented local signal/hook observer -> Agentic Mode coordinator -> dashboard/home status icons (Antigravity, Claude Code, and Antigravity `/swarm`) and workflow prompts. The observer runs behind the Windows-native/integration boundary, never reads secrets or credentials, and reports unknown/unavailable whenever signals are missing or ambiguous.

### Developer and system utility signals (local-only)
Opt-in local Git repository status, loopback-only localhost port/dev-server enumeration, network throughput/VPN interface state, Focus Assist/DND, display brightness/night light, idle detection, ambient focus audio streams, and deterministic smart clipboard transforms remain strictly on the desktop client behind the Windows-native/local service boundary. None of these live signals are sent to the Fastify backend or Supabase; only user-approved configuration presets/profiles (e.g., snap presets, quick-launch profiles, hotkey profiles, nudge schedules, ambient mix presets) sync via the API.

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
Backend health endpoint, structured redacted logs, bounded retries, timeouts, database migration checks and provider outage handling are required. The desktop must remain usable when backend, Supabase, microphone/STT, power telemetry, or local IDE status signals are unavailable.
