import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../core/networking/api_client.dart';
import '../core/persistence/encrypted_db.dart';
import '../core/security/secure_storage_service.dart';
import '../features/ai/gemini_service.dart';
import '../features/sync/sync_engine.dart';
import '../platform/windows/windows_native_bridge.dart';

const _uuid = Uuid();

final secureStorageProvider = Provider<SecureStorageService>(
  (ref) => WindowsSecureStorageService(),
);

final nativeBridgeProvider = Provider<WindowsNativeBridge>(
  (ref) => throw UnimplementedError('Must be overridden in main'),
);

final localDbProvider = Provider<OrbitLocalDb>(
  (ref) => throw UnimplementedError('Must be overridden in main'),
);

final apiClientProvider = Provider<OrbitApiClient>((ref) {
  return OrbitApiClient(
    tokenProvider: () async {
      try {
        return Supabase.instance.client.auth.currentSession?.accessToken;
      } catch (_) {
        return null;
      }
    },
  );
});

final syncEngineProvider = Provider<SyncEngine>((ref) {
  return SyncEngine(
    db: ref.watch(localDbProvider),
    api: ref.watch(apiClientProvider),
  );
});

final geminiServiceProvider = Provider<GeminiService>((ref) {
  return GeminiService(secureStorage: ref.watch(secureStorageProvider));
});

// Phase 5: Top-Edge Floating Pill Island & Full-Screen Workspace state machine
enum OrbitShellMode {
  hiddenThirdPartyFullscreen,
  collapsedPill,
  expandedStrip,
  dashboardOverlay,
  fullScreenWorkspace,
}

enum LayoutMode { overlay, fullscreen }

class OverlayModeNotifier extends Notifier<OverlayMode> {
  @override
  OverlayMode build() => OverlayMode.indicator;

  Future<void> setMode(OverlayMode mode) async {
    state = mode;
    await ref.read(nativeBridgeProvider).setOverlayMode(mode);
  }
}

final overlayModeProvider = NotifierProvider<OverlayModeNotifier, OverlayMode>(
  OverlayModeNotifier.new,
);

class OrbitShellModeNotifier extends Notifier<OrbitShellMode> {
  @override
  OrbitShellMode build() => OrbitShellMode.collapsedPill;

  Future<void> setMode(OrbitShellMode mode) async {
    // Orbit's user-launched Full-Screen Mode never self-hides on 3rd-party fullscreen checks.
    if (mode == OrbitShellMode.hiddenThirdPartyFullscreen &&
        state == OrbitShellMode.fullScreenWorkspace) {
      return;
    }
    state = mode;
    final mapped = switch (mode) {
      OrbitShellMode.hiddenThirdPartyFullscreen => OverlayMode.hidden,
      OrbitShellMode.collapsedPill => OverlayMode.indicator,
      OrbitShellMode.expandedStrip => OverlayMode.strip,
      OrbitShellMode.dashboardOverlay => OverlayMode.dashboard,
      OrbitShellMode.fullScreenWorkspace => OverlayMode.fullscreen,
    };
    await ref.read(overlayModeProvider.notifier).setMode(mapped);
  }

  Future<void> applyFullscreenCheck(FullscreenCheckResult result) async {
    if (state == OrbitShellMode.fullScreenWorkspace) return;
    if (result.isThirdPartyFullscreen && !result.isSelfWindow) {
      await setMode(OrbitShellMode.hiddenThirdPartyFullscreen);
    } else if (!result.isThirdPartyFullscreen &&
        state == OrbitShellMode.hiddenThirdPartyFullscreen) {
      await setMode(OrbitShellMode.collapsedPill);
    }
  }
}

final orbitShellModeProvider =
    NotifierProvider<OrbitShellModeNotifier, OrbitShellMode>(
  OrbitShellModeNotifier.new,
);

class LayoutModeNotifier extends Notifier<LayoutMode> {
  @override
  LayoutMode build() => LayoutMode.overlay;

  void setMode(LayoutMode mode) => state = mode;
}

final layoutModeProvider = NotifierProvider<LayoutModeNotifier, LayoutMode>(
  LayoutModeNotifier.new,
);

class EditGridNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void toggle() => state = !state;
  void setEditing(bool value) => state = value;
}

final editGridProvider = NotifierProvider<EditGridNotifier, bool>(
  EditGridNotifier.new,
);

