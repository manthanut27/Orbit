# Orbit — Design System & Visual Specification

**Status:** Approved design direction (concrete hex values, durations, and package choices marked as proposed until implementation)  
**Target platform:** Windows desktop (Flutter + Dart)  
**Related docs:** [spec.md](spec.md) · [docs/03-FLUTTER-APPLICATION.md](docs/03-FLUTTER-APPLICATION.md) · [docs/04-UI-UX-SPECIFICATION.md](docs/04-UI-UX-SPECIFICATION.md) · [docs/08-WINDOWS-NATIVE-INTEGRATION.md](docs/08-WINDOWS-NATIVE-INTEGRATION.md)

---

## 1. Mood Board & Base Theme — Dark Obsidian Glass

Orbit's visual identity is **Dark Obsidian Glass**: a deep charcoal-slate foundation paired with crisp, low-opacity floating Bézier paths, disciplined monochrome/cool-neutral surfaces, and restrained electric slate-blue accents. The aesthetic aims to feel native to modern Windows 11 desktops while staying razor-sharp and quiet during deep focus or development work.

### Visual references
- **Linear:** razor-thin hairline borders, disciplined typographic hierarchy, high-signal monochrome chrome, and fast keyboard-first transitions.
- **Raycast:** floating translucent command surfaces, instant spatial clarity, compact icon-plus-label rows, and calm micro-motion.
- **Windows 11 Mica / Fluent Dark:** layered depth, subtle top-edge light sheen, crisp focus indicators, and honest system integration (high-contrast and reduced-motion aware).

### Aesthetic adjectives
`Precise` · `Weightless` · `Calm` · `Obsidian` · `Technical` · `Unobtrusive`

### Anti-patterns to avoid
- Neon cyberpunk glows, rainbow gradients, or saturated purple/pink "AI slop" backdrops.
- Heavy drop shadows or thick opaque borders that make widgets look like nested Excel dialogs.
- Unreadable low-contrast text floating directly over bright or fast-moving wallpaper frames.
- Constant pulsing/bouncing animations when the user is idle or reading.
- Color-only status indicators without an accompanying glyph, label, or tooltip.

### Surface hierarchy
| Layer | Role | Visual treatment |
|---|---|---|
| **L0 — Canvas / Backdrop** | Full-Screen Mode backdrop & behind-overlay layer | Obsidian `#090B0F` + Floating Paths or user-selected static/live wallpaper. |
| **L1 — Scrim** | Contrast guard over animated or bright media | Translucent obsidian tint (`#090B0F` at `52%–72%` opacity, user-adjustable). |
| **L2 — Panel / Island** | Top-edge pill island, quick-access strip, dashboard container | Layered frosted glass (`sigma 16–24` on AC), `1px` hairline border, inner top sheen. |
| **L3 — Widget Card** | Individual draggable/resizable widgets | Slightly brighter elevated glass tint, crisp `1px` border, subtle hover lift. |
| **L4 — Dialog / Approval** | AI action approval, voice review, destructive confirmation | High-contrast frosted/solid elevated surface with clear focus trap and dim backdrop. |

### Contrast philosophy
- Primary text and interactive labels must target **≥ 4.5:1** contrast (WCAG AA) against their effective composited surface — including when layered over live wallpapers.
- Telemetry numbers (`JetBrains Mono` with tabular figures) must remain legible at compact sizes without relying on bright neon ink.

---

## 2. Color Tokens & Semantic Status Palette

> **Note:** Concrete hex values below are **proposed starter tokens**. Validate final contrast ratios against the chosen wallpaper scrim and Windows 11 rendering pipeline during implementation.

