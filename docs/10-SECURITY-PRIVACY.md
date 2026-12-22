# 10 — Security and Privacy Specification

## 1. Assets to protect
- Supabase access/refresh tokens.
- Gemini API key.
- Backend provider secrets.
- Tasks, notes, reminders and habits.
- Clipboard history.
- Selected files and screenshots.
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

## 7. Privacy controls
Provide clear settings for:
- Clipboard monitoring and retention.
- AI key management.
- File access scope.
- Sending selected content to Gemini.
- Screenshot sharing.
- Account data export/deletion.
- Diagnostics/telemetry, if introduced.

## 8. Logging
Log operational metadata, request IDs and error codes. Redact credentials and private content. Do not log raw prompts, note bodies, clipboard entries, screenshots or file contents by default.

## 9. Security testing
Test token expiry, invalid tokens, RLS isolation, IDOR attempts, secret leakage, path traversal, malformed tool arguments, prompt injection, replayed sync mutations, SSRF and local cache encryption. Conduct dependency and release-artifact scans.
