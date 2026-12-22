# 04 — UI/UX Design Specification

## 1. Experience goals
The dashboard should be fast to access, visually coherent and unobtrusive. It must not behave like a full-screen application that interrupts the user's current work.

## 2. Main surfaces
- Top-edge hover indicator.
- Dashboard overlay.
- Widget configuration surface.
- Layout manager.
- Settings.
- System tray menu.
- AI action approval dialog.
- Sync/auth status indicators.

## 3. Dashboard behavior
The dashboard is a bounded workspace overlay. Widgets are positioned within its workspace. Dragging a widget should not accidentally activate controls inside it. Resizing should preserve minimum supported dimensions and avoid clipping essential controls.

The dashboard must have visible loading, empty, error, offline and permission-denied states. Transparency must not reduce text/control legibility below acceptable contrast.

## 4. Widget interaction
Each built-in widget should define:
- Title and optional compact mode.
- Minimum and preferred dimensions.
- Resize behavior.
- Drag handle or clear draggable region.
- Configuration entry point.
- Empty/loading/error states.
- Keyboard focus order.
- Persisted settings.

Avoid using a single generic layout that makes every widget look and behave identically when their content needs differ.

## 5. Layout management
Users should be able to create, rename, switch, duplicate and delete layouts. Confirm destructive deletion. Provide a safe default layout and a reset/recovery path.

## 6. Visual design system
Create design tokens for:
- Color roles and semantic states.
- Typography scale.
- Spacing.
- Corner radii.
- Elevation/shadow.
- Motion durations/easing.
- Focus and hover states.

Do not hard-code styling separately in every widget. Support light/dark or theme options only after defining a consistent token system.

## 7. AI approval UX
The approval dialog must state:
- What will happen.
- Which app/file/URL/device target is involved.
- Exact parameters that matter.
- Whether the action changes data or captures content.
- Approve and reject controls.

Do not disguise approval as a generic “Continue” prompt. No action runs merely because the dialog was opened.

## 8. Accessibility
Support keyboard navigation, visible focus, scalable text, adequate contrast and accessible labels. Hover cannot be the only way to open or operate the dashboard; provide a keyboard/tray alternative.
