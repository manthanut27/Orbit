import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/app_config.dart';
import '../errors/orbit_error.dart';

typedef AccessTokenProvider = Future<String?> Function();

class OrbitApiClient {
  final String baseUrl;
  final http.Client _http;
  final AccessTokenProvider _tokenProvider;

  OrbitApiClient({
    String? baseUrl,
    http.Client? httpClient,
    required this._tokenProvider,
  })  : baseUrl = (baseUrl ?? AppConfig.backendBaseUrl).replaceAll(RegExp(r'/$'), ''),
        _http = httpClient ?? http.Client();

  Future<Map<String, dynamic>> get(String path, {bool requireAuth = true}) async {
    return _request('GET', path, requireAuth: requireAuth);
  }

  Future<Map<String, dynamic>> post(
    String path, {
    Map<String, dynamic>? body,
    bool requireAuth = true,
  }) async {
    return _request('POST', path, body: body, requireAuth: requireAuth);
  }

  Future<Map<String, dynamic>> put(
    String path, {
    Map<String, dynamic>? body,
    bool requireAuth = true,
  }) async {
    return _request('PUT', path, body: body, requireAuth: requireAuth);
  }

  Future<Map<String, dynamic>> patch(
    String path, {
    Map<String, dynamic>? body,
    bool requireAuth = true,
  }) async {
    return _request('PATCH', path, body: body, requireAuth: requireAuth);
  }

  Future<Map<String, dynamic>> delete(String path, {bool requireAuth = true}) async {
    return _request('DELETE', path, requireAuth: requireAuth);
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    required bool requireAuth,
  }) async {
    final headers = <String, String>{
      'Accept': 'application/json',
      if (body != null) 'Content-Type': 'application/json',
    };

    if (requireAuth) {
      final token = await _tokenProvider();
      if (token == null || token.isEmpty) {
        throw const OrbitError(
          code: 'UNAUTHORIZED',
          message: 'Please sign in to synchronize with the cloud.',
          statusCode: 401,
        );
      }
      headers['Authorization'] = 'Bearer $token';
    }

    final uri = Uri.parse('$baseUrl$path');
    final encoded = body != null ? jsonEncode(body) : null;

    http.Response res;
    try {
      switch (method) {
        case 'GET':
          res = await _http.get(uri, headers: headers).timeout(const Duration(seconds: 20));
          break;
        case 'POST':
          res = await _http.post(uri, headers: headers, body: encoded).timeout(const Duration(seconds: 20));
          break;
        case 'PUT':
          res = await _http.put(uri, headers: headers, body: encoded).timeout(const Duration(seconds: 20));
          break;
        case 'PATCH':
          res = await _http.patch(uri, headers: headers, body: encoded).timeout(const Duration(seconds: 20));
          break;
        case 'DELETE':
          res = await _http.delete(uri, headers: headers).timeout(const Duration(seconds: 20));
          break;
        default:
          throw OrbitError(code: 'BAD_REQUEST', message: 'Unsupported HTTP method $method');
      }
    } catch (e) {
      if (e is OrbitError) rethrow;
      throw const OrbitError(
        code: 'NETWORK_ERROR',
        message: 'Unable to reach Orbit backend. Working offline.',
      );
    }

    Map<String, dynamic> decoded;
    if (res.body.isEmpty) {
      decoded = <String, dynamic>{};
    } else {
      try {
        final raw = jsonDecode(res.body);
        decoded = raw is Map<String, dynamic> ? raw : <String, dynamic>{};
      } on FormatException {
        decoded = <String, dynamic>{};
      }
    }

    if (res.statusCode >= 400) {
      final errObj = decoded['error'] as Map<String, dynamic>?;
      throw OrbitError(
        code: errObj?['code']?.toString() ?? 'HTTP_${res.statusCode}',
        message: errObj?['message']?.toString() ?? 'Request failed (${res.statusCode})',
        statusCode: res.statusCode,
      );
    }

    return decoded;
  }
}
