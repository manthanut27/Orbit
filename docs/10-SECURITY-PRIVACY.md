# 10 — Security and Privacy Specification

## 1. Assets to protect
- Supabase access/refresh tokens.
- Gemini API key.
- Backend provider secrets.
- Tasks, notes, reminders and habits.
- Clipboard history.
- Selected files and screenshots.
- Microphone audio and voice transcripts.
- User-selected live wallpaper media.
- Local agentic IDE status metadata (note: IDE credentials and source code are out of scope to collect).
- Opted-in local Git repo status metadata (folder paths/aliases and branch/dirty state only).
- Quick-launch profiles, global hotkey profiles, and local ambient focus audio files.
- Dashboard layouts and user preferences.

## 2. Secret storage
- Gemini key: Windows secure credential storage.
- Supabase session: secure platform storage, never plain preferences.
- Backend/search provider secrets: Render environment/secret management.
- Supabase service-role key: server only.
- No secrets in Git, crash logs, telemetry, screenshots or support bundles.

## 3. Authentication and authorization
Use Supabase Auth. Verify access tokens server-side. Derive user identity from verified claims. Apply RLS to all user-owned tables and owner policies to Storage. Test cross-user access attempts.

## 4. AI action security
- Explicit confirmation for every desktop action.
- Typed allowlisted tools only.
- Strict schema validation.
- Path and target validation.
- No arbitrary shell execution.
- Show exact action and target before approval.
- Revalidate at execution time to reduce time-of-check/time-of-use issues.
- Do not allow model output to alter security policy.

## 5. Local data
Encrypt SQLite at rest. Protect encryption keys with Windows secure storage. Limit clipboard retention. Provide clear-history and pause controls. Do not sync clipboard by default. Use least-privilege file access.

## 6. Network security
Use HTTPS. Set timeouts and request-size limits. Validate URLs and guard against SSRF in any backend URL-fetch feature. Apply rate limiting and safe error responses. Keep CORS restricted to actual clients where applicable; desktop apps should not rely on browser CORS as an authorization mechanism.

## 7. Voice Control security and privacy
- **Permissions and consent:** Request and honor Windows microphone permissions. Only activate capture via an explicit user gesture (no silent always-on recording). Show a clear active-listening indicator.
- **Audio retention:** Raw microphone audio must never be persisted to disk, synced, or logged by default. Disclose clearly if an online STT provider is configured and require user consent before audio leaves the device.
- **Prompt-injection defense:** Treat transcribed speech as untrusted input. Speech-to-text output may contain accidental or adversarial instructions (e.g., background audio); it must never expand the tool allowlist, bypass validation, or skip user approval.
- **IDE handoff confirmation gate:** Before dispatching any voice-derived (or AI-drafted) prompt to Antigravity or another agentic IDE, display the target IDE and exact drafted prompt and require explicit user confirmation.
- **No arbitrary execution:** Never execute shell, PowerShell, CMD, or script text produced from voice commands or AI output.

## 8. Untrusted media validation (Live Wallpaper)
Treat all user-selected live wallpaper files as untrusted inputs:
- **Path validation:** Canonicalize paths, reject path traversal, reject unexpected remote/UNC paths unless explicitly supported and approved, and verify read permissions before opening.
- **Allowed formats & content checks:** Restrict to an explicit allowlist of non-executable media formats (e.g., approved image/video containers validated by both extension and header/magic bytes). Do not allow HTML/JS bundles, scripts, executables, or plugins as live wallpapers.
- **Size and resource limits:** Enforce configurable maximum file size, resolution, and frame-rate limits to mitigate denial-of-service or excessive GPU/CPU usage.
- **Safe failure:** Reject malformed or unsupported files with clear errors and fall back to a safe static wallpaper rather than crashing the host process.