### Obsidian neutrals
| Token | Proposed Hex / Alpha | Role |
|---|---|---|
| `bg.canvas` | `#090B0F` | Base obsidian canvas (Full-Screen Mode & fallback backdrop) |
| `bg.elevated` | `#0F131A` | Solid fallback for panels/overlays on battery or reduced-transparency |
| `bg.surfaceTint` | `#161B24` @ `72%` | Frosted glass widget card fill (AC / normal mode) |
| `bg.surfaceHover` | `#1E2531` @ `82%` | Widget hover / active pill surface |
| `bg.scrim` | `#090B0F` @ `60%` | Default contrast scrim over animated/live wallpapers |
| `border.hairline` | `#FFFFFF` @ `10%` | `1px` outer glass hairline border |
| `border.strong` | `#FFFFFF` @ `18%` | Active/focused/selected border |
| `sheen.top` | `#FFFFFF` @ `12%` → `0%` | Inner top-edge specular highlight sheen (`1px` gradient line) |
| `text.primary` | `#F3F6FA` | Headings, active controls, primary telemetry |
| `text.secondary` | `#A7B1C2` | Labels, metadata, inactive tabs |
| `text.muted` | `#6F7A8D` | Placeholders, disabled cues, unavailable metrics |

### Primary accent (Electric Slate-Blue)
| Token | Proposed Hex | Role |
|---|---|---|
| `accent.primary` | `#60A5FA` | Primary action fill, active selection, keyboard focus ring |
| `accent.bright` | `#38BDF8` | Hover accent, active slider thumb, subtle active indicator |
| `accent.subtle` | `#60A5FA` @ `16%` | Active pill tint, selected list item background |

### Semantic status palette
Status **must always** pair color with a distinct glyph and text label/tooltip — never color alone.

| Semantic State | Proposed Hex | Paired Glyph | Typical Orbit Usage |
|---|---|---|---|
| **Done / Ready** | `#34D399` (Emerald) | Check circle | Antigravity / Claude Code task done, `/swarm` done, sync healthy |
| **Working / Active** | `#38BDF8` (Cyan/Blue) | Active ring / spinner | Antigravity / Claude Code working, `/swarm` working, voice listening/transcribing |
| **Paused / Awaiting Approval** | `#FBBF24` (Amber) | Pause / Shield-alert | Wallpaper paused on battery, AI action awaiting approval, voice draft awaiting confirmation |
| **Error / Failed** | `#FB7185` (Rose) | Alert triangle / X-circle | Sync failure, mic permission denied, IDE error, hotkey collision |
| **Idle / Unknown** | `#64748B` (Muted Slate) | Minus / Question circle | IDE idle/disconnected, unconfigured hook, unavailable hardware/OS metric |

### Windows High-Contrast override mapping
When `AccessibilitySettingsService` reports Windows High-Contrast mode active, bypass translucent glass tints and map tokens directly to OS system colors:
- `bg.canvas`, `bg.elevated`, `bg.surfaceTint` → `SystemColors.window` (solid, zero blur)
- `text.primary`, `text.secondary` → `SystemColors.windowText`
- `border.hairline`, `border.strong` → `SystemColors.buttonText` (solid `1px–2px` border)
- `accent.primary`, focus ring → `SystemColors.highlight`
- Disabled / unavailable → `SystemColors.grayText`

---

## 3. Typography System

Orbit pairs **Inter** for crisp UI readability with **JetBrains Mono** for live technical telemetry and prompts.

> **Package note:** Confirm exact font bundling (`fonts/` assets or package name/version) in `apps/windows/pubspec.yaml` before implementation per `AGENTS.md`. Do not invent versions.

- **UI & prose font:** `Inter` (regular `400`, medium `500`, semibold `600`, bold `700`)
- **Telemetry & code/prompt font:** `JetBrains Mono` (regular `400`, medium `500`)
- **Mandatory numeric rule:** Apply `FontFeature.tabularFigures()` to all live numbers (timers, Pomodoro countdowns, stopwatch, CPU/RAM/GPU stats, network throughput, localhost ports, battery percentage) to prevent horizontal layout jitter during updates.

