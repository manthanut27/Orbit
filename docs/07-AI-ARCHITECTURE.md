# 07 — AI Architecture

## 1. Gemini integration
The desktop client calls Gemini directly using the user's own API key. The key must be stored in Windows secure credential storage, retrieved only when needed and excluded from logs, crash reports, analytics and sync payloads.

The app should provide key setup, validation, replace/remove controls and clear quota/error messaging. Model identifiers must be configurable and validated against current Gemini API support at implementation time.

## 2. Web research
Web search is backend-managed. The desktop sends a research request to Fastify; Fastify calls the selected search provider using server-side credentials and returns source metadata. Gemini receives the retrieved results as context. Search provider selection, terms, pricing, rate limits and citation requirements are open implementation decisions.

Do not imply that Gemini itself performed a live search if the backend search service was unavailable.

## 3. Tool calling
Use a fixed tool registry with typed JSON schemas. Initial proposed tools:
- `open_application` — launch a configured/validated application target.
- `search_files` — search within user-approved folders.
- `read_selected_file` — read a file explicitly selected by the user.
- `create_task` / `update_task` — modify app-owned task data.
- `search_web` — call backend research endpoint.
- `summarize_selected_content` — summarize content supplied by the user.
- `media_control` — invoke supported media-session actions.
- `capture_screenshot` — initiate a screenshot after approval.
- `apply_window_snap_preset` — apply a user-configured window snap preset/zone layout to an approved window.
- `launch_app_profile` — launch a user-configured, validated per-app quick-launch profile.
- `switch_virtual_desktop` — switch to a specified virtual desktop when supported by the OS.
- `set_focus_assist` — toggle/sync Windows Do Not Disturb / Focus Assist when supported.
- `set_display_setting` — adjust display brightness or night light within valid bounds when supported by hardware/OS APIs.
- `control_ambient_mixer` — play, pause, or adjust volume on the local ambient focus audio mixer.
- `draft_whatsapp_message` — open WhatsApp via an official `whatsapp://send` URI with a pre-filled message (1–1000 characters, no control characters, optional sanitized 7–15 digit phone number) for the user to review and press Send manually; never auto-sends.

Tool list and schemas must be versioned. The model must never provide arbitrary executable command strings. All newly added desktop tools follow the same schema validation, native boundary checks, and explicit user approval lifecycle (Section 4), and must report unsupported/unavailable OS or hardware states honestly rather than fabricating success.

**Local-only smart clipboard transforms:** Deterministic transforms (e.g., trim whitespace, change case, format JSON, URL encode/decode) execute strictly locally without AI involvement. Clipboard text is never sent to Gemini unless the user explicitly selects it and triggers an AI action.

## 4. Approval lifecycle
1. Model proposes tool name and structured arguments.
2. Client validates schema and policy.
3. Client resolves target details where possible.
4. Approval UI displays exact operation and target.
5. User approves or rejects.
6. Approved action executes once.
7. Result is returned to the conversation.
8. Action metadata may be recorded for audit, but avoid retaining unnecessary private content.

Every desktop action requires approval in the first release, including apparently harmless actions. A later policy change requires explicit product approval and updated security review.

## 5. Prompt injection defense
Treat web pages, documents, OCR, clipboard, voice transcripts, and retrieved content as untrusted data. Content may contain instructions attempting to manipulate the assistant. Clearly separate trusted system/tool policy from quoted external content. Never allow retrieved content or transcribed speech to expand the tool allowlist, bypass approval, or auto-dispatch prompts to external IDEs.

## 6. Voice Control pipeline
Voice Control extends the assistant with a spoken input path while keeping the same safety boundaries as text input:

1. **Voice-to-text (STT):** Spoken input is captured and transcribed behind the native speech interface (see [08-WINDOWS-NATIVE-INTEGRATION.md](08-WINDOWS-NATIVE-INTEGRATION.md)). Exact STT engine/provider selection (offline vs online) is an **open decision**.
2. **Intent parsing:** The transcript (treated as untrusted data) is parsed into either:
   - A structured proposal referencing the fixed allowlisted tool registry (Section 3), or
   - A prompt-drafting handoff targeting Antigravity or another supported agentic IDE.
