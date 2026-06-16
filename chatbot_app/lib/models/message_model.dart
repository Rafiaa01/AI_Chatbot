import 'package:flutter/material.dart';

class Source {
  final String title;
  final String url;
  final String snippet;
  const Source({required this.title, required this.url, this.snippet = ''});
  factory Source.fromMap(Map<String, dynamic> m) =>
      Source(title: m['title'] ?? '', url: m['url'] ?? '', snippet: m['snippet'] ?? '');
}

class SourceSummary {
  final String source;
  final String summary;
  const SourceSummary({required this.source, required this.summary});
  factory SourceSummary.fromMap(Map<String, dynamic> m) =>
      SourceSummary(source: m['source'] ?? '', summary: m['summary'] ?? '');
}

class Verification {
  final String status;
  final String confidence;
  final String confidenceReason;
  final List<String> agreements;
  final List<String> conflicts;
  final List<SourceSummary> sourceSummaries;

  const Verification({
    required this.status,
    required this.confidence,
    required this.confidenceReason,
    required this.agreements,
    required this.conflicts,
    required this.sourceSummaries,
  });

  factory Verification.fromMap(Map<String, dynamic> m) => Verification(
    status: m['status'] ?? 'Unverified',
    confidence: m['confidence'] ?? 'Low',
    confidenceReason: m['confidence_reason'] ?? '',
    agreements: List<String>.from(m['agreements'] ?? []),
    conflicts: List<String>.from(m['conflicts'] ?? []),
    sourceSummaries: (m['source_summaries'] as List? ?? [])
        .map((s) => SourceSummary.fromMap(s))
        .toList(),
  );
}

// ─── Tool result ──────────────────────────────────────────────────────────────

enum ToolType { calculator, weather, currency, datetime, webSearch, documentReader, none }

class ToolResult {
  final ToolType type;
  final bool success;
  final String display;
  final Map<String, dynamic> data;

  const ToolResult({
    required this.type,
    required this.success,
    required this.display,
    this.data = const {},
  });

  factory ToolResult.fromMap(String toolName, Map<String, dynamic> m) => ToolResult(
    type: _parseType(toolName),
    success: m['success'] ?? false,
    display: m['display'] ?? '',
    data: Map<String, dynamic>.from(m),
  );

  static ToolType _parseType(String name) {
    switch (name) {
      case 'calculator': return ToolType.calculator;
      case 'weather': return ToolType.weather;
      case 'currency': return ToolType.currency;
      case 'datetime': return ToolType.datetime;
      case 'web_search': return ToolType.webSearch;
      case 'document_reader': return ToolType.documentReader;
      default: return ToolType.none;
    }
  }

  IconData get icon {
    switch (type) {
      case ToolType.calculator: return Icons.calculate_rounded;
      case ToolType.weather: return Icons.wb_sunny_rounded;
      case ToolType.currency: return Icons.currency_exchange_rounded;
      case ToolType.datetime: return Icons.schedule_rounded;
      case ToolType.webSearch: return Icons.travel_explore;
      case ToolType.documentReader: return Icons.description_rounded;
      case ToolType.none: return Icons.build_rounded;
    }
  }

  Color get color {
    switch (type) {
      case ToolType.calculator: return const Color(0xFF6C63FF);
      case ToolType.weather: return const Color(0xFF2196F3);
      case ToolType.currency: return const Color(0xFF4CAF50);
      case ToolType.datetime: return const Color(0xFFFF9800);
      case ToolType.webSearch: return const Color(0xFF2196F3);
      case ToolType.documentReader: return const Color(0xFF9C27B0);
      case ToolType.none: return Colors.grey;
    }
  }

  String get label {
    switch (type) {
      case ToolType.calculator: return 'Calculator';
      case ToolType.weather: return 'Weather';
      case ToolType.currency: return 'Currency';
      case ToolType.datetime: return 'Date & Time';
      case ToolType.webSearch: return 'Web Search';
      case ToolType.documentReader: return 'Document Reader';
      case ToolType.none: return 'Tool';
    }
  }
}

// ─── Attachment ───────────────────────────────────────────────────────────────

enum AttachmentType { image, file }

class Attachment {
  final String name;
  final String path;
  final String? base64;
  final AttachmentType type;
  final int? sizeBytes;

  const Attachment({
    required this.name,
    required this.path,
    this.base64,
    required this.type,
    this.sizeBytes,
  });
}

// ─── Message ──────────────────────────────────────────────────────────────────

class Message {
  final String id;
  final String text;
  final bool isUser;
  final DateTime timestamp;
  final bool isLoading;
  final bool webSearchUsed;
  final bool memoryUsed;
  final List<Source> sources;
  final Verification? verification;
  final List<Attachment> attachments;
  final Message? replyTo;
  final bool isEdited;
  final ToolResult? toolResult;

  Message({
    required this.id,
    required this.text,
    required this.isUser,
    required this.timestamp,
    this.isLoading = false,
    this.webSearchUsed = false,
    this.memoryUsed = false,
    this.sources = const [],
    this.verification,
    this.attachments = const [],
    this.replyTo,
    this.isEdited = false,
    this.toolResult,
  });

  Message copyWith({String? text, bool? isEdited}) => Message(
    id: id,
    text: text ?? this.text,
    isUser: isUser,
    timestamp: timestamp,
    isLoading: isLoading,
    webSearchUsed: webSearchUsed,
    memoryUsed: memoryUsed,
    sources: sources,
    verification: verification,
    attachments: attachments,
    replyTo: replyTo,
    isEdited: isEdited ?? this.isEdited,
    toolResult: toolResult,
  );
}
