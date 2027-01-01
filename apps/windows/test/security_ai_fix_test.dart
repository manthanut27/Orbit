import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orbit_windows/app/orbit_providers.dart';
import 'package:orbit_windows/core/errors/orbit_error.dart';
import 'package:orbit_windows/core/security/secure_storage_service.dart';
import 'package:orbit_windows/features/ai/gemini_service.dart';
import 'package:orbit_windows/features/dashboard/utility_widgets.dart';
import 'package:orbit_windows/features/voice/gemini_audio_service.dart';
import 'package:win32/win32.dart';

class _ThrowingGeminiService extends GeminiService {
  final Object errorToThrow;

  _ThrowingGeminiService({required this.errorToThrow})
      : super(secureStorage: InMemorySecureStorageService());

  @override
  Future<GeminiTurnResponse> sendPrompt(String userPrompt) async {
    throw errorToThrow;
  }
}

void main() {
  group('WindowsSecureStorageService CredWrite failure handling', () {
    test('throws OrbitError without leaking secret value when CredWrite fails',
        () async {
      const secretValue = 'AIzaSuperSecretValueThatMustNeverLeak12345';
      final storage = WindowsSecureStorageService(
        credWrite: (_, _) =>
            const Win32Result(value: false, error: ERROR_ACCESS_DENIED),
      );

      Object? caught;
      try {
        await storage.setGeminiApiKey(secretValue);
      } catch (e) {
        caught = e;
      }

      expect(caught, isA<OrbitError>());
      final err = caught! as OrbitError;
      expect(err.code, 'SECURE_STORAGE_WRITE_FAILED');
      expect(err.message, contains('Win32 error 5'));
      expect(err.message, isNot(contains(secretValue)));
      expect(err.toString(), isNot(contains(secretValue)));
    });
  });

  group('Gemini API key header transport', () {
    const fakeKey = 'AIzaHeaderOnlySecretKey1234567890';

    test('validateApiKey sends x-goog-api-key header and omits ?key=',
        () async {
      late Uri capturedUri;
      late Map<String, String> capturedHeaders;

      final client = MockClient((request) async {
        capturedUri = request.url;
        capturedHeaders = request.headers;
        return http.Response('{}', 200);
      });

      final service = GeminiService(
        secureStorage: InMemorySecureStorageService(),
        httpClient: client,
      );

      final ok = await service.validateApiKey(fakeKey);
      expect(ok, isTrue);
      expect(capturedUri.queryParameters.containsKey('key'), isFalse);
      expect(capturedUri.toString(), isNot(contains(fakeKey)));
      expect(capturedHeaders['x-goog-api-key'], fakeKey);
    });

    test('sendPrompt sends x-goog-api-key header and omits ?key=', () async {
      late Uri capturedUri;
      late Map<String, String> capturedHeaders;

      final storage = InMemorySecureStorageService();
      await storage.setGeminiApiKey(fakeKey);

      final client = MockClient((request) async {
        capturedUri = request.url;
        capturedHeaders = request.headers;
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'text': 'Hello from Gemini'},
                  ],
                },
              },
            ],
          }),
          200,
        );
      });

      final service = GeminiService(
        secureStorage: storage,
        httpClient: client,
      );

      final response = await service.sendPrompt('Hi');
      expect(response.text, 'Hello from Gemini');
      expect(capturedUri.queryParameters.containsKey('key'), isFalse);
      expect(capturedUri.toString(), isNot(contains(fakeKey)));
      expect(capturedHeaders['x-goog-api-key'], fakeKey);
    });

    test('GeminiAudioService sends x-goog-api-key header and omits ?key=',
        () async {
      late Uri capturedUri;
      late Map<String, String> capturedHeaders;

      final wav = Uint8List(44 + 64);
      final client = MockClient((request) async {
        capturedUri = request.url;
        capturedHeaders = request.headers;
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'text': 'test transcript'},
                  ],
                },
              },
            ],
          }),
          200,
        );
      });

      final service = GeminiAudioService(httpClient: client);
      final transcript = await service.transcribeWav(wav, apiKey: fakeKey);
      expect(transcript, 'test transcript');
      expect(capturedUri.queryParameters.containsKey('key'), isFalse);
      expect(capturedUri.toString(), isNot(contains(fakeKey)));
      expect(capturedHeaders['x-goog-api-key'], fakeKey);
    });
  });

  group('AiCompanionWidget error redaction', () {
    testWidgets('redacts AIza token in thrown errors before displaying',
        (tester) async {
      const leakedKey = 'AIzaLeakedInExceptionToken987654321';
      final fakeGemini = _ThrowingGeminiService(
        errorToThrow: Exception('Request failed for key $leakedKey'),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            geminiServiceProvider.overrideWithValue(fakeGemini),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 400,
                child: AiCompanionWidget(),
              ),
            ),
          ),
        ),
      );

      await tester.enterText(find.byType(TextField), 'hello');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      final richTexts = tester
          .widgetList<RichText>(find.byType(RichText))
          .map((w) => w.text.toPlainText())
          .toList();

      expect(
        richTexts.any((t) => t.contains('[REDACTED_API_KEY]')),
        isTrue,
        reason: 'Expected redacted placeholder in rendered error bubble: $richTexts',
      );
      expect(
        richTexts.any((t) => t.contains(leakedKey)),
        isFalse,
        reason: 'Expected AIza key to never appear in rendered error bubble: $richTexts',
      );
    });
  });
}
