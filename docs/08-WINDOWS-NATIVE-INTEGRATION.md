# 08 — Windows Native Integration

## 1. Scope
Flutter handles cross-platform UI composition, while Windows-specific capabilities are isolated behind native services. This is a Windows-only release, but OS calls must remain modular and testable.

## 2. Required capability areas
- Top-edge overlay/window behavior.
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

## 3. Overlay prototype gate
Build a small technical prototype before implementing the full dashboard. Verify:
- Top-center placement and hit testing.
- Hover open/close behavior.
- Focus and z-order behavior.
- Multi-monitor handling.
- DPI scaling.
- Alt-Tab and taskbar behavior.
- Fullscreen exclusive and borderless detection.
- No overlay over tested games.
- Correct hide/show after display changes, sleep/resume and resolution changes.

Flutter does not automatically guarantee these behaviors. Native Win32 integration or maintained plugins will likely be required.

## 4. Fullscreen suppression
Use foreground-window and monitor/display bounds to identify likely fullscreen windows. Distinguish maximized windows from borderless fullscreen. Exclusive fullscreen may behave differently and must be tested on real hardware. When uncertain, prefer hiding the overlay rather than obstructing the user.

## 5. Startup and tray
Startup must be opt-in or clearly disclosed during setup and controllable in Settings. Tray menu should include open dashboard, settings, sync status and exit. Exiting must actually stop background services; closing the dashboard should not.

## 6. Clipboard
Clipboard monitoring must be configurable, local-first and bounded by retention. Exclude or avoid retaining likely sensitive values where feasible. Provide pause and clear controls. Do not sync clipboard history by default.

## 7. System metrics
Use documented Windows APIs or vetted libraries. Poll at a controlled interval. GPU and temperature availability varies by hardware, driver and vendor. Expose availability state rather than inventing or extrapolating readings.

## 8. Native bridge design
Expose typed methods through a narrow platform interface. Validate all arguments on both Dart and native sides. Native code should reject malformed paths, unsupported operations and unapproved calls. Keep native implementation and build instructions documented.
