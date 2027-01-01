import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../../core/errors/orbit_error.dart';
import '../ai/gemini_service.dart';

/// Direct client-side Gemini REST audio transcription service.
///
/// Privacy invariants:
/// - Never sends the user's BYO Gemini key to the Orbit backend.
/// - Never logs API keys, raw audio bytes, or transcripts.
/// - Always redacts API keys from error messages.
class GeminiAudioService {
  static const String defaultModel = 'gemini-2.5-flash';
  static const String transcriptionPrompt =
      'Transcribe the audio verbatim. Output only the spoken words with no '
      'preamble, labels, commentary, or extra quotes. Preserve exact app names, '
      'contact names, and any quoted message text (for example: hi). If there '
      'is no intelligible speech, output an empty string.';

  final http.Client _http;

  GeminiAudioService({http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  Future<String> transcribeWav(
    Uint8List wavBytes, {
    required String apiKey,
    String model = defaultModel,
  }) async {
    final trimmedKey = apiKey.trim();
    if (trimmedKey.isEmpty) {
      throw const OrbitError(
        code: 'MISSING_GEMINI_KEY',
        message: 'Add your Gemini API key in Settings to use voice transcription.',
      );
    }

    if (wavBytes.length <= 44) {
      throw const OrbitError(
        code: 'EMPTY_AUDIO',
        message: 'No audio was captured. Hold and speak clearly, then try again.',
      );
    }

    final safeModel = model.trim().isEmpty ? defaultModel : model.trim();
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$safeModel:generateContent',
    );

    final body = {
      'contents': [
        {
          'role': 'user',
          'parts': [
            {'text': transcriptionPrompt},
            {
              'inlineData': {
                'mimeType': 'audio/wav',
                'data': base64Encode(wavBytes),
              },
            },
          ],
        },
      ],
    };

    try {
      final res = await _http
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'x-goog-api-key': trimmedKey,
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 30));

      if (res.statusCode == 401 || res.statusCode == 403) {
        throw const OrbitError(
          code: 'INVALID_GEMINI_KEY',
          message: 'Gemini API key was rejected. Check your key in Settings.',
          statusCode: 401,
        );
      }
      if (res.statusCode == 429) {
        throw const OrbitError(
          code: 'GEMINI_QUOTA',
          message: 'Gemini API quota exceeded. Please try again later.',
          statusCode: 429,
        );
      }
      if (res.statusCode >= 400) {
        throw OrbitError(
          code: 'GEMINI_ERROR',
          message: redactApiKey(
            'Gemini transcription failed (${res.statusCode}).',
            knownKey: trimmedKey,
          ),
          statusCode: res.statusCode,
        );
      }

      final decoded = jsonDecode(res.body) as Map<String, dynamic>;
      final candidates = decoded['candidates'] as List<dynamic>?;
      if (candidates == null || candidates.isEmpty) {
        return '';
      }

      final firstCandidate = candidates.first;
      if (firstCandidate is! Map<String, dynamic>) {
        return '';
      }

      final content = firstCandidate['content'] as Map<String, dynamic>?;
      final parts = content?['parts'] as List<dynamic>? ?? const [];

      final buffer = StringBuffer();
      for (final rawPart in parts) {
        if (rawPart is Map<String, dynamic> && rawPart['text'] is String) {
          buffer.write(rawPart['text'] as String);
        }
      }
      return buffer.toString().trim();
    } on OrbitError {
      rethrow;
    } catch (e) {
      throw OrbitError(
        code: 'GEMINI_NETWORK_ERROR',
        message: redactApiKey(e.toString(), knownKey: trimmedKey),
      );
    }
  }
}