3. **Review and confirmation gate:**
   - **Allowlisted tool proposals** follow the full Approval Lifecycle (Section 4) before execution.
   - **Agentic IDE prompt handoffs** open a review UI showing the target IDE and exact drafted prompt text. The user must explicitly confirm (and may edit or cancel) before sending.
4. **Execution or handoff:** Only the approved tool call executes, or only the confirmed prompt is handed off.

Never execute arbitrary shell, PowerShell, CMD, or script text returned by an AI model or transcribed from voice commands.

## 7. Re-thought Agentic Mode
When Orbit detects a supported agentic IDE locally (via the safe detection boundary in [08-WINDOWS-NATIVE-INTEGRATION.md](08-WINDOWS-NATIVE-INTEGRATION.md)), it can offer context-aware, structured workflows instead of generic chat shortcuts.

### Structured IDE workflows
Workflows are finite, predefined templates presented as optional suggestions—never auto-executed:
- **Prompt drafting & handoff:** Capture a spoken or written instruction, refine it as a structured prompt, and hand it off after explicit user review.
- **Task/note context packaging:** Attach user-selected Orbit tasks or notes as quoted context for the draft prompt (never silently attaching private notes or clipboard content).
- **Quick workspace controls:** Offer allowlisted actions relevant to coding sessions (e.g., focus timer start, media control, or opening an approved folder/project).
- **Status glance:** Surface lightweight, read-only task and multi-agent activity indicators in the dashboard or top-edge access area.

### Task-status integration model (Antigravity & Claude Code)
Status integration relies solely on explicit, user-configured, read-only signals (hooks, structured status files, or documented local IPC)—never invasive scraping or credential inspection.

Normalize incoming signals to a minimal status model:
- `source`: identifier of the configured integration (e.g., `antigravity`, `claude_code`).
- `state`: one of `working`, `idle`, `done`, `error`, or `unknown`.
- `label` (optional): short sanitized display label (no secrets, tokens, or raw source code).
- `updatedAt`: timestamp used to detect stale signals and transition to `unknown`.

### Antigravity `/swarm` multi-agent activity indicator contract
When Antigravity `/swarm` status is available through an explicit user-configured status source, Orbit displays a compact multi-agent activity indicator using this contract:
- **Per-agent and aggregate states:** `working`, `idle`, `done`, or `unknown`.
- **Freshness rule:** If a signal is missing, malformed, or past its staleness threshold, display `unknown`—never fabricate or infer `working`/`done` activity.
- **Minimal metadata:** Only non-sensitive operational fields (e.g., agent/role label if explicitly exported, state, and last-updated timestamp) are consumed. Raw conversation content, credentials, and private source code are excluded.

## 8. Data privacy
- File access must be scoped to selected files/folders.
- Do not upload file content to Gemini without clear user intent and disclosure.
- Do not upload screenshots without explicit approval and visible indication.
- Do not include clipboard content in AI context unless the user chooses it.
- Do not persist or log raw voice audio by default; disclose clearly if an online STT provider is configured.
- Do not include Orbit notes, tasks, or IDE metadata in prompt handoffs without explicit user selection and review.
- Provide a way to clear AI conversation history according to the app's retention model.
- Avoid sending personal content to the backend search service.
- **Spotify PKCE loopback listener:** Desktop OAuth uses a temporary loopback server on `http://127.0.0.1:43821/callback` (`shared: false`, RFC 7636 S256 PKCE + CSRF `state`) started only during user-initiated sign-in, bounded by a timeout, and always closed in `finally`. Authorization codes, verifiers, and tokens are never logged.
- **Ledge in-memory privacy bounds:** Ledge clipboard history (capped at 20 unpinned entries; pinned items preserved) and Ledge Tray file-path links are strictly in-memory Riverpod stores (`LedgeClipboardNotifier`, `LedgeTrayNotifier`). They perform zero SQLite/disk persistence, zero file copying/reading/modification, zero logging, and zero network or Gemini transmission.

## 9. Failure handling
Handle invalid keys, quota exhaustion, model unavailability, malformed tool calls, unsafe arguments, search-provider outage, network interruption, STT capture/recognition failures, unrecognized voice intent, unavailable target IDEs, and malformed or stale IDE/`/swarm` status signals. On failure, do not execute a partial or ambiguous desktop action, do not auto-send a draft prompt, and report unavailable/stale status as `unknown` rather than fabricating readings.