### Type scale (proposed baseline)
| Token | Font | Size / Line Height | Weight | Tracking | Usage |
|---|---|---|---|---|---|
| `type.display` | `Inter` | `32px / 38px` | `600` | `-0.02em` | Full-Screen Mode greeting / hero timer header |
| `type.h1` | `Inter` | `20px / 26px` | `600` | `-0.015em` | Panel titles, modal headers (Approval, Voice) |
| `type.h2` | `Inter` | `15px / 20px` | `600` | `-0.01em` | Section headers, layout names |
| `type.h3` | `Inter` | `13px / 18px` | `600` | `0em` | Widget card titles |
| `type.body` | `Inter` | `13px / 19px` | `400` | `0em` | Notes, tasks, approval descriptions, helper text |
| `type.compact` | `Inter` | `12px / 16px` | `500` | `0em` | Top-edge strip labels, pills, buttons |
| `type.monoLarge` | `JetBrains Mono` | `28px / 32px` | `500` | `-0.02em` | Focus/Pomodoro countdown, stopwatch (tabular) |
| `type.mono` | `JetBrains Mono` | `12px / 16px` | `400` | `0em` | CPU/RAM/GPU %, localhost ports, Git branch, voice/AI prompts (tabular) |
| `type.micro` | `Inter` | `10px / 14px` | `500` | `+0.04em` | Status badges, keyboard shortcut caps, uppercase section kickers |

Scale all sizes respectfully with Windows text-scaling accessibility settings.

---

## 4. Adaptive Layered Frosted Glass & Blur Recipe

Orbit uses a layered frosted-glass recipe tuned for legibility and low GPU cost on Windows.

### Standard recipe (AC power, normal motion & contrast)
1. **Clip shape:** `ClipRRect` matching the surface corner radius token.
2. **Blur layer:** `BackdropFilter` with `ImageFilter.blur(sigmaX: 16–24, sigmaY: 16–24)` (use `16` for compact widget cards, `20–24` for the top-edge island and modal sheets).
3. **Surface tint:** semi-transparent obsidian fill (`bg.surfaceTint`, `#161B24` @ `72%`) plus optional calibrated scrim (`bg.scrim`) underneath when placed over animated/live media.
4. **Outer hairline border:** `1px` solid `border.hairline` (`#FFFFFF` @ `10%`).
5. **Inner top highlight sheen:** subtle `1px` horizontal gradient along the top inner edge (`#FFFFFF` @ `12%` fading to `0%` at ends).

### Automatic power & accessibility fallback matrix
| System / User State | Blur Strategy | Surface Fill | Motion / Backdrop |
|---|---|---|---|
| **AC / Charging (default)** | Medium blur (`sigma 16–24`) | `bg.surfaceTint` (`72%`) | Floating Paths / live wallpaper active |
| **On Battery (power policy)** | Low blur (`sigma 4–8`) or disabled | Elevated semi-opaque obsidian (`#0F131A` @ `94%`) | Live wallpaper & Floating Paths paused to static frame |
| **Low Battery Threshold** | Disabled (`sigma 0`) | Solid opaque `bg.elevated` (`#0F131A`) | All background animation stopped |
| **Windows Reduced Motion** | Low blur (`sigma 4–8`) or user pref | `bg.elevated` (`94%`) | Instant transitions; static painted Floating Paths |
| **Windows High Contrast** | Disabled (`sigma 0`) | Solid `SystemColors.window` | Solid borders, zero decorative translucency |

---

## 5. Magnetic Grid & Smooth Drag Motion Physics

Dashboard overlay and Full-Screen Mode widgets support direct manipulation with predictable physics:

### Drag & resize behavior
- **Magnetic grid:** Free dragging with subtle `8px` grid snap guides appearing only during drag/resize. Guides fade in softly when near an edge or neighboring widget alignment axis.
- **Drag lift:** Lifting a widget applies a light scale (`1.0 → 1.02`), upgrades border alpha (`10% → 18%`), and adds a soft obsidian shadow bloom. Do not accidentally trigger inner buttons while initiating a drag (use a dedicated drag handle or explicit drag region).
- **Drop settle:** Releasing snaps to the `8px` grid (or nearest magnetic guide) using a crisp damped spring settle with minimal overshoot.
- **Resize handles:** Corner and edge handles appear subtly on hover/focus, clamping smoothly to each widget's `minWidth`/`minHeight` and `maxWidth`/`maxHeight` so controls never clip.

