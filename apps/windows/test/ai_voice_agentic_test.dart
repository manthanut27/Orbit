import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orbit_windows/core/networking/api_client.dart';
import 'package:orbit_windows/core/theme/orbit_tokens.dart';
import 'package:orbit_windows/features/agentic/agentic_mode_hub.dart';
import 'package:orbit_windows/features/ai/action_approval_dialog.dart';
import 'package:orbit_windows/features/ai/desktop_tools.dart';
import 'package:orbit_windows/features/ai/gemini_service.dart';
import 'package:orbit_windows/features/voice/voice_control_sheet.dart';
import 'package:orbit_windows/platform/windows/mock_windows_native_bridge.dart';
import 'package:orbit_windows/platform/windows/windows_native_bridge.dart';

Widget _wrap(Widget child) {
  return MaterialApp(
    theme: OrbitTokens.darkTheme(),
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );
}

void main() {
  group('DesktopToolValidator & approval gate', () {
    test('rejects unknown tools and arbitrary shell executables/chaining', () {
      expect(
        () => DesktopToolValidator.validateProposal('run_powershell', {'cmd': 'dir'}),
        throwsArgumentError,
      );
      expect(
        () => DesktopToolValidator.validateProposal(
          'open_application',
          {'target': r'C:\Windows\System32\powershell.exe'},
        ),
        throwsArgumentError,
      );
      expect(
        () => DesktopToolValidator.validateProposal(
          'open_application',
          {'target': 'notepad.exe && whoami'},
        ),
        throwsArgumentError,
      );
    });

    test('validates and rejects invalid schemas for all 6 new typed tools', () {
      // apply_window_snap_preset
      final snap = DesktopToolValidator.validateProposal('apply_window_snap_preset', {
        'presetId': 'left',
        'name': 'Left Half',
        'xFraction': 0.0,
        'yFraction': 0.0,
        'widthFraction': 0.5,
        'heightFraction': 1.0,
      });
      expect(snap.requiresExplicitApproval, isTrue);
      expect(
        () => DesktopToolValidator.validateProposal('apply_window_snap_preset', {
          'presetId': 'bad',
          'xFraction': 0.8,
          'yFraction': 0.0,
          'widthFraction': 0.5,
          'heightFraction': 1.0,
        }),
        throwsArgumentError,
      );

      // launch_app_profile
      final profile = DesktopToolValidator.validateProposal('launch_app_profile', {
        'profileName': 'Dev',
        'targets': [
          {'type': 'url', 'target': 'https://github.com'},
        ],
      });
      expect(profile.requiresExplicitApproval, isTrue);
      expect(
        () => DesktopToolValidator.validateProposal('launch_app_profile', {
          'profileName': 'Bad',
          'targets': [
            {'type': 'app', 'target': 'cmd.exe'},
          ],
        }),
        throwsArgumentError,
      );

      // switch_virtual_desktop
      final vd = DesktopToolValidator.validateProposal('switch_virtual_desktop', {'index': 1});
      expect(vd.requiresExplicitApproval, isTrue);
      expect(
        () => DesktopToolValidator.validateProposal('switch_virtual_desktop', {'index': -1}),
        throwsArgumentError,
      );

      // set_focus_assist
      final fa = DesktopToolValidator.validateProposal('set_focus_assist', {'mode': 'priorityOnly'});
      expect(fa.requiresExplicitApproval, isTrue);
      expect(
        () => DesktopToolValidator.validateProposal('set_focus_assist', {'mode': 'invalid'}),
        throwsArgumentError,
      );

      // set_display_setting
      final disp = DesktopToolValidator.validateProposal('set_display_setting', {'brightnessPercent': 50});
      expect(disp.requiresExplicitApproval, isTrue);
      expect(
        () => DesktopToolValidator.validateProposal('set_display_setting', {'brightnessPercent': 150}),
        throwsArgumentError,
      );

      // control_ambient_mixer
      final mixer = DesktopToolValidator.validateProposal('control_ambient_mixer', {
        'action': 'setVolume',
        'volume': 0.4,
      });
      expect(mixer.requiresExplicitApproval, isTrue);
      expect(
        () => DesktopToolValidator.validateProposal('control_ambient_mixer', {
          'action': 'setVolume',
          'volume': 2.0,
        }),
        throwsArgumentError,
      );
    });

    test('rejecting approval prevents execution in DesktopActionExecutor', () async {
      final mockBridge = MockWindowsNativeBridge();
      final executor = DesktopActionExecutor(
        native: mockBridge,
        api: OrbitApiClient(
          baseUrl: 'https://example.invalid',
          tokenProvider: () async => null,
        ),
        onCreateTask: (_, _) async {},
        onUpdateTask: (_) async {},
      );
      final action = DesktopToolValidator.validateProposal('switch_virtual_desktop', {'index': 1});
      final rejected = await executor.executeApproved(action, userApproved: false);
      expect(rejected.executed, isFalse);
      expect(rejected.approved, isFalse);
    });

    testWidgets('ActionApprovalDialog displays safety badges and Awaiting Approval pill', (tester) async {
      final action = DesktopToolValidator.validateProposal('set_focus_assist', {'mode': 'priorityOnly'});
      await tester.pumpWidget(_wrap(ActionApprovalDialog(action: action)));
      expect(find.text('Approve Desktop Action'), findsOneWidget);
      expect(find.text('Awaiting Approval'), findsOneWidget);
      expect(find.text('Schema Validated'), findsOneWidget);
      expect(find.text('No Arbitrary Shell'), findsOneWidget);
      expect(find.text('Reject'), findsOneWidget);
      expect(find.text('Approve & Execute'), findsOneWidget);
    });
  });

  group('Gemini BYO key redaction', () {
    test('redactApiKey strips known keys, AIza tokens, and query key params', () {
      const fakeKey = 'AIzaSyFakeSecretKeyValue1234567890';
      final raw = 'Failed GET https://example.com?key=$fakeKey error=$fakeKey';
      final redacted = redactApiKey(raw, knownKey: fakeKey);
      expect(redacted, isNot(contains(fakeKey)));
      expect(redacted, contains('[REDACTED_API_KEY]'));
    });
  });

  group('VoiceControlSheet', () {
    testWidgets('review state shows privacy notice and requires explicit Send & Approve', (tester) async {
      String? sentPrompt;
      VoiceDestination? sentDest;

      await tester.pumpWidget(
        _wrap(
          VoiceControlSheet(
            initialState: VoiceControlUiState.review,
            initialTranscript: 'Draft a test plan for Phase 8',
            onConfirmSend: (prompt, dest) {
              sentPrompt = prompt;
              sentDest = dest;
            },
          ),
        ),
      );

      expect(find.text('Audio discarded locally — never saved or logged'), findsOneWidget);
      expect(find.text('Review before sending — nothing auto-dispatches'), findsOneWidget);
      expect(sentPrompt, isNull);

      await tester.tap(find.text('Send & Approve'));
      expect(sentPrompt, 'Draft a test plan for Phase 8');
      expect(sentDest, VoiceDestination.antigravityIde);
    });

    testWidgets('renders permissionDenied and micUnavailable states honestly', (tester) async {
      await tester.pumpWidget(
        _wrap(const VoiceControlSheet(initialState: VoiceControlUiState.permissionDenied)),
      );
      expect(find.textContaining('Microphone permission denied'), findsOneWidget);

      await tester.pumpWidget(
        _wrap(const VoiceControlSheet(initialState: VoiceControlUiState.micUnavailable)),
      );
      expect(find.textContaining('unavailable'), findsOneWidget);
    });
  });

  group('AgenticModeHub', () {
    testWidgets('shows fresh Working state and honest Unknown fallback on stale signals', (tester) async {
      final now = DateTime(2026, 12, 24, 15, 0, 0);
      await tester.pumpWidget(
        _wrap(
          AgenticModeHub(
            nowOverride: now,
            detectedIdes: [
              DetectedIdeStatus(
                source: 'antigravity',
                isRunning: true,
                state: AgenticTaskState.working,
                swarmState: AgenticTaskState.working,
                updatedAt: now.subtract(const Duration(seconds: 10)),
              ),
              DetectedIdeStatus(
                source: 'claude_code',
                isRunning: true,
                state: AgenticTaskState.done,
                updatedAt: now.subtract(const Duration(minutes: 5)),
              ),
            ],
            workflows: const [
              AgenticWorkflow(
                id: 'wf1',
                name: 'Ship PR',
                steps: [
                  AgenticWorkflowStep(
                    id: 's1',
                    title: 'Run analyzer',
                    state: WorkflowStepState.done,
                  ),
                  AgenticWorkflowStep(
                    id: 's2',
                    title: 'Approve action',
                    state: WorkflowStepState.awaitingApproval,
                  ),
                ],
              ),
            ],
          ),
        ),
      );

      expect(find.text('Antigravity · Working'), findsOneWidget);
      expect(find.text('/swarm · Working'), findsOneWidget);
      expect(find.text('Claude Code · Unknown'), findsOneWidget);
      expect(find.text('Ship PR'), findsOneWidget);
      expect(find.text('Run analyzer'), findsOneWidget);
    });
  });
}
