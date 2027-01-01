import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:orbit_windows/core/errors/orbit_error.dart';
import 'package:orbit_windows/features/voice/gemini_audio_service.dart';
import 'package:orbit_windows/features/voice/voice_controller.dart';
import 'package:orbit_windows/features/voice/voice_control_sheet.dart';

Uint8List _fakeWav({int pcmBytes = 320}) {
  final bytes = Uint8List(44 + pcmBytes);
  // Minimal RIFF/WAVE header marker bytes.
  bytes.setRange(0, 4, utf8.encode('RIFF'));
  bytes.setRange(8, 12, utf8.encode('WAVE'));
  bytes.setRange(12, 16, utf8.encode('fmt '));
  bytes.setRange(36, 40, utf8.encode('data'));
  for (var i = 44; i < bytes.length; i++) {
    bytes[i] = i % 255;
  }
  return bytes;
}

class _FakeAudioCaptureClient implements AudioCaptureClient {
  AudioCaptureResult availabilityResult =
      const AudioCaptureResult(status: AudioCaptureStatus.ok);
  AudioCaptureResult startResult =
      const AudioCaptureResult(status: AudioCaptureStatus.ok);
  AudioCaptureResult stopResult =
      const AudioCaptureResult(status: AudioCaptureStatus.empty);
  int cancelCalls = 0;

  @override
  Future<AudioCaptureResult> checkAvailability() async => availabilityResult;

  @override
  Future<AudioCaptureResult> startCapture() async => startResult;

  @override
  Future<AudioCaptureResult> stopCapture() async => stopResult;

  @override
  Future<void> cancelCapture() async {
    cancelCalls++;
  }
}

