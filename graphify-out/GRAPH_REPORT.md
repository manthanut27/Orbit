# Graph Report - Orbit  (2026-12-26)

## Corpus Check
- 128 files · ~105,554 words
- Verdict: corpus is large enough that graph structure adds value.
- Unclassified: 14 file(s) not represented in the graph (top: (none) 5, .example 1, .http 1)

## Summary
- 2112 nodes · 3274 edges · 88 communities (74 shown, 14 thin omitted)
- Extraction: 99% EXTRACTED · 1% INFERRED · 0% AMBIGUOUS · INFERRED: 31 edges (avg confidence: 0.88)
- Token cost: 0 input · 0 output

## Community Hubs (Navigation)
- Win32 Native Bridge
- Windows Bridge Contracts
- Obsidian Glass Tokens
- Mock Native Bridge
- Overlay Shell & Bento Grid
- Local Dev Utilities UI
- IPv4/IPv6 Port & Git Probe
- Wallpaper Picker Sheet
- Riverpod App Providers
- Full-Screen Workspace
- Offline Sync Engine
- Floating Paths Backdrop
- Backend Routes & DB
- Backend Orbit Feature Schemas
- Wallpaper Validation & Control
- Encrypted SQLite Cache
- Spotify API Service
- Backend Error Handling
- Windows Credential Storage
- Spotify Widget & Art
- Draggable Widget Frame
- Productivity Providers
- Allowlisted Desktop Tools
- Tasks, Focus & Notes UI
- Agentic Mode Hub
- Module 25
- Module 26
- Module 27
- Module 28
- Module 29
- Module 30
- Module 31
- Module 32
- Module 33
- Module 34
- Module 35
- Module 36
- Module 37
- Module 38
- Module 39
- Module 40
- Module 41
- Module 42
- Module 43
- Module 44
- Module 45
- Module 46
- Module 47
- Module 48
- Module 49
- Module 50
- Module 51
- Module 52
- Module 53
- Module 54
- Module 55
- Module 56
- Module 57
- Module 58
- Module 59
- Module 60
- Module 61
- Module 62
- Module 63
- Module 64
- Module 65
- Module 66
- Module 67
- Module 68
- Module 69
- Module 70
- Module 71
- Module 72
- Module 74
- Module 75
- Module 76
- Module 77
- Module 78
- Module 79
- Module 80
- Module 81
- Module 82
- Module 83
- Module 84

## God Nodes (most connected - your core abstractions)
1. `_` - 53 edges
2. `handleDbError()` - 38 edges
3. `assertFound()` - 32 edges
4. `localDbProvider` - 32 edges
5. `getNextCursor()` - 31 edges
6. `buildApp()` - 28 edges
7. `syncProvider` - 26 edges
8. `fastify` - 25 edges
9. `zod` - 25 edges
10. `fastify-type-provider-zod` - 23 edges

## Surprising Connections (you probably didn't know these)
- `Dependabot Configuration` --references--> `orbit_windows Pubspec Manifest`  [INFERRED]
  .github/dependabot.yml → apps/windows/pubspec.yaml
- `CI Windows Workflow` --references--> `orbit_windows Pubspec Manifest`  [INFERRED]
  .github/workflows/ci-windows.yml → apps/windows/pubspec.yaml
- `Dependabot Configuration` --references--> `Fastify Modular Monolith Backend`  [INFERRED]
  .github/dependabot.yml → apps/backend/README.md
- `Build, Package & Release (Windows) Job` --references--> `orbit_windows Pubspec Manifest`  [INFERRED]
  .github/workflows/cd-release.yml → apps/windows/pubspec.yaml
- `Deploy Backend (Render) Job` --conceptually_related_to--> `Render Web Service (orbit-backend)`  [INFERRED]
  .github/workflows/cd-release.yml → render.yaml

## Import Cycles
- None detected.