## 9. Agentic IDE detection and status boundary
- **Least-privilege detection:** Limit local IDE detection to basic process/window metadata required to identify supported IDEs (e.g., Antigravity, Claude Code). Do not inject code, scrape IDE UI/memory, or inspect private workspace state.
- **Minimal read-only status signals:** Consume only explicitly user-configured, sanitized status fields (e.g., `source`, `state`, optional short label, `updatedAt`) for status icons and `/swarm` indicators.
- **Strict exclusions:** Never read, store, transmit, or log IDE auth tokens, API keys, secrets, environment variables, or private source code without explicit user-scoped consent and feature design.
- **Untrusted status data:** Validate status file paths and schemas strictly; reject unexpected fields and treat malformed/stale signals as `unknown`.

## 10. Windowing, workspace, developer, and local utility security boundaries
- **No arbitrary shell execution:** Local Git status, localhost port enumeration, app quick-launch profiles, window snapping, and virtual desktop switching must never execute arbitrary shell, PowerShell, CMD, or script strings.
- **Quick-launch profiles:** Validate targets against an explicit allowlist of canonicalized executable paths, approved folders, or safe URL schemes (`http`/`https` or explicitly permitted local paths). Reject path traversal and unexpected command-line injection.
- **Opt-in local Git repos:** Inspect only folders explicitly selected by the user. Limit reads to minimal repository status metadata (e.g., branch, dirty flag, ahead/behind counts). Never read `.env` files, Git credentials/tokens, or private source code contents.
- **Localhost port / dev-server monitor:** Perform read-only enumeration of local loopback listening ports only. Do not probe external hosts, inspect packet payloads, or kill processes without explicit user approval via an allowlisted action.
- **Network / VPN indicator:** Read aggregate interface metrics and connection state locally; never inspect packet contents or log private network identifiers unnecessarily.
- **Local-only smart clipboard transforms:** Run deterministic transforms strictly on-device. Do not send clipboard content to Gemini or the backend unless the user explicitly triggers an AI action, and never log original or transformed clipboard text.
- **Global hotkey profiles:** Reject reserved Windows OS combinations (e.g., `Ctrl+Alt+Del`, `Win+L`), handle collisions cleanly, and never log general keystrokes outside registered hotkeys.
- **Local ambient focus audio:** Treat user-selected ambient audio files as untrusted media—canonicalize paths, enforce an explicit allowlist of non-executable audio formats (validated by extension and header/magic bytes), enforce file-size limits, and fail safely on malformed files.
- **Idle detection:** Use aggregate idle duration only; never record keystroke content, mouse trails, or active-window private titles for break/hydration nudges.

## 11. Privacy controls
Provide clear settings for:
- Clipboard monitoring, retention, and local-only transforms.
- AI key management.
- File access scope and opted-in local Git repository folders.
- Sending selected content to Gemini.
- Screenshot sharing.
- Voice Control microphone access, active listening trigger, and STT mode (offline vs online, if offered).
- Live wallpaper media selection and battery/AC pause behavior.
- Agentic Mode IDE detection and user-configured status sources.
- Localhost port monitor and network/VPN indicator visibility.
- Quick-launch profiles, global hotkey profiles, and break/hydration nudge schedules.
- Account data export/deletion.
- Diagnostics/telemetry, if introduced.

## 12. Logging
Log operational metadata, request IDs and error codes. Redact credentials and private content. Do not log raw prompts, note bodies, clipboard entries or transform outputs, screenshots, raw voice audio, voice transcripts, IDE secrets/tokens, `.env` or Git credentials, private source code, keystroke content, or file contents by default.

## 13. Security testing
Test token expiry, invalid tokens, RLS isolation, IDOR attempts, secret leakage, path traversal, malformed tool arguments, prompt injection (including voice transcripts), confirmation-gate bypass attempts for IDE prompt handoffs and new desktop tools, microphone permission denial, malformed/oversized/executable live wallpaper and ambient audio media, quick-launch target validation/injection, unauthorized Git folder access or `.env` exposure, loopback-only port enumeration bounds, clipboard transform zero-network/zero-log isolation, reserved/conflicting hotkey handling, IDE status file spoofing/malformed payloads, Orbit Full-Screen Mode self-hide regressions, replayed sync mutations, SSRF and local cache encryption. Conduct dependency and release-artifact scans.