void main() {
  group('GeminiAudioService', () {
    test('formats inlineData audio/wav request and returns trimmed transcript',
        () async {
      final wav = _fakeWav();
      late Uri capturedUri;
      late Map<String, String> capturedHeaders;
      late Map<String, dynamic> capturedBody;

      final client = MockClient((request) async {
        capturedUri = request.url;
        capturedHeaders = request.headers;
        capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'text': '  Open WhatsApp and say "hi" to Sam  '},
                  ],
                },
              },
            ],
          }),
          200,
        );
      });

      final service = GeminiAudioService(httpClient: client);
      final result = await service.transcribeWav(
        wav,
        apiKey: 'AIzaTestSecretKey1234567890',
        model: 'gemini-2.5-flash',
      );

      expect(result, 'Open WhatsApp and say "hi" to Sam');
      expect(
        capturedUri.path,
        contains('/v1beta/models/gemini-2.5-flash:generateContent'),
      );
      expect(capturedUri.queryParameters.containsKey('key'), isFalse);
      expect(capturedHeaders['x-goog-api-key'], 'AIzaTestSecretKey1234567890');

      final parts = ((capturedBody['contents'] as List).first
          as Map<String, dynamic>)['parts'] as List;
      expect(parts.length, 2);
      expect(parts[0]['text'], GeminiAudioService.transcriptionPrompt);
      expect(parts[1]['inlineData']['mimeType'], 'audio/wav');
      expect(parts[1]['inlineData']['data'], base64Encode(wav));
    });

    test('throws MISSING_GEMINI_KEY when key is blank', () async {
      final service = GeminiAudioService(
        httpClient: MockClient((_) async => http.Response('{}', 200)),
      );

      expect(
        () => service.transcribeWav(_fakeWav(), apiKey: '   '),
        throwsA(
          isA<OrbitError>().having((e) => e.code, 'code', 'MISSING_GEMINI_KEY'),
        ),
      );
    });

    test('throws EMPTY_AUDIO when wav has no PCM payload', () async {
      final service = GeminiAudioService(
        httpClient: MockClient((_) async => http.Response('{}', 200)),
      );

      expect(
        () => service.transcribeWav(Uint8List(44), apiKey: 'AIzaValidKey12345'),
        throwsA(
          isA<OrbitError>().having((e) => e.code, 'code', 'EMPTY_AUDIO'),
        ),
      );
    });

    test('redacts API key from network exception messages', () async {
      const secretKey = 'AIzaSuperSecretKey9999999';
      final service = GeminiAudioService(
        httpClient: MockClient((_) async {
          throw Exception('Connection failed for ?key=$secretKey');
        }),
      );

      try {
        await service.transcribeWav(_fakeWav(), apiKey: secretKey);
        fail('Expected OrbitError');
      } on OrbitError catch (e) {
        expect(e.code, 'GEMINI_NETWORK_ERROR');
        expect(e.message, isNot(contains(secretKey)));
        expect(e.message, contains('[REDACTED_API_KEY]'));
      }
    });

    test('maps 401/403 to INVALID_GEMINI_KEY', () async {
      final service = GeminiAudioService(
        httpClient: MockClient((_) async => http.Response('forbidden', 403)),
      );

      expect(
        () => service.transcribeWav(_fakeWav(), apiKey: 'AIzaBadKey1234567'),
        throwsA(
          isA<OrbitError>().having((e) => e.code, 'code', 'INVALID_GEMINI_KEY'),
        ),
      );
    });
  });

  group('VoiceController', () {
    test('transitions idle -> listening -> transcribing -> review', () async {
      final fakeCapture = _FakeAudioCaptureClient()
        ..stopResult = AudioCaptureResult(
          status: AudioCaptureStatus.ok,
          wavBytes: _fakeWav(),
          durationMs: 1200,
        );
      final observedStates = <VoiceControlUiState>[];
      final controller = VoiceController(
        captureClient: fakeCapture,
        transcribeWav: (bytes, {required apiKey, model = ''}) async {
          expect(bytes.length, 44 + 320);
          return 'Message Alice "hi" on WhatsApp';
        },
      );
      controller.addListener(() => observedStates.add(controller.state));

      final started = await controller.startListening();
      expect(started, isTrue);
      expect(controller.state, VoiceControlUiState.listening);

      await controller.stopAndTranscribe(apiKey: 'AIzaTestKey123456');

      expect(controller.state, VoiceControlUiState.review);
      expect(controller.transcript, 'Message Alice "hi" on WhatsApp');
      expect(controller.lastDurationMs, 1200);
      expect(observedStates, [
        VoiceControlUiState.listening,
        VoiceControlUiState.transcribing,
        VoiceControlUiState.review,
      ]);
      // Ensure transient buffer was zeroed after transcription.
      expect(fakeCapture.stopResult.wavBytes!.every((b) => b == 0), isTrue);
    });

    test('handles micUnavailable transition', () async {
      final fakeCapture = _FakeAudioCaptureClient()
        ..startResult = const AudioCaptureResult(
          status: AudioCaptureStatus.micUnavailable,
          message: 'No microphone device detected.',
        );
      final controller = VoiceController(
        captureClient: fakeCapture,
        transcribeWav: (_, {required apiKey, model = ''}) async => '',
      );

      final started = await controller.startListening();
      expect(started, isFalse);
      expect(controller.state, VoiceControlUiState.micUnavailable);
      expect(controller.errorMessage, contains('No microphone'));
    });

    test('handles permissionDenied transition', () async {
      final fakeCapture = _FakeAudioCaptureClient()
        ..startResult = const AudioCaptureResult(
          status: AudioCaptureStatus.permissionDenied,
          message: 'Permission denied.',
        );
      final controller = VoiceController(
        captureClient: fakeCapture,
        transcribeWav: (_, {required apiKey, model = ''}) async => '',
      );

      final started = await controller.startListening();
      expect(started, isFalse);
      expect(controller.state, VoiceControlUiState.permissionDenied);
      expect(controller.errorMessage, contains('Permission denied'));
    });

    test('cancel discards audio and returns to idle without calling STT',
        () async {
      var sttCalls = 0;
      final fakeCapture = _FakeAudioCaptureClient();
      final controller = VoiceController(
        captureClient: fakeCapture,
        transcribeWav: (_, {required apiKey, model = ''}) async {
          sttCalls++;
          return 'should not run';
        },
      );

      await controller.startListening();
      expect(controller.state, VoiceControlUiState.listening);

      await controller.cancel();
      expect(fakeCapture.cancelCalls, 1);
      expect(sttCalls, 0);
      expect(controller.state, VoiceControlUiState.idle);
      expect(controller.transcript, isEmpty);
      expect(controller.lastDurationMs, isNull);
    });

    test('redacts API key when STT throws', () async {
      const secretKey = 'AIzaVoiceSecretKey888888';
      final fakeCapture = _FakeAudioCaptureClient()
        ..stopResult = AudioCaptureResult(
          status: AudioCaptureStatus.ok,
          wavBytes: _fakeWav(),
          durationMs: 500,
        );
      final controller = VoiceController(
        captureClient: fakeCapture,
        transcribeWav: (_, {required apiKey, model = ''}) async {
          throw Exception('Failed with key $secretKey');
        },
      );

      await controller.startListening();
      await controller.stopAndTranscribe(apiKey: secretKey);

      expect(controller.state, VoiceControlUiState.error);
      expect(controller.errorMessage, isNot(contains(secretKey)));
      expect(controller.errorMessage, contains('[REDACTED_API_KEY]'));
    });

    test('handles unmodifiable MethodChannel Uint8List without throwing',
        () async {
      final readOnlyWav = _fakeWav().asUnmodifiableView();
      final fakeCapture = _FakeAudioCaptureClient()
        ..stopResult = AudioCaptureResult(
          status: AudioCaptureStatus.ok,
          wavBytes: readOnlyWav,
          durationMs: 900,
        );
      final controller = VoiceController(
        captureClient: fakeCapture,
        transcribeWav: (_, {required apiKey, model = ''}) async =>
            'open whatsapp',
      );

      await controller.startListening();
      await controller.stopAndTranscribe(apiKey: 'AIzaTestKey123456');

      expect(controller.state, VoiceControlUiState.review);
      expect(controller.transcript, 'open whatsapp');
    });

    test('dispose mid-flight during cancel and stop does not throw', () async {
      final fakeCapture = _FakeAudioCaptureClient()
        ..stopResult = AudioCaptureResult(
          status: AudioCaptureStatus.ok,
          wavBytes: _fakeWav().asUnmodifiableView(),
          durationMs: 600,
        );
      final controller = VoiceController(
        captureClient: fakeCapture,
        transcribeWav: (_, {required apiKey, model = ''}) async {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return 'late result';
        },
      );

      await controller.startListening();
      final stopFuture = controller.stopAndTranscribe(apiKey: 'AIzaTest123');
      final cancelFuture = controller.cancel();
      controller.dispose();

      await Future.wait([stopFuture, cancelFuture]);
      expect(fakeCapture.cancelCalls, 1);
    });
  });
}
