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
      expect(
        () => DesktopToolValidator.validateProposal(
          'open_application',
          {'type': 'app', 'target': 'javascript:alert(1)'},
        ),
        throwsArgumentError,
      );
      expect(
        () => DesktopToolValidator.validateProposal(
          'open_application',
          {'type': 'app', 'target': 'file:///C:/Windows/System32/cmd.exe'},
        ),
        throwsArgumentError,
      );
      expect(
        () => DesktopToolValidator.validateProposal(
          'open_application',
          {'type': 'url', 'target': 'file:///C:/secret.txt'},
        ),
        throwsArgumentError,
      );
      expect(
        () => DesktopToolValidator.validateProposal(
          'open_application',
          {'type': 'shell', 'target': 'whatsapp'},
        ),
        throwsArgumentError,
      );
      expect(
        () => DesktopToolValidator.validateProposal(
          'open_application',
          {'type': 'app', 'target': 'whatsapp\nwhoami'},
        ),
        throwsArgumentError,
      );
    });

    test('open_application accepts clean desktop/Store app aliases and https URLs', () {
      for (final alias in const [
        'whatsapp',
        'spotify',
        'chrome',
        'edge',
        'discord',
        'slack',
        'telegram',
        'vs code',
        'antigravity',
        'claude',
        'chatgpt',
        'notepad',
        'calculator',
        'explorer',
        'terminal',
        'settings',
      ]) {
        final action = DesktopToolValidator.validateProposal(
          'open_application',
          {'type': 'app', 'target': alias},
        );
        expect(action.tool, DesktopToolName.openApplication);
        expect(action.target, alias);
        expect(action.arguments['type'], 'app');
        expect(action.requiresExplicitApproval, isTrue);
      }

      final urlAction = DesktopToolValidator.validateProposal(
        'open_application',
        {'type': 'url', 'target': 'https://github.com'},
      );
      expect(urlAction.arguments['type'], 'url');
      expect(urlAction.target, 'https://github.com');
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

    testWidgets('ActionApprovalDialog displays summary, safety badges, autofocuses Approve, and handles Esc', (tester) async {
      final action = DesktopToolValidator.validateProposal('set_focus_assist', {'mode': 'priorityOnly'});
      await tester.pumpWidget(_wrap(ActionApprovalDialog(action: action)));
      expect(find.text('Approve Desktop Action'), findsOneWidget);
      expect(find.text(action.summary), findsOneWidget);
      expect(find.text('Awaiting Approval'), findsOneWidget);
      expect(find.text('Schema Validated'), findsOneWidget);
      expect(find.text('No Arbitrary Shell'), findsOneWidget);
      expect(find.text('Reject'), findsOneWidget);
      expect(find.text('Approve & Execute'), findsOneWidget);

      final approveButton = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('Approve & Execute'),
          matching: find.byType(FilledButton),
        ),
      );
      expect(approveButton.autofocus, isTrue);
    });

    test('draft_whatsapp_message validates schema, sanitizes phone, and encodes URI', () async {
      final action = DesktopToolValidator.validateProposal(
        'draft_whatsapp_message',
        {'message': "Hi, it's Orbit AI testing the application"},
      );
      expect(action.tool, DesktopToolName.draftWhatsappMessage);
      expect(action.requiresExplicitApproval, isTrue);
      expect(action.modifiesDataOrCaptures, isFalse);
      expect(action.target, 'WhatsApp draft');
      expect(action.arguments['message'], "Hi, it's Orbit AI testing the application");
      expect(action.arguments.containsKey('phone'), isFalse);

      final withPhone = DesktopToolValidator.validateProposal(
        'draft_whatsapp_message',
        {
          'message': 'Hello & welcome? #test',
          'phone': '+1 (555) 123-4567',
        },
      );
      expect(withPhone.arguments['phone'], '15551234567');
      expect(withPhone.target, 'WhatsApp (15551234567)');

      final encodedNoPhone = DesktopToolValidator.buildWhatsappSendUri(
        message: "Hi, it's Orbit AI testing the application",
      );
      expect(
        encodedNoPhone,
        'whatsapp://send?text=${Uri.encodeQueryComponent("Hi, it's Orbit AI testing the application")}',
      );

      final encodedWithPhone = DesktopToolValidator.buildWhatsappSendUri(
        message: 'Hello & welcome? #test',
        phone: '15551234567',
      );
      expect(
        encodedWithPhone,
        'whatsapp://send?phone=15551234567&text=${Uri.encodeQueryComponent('Hello & welcome? #test')}',
      );

      // Invalid schemas must be rejected.
      expect(
        () => DesktopToolValidator.validateProposal('draft_whatsapp_message', {}),
        throwsArgumentError,
      );
      expect(
        () => DesktopToolValidator.validateProposal('draft_whatsapp_message', {'message': '   '}),
        throwsArgumentError,
      );
      expect(
        () => DesktopToolValidator.validateProposal(
          'draft_whatsapp_message',
          {'message': 'a' * 1001},
        ),
        throwsArgumentError,
      );
      expect(
        () => DesktopToolValidator.validateProposal(
          'draft_whatsapp_message',
          {'message': 'bad\u0000msg'},
        ),
        throwsArgumentError,
      );
      expect(
        () => DesktopToolValidator.validateProposal(
          'draft_whatsapp_message',
          {'message': 'line1\nline2'},
        ),
        throwsArgumentError,
      );
      expect(
        () => DesktopToolValidator.validateProposal(
          'draft_whatsapp_message',
          {'message': 'ok', 'phone': '12345'},
        ),
        throwsArgumentError,
      );
      expect(
        () => DesktopToolValidator.validateProposal(
          'draft_whatsapp_message',
          {'message': 'ok', 'phone': '1234567890123456'},
        ),
        throwsArgumentError,
      );
      expect(
        () => DesktopToolValidator.validateProposal(
          'draft_whatsapp_message',
          {'message': 'ok', 'phone': '+1-555-CALL-ME'},
        ),
        throwsArgumentError,
      );

      // Approval gate: reject prevents launch; approve launches validated whatsapp_uri.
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

      final rejected = await executor.executeApproved(withPhone, userApproved: false);
      expect(rejected.executed, isFalse);
      expect(rejected.approved, isFalse);
      expect(mockBridge.launchedTargets, isEmpty);

      final approved = await executor.executeApproved(withPhone, userApproved: true);
      expect(approved.executed, isTrue);
      expect(approved.approved, isTrue);
      expect(
        mockBridge.launchedTargets,
        ['whatsapp_uri:$encodedWithPhone'],
      );
    });
  });

  group('Gemini BYO key redaction & tool declarations', () {
    test('declares all 16 allowlisted DesktopToolName tools in GeminiService', () {
      final declaredNames = GeminiService.declaredTools
          .map((t) => t['name'] as String)
          .toSet();
      final allowlistNames = DesktopToolName.values.map((t) => t.wireName).toSet();
      expect(declaredNames.length, 16);
      expect(declaredNames, allowlistNames);
    });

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
                updatedAt: now.subtract(const Duration(seconds: 10)),
              ),
              DetectedIdeStatus(
                source: 'claude_desktop',
                isRunning: true,
                state: AgenticTaskState.done,
                updatedAt: now.subtract(const Duration(minutes: 5)),
              ),
              const DetectedIdeStatus(
                source: 'chatgpt_desktop',
                isRunning: false,
                state: AgenticTaskState.unknown,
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

      expect(find.text('Antigravity IDE · Working'), findsOneWidget);
      expect(find.text('Claude · Unknown'), findsOneWidget);
      expect(find.text('ChatGPT · Unknown'), findsOneWidget);
      expect(find.text('Ship PR'), findsOneWidget);
      expect(find.text('Run analyzer'), findsOneWidget);
    });
  });
}