// Phase 5: Native platform status providers
final powerStatusProvider = FutureProvider<PowerStatus>(
  (ref) => ref.watch(nativeBridgeProvider).getPowerStatus(),
);

final systemMetricsProvider = FutureProvider<SystemMetricsSnapshot>(
  (ref) => ref.watch(nativeBridgeProvider).readSystemMetrics(),
);

final detectedIdesProvider = FutureProvider<List<DetectedIdeStatus>>(
  (ref) => ref.watch(nativeBridgeProvider).detectAgenticIdes(),
);

final virtualDesktopStateProvider = FutureProvider<VirtualDesktopState>(
  (ref) => ref.watch(nativeBridgeProvider).getVirtualDesktops(),
);

final focusAssistStateProvider = FutureProvider<FocusAssistState>(
  (ref) => ref.watch(nativeBridgeProvider).getFocusAssist(),
);

// Phase 5: Accessibility sync overrides (high-contrast & reduced-motion)
class AccessibilityOverrides {
  final bool highContrast;
  final bool reducedMotion;

  const AccessibilityOverrides({
    this.highContrast = false,
    this.reducedMotion = false,
  });

  AccessibilityOverrides copyWith({bool? highContrast, bool? reducedMotion}) =>
      AccessibilityOverrides(
        highContrast: highContrast ?? this.highContrast,
        reducedMotion: reducedMotion ?? this.reducedMotion,
      );
}

class AccessibilityOverridesNotifier extends Notifier<AccessibilityOverrides> {
  @override
  AccessibilityOverrides build() {
    final db = ref.read(localDbProvider);
    final hc = db.getPreference('a11y_high_contrast') == 'true';
    final rm = db.getPreference('a11y_reduced_motion') == 'true';
    return AccessibilityOverrides(highContrast: hc, reducedMotion: rm);
  }

  void setHighContrast(bool value) {
    state = state.copyWith(highContrast: value);
    ref.read(localDbProvider).setPreference('a11y_high_contrast', value.toString());
  }

  void setReducedMotion(bool value) {
    state = state.copyWith(reducedMotion: value);
    ref.read(localDbProvider).setPreference('a11y_reduced_motion', value.toString());
  }
}

final accessibilityOverridesProvider =
    NotifierProvider<AccessibilityOverridesNotifier, AccessibilityOverrides>(
  AccessibilityOverridesNotifier.new,
);

// Phase 5: Global hotkey profiles with live collision & reserved OS shortcut feedback
class HotkeyBindingState {
  final String id;
  final String label;
  final String shortcut;
  final HotkeyStatus status;
  final String? message;

  const HotkeyBindingState({
    required this.id,
    required this.label,
    required this.shortcut,
    this.status = HotkeyStatus.registered,
    this.message,
  });

  HotkeyBindingState copyWith({
    String? shortcut,
    HotkeyStatus? status,
    String? message,
  }) =>
      HotkeyBindingState(
        id: id,
        label: label,
        shortcut: shortcut ?? this.shortcut,
        status: status ?? this.status,
        message: message,
      );
}

class HotkeyProfilesNotifier extends Notifier<List<HotkeyBindingState>> {
  @override
  List<HotkeyBindingState> build() => const [
        HotkeyBindingState(
          id: 'open_orbit',
          label: 'Expand Pill / Command',
          shortcut: 'Ctrl+Space',
        ),
        HotkeyBindingState(
          id: 'voice_control',
          label: 'Voice Control',
          shortcut: 'Ctrl+Shift+V',
        ),
        HotkeyBindingState(
          id: 'fullscreen_mode',
          label: 'Full-Screen Mode',
          shortcut: 'Ctrl+Shift+F',
        ),
      ];

  Future<HotkeyRegistrationResult> updateBinding(String id, String shortcut) async {
    final trimmed = shortcut.trim();
    final result = await ref
        .read(nativeBridgeProvider)
        .registerGlobalHotkey(id: id, shortcut: trimmed);

    state = [
      for (final item in state)
        if (item.id == id)
          item.copyWith(
            shortcut: trimmed,
            status: result.status,
            message: result.message,
          )
        else
          item,
    ];
    return result;
  }
}

final hotkeyProfilesProvider =
    NotifierProvider<HotkeyProfilesNotifier, List<HotkeyBindingState>>(
  HotkeyProfilesNotifier.new,
);

