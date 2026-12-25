import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orbit_windows/app/orbit_providers.dart';
import 'package:orbit_windows/core/persistence/encrypted_db.dart';
import 'package:orbit_windows/features/ambient_audio/ambient_mixer_widget.dart';
import 'package:orbit_windows/features/dashboard/utility_widgets.dart';
import 'package:orbit_windows/features/fullscreen/fullscreen_workspace.dart';
import 'package:orbit_windows/features/wallpaper/wallpaper_controller.dart';
import 'package:orbit_windows/features/wallpaper/wallpaper_picker_sheet.dart';
import 'package:orbit_windows/platform/windows/mock_windows_native_bridge.dart';
import 'package:orbit_windows/platform/windows/windows_native_bridge.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences/shared_preferences.dart';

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

  group('SystemMediaWidget CPU/RAM/GPU telemetry UI', () {
    testWidgets('shows CPU, RAM, and honest unavailable GPU state only', (tester) async {
      final mockBridge = _StubMetricsBridge(
        SystemMetricsSnapshot(
          cpuPercent: 24,
          ramUsedGb: 8.3,
          ramTotalGb: 16.0,
          ramPercent: 52,
          gpuPercent: null,
          gpuAvailable: false,
          capturedAt: DateTime(2026),
        ),
      );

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

      expect(find.text('CPU'), findsOneWidget);
      expect(find.text('24.0%'), findsOneWidget);
      expect(find.text('RAM'), findsOneWidget);
      expect(find.text('8.3 / 16.0 GB (52%)'), findsOneWidget);
      expect(find.text('GPU'), findsOneWidget);
      expect(find.text('Unavailable'), findsOneWidget);
      expect(find.textContaining('Focus Assist'), findsNothing);
      expect(find.textContaining('Brightness'), findsNothing);
    });
  });

  group('Wallpaper persistence & WallpaperPickerSheet', () {
    test('persists and restores a valid local image and clears cleanly', () async {
      SharedPreferences.setMockInitialValues({});
      final tempDir = await Directory.systemTemp.createTemp('orbit_wp_test_');
      addTearDown(() async {
        if (tempDir.existsSync()) await tempDir.delete(recursive: true);
      });

      final pngFile = File('${tempDir.path}/bg.png');
      await pngFile.writeAsBytes(const [
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
      ]);

      final container1 = ProviderContainer();
      addTearDown(container1.dispose);
      final res = await container1
          .read(wallpaperControllerProvider.notifier)
          .selectMediaFile(pngFile.path, power: const PowerStatus.unavailable());
      expect(res.isValid, isTrue);
      // Allow fire-and-forget _persist() to complete.
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final container2 = ProviderContainer();
      addTearDown(container2.dispose);
      await container2
          .read(wallpaperControllerProvider.notifier)
          .restorePersisted(power: const PowerStatus.unavailable());
      final restored = container2.read(wallpaperControllerProvider);
      expect(restored.hasImageWallpaper, isTrue);
      expect(restored.selectedPath, pngFile.path);

      container2.read(wallpaperControllerProvider.notifier).clearToStatic();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(container2.read(wallpaperControllerProvider).selectedPath, isNull);
    });

    testWidgets('browse valid mp4 shows honest decoder notice, clear resets, exe rejected', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final tempDir = Directory.systemTemp.createTempSync('orbit_wp_sheet_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final mp4File = File('${tempDir.path}/loop.mp4');
      mp4File.writeAsBytesSync(const [
        0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70,
        0x6D, 0x70, 0x34, 0x32, 0x00, 0x00, 0x00, 0x00,
      ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            nativeBridgeProvider.overrideWithValue(MockWindowsNativeBridge()),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: WallpaperPickerSheet(
                  filePicker: () async => mp4File.path,
                ),
              ),
            ),
          ),
        ),
      );

      // Browse valid mp4 -> honest video disclosure shown
      await tester.tap(find.byKey(const ValueKey('wallpaper-browse-button')));
      await tester.pumpAndSettle();
      expect(
        find.text(WallpaperController.videoPlaybackUnavailableNotice),
        findsOneWidget,
      );

      // Reject executable path
      await tester.enterText(
        find.byKey(const ValueKey('wallpaper-path-input')),
        'C:/media/bad.exe',
      );
      await tester.tap(find.byKey(const ValueKey('wallpaper-apply-button')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Executable files (.exe)'), findsOneWidget);

      // Clear resets back to static obsidian
      await tester.tap(find.byKey(const ValueKey('wallpaper-clear-button')));
      await tester.pumpAndSettle();
      expect(find.text('Static Obsidian'), findsOneWidget);
    });
  });

  group('FullscreenWorkspace', () {
    testWidgets('renders Wallpaper button and all key workspace widgets', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final db = OrbitLocalDb.openInMemory();
      addTearDown(db.close);

      await tester.binding.setSurfaceSize(const Size(1440, 1080));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            nativeBridgeProvider.overrideWithValue(MockWindowsNativeBridge()),
            localDbProvider.overrideWithValue(db),
          ],
          child: MaterialApp(
            home: FullscreenWorkspace(
              animateBackdrop: false,
              onExit: () {},
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byKey(const ValueKey('fullscreen-wallpaper-button')), findsOneWidget);
      expect(find.text('FOCUS TIMER'), findsOneWidget);
      expect(find.text('SYSTEM · CPU / RAM / GPU'), findsOneWidget);
      expect(find.text('SPOTIFY / SMTC'), findsOneWidget);
      expect(find.text('TASKS'), findsOneWidget);
      expect(find.text('NOTES'), findsOneWidget);
      expect(find.text('LOCALHOST PORTS'), findsOneWidget);
      expect(find.text('LOCAL GIT STATUS'), findsOneWidget);
    });
  });
}

class _StubMetricsBridge extends MockWindowsNativeBridge {
  final SystemMetricsSnapshot _snapshot;
  _StubMetricsBridge(this._snapshot);

  @override
  Future<SystemMetricsSnapshot> readSystemMetrics() async => _snapshot;
}