### Motion tokens (proposed baseline)
| Token | Duration / Physics | Curve | Usage |
|---|---|---|---|
| `motion.fast` | `120ms` | `easeOutCubic` | Hover fills, button press, pill highlights, icon swaps |
| `motion.standard` | `200ms` | `easeOutCubic` | Top-edge pill ↔ strip expansion, drawers, tab switches |
| `motion.spatial` | `280ms` | `easeOutExpo` | Expanded strip ↔ full dashboard overlay, Full-Screen Mode enter/exit |
| `motion.springSettle` | Damped spring (`mass: 1`, `stiffness: 420`, `damping: 32`) | Physics | Widget drop settle after drag |
| `motion.dragLift` | `140ms` | `easeOutCubic` | Scale `1.0 → 1.02` and shadow bloom on drag start |
| `motion.reduced` | `0ms` (instant) | `linear` | Mandatory fallback when system reduced-motion is enabled |

### Flutter performance rules
- Wrap every widget card in a `RepaintBoundary` so updating one widget (e.g., CPU graph or timer tick) does not repaint the whole workspace.
- **Never animate `BackdropFilter` sigma every frame.** Keep blur sigma constant per tier (AC vs battery) and animate opacity/transform/clip rect instead.
- Isolate active drag transforms (`Transform.translate` / `Transform.scale`) from widget content trees to avoid rebuilding expensive child widgets during pointer moves.

---

## 6. Floating Paths Background (Flutter Translation)

Orbit translates the visual language of 21st.dev's `@bundui/components/floating-paths` into a native **Flutter `CustomPainter` + `AnimationController`** backdrop.

> **Architecture boundary:** Orbit's Windows client is **Flutter + Dart** (see `AGENTS.md`). We do **NOT** add React, Tailwind CSS, Framer Motion, or shadcn/ui to this repository. Any standalone React/shadcn version would belong only in a separate external web marketing preview and is out of scope for the Orbit Windows repo.

### Faithful Flutter technical specification
- **Component structure:**
  - `FloatingPathsBackground` (`StatefulWidget`) owning an `AnimationController` (or paused static mode when on battery/reduced-motion) and wrapping a `RepaintBoundary` + `CustomPaint`.
  - `_FloatingPathsPainter` (`CustomPainter`) rendering two mirrored layers (`position = 1` and `position = -1`) inside a `696 × 316` logical coordinate box scaled to fill/cover the canvas cleanly.
- **Path geometry:**
  - Generate `36` cubic Bézier paths (`i = 0..35`) per layer (`position ∈ {1, -1}`), translating the reference formula directly:
    - Start: `M (-(380 - i * 5 * position)) (-(189 + i * 6))`
    - Segment 1: `C (-(380 - i * 5 * position)) (-(189 + i * 6)) (-(312 - i * 5 * position)) (216 - i * 6) (152 - i * 5 * position) (343 - i * 6)`
    - Segment 2: `C (616 - i * 5 * position) (470 - i * 6) (684 - i * 5 * position) (875 - i * 6) (684 - i * 5 * position) (875 - i * 6)`
  - Map the `696 × 316` viewBox into the available widget `Size` using uniform cover/scale matrix transformation in `paint()`.
- **Stroke & dark-obsidian opacity calibration:**
  - Stroke width: `0.5 + i * 0.03` (logical pixels), crisp round caps, `PaintingStyle.stroke`, color `#FFFFFF` (or subtle cool slate-white `#E2E8F0`).
  - Reference opacity formula: `0.1 + i * 0.03`. **Calibration for Dark Obsidian Glass:** clamp and attenuate alpha cleanly (e.g., `(0.1 + i * 0.03).clamp(0.0, 0.32)` on Full-Screen Mode and lower `× 0.55` behind the dashboard overlay) so lines remain refined and never wash out widget contrast.