// Phase 5: Window snap presets
final windowSnapPresetsProvider = Provider<List<WindowSnapPreset>>((ref) {
  return const [
    WindowSnapPreset(
      id: 'left_half',
      name: 'Left Half',
      zone: WindowSnapZone(xFraction: 0, yFraction: 0, widthFraction: 0.5, heightFraction: 1),
    ),
    WindowSnapPreset(
      id: 'right_half',
      name: 'Right Half',
      zone: WindowSnapZone(xFraction: 0.5, yFraction: 0, widthFraction: 0.5, heightFraction: 1),
    ),
    WindowSnapPreset(
      id: 'focus_center',
      name: 'Focus Center',
      zone: WindowSnapZone(xFraction: 0.15, yFraction: 0.1, widthFraction: 0.7, heightFraction: 0.8),
    ),
    WindowSnapPreset(
      id: 'top_half',
      name: 'Top Half',
      zone: WindowSnapZone(xFraction: 0, yFraction: 0, widthFraction: 1, heightFraction: 0.5),
    ),
  ];
});

// Dashboard opacity & theme state
class AppearanceNotifier extends Notifier<double> {
  @override
  double build() {
    final saved = ref.read(localDbProvider).getPreference('surface_opacity');
    return double.tryParse(saved ?? '') ?? 0.94;
  }

  void setOpacity(double value) {
    final clamped = value.clamp(0.6, 1.0);
    state = clamped;
    ref.read(localDbProvider).setPreference('surface_opacity', clamped.toStringAsFixed(2));
  }
}

final appearanceOpacityProvider = NotifierProvider<AppearanceNotifier, double>(
  AppearanceNotifier.new,
);

// Sync state
class SyncState {
  final bool syncing;
  final int pendingCount;
  final DateTime? lastSyncedAt;
  final String? lastError;
  final List<SyncConflict> conflicts;

  const SyncState({
    this.syncing = false,
    this.pendingCount = 0,
    this.lastSyncedAt,
    this.lastError,
    this.conflicts = const [],
  });
}

class SyncNotifier extends Notifier<SyncState> {
  @override
  SyncState build() {
    final pending = ref.read(localDbProvider).countPendingOutbox();
    return SyncState(pendingCount: pending);
  }

  void refreshPending() {
    state = SyncState(
      syncing: state.syncing,
      pendingCount: ref.read(localDbProvider).countPendingOutbox(),
      lastSyncedAt: state.lastSyncedAt,
      lastError: state.lastError,
      conflicts: state.conflicts,
    );
  }

  Future<void> syncNow() async {
    if (state.syncing) return;
    state = SyncState(
      syncing: true,
      pendingCount: ref.read(localDbProvider).countPendingOutbox(),
      lastSyncedAt: state.lastSyncedAt,
      conflicts: state.conflicts,
    );

    final result = await ref.read(syncEngineProvider).syncNow();
    ref.invalidate(tasksProvider);
    ref.invalidate(notesProvider);
    ref.invalidate(remindersProvider);
    ref.invalidate(habitsProvider);
    ref.invalidate(layoutsProvider);
    ref.invalidate(shortcutsProvider);
    ref.invalidate(bookmarksProvider);

    state = SyncState(
      syncing: false,
      pendingCount: ref.read(localDbProvider).countPendingOutbox(),
      lastSyncedAt: result.errorMessage == null ? result.syncedAt : state.lastSyncedAt,
      lastError: result.errorMessage,
      conflicts: result.conflicts,
    );
  }
}

final syncProvider = NotifierProvider<SyncNotifier, SyncState>(SyncNotifier.new);

// Generic offline-first entity notifier helper
class TasksNotifier extends Notifier<List<Map<String, dynamic>>> {
  @override
  List<Map<String, dynamic>> build() => ref.read(localDbProvider).listEntities('task');

  void addTask(String title, {String priority = 'medium', String? dueAt}) {
    final id = _uuid.v4();
    ref.read(localDbProvider).writeEntityAndEnqueue(
      entityType: 'task',
      entityId: id,
      operation: 'upsert',
      entityData: {
        'id': id,
        'title': title,
        'description': '',
        'priority': priority,
        'status': 'todo',
        'due_at': dueAt,
        'completed_at': null,
      },
    );
    state = ref.read(localDbProvider).listEntities('task');
    ref.read(syncProvider.notifier).refreshPending();
  }

