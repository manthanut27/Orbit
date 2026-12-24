import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orbit_windows/app/orbit_providers.dart';
import 'package:orbit_windows/features/ambient_audio/ambient_mixer_widget.dart';
import 'package:orbit_windows/features/dashboard/utility_widgets.dart';
import 'package:orbit_windows/features/wallpaper/wallpaper_controller.dart';
import 'package:orbit_windows/platform/windows/mock_windows_native_bridge.dart';
import 'package:orbit_windows/platform/windows/windows_native_bridge.dart';

void main() {
  group('WallpaperMediaValidator', () {
    test('rejects executables, path traversal, null bytes, oversized files, and bad magic bytes', () {
      expect(
        WallpaperMediaValidator.validate(path: 'C:/media/evil.exe').isValid,
        isFalse,
      );
      expect(
        WallpaperMediaValidator.validate(path: 'C:/media/script.ps1').isValid,
        isFalse,
      );
      expect(
        WallpaperMediaValidator.validate(path: '../secret.mp4').isValid,
        isFalse,
      );
      expect(
        WallpaperMediaValidator.validate(path: 'C:/media/bad\u0000.mp4').isValid,
        isFalse,
      );
      expect(
        WallpaperMediaValidator.validate(
          path: 'C:/media/huge.mp4',
          sizeBytes: WallpaperMediaValidator.maxBytes + 1,
        ).isValid,
        isFalse,
      );
      expect(
        WallpaperMediaValidator.validate(
          path: 'C:/media/fake.png',
          headerBytes: const [0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07],
        ).isValid,
        isFalse,
      );
    });

    test('accepts valid PNG, MP4, and WEBM headers within size limit', () {
      final png = WallpaperMediaValidator.validate(
        path: 'C:/media/bg.png',
        sizeBytes: 1024,
        headerBytes: const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A],
      );
      expect(png.isValid, isTrue);
      expect(png.isVideo, isFalse);

      final mp4 = WallpaperMediaValidator.validate(
        path: 'C:/media/bg.mp4',
        sizeBytes: 2048,
        headerBytes: const [0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70],
      );
      expect(mp4.isValid, isTrue);
      expect(mp4.isVideo, isTrue);

      final webm = WallpaperMediaValidator.validate(
        path: 'C:/media/bg.webm',
        sizeBytes: 2048,
        headerBytes: const [0x1A, 0x45, 0xDF, 0xA3],
      );
      expect(webm.isValid, isTrue);
      expect(webm.isVideo, isTrue);
    });
  });

  group('WallpaperController power awareness', () {
    test('handles AC <-> battery <-> low-battery <-> resume <-> manual pause <-> unavailable', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final ctrl = container.read(wallpaperControllerProvider.notifier);

      const acPower = PowerStatus(
        isOnAc: true,
        isCharging: false,
        batteryPercent: 100,
        isPowerSaver: false,
        isAvailable: true,
      );
      const batteryPower = PowerStatus(
        isOnAc: false,
        isCharging: false,
        batteryPercent: 65,
        isPowerSaver: false,
        isAvailable: true,
      );
      const lowBatteryPower = PowerStatus(
        isOnAc: false,
        isCharging: false,
        batteryPercent: 15,
        isPowerSaver: true,
        isAvailable: true,
      );
      const unknownPower = PowerStatus.unavailable();

      ctrl.selectMedia(
        path: 'C:/media/wave.mp4',
        sizeBytes: 1024,
        headerBytes: const [0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70],
        power: acPower,
      );
      expect(container.read(wallpaperControllerProvider).playbackState,
          WallpaperPlaybackState.liveAc);

      ctrl.onPowerChanged(batteryPower);
      expect(container.read(wallpaperControllerProvider).playbackState,
          WallpaperPlaybackState.pausedOnBattery);

      ctrl.onPowerChanged(lowBatteryPower);
      expect(container.read(wallpaperControllerProvider).playbackState,
          WallpaperPlaybackState.pausedLowBattery);

      ctrl.onPowerChanged(acPower);
      expect(container.read(wallpaperControllerProvider).playbackState,
          WallpaperPlaybackState.liveAc);

      ctrl.setManualPaused(true, power: acPower);
      expect(container.read(wallpaperControllerProvider).playbackState,
          WallpaperPlaybackState.pausedManual);

      ctrl.setManualPaused(false, power: unknownPower);
      expect(container.read(wallpaperControllerProvider).playbackState,
          WallpaperPlaybackState.staticFallback);
    });
  });

  group('AmbientMixer & IdleNudgePolicy', () {
    testWidgets('toggles master play, mutes track, and switches presets locally', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(body: AmbientMixerWidget()),
          ),
        ),
      );
      expect(find.text('Local-only'), findsOneWidget);

      final container = ProviderScope.containerOf(tester.element(find.byType(AmbientMixerWidget)));
      expect(container.read(ambientMixerProvider).isPlaying, isFalse);

      await tester.tap(find.byKey(const ValueKey('ambient-master-toggle')));
      await tester.pump();
      expect(container.read(ambientMixerProvider).isPlaying, isTrue);

      await tester.tap(find.byKey(const ValueKey('ambient-mute-rain')));
      await tester.pump();
      expect(
        container.read(ambientMixerProvider).tracks.firstWhere((t) => t.id == 'rain').muted,
        isTrue,
      );

      await tester.tap(find.text('Silent'));
      await tester.pump();
      expect(container.read(ambientMixerProvider).isPlaying, isFalse);
      expect(container.read(ambientMixerProvider).activePreset, 'Silent');
    });

    test('suppresses break/hydration nudges during 3rd-party fullscreen', () {
      expect(
        IdleNudgePolicy.shouldShowNudge(
          isThirdPartyFullscreen: true,
          idleSeconds: 5,
          activeMinutes: 60,
        ),
        isFalse,
      );
      expect(
        IdleNudgePolicy.shouldShowNudge(
          isThirdPartyFullscreen: false,
          idleSeconds: 5,
          activeMinutes: 60,
        ),
        isTrue,
      );
      expect(
        IdleNudgePolicy.shouldShowNudge(
          isThirdPartyFullscreen: false,
          idleSeconds: 5,
          activeMinutes: 60,
          snoozed: true,
        ),
        isFalse,
      );
    });
  });

  group('SystemMediaWidget honest unavailable UI', () {
    testWidgets('shows unavailable Focus Assist and display brightness states honestly', (tester) async {
      final mockBridge = MockWindowsNativeBridge()
        ..focusAssistState = const FocusAssistState.unavailable()
        ..displayControlState = const DisplayControlState.unavailable();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            nativeBridgeProvider.overrideWithValue(mockBridge),
          ],
          child: const MaterialApp(
            home: Scaffold(body: SystemMediaWidget()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Focus Assist: Unavailable'), findsOneWidget);
      expect(find.text('Brightness: Not supported on this display'), findsOneWidget);
      expect(find.text('Night Light: Unavailable'), findsOneWidget);
    });
  });
}