- **Deterministic animation (no rebuild jitter):**
  - Do **NOT** call unseeded `Random()` inside `build()` or `paint()`.
  - Precompute per-path deterministic durations in the `20–30s` range using a fixed seed (or index hash) so each path loops smoothly and consistently without jumping on widget rebuilds.
  - Use a linear repeating `AnimationController` with `PathMetric.extractPath(...)` to animate the traveling visible segment (`pathLength` + wrapped `pathOffset`) along each cached `Path` object.
  - Cache constructed `Path` and `PathMetric` objects whenever `Size` or `position` has not changed.

### Placement & power/accessibility lifecycle
- **Orbit Full-Screen Mode:** default animated backdrop behind the user-customizable workspace (swappable with user-selected static or live wallpaper).
- **Dashboard overlay:** subtle, attenuated low-opacity layer behind widget cards.
- **Battery / low-battery / reduced-motion:** automatically **pause** the `AnimationController` and render a single crisp static frame at zero idle frame cost. Resume cleanly when AC power returns and policy permits.

---

## 7. Top-Edge Widget Access Form Factor — Floating Pill Island

Orbit's top-edge entry point uses a **Floating Pill Island** (Dynamic Island-inspired) centered at the top edge of the primary display (multi-monitor placement policy remains an open decision in [spec.md](spec.md)).

```mermaid
stateDiagram-v2
    [*] --> CollapsedPill
    CollapsedPill --> ExpandedStrip: Hover / click / hotkey
    ExpandedStrip --> CollapsedPill: Leave / collapse
    ExpandedStrip --> FullDashboard: Expand / dashboard action
    FullDashboard --> ExpandedStrip: Collapse to strip
    FullDashboard --> CollapsedPill: Dismiss / Escape
    CollapsedPill --> HiddenFullscreen: 3rd-party fullscreen detected
    ExpandedStrip --> HiddenFullscreen: 3rd-party fullscreen detected
    FullDashboard --> HiddenFullscreen: 3rd-party fullscreen detected
    HiddenFullscreen --> CollapsedPill: 3rd-party fullscreen exited
```

### Form-factor stages
1. **Hidden (3rd-party fullscreen):** Completely hidden when another app/game occupies fullscreen. Does **not** hide Orbit's own user-launched Full-Screen Mode.
2. **Collapsed Pill:** Compact centered obsidian glass capsule at the top edge with minimal quiet cues (e.g., active focus timer tick, voice mic readiness dot, or subtle Antigravity/`/swarm` working dot).
3. **Expanded Quick-Access Strip:** Smoothly widens into a horizontal capsule strip exposing compact glanceable widgets: computer stats (CPU/RAM/GPU where available), music/media controls, voice mic trigger, and Antigravity / Claude Code / `/swarm` status pills.
4. **Full Dashboard Overlay:** Expands smoothly into the customizable multi-widget workspace supporting the magnetic `8px` grid, drag/resize, layouts, and widget settings.

Keyboard shortcut and system tray actions must always mirror hover interactions so hover is never the only way to operate Orbit.

---

## 8. Iconography, Spacing, Radii & Component Anatomy

### Iconography
- Use crisp monochrome line icons with consistent stroke weight (e.g., `1.5px–1.75px` optical stroke), such as `lucide_icons` or an equivalent Flutter vector icon pack (**exact package name and version must be confirmed in `pubspec.yaml` before implementation**).
- Reserve brand/status fills exclusively for semantic status dots/badges (`Done`, `Working`, `Paused`, `Error`, `Idle`/`Unknown`).

### Spacing scale (`4px` base)
`4px` (tight) · `8px` (compact / magnetic grid base) · `12px` (intra-card gap) · `16px` (standard card padding) · `20px` (panel padding) · `24px` (section gap) · `32px` (Full-Screen Mode outer margin)