## Hyperedges (group relationships)
- **Orbit CI/CD Pipelines (Backend, Supabase, Windows, Release)** — github_workflows_ci_backend_workflow, github_workflows_ci_supabase_workflow, github_workflows_ci_windows_workflow, github_workflows_cd_release_workflow [EXTRACTED 1.00]
- **Windows Flutter Native CMake Build Graph** — apps_windows_pubspec_manifest, apps_windows_windows_cmakelists_project, apps_windows_windows_flutter_cmakelists_config, apps_windows_windows_runner_cmakelists_target [EXTRACTED 1.00]
- **Orbit Specification, Rules & Status Governance** — readme_orbit_documentation, agents_doc, status_audit_doc [EXTRACTED 1.00]
- **Voice & AI Approval-Gated Execution Pipeline** — spec_voice_control, docs_08_windows_native_integration_stt_boundary, docs_07_ai_architecture_allowlisted_tools, docs_07_ai_architecture_approval_lifecycle, docs_04_ui_ux_specification_ai_approval_ux [EXTRACTED 1.00]
- **Orbit Offline-First Sync Architecture** — docs_02_system_architecture_windows_client, docs_05_database_architecture_local_sqlite, docs_09_offline_sync_outbox, docs_02_system_architecture_fastify_backend, docs_02_system_architecture_supabase [EXTRACTED 1.00]
- **Power-Aware Live Wallpaper & Full-Screen Mode** — spec_fullscreen_mode, spec_live_wallpaper, docs_08_windows_native_integration_power_api, docs_08_windows_native_integration_hwnd_pid_check, design_adaptive_frosted_glass [EXTRACTED 1.00]

## Communities (88 total, 14 thin omitted)

### Community 0 - "Win32 Native Bridge"
Cohesion: 0.02
Nodes (112): _addCounter, _applyWindowCornerRegion, applyWindowSnapPreset, _appModelSystemAppDataPath, _appRegName, _blockedExecutableNames, cancelVoiceCapture, captureScreenshot (+104 more)

### Community 1 - "Windows Bridge Contracts"
Cohesion: 0.02
Nodes (104): appliedBounds, applyWindowSnapPreset, batteryPercent, brightnessAvailable, brightnessPercent, cancelVoiceCapture, capturedAt, captureScreenshot (+96 more)

### Community 2 - "Obsidian Glass Tokens"
Cohesion: 0.02
Nodes (79): accentBright, accentDanger, accentPrimary, accentSubtle, accentSuccess, accentWarning, bgCanvas, bgCard (+71 more)

### Community 3 - "Mock Native Bridge"
Cohesion: 0.03
Nodes (71): allowVirtualDesktopSwitch, applyWindowSnapPreset, cancelVoiceCapture, captureScreenshot, checkMicrophoneAvailability, checkThirdPartyFullscreen, clipboardText, currentMode (+63 more)

### Community 4 - "Overlay Shell & Bento Grid"
Cohesion: 0.03
Nodes (63): _addGitRepo, animateBackdrop, _applyStripRoundRectRgn, base, _BentoItemSpec, _cachedMonitor, child, clamp (+55 more)

### Community 5 - "Local Dev Utilities UI"
Cohesion: 0.03
Nodes (61): ahead, alias, applyLocalClipboardTransform, behind, branch, build, changedFileCount, ClipboardTransformResult (+53 more)

### Community 6 - "IPv4/IPv6 Port & Git Probe"
Cohesion: 0.03
Nodes (55): aDev, _afInet, _afInet6, allZeroPrefix10, appData, b1, b2, b3 (+47 more)

### Community 7 - "Wallpaper Picker Sheet"
Cohesion: 0.04
Nodes (46): _applyPath, _browseFile, _busy, comdlg, createState, _currentPower, dispose, dwReserved (+38 more)

### Community 8 - "Riverpod App Providers"
Cohesion: 0.04
Nodes (47): AccessibilityOverrides, AccessibilityOverridesNotifier, addTask, applyFullscreenCheck, bookmarksProvider, conflicts, copyWith, createLayout (+39 more)

### Community 9 - "Full-Screen Workspace"
Cohesion: 0.04
Nodes (39): activeColor, animateBackdrop, _buildAgenticSummary, _buildFocusTimer, child, createState, _detectEditorRepos, dispose (+31 more)

### Community 10 - "Offline Sync Engine"
Cohesion: 0.04
Nodes (47): _api, baseSeconds, baseTs, bounded, classifySyncError, computeSyncBackoffDelay, conflicts, _db (+39 more)

### Community 11 - "Floating Paths Backdrop"
Cohesion: 0.04
Nodes (39): animate, build, buildPaths, _controller, createState, didChangeDependencies, didUpdateWidget, dispose (+31 more)

