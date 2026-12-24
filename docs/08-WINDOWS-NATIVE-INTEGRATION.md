# 08 — Windows Native Integration

## 1. Scope
Flutter handles cross-platform UI composition, while Windows-specific capabilities are isolated behind native services. This is a Windows-only release, but OS calls must remain modular and testable.

## 2. Required capability areas
- Top-edge widget access overlay/window behavior.
- Orbit Full-Screen Mode window management (distinct from third-party fullscreen apps).
- Always-on-top and window activation policy.
- Global pointer/hover detection or an equivalent supported mechanism.
- Fullscreen foreground-window detection.
- System tray icon and menu.
- Startup registration.
- Global/registered keyboard shortcuts if approved.
- Windows notifications and reminder scheduling.
- Clipboard access and change monitoring.
- Application/file/folder launching.
- System metrics.
- Windows media-session controls.
- Screenshot capture.
- Microphone capture and speech-to-text (STT) interface for Voice Control.
- Battery/AC power-status notifications and live wallpaper host lifecycle.
- Safe local agentic IDE detection and read-only status integration.
- Window snap presets, per-app quick-launch profiles, and virtual desktop indicator/switcher.
- Focus Assist / Do Not Disturb sync, display brightness and night-light controls.
- Local ambient focus audio mixer and idle/break posture & hydration nudge detection.
- Opt-in read-only local Git repo status, loopback-only localhost port enumeration, and network throughput/VPN/interface indicators.
- Local-only deterministic smart clipboard transforms.
- Customizable global hotkey profiles with conflict detection.
- System high-contrast and reduced-motion accessibility sync.

## 3. Top-Edge Widget Access and overlay prototype gate
The top-edge widget access system positions a compact hover/access window along the top screen edge to open the dashboard on demand without keeping a permanent main window visible.

Build a small technical prototype before implementing the full dashboard. Verify:
- Top-center placement, hover zone sizing, and hit testing.
- Hover open/close behavior and focus/z-order behavior.
- Multi-monitor handling: handle differing resolutions, vertical offsets, primary-display changes, disconnect/reconnect events, and ensure the access window stays within valid monitor work-area coordinates.
- DPI scaling across mixed-DPI monitors.
- Alt-Tab and taskbar behavior.
- Fullscreen exclusive and borderless detection.
- No overlay over tested third-party fullscreen apps and games.
- Correct hide/show after display changes, sleep/resume and resolution changes.

Flutter does not automatically guarantee these behaviors. Native Win32 integration or maintained plugins will likely be required. Exact hover delay, monitor placement policy (primary only vs active monitor), and repositionability remain open UX decisions.

## 4. Fullscreen suppression and Orbit Full-Screen Mode
Use foreground-window and monitor/display bounds to identify likely third-party fullscreen windows. Distinguish maximized windows from borderless fullscreen. Exclusive fullscreen may behave differently and must be tested on real hardware. When uncertain about a third-party app, prefer hiding the top-edge overlay rather than obstructing the user.

### Distinguishing Orbit Full-Screen Mode
Orbit supports a user-launched Full-Screen Mode window. The fullscreen detector must **not** treat Orbit's own window as a third-party fullscreen app or self-hide/disrupt it:
- Maintain an explicit registry of Orbit-owned window handles (`HWND`) and verify the foreground window's owning process ID (`PID`) matches the current Orbit process.
- When an Orbit-owned Full-Screen Mode window is in the foreground, suppress self-hide logic for that mode while keeping normal monitor/DPI bounds management.
- When a third-party window enters fullscreen on the same display, continue hiding the top-edge overlay as required.
- Document and test transitions between Orbit Full-Screen Mode, the top-edge overlay, and third-party fullscreen apps (including multi-monitor setups where a game runs on one display and Orbit is on another).

## 5. Voice Control (microphone capture & STT)
Isolate microphone capture and speech recognition behind a typed native interface (e.g., permission check, start/stop listening, partial/final transcript stream, cancel, error state).

- **Permissions:** Check and respect Windows microphone privacy permissions; handle denied or missing devices gracefully with actionable errors.
- **Audio lifecycle:** Stream audio in memory only during active listening. Do not persist or log raw audio by default.
- **Offline vs online STT considerations:**
  - *Offline STT* (e.g., Windows Speech / local on-device models) improves privacy and works offline, but varies in language coverage, accuracy, and resource footprint.
  - *Online STT* offers broader accuracy/languages, but requires network access, latency handling, and explicit user disclosure before sending audio off-device.
- **Open decision:** The exact STT engine/provider (offline, online, or user-selectable hybrid) is not yet finalized and must be confirmed before implementation.

## 6. Live Wallpaper with power and battery awareness
Isolate power-status monitoring and wallpaper hosting behind native interfaces.

- **Power/AC status API:** Use documented Windows power-status APIs and notifications (e.g., `GetSystemPowerStatus` / `WM_POWERBROADCAST` or equivalent OS notifications) to detect AC vs battery state, low-battery/saver state, and suspend/resume events.
- **Host lifecycle:**
  - Pause or stop animated/live wallpaper rendering when running on battery (or under battery saver) according to user configuration.
  - Automatically resume when AC power is restored and the session is unlocked/active.
  - Cleanly release rendering resources on pause, lock screen, display change, and app exit.