  void toggleTask(Map<String, dynamic> task) {
    final done = task['status'] == 'done';
    final nextStatus = done ? 'todo' : 'done';
    ref.read(localDbProvider).writeEntityAndEnqueue(
      entityType: 'task',
      entityId: task['id'] as String,
      operation: 'upsert',
      baseUpdatedAt: task['updated_at'] as String?,
      entityData: {
        ...task,
        'status': nextStatus,
        'completed_at': done ? null : DateTime.now().toUtc().toIso8601String(),
      },
    );
    state = ref.read(localDbProvider).listEntities('task');
    ref.read(syncProvider.notifier).refreshPending();
  }

  void deleteTask(String id) {
    ref.read(localDbProvider).writeEntityAndEnqueue(
      entityType: 'task',
      entityId: id,
      operation: 'delete',
      entityData: {'id': id},
    );
    state = ref.read(localDbProvider).listEntities('task');
    ref.read(syncProvider.notifier).refreshPending();
  }
}

final tasksProvider = NotifierProvider<TasksNotifier, List<Map<String, dynamic>>>(
  TasksNotifier.new,
);

class NotesNotifier extends Notifier<List<Map<String, dynamic>>> {
  @override
  List<Map<String, dynamic>> build() => ref.read(localDbProvider).listEntities('note');

  void saveNote({String? id, required String title, required String body}) {
    final noteId = id ?? _uuid.v4();
    ref.read(localDbProvider).writeEntityAndEnqueue(
      entityType: 'note',
      entityId: noteId,
      operation: 'upsert',
      entityData: {'id': noteId, 'title': title, 'body': body, 'tags': <String>[]},
    );
    state = ref.read(localDbProvider).listEntities('note');
    ref.read(syncProvider.notifier).refreshPending();
  }

  void deleteNote(String id) {
    ref.read(localDbProvider).writeEntityAndEnqueue(
      entityType: 'note',
      entityId: id,
      operation: 'delete',
      entityData: {'id': id},
    );
    state = ref.read(localDbProvider).listEntities('note');
    ref.read(syncProvider.notifier).refreshPending();
  }
}

final notesProvider = NotifierProvider<NotesNotifier, List<Map<String, dynamic>>>(
  NotesNotifier.new,
);

class RemindersNotifier extends Notifier<List<Map<String, dynamic>>> {
  @override
  List<Map<String, dynamic>> build() => ref.read(localDbProvider).listEntities('reminder');

  void addReminder(String title, DateTime scheduledAt) {
    final id = _uuid.v4();
    ref.read(localDbProvider).writeEntityAndEnqueue(
      entityType: 'reminder',
      entityId: id,
      operation: 'upsert',
      entityData: {
        'id': id,
        'title': title,
        'scheduled_at': scheduledAt.toUtc().toIso8601String(),
        'status': 'pending',
      },
    );
    state = ref.read(localDbProvider).listEntities('reminder');
    ref.read(syncProvider.notifier).refreshPending();
  }

  void dismissReminder(Map<String, dynamic> reminder) {
    ref.read(localDbProvider).writeEntityAndEnqueue(
      entityType: 'reminder',
      entityId: reminder['id'] as String,
      operation: 'upsert',
      entityData: {...reminder, 'status': 'dismissed'},
    );
    state = ref.read(localDbProvider).listEntities('reminder');
    ref.read(syncProvider.notifier).refreshPending();
  }
}

final remindersProvider = NotifierProvider<RemindersNotifier, List<Map<String, dynamic>>>(
  RemindersNotifier.new,
);

class HabitsNotifier extends Notifier<List<Map<String, dynamic>>> {
  @override
  List<Map<String, dynamic>> build() => ref.read(localDbProvider).listEntities('habit');

  void addHabit(String title) {
    final id = _uuid.v4();
    ref.read(localDbProvider).writeEntityAndEnqueue(
      entityType: 'habit',
      entityId: id,
      operation: 'upsert',
      entityData: {'id': id, 'title': title, 'is_active': true},
    );
    state = ref.read(localDbProvider).listEntities('habit');
    ref.read(syncProvider.notifier).refreshPending();
  }
}

final habitsProvider = NotifierProvider<HabitsNotifier, List<Map<String, dynamic>>>(
  HabitsNotifier.new,
);

class ShortcutsNotifier extends Notifier<List<Map<String, dynamic>>> {
  @override
  List<Map<String, dynamic>> build() => ref.read(localDbProvider).listEntities('shortcut');