### Community 12 - "Backend Routes & DB"
Cohesion: 0.15
Nodes (31): bookmarkSchema, httpUrlSchema, AnalyticsSummary, computeAnalyticsSummary(), focusSessionSchema, sessionStatusSchema, sessionTypeSchema, habitEntrySchema (+23 more)

### Community 13 - "Backend Orbit Feature Schemas"
Cohesion: 0.06
Nodes (41): agenticWorkflowDefinitionSchema, agenticWorkflowSchema, agenticWorkflowStepSchema, ambientAudioPresetSchema, ambientTrackMixSchema, createAgenticWorkflowSchema, createAmbientAudioPresetSchema, createHotkeyProfileSchema (+33 more)

### Community 14 - "Wallpaper Validation & Control"
Cohesion: 0.05
Nodes (41): _, allowedImageExtensions, allowedVideoExtensions, blockedExecutableExtensions, build, clearToStatic, copyWith, errorMessage (+33 more)

### Community 15 - "Encrypted SQLite Cache"
Cohesion: 0.05
Nodes (36): addClipboardEntry, attemptCount, baseUpdatedAt, clearClipboardHistory, close, countPendingOutbox, createdAt, _db (+28 more)

### Community 16 - "Spotify API Service"
Cohesion: 0.05
Nodes (37): accessToken, album, albumArtUrl, artist, _baseUrl, data, durationMs, expiresIn (+29 more)

### Community 17 - "Backend Error Handling"
Cohesion: 0.09
Nodes (28): AppError, ErrorCode, formatErrorEnvelope(), REDACTED_LOG_PATHS, redactSensitiveDetails(), AuthenticatedUser, createAuthPreHandler(), extractBearerToken() (+20 more)

### Community 18 - "Windows Credential Storage"
Cohesion: 0.06
Nodes (27): _dbKey, _dbKeyTarget, _deleteCredential, deleteGeminiApiKey, deleteSpotifyAccessToken, _geminiKey, _geminiKeyTarget, getGeminiApiKey (+19 more)

### Community 19 - "Spotify Widget & Art"
Cohesion: 0.06
Nodes (32): SpotifyApiClient, SpotifyTrackSnapshot, borderRadius, _buildDisconnectedView, _buildNowPlaying, _buildPlaylists, _buildSmtcNowPlaying, _clientId (+24 more)

### Community 20 - "Draggable Widget Frame"
Cohesion: 0.06
Nodes (30): WidgetPlacement, build, child, clampSize, createState, _handleDragEnd, _handleDragStart, _handleDragUpdate (+22 more)

### Community 21 - "Productivity Providers"
Cohesion: 0.12
Nodes (31): addBookmark, addHabit, addReminder, addShortcut, AppearanceNotifier, BookmarksNotifier, captureIfNew, clear (+23 more)

### Community 22 - "Allowlisted Desktop Tools"
Cohesion: 0.06
Nodes (30): _api, approved, arguments, _blockedExecutables, buildWhatsappSendUri, _controlChars, data, DesktopActionExecutor (+22 more)

### Community 23 - "Tasks, Focus & Notes UI"
Cohesion: 0.08
Nodes (25): notesProvider, build, createState, _ctrl, dispose, FocusWidget, _FocusWidgetState, _format (+17 more)

### Community 24 - "Agentic Mode Hub"
Cohesion: 0.07
Nodes (26): AgenticWorkflow, AgenticWorkflowStep, _bannerDismissed, build, createState, detectedIdes, _enabled, id (+18 more)

### Community 25 - "Module 25"
Cohesion: 0.08
Nodes (24): album, artist, available, build, _channel, fromMap, getCurrentMedia, hasTrack (+16 more)

### Community 26 - "Module 26"
Cohesion: 0.14
Nodes (24): accessibilityOverridesProvider, ActiveLayoutIdNotifier, activeLayoutIdProvider, build, detectedIdesProvider, editGridProvider, layoutModeProvider, layoutsProvider (+16 more)

### Community 27 - "Module 27"
Cohesion: 0.08
Nodes (20): _AiMessage, _AiMessageKind, _appendMessage, _bubbleBorder, _bubbleFill, createState, dispose, kind (+12 more)

### Community 28 - "Module 28"
Cohesion: 0.31
Nodes (23): buildApp(), assertFound(), getNextCursor(), handleDbError(), createSupabaseFactory(), registerAgenticRoutes(), registerAmbientAudioPresetRoutes(), registerBookmarkRoutes() (+15 more)

