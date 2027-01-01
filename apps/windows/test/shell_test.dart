import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orbit_windows/app/orbit_providers.dart';
import 'package:orbit_windows/core/persistence/encrypted_db.dart';
import 'package:orbit_windows/core/security/secure_storage_service.dart';
import 'package:orbit_windows/features/dashboard/productivity_widgets.dart';
import 'package:orbit_windows/features/overlay/orbit_shell.dart';
import 'package:orbit_windows/features/settings/settings_dialog.dart';
import 'package:orbit_windows/main.dart';
import 'package:orbit_windows/platform/windows/mock_windows_native_bridge.dart';
import 'package:orbit_windows/platform/windows/windows_native_bridge.dart';

class _DelayedStartupMockBridge extends MockWindowsNativeBridge {
  Completer<void>? startupCompleter;

  @override
  Future<void> setStartupEnabled(bool enabled) async {
    await startupCompleter?.future;
    await super.setStartupEnabled(enabled);
  }
}

void main() {
  group('OrbitShell state machine & Full-Screen Mode', () {
    testWidgets(
      'transitions collapsedPill -> expandedStrip -> dashboardOverlay -> fullScreenWorkspace -> exit',
      (tester) async {
        tester.view.physicalSize = const Size(1024, 720);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final db = OrbitLocalDb.openInMemory();
        addTearDown(db.close);
        final mockBridge = MockWindowsNativeBridge();
        final mockStorage = InMemorySecureStorageService();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              secureStorageProvider.overrideWithValue(mockStorage),
              localDbProvider.overrideWithValue(db),
              nativeBridgeProvider.overrideWithValue(mockBridge),
            ],
            child: const OrbitApp(enableNativePolling: false),
          ),
        );
        await tester.pumpAndSettle();

        // Starts in collapsed pill island
        expect(find.text('Ctrl+Space'), findsOneWidget);
        expect(find.textContaining('CPU'), findsOneWidget);

        // Transition to expanded quick-access strip (zero overflow at 1024px)
        final container = ProviderScope.containerOf(tester.element(find.byType(OrbitShell)));
        await container
            .read(orbitShellModeProvider.notifier)
            .setMode(OrbitShellMode.expandedStrip);
        await tester.pumpAndSettle();
        expect(container.read(overlayModeProvider), OverlayMode.strip);
        expect(mockBridge.currentMode, OverlayMode.strip);
        expect(find.byTooltip('Open Dashboard'), findsOneWidget);
        expect(find.text('RAM'), findsOneWidget);
        expect(find.text('GPU'), findsOneWidget);

        // Tap Open Dashboard button to transition to dashboard overlay
        await tester.tap(find.byTooltip('Open Dashboard'));
        await tester.pumpAndSettle();
        expect(container.read(overlayModeProvider), OverlayMode.dashboard);
        expect(find.text('Orbit'), findsWidgets);
        expect(find.text('Home'), findsOneWidget);
        expect(find.byTooltip('Tray'), findsOneWidget);
        expect(find.byTooltip('Clipboard'), findsOneWidget);

        // Transition to Orbit Full-Screen Mode workspace
        await container
            .read(orbitShellModeProvider.notifier)
            .setMode(OrbitShellMode.fullScreenWorkspace);
        await tester.pump(const Duration(milliseconds: 300));
        expect(container.read(overlayModeProvider), OverlayMode.fullscreen);
        expect(mockBridge.currentMode, OverlayMode.fullscreen);
        expect(find.text('Full-Screen Mode'), findsOneWidget);
        expect(find.text('FOCUS TIMER'), findsOneWidget);
        expect(find.text('25:00'), findsOneWidget);
        expect(find.text('Exit Full-Screen · Esc'), findsOneWidget);

        // Exit Full-Screen Mode back to dashboard overlay
        await tester.tap(find.text('Exit Full-Screen · Esc'));
        await tester.pumpAndSettle();
        expect(find.text('Orbit'), findsWidgets);
      },
    );

    test('computeExpandedStripWidth scales dynamically and clamps to monitor width', () {
      expect(computeExpandedStripWidth(0), 480.0);
      expect(computeExpandedStripWidth(1), 640.0);
      expect(computeExpandedStripWidth(2), 800.0);
      expect(computeExpandedStripWidth(3), 960.0);
      expect(computeExpandedStripWidth(5), 960.0);
      expect(computeExpandedStripWidth(3, maxWidth: 720.0), 720.0);
      expect(computeExpandedStripWidth(0, maxWidth: 400.0), 400.0);
    });

    testWidgets(
      'dashboard hides search pill & Agentic Mode Hub and renders Orbit AI as 2x2 block',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final db = OrbitLocalDb.openInMemory();
        addTearDown(db.close);
        final mockBridge = MockWindowsNativeBridge();
        final mockStorage = InMemorySecureStorageService();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              secureStorageProvider.overrideWithValue(mockStorage),
              localDbProvider.overrideWithValue(db),
              nativeBridgeProvider.overrideWithValue(mockBridge),
            ],
            child: const OrbitApp(enableNativePolling: false),
          ),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(tester.element(find.byType(OrbitShell)));
        await container
            .read(orbitShellModeProvider.notifier)
            .setMode(OrbitShellMode.dashboardOverlay);
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('orbit-command-pill')), findsNothing);
        expect(find.text('Search commands, files, ports...'), findsNothing);
        expect(find.text('AGENTIC MODE HUB'), findsNothing);

        expect(find.text('ORBIT AI'), findsOneWidget);
        expect(find.text('LOCAL DEV'), findsOneWidget);
        expect(find.text('STATS'), findsOneWidget);
      },
    );

    testWidgets(
      'collapsed pill renders cleanly at 380x52 with zero overflow',
      (tester) async {
        tester.view.physicalSize = const Size(380, 52);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final db = OrbitLocalDb.openInMemory();
        addTearDown(db.close);
        final mockBridge = MockWindowsNativeBridge();
        final mockStorage = InMemorySecureStorageService();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              secureStorageProvider.overrideWithValue(mockStorage),
              localDbProvider.overrideWithValue(db),
              nativeBridgeProvider.overrideWithValue(mockBridge),
            ],
            child: const OrbitApp(enableNativePolling: false),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('CPU'), findsOneWidget);
        expect(find.textContaining('RAM'), findsOneWidget);
        expect(find.text('Ctrl+Space'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '3rd-party fullscreen suppresses pill/overlay but Orbit Full-Screen Mode never self-hides',
      (tester) async {
        final db = OrbitLocalDb.openInMemory();
        addTearDown(db.close);
        final mockBridge = MockWindowsNativeBridge();
        final mockStorage = InMemorySecureStorageService();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              secureStorageProvider.overrideWithValue(mockStorage),
              localDbProvider.overrideWithValue(db),
              nativeBridgeProvider.overrideWithValue(mockBridge),
            ],
            child: const OrbitApp(enableNativePolling: false),
          ),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(tester.element(find.byType(OrbitShell)));

        // 3rd-party fullscreen hides collapsed pill
        await container.read(orbitShellModeProvider.notifier).applyFullscreenCheck(
              const FullscreenCheckResult(
                isThirdPartyFullscreen: true,
                isSelfWindow: false,
                foregroundPid: 9999,
              ),
            );
        await tester.pumpAndSettle();
        expect(
          container.read(orbitShellModeProvider),
          OrbitShellMode.hiddenThirdPartyFullscreen,
        );
        expect(find.text('Ctrl+Space'), findsNothing);

        // Orbit Full-Screen Mode stays visible even if a 3rd-party fullscreen result arrives
        await container
            .read(orbitShellModeProvider.notifier)
            .setMode(OrbitShellMode.fullScreenWorkspace);
        await container.read(orbitShellModeProvider.notifier).applyFullscreenCheck(
              const FullscreenCheckResult(
                isThirdPartyFullscreen: true,
                isSelfWindow: false,
                foregroundPid: 9999,
              ),
            );
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          container.read(orbitShellModeProvider),
          OrbitShellMode.fullScreenWorkspace,
        );
        expect(find.text('Full-Screen Mode'), findsOneWidget);
      },
    );
  });

  group('Layout recovery & Settings (hotkeys, accessibility)', () {
    test('safeParseWidgets recovers cleanly from corrupt/invalid layout JSON', () {
      expect(LayoutsNotifier.safeParseWidgets(null).length, defaultWidgets().length);
      expect(LayoutsNotifier.safeParseWidgets('{not valid json').length, defaultWidgets().length);
      expect(LayoutsNotifier.safeParseWidgets({'widgets': 'bad'}).length, defaultWidgets().length);
      expect(LayoutsNotifier.safeParseWidgets({'widgets': []}).length, defaultWidgets().length);
      expect(LayoutsNotifier.safeParseWidgets({'widgets': [123, 'x']}).length, defaultWidgets().length);
    });

    testWidgets('SettingsDialog shows reserved OS hotkey error and applies high-contrast/reduced-motion',
        (tester) async {
      final db = OrbitLocalDb.openInMemory();
      addTearDown(db.close);
      final mockBridge = MockWindowsNativeBridge();
      final mockStorage = InMemorySecureStorageService();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            secureStorageProvider.overrideWithValue(mockStorage),
            localDbProvider.overrideWithValue(db),
            nativeBridgeProvider.overrideWithValue(mockBridge),
          ],
          child: const MaterialApp(
            home: Scaffold(body: SettingsDialog()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Enter reserved OS shortcut Ctrl+Alt+Delete and attempt bind
      await tester.enterText(
        find.byKey(const ValueKey('hotkey-input-open_orbit')),
        'Ctrl+Alt+Delete',
      );
      await tester.tap(find.byKey(const ValueKey('hotkey-apply-open_orbit')));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.error_outline), findsOneWidget);

      // Toggle High-Contrast & Reduced Motion
      final container = ProviderScope.containerOf(tester.element(find.byType(SettingsDialog)));
      await tester.tap(find.text('High-Contrast Mode'));
      await tester.tap(find.text('Reduced Motion'));
      await tester.pumpAndSettle();

      expect(container.read(accessibilityOverridesProvider).highContrast, isTrue);
      expect(container.read(accessibilityOverridesProvider).reducedMotion, isTrue);
    });

    testWidgets(
      'SettingsDialog ignores setStartupEnabled completion after unmount',
      (tester) async {
        final db = OrbitLocalDb.openInMemory();
        addTearDown(db.close);
        final mockBridge = _DelayedStartupMockBridge()
          ..startupCompleter = Completer<void>();
        final mockStorage = InMemorySecureStorageService();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              secureStorageProvider.overrideWithValue(mockStorage),
              localDbProvider.overrideWithValue(db),
              nativeBridgeProvider.overrideWithValue(mockBridge),
            ],
            child: const MaterialApp(
              home: Scaffold(body: SettingsDialog()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Start automatically with Windows'));
        await tester.pump();

        // Unmount before async native call resolves
        await tester.pumpWidget(const SizedBox.shrink());
        mockBridge.startupCompleter!.complete();
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'focusTimerProvider stays synchronized across Full-Screen Mode and dashboard transitions',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final db = OrbitLocalDb.openInMemory();
        addTearDown(db.close);
        final mockBridge = MockWindowsNativeBridge();
        final mockStorage = InMemorySecureStorageService();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              secureStorageProvider.overrideWithValue(mockStorage),
              localDbProvider.overrideWithValue(db),
              nativeBridgeProvider.overrideWithValue(mockBridge),
            ],
            child: const OrbitApp(enableNativePolling: false),
          ),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(tester.element(find.byType(OrbitShell)));

        await container
            .read(orbitShellModeProvider.notifier)
            .setMode(OrbitShellMode.fullScreenWorkspace);
        await tester.pump(const Duration(milliseconds: 300));

        // Adjust to 30:00 and start the shared timer
        await tester.tap(find.text('+5m'));
        await tester.pump();
        expect(find.text('30:00'), findsOneWidget);
        expect(container.read(focusTimerProvider).seconds, 30 * 60);

        await tester.tap(find.text('Start'));
        await tester.pump(const Duration(seconds: 2));
        expect(container.read(focusTimerProvider).running, isTrue);
        final secondsBeforeExit = container.read(focusTimerProvider).seconds;
        expect(secondsBeforeExit, lessThan(30 * 60));

        // Exit to dashboard overlay — timer keeps running in shared provider
        await tester.tap(find.text('Exit Full-Screen · Esc'));
        await tester.pumpAndSettle();
        expect(container.read(focusTimerProvider).running, isTrue);

        // Re-enter Full-Screen Mode — displays the live synchronized countdown
        await container
            .read(orbitShellModeProvider.notifier)
            .setMode(OrbitShellMode.fullScreenWorkspace);
        await tester.pump(const Duration(milliseconds: 300));

        final current = container.read(focusTimerProvider);
        expect(current.running, isTrue);
        expect(current.seconds, lessThanOrEqualTo(secondsBeforeExit));
        final mins = (current.seconds ~/ 60).toString().padLeft(2, '0');
        final secs = (current.seconds % 60).toString().padLeft(2, '0');
        expect(find.text('$mins:$secs'), findsOneWidget);

        // Stop timer cleanly before teardown
        await tester.tap(find.text('Pause'));
        await tester.pump();
        expect(container.read(focusTimerProvider).running, isFalse);
      },
    );
  });
}