### Corner radii scale
- `radius.xs` (`6px`): keyboard caps, micro badges, compact inputs
- `radius.sm` (`10px`): buttons, dropdown items, nested sub-cards
- `radius.md` (`14px`): standard widget cards
- `radius.lg` (`18px`): dashboard panel container, modal dialogs
- `radius.pill` (`999px`): floating pill island, status pills, quick-action chips

### Core component anatomy & state specs
All detailed functional behavior and edge-case requirements live in [docs/04-UI-UX-SPECIFICATION.md](docs/04-UI-UX-SPECIFICATION.md). Visual standards per surface:

- **Widget card anatomy:** optional compact header (monochrome icon + `type.h3` title + drag handle + hover-revealed config button) → body content → optional footer status line. Must visually handle `loading` (subtle shimmer/static bar on reduced-motion), `empty` (icon + concise action CTA), `error`, `offline`, `permission-denied`, and `unavailable`.
- **Voice Control modal:** centered obsidian glass sheet with distinct visual states: `Idle`, `Listening` (cyan/blue active ring + live timer + Stop/Cancel), `Transcribing`, `Review / Confirm Prompt` (`JetBrains Mono` editable transcript, target IDE selector or allowlisted action summary), `Error / Permission Denied`, and `Mic Unavailable`.
- **Agentic Mode (`Antigravity`, `Claude Code`, `/swarm`):** compact glass status pills pairing icon + semantic glyph + label (`Working`, `Done`, `Idle`, `Error`, `Unknown`). Multi-agent `/swarm` badge uses a distinct cluster glyph so it reads immediately alongside single-IDE status. IDE-detection banner uses a subtle top-aligned amber/slate strip with Activate / Dismiss actions.
- **Live Wallpaper power badge:** compact amber pill (`Paused — On Battery` / `Paused — Low Battery`) or slate pill (`Static Fallback` / `Unavailable`) in wallpaper settings and optionally on the Full-Screen Mode corner edge.
- **AI Approval dialog:** L4 high-contrast modal clearly showing proposed tool name, resolved target/path/URL, exact parameters, data-change/capture warning, and explicit **Approve** vs **Reject** buttons (never disguised as "Continue").
- **13 Approved Windows widgets:** Window snap zone picker, quick-launch profile cards, virtual desktop pill switcher, Focus Assist / DND toggle, display brightness & night-light sliders, ambient focus audio mixer, idle/break/hydration nudge card, opted-in local Git repo status widget (explicit opt-in empty state), read-only localhost port monitor, network throughput/VPN indicator, local-only smart clipboard transforms (explicit **Local-only** tag), global hotkey profile editor (inline conflict/collision highlight), and Windows high-contrast/reduced-motion status sync.

---

## 9. Design-to-Code Workflow (Flutter)

Before implementing or modifying any Flutter UI screen or widget:
1. **Read tokens first:** Centralize colors, typography, spacing, radii, glass blur tiers, and motion curves in `apps/windows/lib/core/theme/` (single source of truth; zero hard-coded hex values inside individual widgets).
2. **Respect architecture boundaries:** Keep widgets separate from persistence, networking, and Windows native calls (per [docs/03-FLUTTER-APPLICATION.md](docs/03-FLUTTER-APPLICATION.md)).
3. **Check every required state:** Implement `loading`, `empty`, `error`, `offline`, `permission-denied`, and `unavailable` states honestly — never fabricate hardware, battery, Git, VPN, or IDE/`/swarm` readings.
4. **Apply performance guards:** Add `RepaintBoundary` per widget card, use `FontFeature.tabularFigures()` on live numbers, never animate `BackdropFilter` sigma per frame, and pause `FloatingPathsBackground` on battery/reduced-motion.
5. **Run accessibility gates:** Verify WCAG AA text contrast over scrim + animated backdrops, keyboard navigation & visible focus rings, screen-reader semantic labels, non-color status pairings, Windows High-Contrast override rendering, and reduced-motion (`0ms`) transitions.
