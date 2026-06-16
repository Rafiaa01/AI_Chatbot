import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../models/message_model.dart';

class ChatResponse {
  final String reply;
  final bool webSearchUsed;
  final bool memoryUsed;
  final List<Source> sources;
  final Verification? verification;
  final ToolResult? toolResult;

  ChatResponse({
    required this.reply,
    required this.webSearchUsed,
    required this.memoryUsed,
    required this.sources,
    this.verification,
    this.toolResult,
  });
}

class ChatService {
  static const String _baseUrl = 'http://localhost:5000';
  static const String _userIdKey = 'chatbot_user_id';
  String? _userId;

  Future<String> getUserId() async {
    if (_userId != null) return _userId!;
    final prefs = await SharedPreferences.getInstance();
    _userId = prefs.getString(_userIdKey);
    if (_userId == null) {
      _userId = const Uuid().v4();
      await prefs.setString(_userIdKey, _userId!);
    }
    return _userId!;
  }

  Future<ChatResponse> sendMessage(
    List<Map<String, String>> messages, {
    List<Attachment> attachments = const [],
  }) async {
    final userId = await getUserId();
    try {
      final attachPayload = <Map<String, dynamic>>[];
      for (final att in attachments) {
        if (att.base64 != null) {
          attachPayload.add({'name': att.name, 'type': att.type.name, 'base64': att.base64});
        }
      }

      final response = await http.post(
        Uri.parse('$_baseUrl/chat'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'messages': messages,
          'user_id': userId,
          'attachments': attachPayload,
        }),
      ).timeout(const Duration(seconds: 90));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);

        ToolResult? toolResult;
        final toolName = data['tool_used'] as String?;
        final toolData = data['tool_result'] as Map<String, dynamic>?;
        if (toolName != null && toolData != null) {
          toolResult = ToolResult.fromMap(toolName, toolData);
        }

        return ChatResponse(
          reply: data['reply'] ?? 'No response',
          webSearchUsed: data['web_search_used'] ?? false,
          memoryUsed: data['memory_used'] ?? false,
          sources: (data['sources'] as List? ?? []).map((s) => Source.fromMap(s)).toList(),
          verification: data['verification'] != null
              ? Verification.fromMap(data['verification'])
              : null,
          toolResult: toolResult,
        );
      }
      final data = jsonDecode(response.body);
      throw Exception(data['error'] ?? 'Server error ${response.statusCode}');
    } catch (e) {
      throw Exception('Connection failed: $e');
    }
  }

  Future<Map<String, dynamic>> getMemory() async {
    final userId = await getUserId();
    final r = await http.get(Uri.parse('$_baseUrl/memory/$userId'));
    return jsonDecode(r.body);
  }

  Future<List<Map<String, dynamic>>> getHistory({int limit = 30}) async {
    final userId = await getUserId();
    final r = await http.get(Uri.parse('$_baseUrl/history/$userId?limit=$limit'));
    final data = jsonDecode(r.body);
    return List<Map<String, dynamic>>.from(data['history'] ?? []);
  }

  Future<void> clearMemory() async {
    final userId = await getUserId();
    await http.delete(Uri.parse('$_baseUrl/memory/$userId'));
  }
}