- **GPU/CPU impact considerations:** Cap frame rate, avoid busy-wait loops, prefer hardware-accelerated decoding only when stable and supported, and degrade gracefully to a static frame when GPU/CPU budget is constrained or hardware decoding is unavailable. Measure background footprint before making performance claims.
- **Media boundary:** Treat user-selected wallpaper files as untrusted inputs; validate path, format, and size before loading (see [10-SECURITY-PRIVACY.md](10-SECURITY-PRIVACY.md)). Never execute scripts or binaries as wallpaper content.

## 7. Local agentic IDE detection and status integration
Keep IDE detection and status ingestion isolated behind a read-only native service boundary.

- **Safe detection:** Use standard Windows process and foreground-window inspection (scoped to configured IDE executable names/window metadata) to detect running supported IDEs such as Antigravity and Claude Code. Do not inject DLLs, hook IDE internals, scrape UI memory, or inspect IDE credentials.
- **Safe status integration:** Consume status strictly through explicit, user-configured sources:
  - User-configured hooks writing sanitized JSON status files in an agreed read-only location, or
  - Documented local IPC endpoints enabled by the user.
- **Validation & resilience:** Validate file paths, payload schemas, and timestamps before surfacing status. Missing, inaccessible, malformed, or stale status sources must map to `unknown` rather than fabricated states.

## 8. Windowing, workspace, environment, and developer utilities
All additional Windows capabilities remain isolated behind typed native interfaces with honest unavailable/unsupported fallbacks:

- **Window snap presets & zone layouts:** Use documented Win32 window-positioning APIs validated against active monitor work areas and DPI bounds. Reject handles owned by elevated/protected processes if access is denied.
- **Per-app quick-launch profiles:** Launch only canonicalized, validated executable paths, approved folders, or safe URLs from user-configured profiles. Never accept arbitrary shell/PowerShell/CMD strings.
- **Virtual desktop indicator & switcher:** *Windows version caveat:* public Windows APIs for virtual desktop enumeration and switching are limited; undocumented COM interfaces may break across Windows builds. Isolate behind an adapter interface, guard against version mismatches, and report `unavailable` cleanly rather than crashing.
- **Do Not Disturb / Focus Assist sync:** Read/toggle only through supported Windows notification/quiet-hours APIs where available. If the Windows build or policy restricts programmatic changes, display the current state honestly or mark control `unavailable`.
- **Display brightness & night-light controls:** Use DDC/CI (external monitors) and WMI/supported display APIs (integrated panels) where hardware and drivers expose them. Night light lacks a stable universal public toggle across all builds; expose `unavailable` rather than fabricating state or forcing unsupported registry edits.
- **Local ambient focus audio mixer:** Play validated local audio assets only, with per-channel volume controls, low CPU overhead, and clean resource release on pause, suspend, and exit.
- **Idle/break posture & hydration nudges:** Use documented idle-input APIs (e.g., `GetLastInputInfo`) to drive local break/posture/hydration reminders without logging keystrokes or input content.
- **Opt-in local Git repo status:** Read status only for user-selected, explicitly opted-in repository folders. Prefer read-only library/API inspection or strictly fixed read-only status queries with no arbitrary arguments, no shell invocation, and no reading of `.env`, secrets, or source file contents.
- **Localhost port / dev-server monitor:** Enumerate listening loopback TCP/UDP ports using documented Windows IP Helper APIs (read-only). Do not probe external hosts and do not terminate processes without explicit user approval through an allowlisted action.
- **Network throughput & VPN/interface indicator:** Read interface byte counters and connection status from documented Windows networking APIs at a controlled polling interval. VPN classification varies by adapter/driver; report `unknown`/`unavailable` when adapter metadata cannot confirm VPN state.
- **Local-only smart clipboard transforms:** Execute deterministic transforms (e.g., whitespace trim, case conversion, JSON formatting, URL encoding/decoding) entirely on-device inside the local service boundary with no network calls or logging.
- **Customizable global hotkey profiles:** Register shortcuts via Win32 `RegisterHotKey` (or equivalent). Detect and surface collisions with existing apps or reserved OS combinations; unregister cleanly on profile change and exit.
- **System high-contrast & reduced-motion sync:** Subscribe to Windows accessibility and animation-preference notifications/settings (e.g., high-contrast mode and client-area animation flags) so Orbit updates contrast tokens and reduces motion immediately without restart.

## 9. Startup and tray
Startup must be opt-in or clearly disclosed during setup and controllable in Settings. Tray menu should include open dashboard, settings, sync status and exit. Exiting must actually stop background services (including microphone capture, wallpaper host, ambient audio mixer, global hotkeys, and status watchers); closing the dashboard should not.

## 10. Clipboard
Clipboard monitoring must be configurable, local-first and bounded by retention. Exclude or avoid retaining likely sensitive values where feasible. Provide pause and clear controls. Do not sync clipboard history by default.

## 11. System metrics
Use documented Windows APIs or vetted libraries. Poll at a controlled interval. GPU and temperature availability varies by hardware, driver and vendor. Expose availability state rather than inventing or extrapolating readings.

## 12. Native bridge design
Expose typed methods through a narrow platform interface. Validate all arguments on both Dart and native sides. Native code should reject malformed paths, unsupported operations and unapproved calls. Keep native implementation and build instructions documented.
