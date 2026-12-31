## Summary

<!-- Briefly describe what this PR changes and why. -->

## Related issue / doc

<!-- Link issue number or relevant doc (e.g., spec.md, phases.md). -->

## Screenshots or GIFs (if UI changed)

<!-- Drag and drop screenshots or a short GIF for visual/layout changes. Write "N/A" if not applicable. -->

## Test checklist

- [ ] `flutter analyze` passes (run in `apps/windows/`)
- [ ] `flutter test` passes (run in `apps/windows/`)
- [ ] `npm test` passes (run in `apps/backend/`, if backend changed)
- [ ] Tested relevant error, offline, empty, or permission-denied states

## Security & safety check

- [ ] No secrets, API keys, passwords, tokens, or service-role keys committed or logged
- [ ] No arbitrary shell/PowerShell/CMD execution from AI output
- [ ] Any AI-proposed or voice-initiated desktop action requires explicit user approval
- [ ] Changes stay within Windows-only scope and preserve Supabase RLS boundaries