  void addShortcut(String type, String label, String target) {
    final id = _uuid.v4();
    ref.read(localDbProvider).writeEntityAndEnqueue(
      entityType: 'shortcut',
      entityId: id,
      operation: 'upsert',
      entityData: {'id': id, 'type': type, 'label': label, 'target': target, 'sort_order': 0},
    );
    state = ref.read(localDbProvider).listEntities('shortcut');
    ref.read(syncProvider.notifier).refreshPending();
  }
}

final shortcutsProvider = NotifierProvider<ShortcutsNotifier, List<Map<String, dynamic>>>(
  ShortcutsNotifier.new,
);

class BookmarksNotifier extends Notifier<List<Map<String, dynamic>>> {
  @override
  List<Map<String, dynamic>> build() => ref.read(localDbProvider).listEntities('bookmark');

  void addBookmark(String title, String url) {
    final id = _uuid.v4();
    ref.read(localDbProvider).writeEntityAndEnqueue(
      entityType: 'bookmark',
      entityId: id,
      operation: 'upsert',
      entityData: {'id': id, 'title': title, 'url': url, 'tags': <String>[], 'sort_order': 0},
    );
    state = ref.read(localDbProvider).listEntities('bookmark');
    ref.read(syncProvider.notifier).refreshPending();
  }
}

final bookmarksProvider = NotifierProvider<BookmarksNotifier, List<Map<String, dynamic>>>(
  BookmarksNotifier.new,
);

// Dashboard layouts with draggable & resizable widgets
class WidgetPlacement {
  final String instanceId;
  final String widgetType;
  final double x;
  final double y;
  final double width;
  final double height;
  final bool visible;

  const WidgetPlacement({
    required this.instanceId,
    required this.widgetType,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    this.visible = true,
  });

  WidgetPlacement copyWith({
    double? x,
    double? y,
    double? width,
    double? height,
    bool? visible,
  }) =>
      WidgetPlacement(
        instanceId: instanceId,
        widgetType: widgetType,
        x: x ?? this.x,
        y: y ?? this.y,
        width: width ?? this.width,
        height: height ?? this.height,
        visible: visible ?? this.visible,
      );

  Map<String, dynamic> toJson() => {
        'instanceId': instanceId,
        'widgetType': widgetType,
        'schemaVersion': 1,
        'x': x,
        'y': y,
        'width': width,
        'height': height,
        'visible': visible,
        'config': <String, dynamic>{},
      };

  static WidgetPlacement fromJson(Map<String, dynamic> json) => WidgetPlacement(
        instanceId: json['instanceId'] as String? ?? _uuid.v4(),
        widgetType: json['widgetType'] as String? ?? 'tasks',
        x: (json['x'] as num?)?.toDouble() ?? 16,
        y: (json['y'] as num?)?.toDouble() ?? 16,
        width: ((json['width'] as num?)?.toDouble() ?? 340).clamp(240.0, 900.0),
        height: ((json['height'] as num?)?.toDouble() ?? 280).clamp(180.0, 650.0),
        visible: json['visible'] as bool? ?? true,
      );
}

List<WidgetPlacement> defaultWidgets() => const [
      WidgetPlacement(instanceId: 'w-tasks', widgetType: 'tasks', x: 12, y: 12, width: 340, height: 300),
      WidgetPlacement(instanceId: 'w-focus', widgetType: 'focus', x: 364, y: 12, width: 300, height: 300),
      WidgetPlacement(instanceId: 'w-notes', widgetType: 'notes', x: 676, y: 12, width: 340, height: 300),
      WidgetPlacement(instanceId: 'w-ai', widgetType: 'ai', x: 12, y: 324, width: 420, height: 280),
      WidgetPlacement(instanceId: 'w-system', widgetType: 'system', x: 444, y: 324, width: 280, height: 280),
      WidgetPlacement(instanceId: 'w-launcher', widgetType: 'launcher', x: 736, y: 324, width: 280, height: 280),
    ];

class LayoutsNotifier extends Notifier<List<Map<String, dynamic>>> {
  /// Crash-safe parser for layout payloads. Falls back to [defaultWidgets] if
  /// the input is malformed, invalid JSON, or missing valid widget entries.
  static List<WidgetPlacement> safeParseWidgets(dynamic rawLayout) {
    try {
      dynamic decoded = rawLayout;
      if (decoded is String) {
        decoded = jsonDecode(decoded);
      }
      if (decoded is! Map<String, dynamic>) {
        return defaultWidgets();
      }
      final rawWidgets = decoded['widgets'];
      if (rawWidgets is! List || rawWidgets.isEmpty) {
        return defaultWidgets();
      }
      final parsed = <WidgetPlacement>[];
      for (final item in rawWidgets) {
        if (item is Map<String, dynamic>) {
          parsed.add(WidgetPlacement.fromJson(item));
        }
      }
      return parsed.isEmpty ? defaultWidgets() : parsed;
    } catch (_) {
      return defaultWidgets();
    }
  }