### Community 29 - "Module 29"
Cohesion: 0.09
Nodes (17): blurSigma, borderColor, borderRadius, borderWidth, boxShadow, build, child, fillColor (+9 more)

### Community 30 - "Module 30"
Cohesion: 0.12
Nodes (22): Orbit Backend API README, Fastify Modular Monolith Backend, Flutter Analysis Options (flutter_lints), orbit_windows Pubspec Manifest, sqlite3mc Native Encryption Hook, Orbit Windows Desktop README, Windows Native Assets Install Step, Windows Top-Level CMake Project (orbit_windows) (+14 more)

### Community 32 - "Module 32"
Cohesion: 0.10
Nodes (20): activePreset, AmbientMixerNotifier, ambientMixerProvider, AmbientMixerState, AmbientMixerWidget, AmbientTrack, applyPreset, build (+12 more)

### Community 33 - "Module 33"
Cohesion: 0.15
Nodes (12): BuildAppOptions, Env, envSchema, parseEnv(), SupabaseFactory, main(), createMockSupabaseFactory(), InMemorySupabaseStore (+4 more)

### Community 34 - "Module 34"
Cohesion: 0.14
Nodes (19): apiClientProvider, appearanceOpacityProvider, geminiServiceProvider, hotkeyProfilesProvider, tasksProvider, TasksWidget, _TasksWidgetState, AiCompanionWidget (+11 more)

### Community 35 - "Module 35"
Cohesion: 0.10
Nodes (18): OrbitStatusTone, build, createState, _destination, dispose, errorMessage, initialDestination, initialState (+10 more)

### Community 36 - "Module 36"
Cohesion: 0.11
Nodes (18): compilerOptions, declaration, esModuleInterop, forceConsistentCasingInFileNames, lib, module, moduleResolution, noImplicitOverride (+10 more)

### Community 37 - "Module 37"
Cohesion: 0.13
Nodes (8): SmtcBridge, action_queue_, channel_, queue_mutex_, running_, snapshot_, snapshot_mutex_, worker_

### Community 38 - "Module 38"
Cohesion: 0.11
Nodes (16): description, engines, node, name, private, type, version, @fastify/cors (+8 more)

### Community 39 - "Module 39"
Cohesion: 0.16
Nodes (18): clipboardHistoryProvider, nativeBridgeProvider, orbitShellModeProvider, OverlayModeNotifier, overlayModeProvider, setMode, shortcutsProvider, build (+10 more)

### Community 40 - "Module 40"
Cohesion: 0.11
Nodes (17): OrbitGlassSurface, _StatusChip, _GitRepoRow, GitRepoStatusWidget, LocalhostPortMonitorWidget, _LocalOnlyBadge, NetworkVpnWidget, _StatusPill (+9 more)

### Community 41 - "Module 41"
Cohesion: 0.12
Nodes (12): declaredTools, GeminiService, GeminiTurnResponse, _http, model, proposedAction, redactApiKey, sanitized (+4 more)

### Community 42 - "Module 42"
Cohesion: 0.12
Nodes (9): appTrayIcon, appTrayMenu, dbKey, enableNativePolling, initializeOverlay, localDb, main, nativeBridge (+1 more)

### Community 43 - "Module 43"
Cohesion: 0.19
Nodes (5): Scale(), Win32Window::Win32Window(), WindowClassRegistrar, class_registered_, instance_

### Community 44 - "Module 44"
Cohesion: 0.12
Nodes (11): createState, _ctrlForHotkey, dispose, _emailCtrl, _geminiKeyCtrl, _hasGeminiKey, _hotkeyCtrls, initState (+3 more)

### Community 46 - "Module 46"
Cohesion: 0.13
Nodes (10): AccessTokenProvider, baseUrl, delete, _http, OrbitApiClient, patch, post, put (+2 more)

### Community 47 - "Module 47"
Cohesion: 0.13
Nodes (11): action, ActionApprovalDialog, build, _DetailRow, icon, label, mono, requestApproval (+3 more)

### Community 49 - "Module 49"
Cohesion: 0.18
Nodes (5): RegisterPlugins(), Win32Window, child_content_, quit_on_close_, window_handle_

### Community 50 - "Module 50"
Cohesion: 0.18
Nodes (4): wWinMain(), CreateAndAttachConsole(), GetCommandLineArguments(), Utf8FromUtf16()

