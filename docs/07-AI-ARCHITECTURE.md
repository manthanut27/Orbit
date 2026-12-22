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

Tool list and schemas must be versioned. The model must never provide arbitrary executable command strings.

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
Treat web pages, documents, OCR, clipboard and retrieved content as untrusted data. Content may contain instructions attempting to manipulate the assistant. Clearly separate trusted system/tool policy from quoted external content. Never allow retrieved content to expand the tool allowlist or bypass approval.

## 6. Data privacy
- File access must be scoped to selected files/folders.
- Do not upload file content to Gemini without clear user intent and disclosure.
- Do not upload screenshots without explicit approval and visible indication.
- Do not include clipboard content in AI context unless the user chooses it.
- Provide a way to clear AI conversation history according to the app's retention model.
- Avoid sending personal content to the backend search service.

## 7. Failure handling
Handle invalid keys, quota exhaustion, model unavailability, malformed tool calls, unsafe arguments, search-provider outage and network interruption. On failure, do not execute a partial or ambiguous desktop action.