  @override
  List<Map<String, dynamic>> build() {
    final existing = ref.read(localDbProvider).listEntities('layout');
    if (existing.isEmpty) {
      final id = _uuid.v4();
      final initial = {
        'id': id,
        'name': 'Default Workspace',
        'mode': 'overlay',
        'is_default': true,
        'schema_version': 1,
        'layout': {'widgets': defaultWidgets().map((w) => w.toJson()).toList()},
      };
      ref.read(localDbProvider).writeEntityAndEnqueue(
        entityType: 'layout',
        entityId: id,
        operation: 'upsert',
        entityData: initial,
      );
      return ref.read(localDbProvider).listEntities('layout');
    }
    return existing;
  }

  void createLayout(String name, {String mode = 'overlay'}) {
    final id = _uuid.v4();
    ref.read(localDbProvider).writeEntityAndEnqueue(
      entityType: 'layout',
      entityId: id,
      operation: 'upsert',
      entityData: {
        'id': id,
        'name': name,
        'mode': mode,
        'is_default': false,
        'schema_version': 1,
        'layout': {'widgets': defaultWidgets().map((w) => w.toJson()).toList()},
      },
    );
    state = ref.read(localDbProvider).listEntities('layout');
    ref.read(syncProvider.notifier).refreshPending();
  }

  void updateLayoutWidgets(String layoutId, List<WidgetPlacement> widgets) {
    final current = state.firstWhere((l) => l['id'] == layoutId, orElse: () => {});
    if (current.isEmpty) return;
    ref.read(localDbProvider).writeEntityAndEnqueue(
      entityType: 'layout',
      entityId: layoutId,
      operation: 'upsert',
      baseUpdatedAt: current['updated_at'] as String?,
      entityData: {
        ...current,
        'layout': {'widgets': widgets.map((w) => w.toJson()).toList()},
      },
    );
    state = ref.read(localDbProvider).listEntities('layout');
    ref.read(syncProvider.notifier).refreshPending();
  }

  void deleteLayout(String layoutId) {
    if (state.length <= 1) return;
    ref.read(localDbProvider).writeEntityAndEnqueue(
      entityType: 'layout',
      entityId: layoutId,
      operation: 'delete',
      entityData: {'id': layoutId},
    );
    state = ref.read(localDbProvider).listEntities('layout');
    ref.read(syncProvider.notifier).refreshPending();
  }
}

final layoutsProvider = NotifierProvider<LayoutsNotifier, List<Map<String, dynamic>>>(
  LayoutsNotifier.new,
);

class ActiveLayoutIdNotifier extends Notifier<String> {
  @override
  String build() {
    final layouts = ref.watch(layoutsProvider);
    final def = layouts.firstWhere((l) => l['is_default'] == true, orElse: () => layouts.first);
    return def['id'] as String;
  }

  void select(String id) => state = id;
}

final activeLayoutIdProvider = NotifierProvider<ActiveLayoutIdNotifier, String>(
  ActiveLayoutIdNotifier.new,
);

// Clipboard history (local-only)
class ClipboardHistoryNotifier extends Notifier<List<Map<String, dynamic>>> {
  @override
  List<Map<String, dynamic>> build() => ref.read(localDbProvider).listClipboardHistory();

  void captureIfNew(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    // Basic sensitive-content filter (avoid storing obvious JWTs or API keys)
    if (trimmed.startsWith('AIza') || trimmed.startsWith('eyJ')) return;
    if (state.isNotEmpty && state.first['content'] == trimmed) return;
    ref.read(localDbProvider).addClipboardEntry(trimmed);
    state = ref.read(localDbProvider).listClipboardHistory();
  }

  void clear() {
    ref.read(localDbProvider).clearClipboardHistory();
    state = [];
  }
}

final clipboardHistoryProvider =
    NotifierProvider<ClipboardHistoryNotifier, List<Map<String, dynamic>>>(
  ClipboardHistoryNotifier.new,
);