### Community 51 - "Module 51"
Cohesion: 0.22
Nodes (3): HStringToUtf8(), SmtcBridge::SmtcBridge(), WideToUtf8()

### Community 52 - "Module 52"
Cohesion: 0.15
Nodes (10): Finite Allowlist of Typed Desktop Tools, 07 AI Architecture, Antigravity /swarm Status Indicator Contract, Local-Only Native Utilities (Git, Ports, Network, DDC/CI, Hotkeys), 08 Windows Native Integration, Windows Power Status API (GetSystemPowerStatus / WM_POWERBROADCAST), Microphone Capture & STT Native Boundary, 10 Security and Privacy Specification (+2 more)

### Community 53 - "Module 53"
Cohesion: 0.24
Nodes (13): focusAssistStateProvider, powerStatusProvider, virtualDesktopStateProvider, windowSnapPresetsProvider, build, FullscreenWorkspace, _FullscreenWorkspaceState, _restoreWallpaperOnce (+5 more)

### Community 54 - "Module 54"
Cohesion: 0.17
Nodes (11): Adaptive Frosted Glass & Blur Fallback Matrix, Obsidian Color Tokens & Semantic Status Palette, Windows High-Contrast Override Mapping, Magnetic 8px Grid & Drag Motion Physics, Dark Obsidian Glass Design System, Inter + JetBrains Mono Typography System, GitHub Actions CI/CD Workflows & Dependabot, 11 Deployment and Operations (+3 more)

### Community 55 - "Module 55"
Cohesion: 0.18
Nodes (9): AGENTS.md Coding Agent Instructions, Phased Implementation Task List (Phases 1-9), Sequential Migration Filename Check, RLS Enabled Check for CREATE TABLE, Supabase Secret Pattern Scan, CI Supabase Workflow, Orbit Architecture Overview, Orbit Project Documentation (README) (+1 more)

### Community 56 - "Module 56"
Cohesion: 0.21
Nodes (11): CONFLICT_CHECKED_ENTITIES, ENTITY_TABLE_MAP, hasConflict(), registerSyncRoutes(), sanitizeSyncPayload(), SOFT_DELETE_ENTITIES, SyncEntityType, syncEntityTypeSchema (+3 more)

### Community 58 - "Module 58"
Cohesion: 0.18
Nodes (10): FloatingPathsBackground CustomPainter, Floating Pill Island State Machine, 01 Software Requirements Specification, Functional Requirements FR-001 to FR-042, HWND + PID Orbit Self-Exclusion Check, Orbit Full-Screen Mode, Orbit Product Specification, Third-Party Fullscreen Suppression (+2 more)

### Community 59 - "Module 59"
Cohesion: 0.20
Nodes (3): main, main, _wrap

### Community 60 - "Module 60"
Cohesion: 0.18
Nodes (11): dependencies, dotenv, fastify, @fastify/cors, @fastify/helmet, @fastify/rate-limit, @fastify/swagger, @fastify/swagger-ui (+3 more)

### Community 61 - "Module 61"
Cohesion: 0.18
Nodes (4): SystemMetricsSnapshot, main, readSystemMetrics, _snapshot

### Community 62 - "Module 62"
Cohesion: 0.20
Nodes (8): SmtcSnapshot, album, artist, available, is_playing, source_app, thumbnail, title

### Community 63 - "Module 63"
Cohesion: 0.22
Nodes (10): secureStorageProvider, _loadState, disconnect, _loadStoredToken, nextTrack, previousTrack, spotifyApiClientProvider, SpotifyNotifier (+2 more)

### Community 64 - "Module 64"
Cohesion: 0.27
Nodes (8): AgenticModeHub, _AgenticModeHubState, DraggableResizableWidgetFrame, _DraggableResizableWidgetFrameState, SmartClipboardTransformsWidget, _SmartClipboardTransformsWidgetState, VoiceControlSheet, _VoiceControlSheetState

### Community 68 - "Module 68"
Cohesion: 0.22
Nodes (4): FlutterWindow, flutter_controller_, project_, smtc_bridge_

