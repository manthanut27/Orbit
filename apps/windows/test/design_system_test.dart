import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_windows/app/orbit_providers.dart';
import 'package:orbit_windows/core/theme/orbit_backdrop.dart';
import 'package:orbit_windows/core/theme/orbit_glass.dart';
import 'package:orbit_windows/core/theme/orbit_tokens.dart';
import 'package:orbit_windows/features/dashboard/widget_frame.dart';

void main() {
  group('OrbitTokens (Orbit Island Pitch-Black)', () {
    test('defines pitch-black surface, Apple dark-mode blue accent, and tabular figures', () {
      expect(OrbitTokens.bgCanvas, const Color(0xFF000000));
      expect(OrbitTokens.bgSurface, const Color(0xFF000000));
      expect(OrbitTokens.accentPrimary, const Color(0xFF0A84FF));
      expect(OrbitTokens.ledgeOrange, const Color(0xFFFF9F0A));
      expect(OrbitTokens.ledgeGreen, const Color(0xFF30D158));
      expect(OrbitTokens.ledgeRed, const Color(0xFFFF453A));

      final mono = OrbitTokens.tabularStyle(fontSize: 14);
      expect(mono.fontFamily, OrbitTokens.fontMono);
      expect(mono.fontFeatures, contains(const FontFeature.tabularFigures()));

      for (final tone in OrbitStatusTone.values) {
        expect(tone.label.isNotEmpty, isTrue);
        expect(tone.color.a, greaterThan(0));
      }
    });

    test('highContrastTheme provides pure black surface and crisp white borders', () {
      final hc = OrbitTokens.highContrastTheme();
      expect(hc.scaffoldBackgroundColor, Colors.black);
      expect(hc.colorScheme.onSurface, Colors.white);
      expect(OrbitTokens.effectiveDuration(OrbitTokens.motionStandard, reducedMotion: true),
          Duration.zero);
    });
  });

  group('OrbitGlassSurface adaptive fallback', () {
    testWidgets('uses BackdropFilter on AC and disables it on low-battery/high-contrast',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: OrbitGlassSurface(
              useBlur: true,
              pitchBlack: false,
              onBattery: false,
              lowBattery: false,
              highContrast: false,
              child: Text('AC'),
            ),
          ),
        ),
      );
      expect(find.byType(BackdropFilter), findsOneWidget);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: OrbitGlassSurface(
              useBlur: true,
              pitchBlack: false,
              onBattery: true,
              child: Text('Battery'),
            ),
          ),
        ),
      );
      expect(find.byType(BackdropFilter), findsOneWidget);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: OrbitGlassSurface(
              useBlur: true,
              pitchBlack: false,
              lowBattery: true,
              child: Text('Low Battery'),
            ),
          ),
        ),
      );
      expect(find.byType(BackdropFilter), findsNothing);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: OrbitGlassSurface(
              useBlur: true,
              pitchBlack: false,
              highContrast: true,
              child: Text('High Contrast'),
            ),
          ),
        ),
      );
      expect(find.byType(BackdropFilter), findsNothing);
    });
  });

  group('OrbitBackdrop (Floating Paths)', () {
    test('generates 36 deterministic cubic Bezier paths per layer', () {
      final a = OrbitBackdrop.buildPaths(position: 1);
      final b = OrbitBackdrop.buildPaths(position: 1);
      final mirrored = OrbitBackdrop.buildPaths(position: -1);

      expect(a.length, 36);
      expect(mirrored.length, 36);
      for (var i = 0; i < 36; i++) {
        expect(a[i].durationSeconds, inInclusiveRange(20.0, 30.0));
        expect(a[i].durationSeconds, b[i].durationSeconds);
        expect(a[i].strokeWidth, closeTo(0.5 + i * 0.03, 1e-6));
        expect(a[i].opacity, inInclusiveRange(0.04, 0.22));
      }
    });

    testWidgets('renders inside RepaintBoundary and pauses cleanly on battery/reduced-motion',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: SizedBox(
            width: 800,
            height: 600,
            child: OrbitBackdrop(animate: true, onBattery: true),
          ),
        ),
      );
      expect(find.byType(RepaintBoundary), findsWidgets);
      expect(find.byType(CustomPaint), findsWidgets);

      await tester.pumpWidget(
        const MaterialApp(
          home: SizedBox(
            width: 800,
            height: 600,
            child: OrbitBackdrop(animate: true, reducedMotion: true),
          ),
        ),
      );
      expect(find.byType(CustomPaint), findsWidgets);
    });
  });

  group('DraggableResizableWidgetFrame', () {
    test('snaps coordinates to 8px grid and clamps resize bounds', () {
      expect(DraggableResizableWidgetFrame.snapToGrid(11), 8);
      expect(DraggableResizableWidgetFrame.snapToGrid(13), 16);
      expect(DraggableResizableWidgetFrame.snapToGrid(24), 24);

      expect(
        DraggableResizableWidgetFrame.clampSize(const Size(100, 90)),
        const Size(240, 180),
      );
      expect(
        DraggableResizableWidgetFrame.clampSize(const Size(1200, 800)),
        const Size(900, 650),
      );
      expect(
        DraggableResizableWidgetFrame.clampSize(const Size(301, 211)),
        const Size(304, 208),
      );
    });

    testWidgets('renders with RepaintBoundary and 0ms duration on reduced-motion',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Stack(
            children: [
              DraggableResizableWidgetFrame(
                placement: const WidgetPlacement(
                  instanceId: 'tasks-1',
                  widgetType: 'tasks',
                  x: 16,
                  y: 16,
                  width: 320,
                  height: 240,
                ),
                title: 'Tasks',
                icon: Icons.check_box_outlined,
                reducedMotion: true,
                onMove: (_) {},
                onResize: (_) {},
                onHide: () {},
                child: const Text('Body'),
              ),
            ],
          ),
        ),
      );

      final scale = tester.widget<AnimatedScale>(find.byType(AnimatedScale));
      expect(scale.duration, Duration.zero);
      expect(find.text('TASKS'), findsOneWidget);
      expect(find.byType(OrbitGlassSurface), findsOneWidget);
    });
  });
}
