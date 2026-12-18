
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class ApiService {
  static const String _override = String.fromEnvironment('API_URL');

  static String get baseUrl {
    if (_override.isNotEmpty) return _override;

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://178.92.120.250:3001';
    }

    return 'http://178.92.120.250:3001';
  }

  static const Duration connectionTimeout = Duration(seconds: 8);
  static const Duration modelsTimeout = Duration(seconds: 15);
  static const Duration chatTimeout = Duration(seconds: 60);
  static const Duration jobTimeout = Duration(seconds: 10);
  static const Duration searchTimeout = Duration(seconds: 45);

  static Map<String, dynamic> _decode(http.Response response) {
    dynamic decoded;

    try {
      decoded = jsonDecode(response.body);
    } catch (_) {
      throw Exception(
        'Backend sent a non-JSON reply (HTTP ${response.statusCode}). '
        'Check that $baseUrl is your PARRY AI server.',
      );
    }

    if (decoded is! Map) {
      throw Exception('Invalid response from PARRY AI backend.');
    }

    return Map<String, dynamic>.from(decoded);
  }

  static String _errorOf(Map<String, dynamic> data, String fallback) {
    return (data['message'] ?? data['error'] ?? fallback).toString();
  }

  static Future<Map<String, dynamic>> searchWeb(String query) async {
    final cleanedQuery = query.trim();

    if (cleanedQuery.isEmpty) {
      throw Exception('Enter a search query.');
    }

    try {
      final uri = Uri.parse('$baseUrl/api/search/test').replace(
        queryParameters: {'q': cleanedQuery},
      );

      final response = await http.get(uri).timeout(searchTimeout);
      final data = _decode(response);

      if (response.statusCode != 200 || data['status'] != 'success') {
        throw Exception(_errorOf(data, 'Live web search failed.'));
      }

      if (data['sources'] is! List) {
        throw Exception('Backend returned no valid search results.');
      }

      return data;
    } on TimeoutException {
      throw Exception('Web search timed out. Try again.');
    } catch (e) {
      if (e is Exception) rethrow;
      throw Exception('Could not perform web search: $e');
    }
  }

  static Future<String> testConnection() async {
    try {
      final response =
          await http.get(Uri.parse('$baseUrl/')).timeout(connectionTimeout);

      if (response.statusCode < 500) {
        return 'Backend reachable at $baseUrl (HTTP ${response.statusCode}).';
      }

      return 'Backend error at $baseUrl: HTTP ${response.statusCode}';
    } on TimeoutException {
      return 'Connection to $baseUrl timed out. Is the server running?';
    } catch (e) {
      return 'Connection to $baseUrl failed: $e';
    }
  }

  static Future<Map<String, dynamic>> testBackend() async {
    final connection = await testConnection();
    final reachable = connection.startsWith('Backend reachable');

    if (!reachable) {
      return {
        'connected': false,
        'message': connection,
        'modelCount': 0,
      };
    }

    try {
      final models = await fetchModels();

      return {
        'connected': true,
        'message': connection,
        'modelCount': models.length,
      };
    } catch (e) {
      return {
        'connected': true,
        'message': '$connection But loading models failed: $e',
        'modelCount': 0,
      };
    }
  }

  static Future<List<dynamic>> fetchModels({bool refresh = false}) async {
    try {
      final uri = Uri.parse('$baseUrl/api/models').replace(
        queryParameters: refresh ? {'refresh': 'true'} : null,
      );

      final response = await http.get(uri).timeout(modelsTimeout);
      final data = _decode(response);

      if (response.statusCode != 200) {
        throw Exception(_errorOf(data, 'Model loading failed.'));
      }

      if (data['models'] is! List) {
        throw Exception('Backend returned an invalid model list.');
      }

      return List<dynamic>.from(data['models']);
    } on TimeoutException {
      throw Exception('Loading models timed out ($baseUrl).');
    } catch (e) {
      if (e is Exception) rethrow;
      throw Exception('Could not load models: $e');
    }
  }

  static Future<Map<String, dynamic>> startChatJob(
    String prompt,
    List<String> models,
  ) async {
    try {
      final response = await http
          .post(
            Uri.parse('$baseUrl/api/chat/start'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'prompt': prompt, 'models': models}),
          )
          .timeout(jobTimeout);

      final data = _decode(response);
      final ok = response.statusCode == 200 || response.statusCode == 202;

      if (!ok || data['jobId'] == null) {
        throw Exception(_errorOf(data, 'Could not start PARRY AI.'));
      }

      return data;
    } on TimeoutException {
      throw Exception('Starting PARRY AI timed out.');
    } catch (e) {
      if (e is Exception) rethrow;
      throw Exception('Could not start PARRY AI: $e');
    }
  }

  static Future<Map<String, dynamic>> getChatJobStatus(String jobId) async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/api/chat/status/$jobId'))
          .timeout(jobTimeout);

      final data = _decode(response);

      if (response.statusCode != 200) {
        throw Exception(_errorOf(data, 'Could not retrieve job status.'));
      }

      return data;
    } on TimeoutException {
      throw Exception('Checking PARRY AI status timed out.');
    } catch (e) {
      if (e is Exception) rethrow;
      throw Exception('Could not check PARRY AI: $e');
    }
  }

  static Future<Map<String, dynamic>> sendPrompt(
    String prompt,
    List<String> models,
  ) async {
    try {
      final response = await http
          .post(
            Uri.parse('$baseUrl/api/chat'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'prompt': prompt, 'models': models}),
          )
          .timeout(chatTimeout);

      final data = _decode(response);

      if (response.statusCode != 200) {
        throw Exception(
          _errorOf(data, 'Request failed: ${response.statusCode}'),
        );
      }

      return data;
    } on TimeoutException {
      throw Exception('Request timed out.');
    } catch (e) {
      if (e is Exception) rethrow;
      throw Exception('Could not contact PARRY AI: $e');
    }
  }
}