### Community 69 - "Module 69"
Cohesion: 0.28
Nodes (8): 02 System Architecture, Fastify Backend on Render, Supabase (PostgreSQL, Auth, Storage, Realtime), Windows Desktop Client (Flutter + Dart), 03 Flutter Application Architecture, Riverpod State Layers (UI, Domain, Persistence, Network, Platform), Flutter Service & Native Adapter Interfaces, Widget Host & Schema Versioning

### Community 70 - "Module 70"
Cohesion: 0.22
Nodes (6): Supabase PostgreSQL Entity Model, 05 Database Architecture, Encrypted Local SQLite Cache & Outbox, Read-Only widget_catalog Registry, 09 Offline Cache and Synchronization, Transactional Sync Outbox & Bounded Backoff

### Community 71 - "Module 71"
Cohesion: 0.25
Nodes (5): code, message, OrbitError, statusCode, toString

### Community 72 - "Module 72"
Cohesion: 0.25
Nodes (4): MockWindowsNativeBridge, bridge, main, _StubMetricsBridge

### Community 74 - "Module 74"
Cohesion: 0.29
Nodes (7): scripts, build, dev, start, test, test:watch, typecheck

### Community 75 - "Module 75"
Cohesion: 0.29
Nodes (5): AppConfig, backendBaseUrl, defaultGeminiModel, supabaseAnonKey, supabaseUrl

### Community 76 - "Module 76"
Cohesion: 0.33
Nodes (5): _MibTcp6RowOwnerPid, _MibTcpRowOwnerPid, _PdhFmtCounterValueDouble, _PdhFmtCounterValueItemDouble, _ProcessEntry32W

### Community 77 - "Module 77"
Cohesion: 0.33
Nodes (6): Agentic Mode Hub & IDE/swarm Status UX, AI Action Approval Dialog UX, 13 Approved Windows Utility & Accessibility Widgets, 04 UI/UX Design Specification, Voice Control Modal UI States, Live Wallpaper Playback & Power States

### Community 78 - "Module 78"
Cohesion: 0.40
Nodes (5): devDependencies, tsx, @types/node, typescript, vitest

### Community 79 - "Module 79"
Cohesion: 0.40
Nodes (4): 06 Backend Architecture, Backend-Managed Web Research Service, Fastify /v1 REST Endpoint Families, Gemini BYO Key Integration

### Community 80 - "Module 80"
Cohesion: 0.50
Nodes (3): Point, x, y

### Community 81 - "Module 81"
Cohesion: 0.50
Nodes (3): Size, height, width

## Knowledge Gaps
- **1230 isolated node(s):** `@types/node`, `tsx`, `typescript`, `LayoutMode`, `HotkeyBindingState` (+1225 more)
  These have ≤1 connection - possible missing edges or undocumented components. (Counts symbols only; 1479 node(s) total have ≤1 connection when file, concept and rationale nodes are included.)
- **14 thin communities (<3 nodes) omitted from report** — run `graphify query` to explore isolated nodes.

## Suggested Questions
_Questions this graph is uniquely positioned to answer:_

- **Why does `_` connect `Wallpaper Validation & Control` to `Module 65`, `Floating Paths Backdrop`, `Module 44`, `Module 75`, `Module 82`, `Module 53`, `Module 25`, `Module 61`, `Module 57`?**
  _High betweenness centrality (0.033) - this node is a cross-community bridge._
- **What connects `@types/node`, `tsx`, `typescript` to the rest of the system?**
  _1230 weakly-connected nodes found - possible documentation gaps or missing edges._
- **Should `Win32 Native Bridge` be split into smaller, more focused modules?**
  _Cohesion score 0.015384615384615385 - nodes in this community are weakly interconnected._
- **Why does `SystemMetricsSnapshot` connect `Module 61` to `Riverpod App Providers`, `Win32 Native Bridge`, `Windows Bridge Contracts`?**
  _High betweenness centrality (0.011) - this node is a cross-community bridge._
- **Should `Windows Bridge Contracts` be split into smaller, more focused modules?**
  _Cohesion score 0.018867924528301886 - nodes in this community are weakly interconnected._
- **Why does `OrbitStatusTone` connect `Module 35` to `Full-Screen Workspace`, `Obsidian Glass Tokens`, `Overlay Shell & Bento Grid`?**
  _High betweenness centrality (0.008) - this node is a cross-community bridge._
- **Should `Obsidian Glass Tokens` be split into smaller, more focused modules?**
  _Cohesion score 0.022988505747126436 - nodes in this community are weakly interconnected._