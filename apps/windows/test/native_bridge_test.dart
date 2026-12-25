import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_windows/platform/windows/mock_windows_native_bridge.dart';
import 'package:orbit_windows/platform/windows/windows_native_bridge.dart';

void main() {
  late MockWindowsNativeBridge bridge;

  setUp(() {
    bridge = MockWindowsNativeBridge();
  });

  group('OrbitOverlayWindowSizes', () {
    test('computes generous default bounds for indicator, strip, dashboard, and fullscreen', () async {
      const monitor = Rect.fromLTWH(0, 0, 1920, 1080);

      final indicator = OrbitOverlayWindowSizes.rectForMode(OverlayMode.indicator, monitor)!;
      expect(indicator.width, greaterThanOrEqualTo(360));
      expect(indicator.height, greaterThanOrEqualTo(48));
      expect(indicator.size, const Size(380, 52));
      expect(indicator.top, 4);

      final strip = OrbitOverlayWindowSizes.rectForMode(OverlayMode.strip, monitor)!;
      expect(strip.width, greaterThanOrEqualTo(800));
      expect(strip.height, greaterThanOrEqualTo(80));
      expect(strip.size, const Size(980, 88));

      final dashboard = OrbitOverlayWindowSizes.rectForMode(OverlayMode.dashboard, monitor)!;
      expect(dashboard.width, greaterThanOrEqualTo(960));
      expect(dashboard.height, greaterThanOrEqualTo(640));
      expect(dashboard.width, lessThanOrEqualTo(1280));
      expect(dashboard.height, lessThanOrEqualTo(820));

      final fullscreen = OrbitOverlayWindowSizes.rectForMode(OverlayMode.fullscreen, monitor)!;
      expect(fullscreen, monitor);

      expect(OrbitOverlayWindowSizes.rectForMode(OverlayMode.hidden, monitor), isNull);

      // Narrow display clamp for strip
      const narrow = Rect.fromLTWH(0, 0, 800, 600);
      final narrowStrip = OrbitOverlayWindowSizes.rectForMode(OverlayMode.strip, narrow)!;
      expect(narrowStrip.width, 768);
    });

    test('MockWindowsNativeBridge tracks mode history and updates windowBounds', () async {
      await bridge.setOverlayMode(OverlayMode.strip);
      expect(bridge.currentMode, OverlayMode.strip);
      expect(bridge.modeHistory, contains(OverlayMode.strip));
      expect((await bridge.getWindowBounds())!.size, const Size(980, 88));
      expect(bridge.isAlwaysOnTop, isTrue);
      expect(bridge.isVisibleInTaskbar, isFalse);

      // Orbit Full-Screen Mode behaves like a normal window:
      // uses work area (leaves taskbar visible), not always-on-top, visible in taskbar.
      await bridge.setOverlayMode(OverlayMode.fullscreen);
      expect((await bridge.getWindowBounds()), bridge.primaryMonitorWorkArea);
      expect(bridge.isAlwaysOnTop, isFalse);
      expect(bridge.isVisibleInTaskbar, isTrue);

      // Returning to overlay modes restores always-on-top & hides from taskbar.
      for (final mode in [OverlayMode.indicator, OverlayMode.strip, OverlayMode.dashboard]) {
        await bridge.setOverlayMode(mode);
        expect(bridge.isAlwaysOnTop, isTrue, reason: 'Expected alwaysOnTop for $mode');
        expect(bridge.isVisibleInTaskbar, isFalse, reason: 'Expected hidden taskbar for $mode');
      }
    });
  });

  group('PowerStatus', () {
    test('reports AC power on desktop honestly with null batteryPercent', () async {
      final status = await bridge.getPowerStatus();
      expect(status.isAvailable, isTrue);
      expect(status.isOnAc, isTrue);
      expect(status.batteryPercent, isNull);
    });

    test('reports unavailable power status honestly', () async {
      bridge.powerStatus = const PowerStatus.unavailable();
      final status = await bridge.getPowerStatus();
      expect(status.isAvailable, isFalse);
      expect(status.batteryPercent, isNull);
    });
  });

  group('Fullscreen HWND + PID self-exclusion', () {
    test('does not self-hide when foreground PID matches Orbit', () async {
      bridge.fullscreenActive = true;
      bridge.foregroundPid = 4242;
      bridge.foregroundHwnd = 0x1001;

      final result = await bridge.checkThirdPartyFullscreen(
        selfPid: 4242,
        selfHwnd: 0x9999,
      );
      expect(result.isSelfWindow, isTrue);
      expect(result.isThirdPartyFullscreen, isFalse);
    });

    test('does not self-hide when foreground HWND matches Orbit Full-Screen Mode', () async {
      bridge.fullscreenActive = true;
      bridge.foregroundPid = 9999;
      bridge.foregroundHwnd = 0x2002;

      final result = await bridge.checkThirdPartyFullscreen(
        selfPid: 4242,
        selfHwnd: 0x2002,
      );
      expect(result.isSelfWindow, isTrue);
      expect(result.isThirdPartyFullscreen, isFalse);
    });

    test('suppresses overlay for third-party fullscreen app', () async {
      bridge.fullscreenActive = true;
      bridge.foregroundPid = 7777;
      bridge.foregroundHwnd = 0x3003;

      final result = await bridge.checkThirdPartyFullscreen(
        selfPid: 4242,
        selfHwnd: 0x2002,
      );
      expect(result.isSelfWindow, isFalse);
      expect(result.isThirdPartyFullscreen, isTrue);
    });
  });

  group('WindowSnapPreset', () {
    test('applies valid left-half preset against monitor bounds', () async {
      const preset = WindowSnapPreset(
        id: 'left-half',
        name: 'Left Half',
        zone: WindowSnapZone(
          xFraction: 0,
          yFraction: 0,
          widthFraction: 0.5,
          heightFraction: 1,
        ),
      );
      final result = await bridge.applyWindowSnapPreset(preset);
      expect(result.status, NativeCapabilityStatus.available);
      expect(result.appliedBounds, const Rect.fromLTWH(0, 0, 960, 1080));
    });

    test('rejects invalid zone fractions and surfaces permission denied', () async {
      const badPreset = WindowSnapPreset(
        id: 'bad',
        name: 'Overflow',
        zone: WindowSnapZone(
          xFraction: 0.8,
          yFraction: 0,
          widthFraction: 0.5,
          heightFraction: 1,
        ),
      );
      final invalid = await bridge.applyWindowSnapPreset(badPreset);
      expect(invalid.status, NativeCapabilityStatus.error);

      bridge.snapStatus = NativeCapabilityStatus.permissionDenied;
      const validPreset = WindowSnapPreset(
        id: 'full',
        name: 'Full',
        zone: WindowSnapZone(
          xFraction: 0,
          yFraction: 0,
          widthFraction: 1,
          heightFraction: 1,
        ),
      );
      final denied = await bridge.applyWindowSnapPreset(validPreset);
      expect(denied.status, NativeCapabilityStatus.permissionDenied);
    });
  });

  group('VirtualDesktops', () {
    test('switches when available and reports unavailable on unsupported builds', () async {
      final switched = await bridge.switchVirtualDesktop(1);
      expect(switched, NativeCapabilityStatus.available);
      final state = await bridge.getVirtualDesktops();
      expect(state.currentIndex, 1);

      bridge.virtualDesktopState = const VirtualDesktopState.unavailable();
      expect(await bridge.switchVirtualDesktop(0), NativeCapabilityStatus.unavailable);
    });
  });

  group('Global hotkeys', () {
    test('registers valid shortcut and detects in-app collisions', () async {
      final first = await bridge.registerGlobalHotkey(
        id: 'toggle_orbit',
        shortcut: 'Ctrl+Alt+O',
      );
      expect(first.status, HotkeyStatus.registered);

      final conflict = await bridge.registerGlobalHotkey(
        id: 'open_ai',
        shortcut: 'alt + ctrl + o',
      );
      expect(conflict.status, HotkeyStatus.conflict);

      expect(await bridge.unregisterGlobalHotkey('toggle_orbit'), isTrue);
      final afterUnreg = await bridge.registerGlobalHotkey(
        id: 'open_ai',
        shortcut: 'Ctrl+Alt+O',
      );
      expect(afterUnreg.status, HotkeyStatus.registered);
    });

    test('rejects reserved OS shortcuts and empty inputs', () async {
      for (final combo in ['Ctrl+Alt+Delete', 'Win+L', 'Alt+Tab', 'Ctrl+Shift+Esc']) {
        final res = await bridge.registerGlobalHotkey(id: 'x', shortcut: combo);
        expect(res.status, HotkeyStatus.reserved, reason: 'Should reject $combo');
      }
      final empty = await bridge.registerGlobalHotkey(id: 'x', shortcut: '  ');
      expect(empty.status, HotkeyStatus.invalid);
    });
  });

  group('FocusAssist & DisplayControls', () {
    test('updates Focus Assist and brightness when available', () async {
      final fa = await bridge.setFocusAssist(FocusAssistMode.priorityOnly);
      expect(fa.status, NativeCapabilityStatus.available);
      expect(fa.mode, FocusAssistMode.priorityOnly);

      final disp = await bridge.setDisplayBrightness(40);
      expect(disp.brightnessPercent, 40);

      final nl = await bridge.setNightLight(true);
      expect(nl.nightLightEnabled, isTrue);
    });

    test('returns honest unavailable states and rejects out-of-range brightness', () async {
      bridge.focusAssistState = const FocusAssistState.unavailable();
      expect((await bridge.setFocusAssist(FocusAssistMode.alarmsOnly)).status,
          NativeCapabilityStatus.unavailable);

      bridge.displayControlState = const DisplayControlState.unavailable();
      expect((await bridge.setDisplayBrightness(50)).status,
          NativeCapabilityStatus.unavailable);
      expect((await bridge.setNightLight(true)).status,
          NativeCapabilityStatus.unavailable);
      expect((await bridge.setDisplayBrightness(150)).status,
          NativeCapabilityStatus.error);
    });
  });

  group('IdleStatus', () {
    test('returns aggregate idle seconds without input content', () async {
      final idle = await bridge.getIdleStatus();
      expect(idle.isAvailable, isTrue);
      expect(idle.idleSeconds, 12);
    });
  });

  group('Microphone & VoiceCapture', () {
    test('handles success, cancel, permissionDenied, and unavailable states', () async {
      expect(await bridge.checkMicrophoneAvailability(), MicCaptureState.idle);
      final started = await bridge.startVoiceCapture();
      expect(started.state, MicCaptureState.listening);
      final stopped = await bridge.stopVoiceCapture();
      expect(stopped.isFinal, isTrue);
      expect(stopped.transcript, isNotEmpty);

      await bridge.cancelVoiceCapture();
      expect(bridge.micCancelled, isTrue);

      bridge.micAvailability = MicCaptureState.permissionDenied;
      expect((await bridge.startVoiceCapture()).state, MicCaptureState.permissionDenied);

      bridge.micAvailability = MicCaptureState.unavailable;
      expect((await bridge.startVoiceCapture()).state, MicCaptureState.unavailable);
    });
  });

  group('Agentic IDE & /swarm detection', () {
    test('preserves fresh states and falls back to unknown when stale or missing', () async {
      final now = DateTime(2026, 12, 24, 12, 0, 0);
      bridge.simulatedNow = now;
      bridge.simulatedIdes = [
        DetectedIdeStatus(
          source: 'antigravity',
          isRunning: true,
          state: AgenticTaskState.working,
          swarmState: AgenticTaskState.working,
          label: 'Building Phase 4',
          updatedAt: now.subtract(const Duration(seconds: 10)),
        ),
        DetectedIdeStatus(
          source: 'claude_code',
          isRunning: true,
          state: AgenticTaskState.done,
          updatedAt: now.subtract(const Duration(minutes: 5)),
        ),
        const DetectedIdeStatus(
          source: 'antigravity_missing_ts',
          isRunning: true,
          state: AgenticTaskState.working,
          swarmState: AgenticTaskState.working,
          updatedAt: null,
        ),
      ];

      final results = await bridge.detectAgenticIdes(
        maxSignalAge: const Duration(seconds: 60),
      );
      expect(results[0].state, AgenticTaskState.working);
      expect(results[0].swarmState, AgenticTaskState.working);
      expect(results[0].isStale, isFalse);

      expect(results[1].state, AgenticTaskState.unknown);
      expect(results[1].isStale, isTrue);

      expect(results[2].state, AgenticTaskState.unknown);
      expect(results[2].swarmState, AgenticTaskState.unknown);
      expect(results[2].isStale, isTrue);
    });
  });
}
