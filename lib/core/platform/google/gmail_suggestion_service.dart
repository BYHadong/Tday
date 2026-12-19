import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../domain/domain.dart';
import '../cloud_endpoints.dart';
import 'google_calendar_service.dart';

class GmailMessageSummary {
  const GmailMessageSummary({
    required this.id,
    required this.subject,
    required this.sender,
    required this.snippet,
    this.dateHeader,
  });

  final String id;
  final String subject;
  final String sender;
  final String snippet;
  final String? dateHeader;
}

class GmailScheduleCandidate {
  const GmailScheduleCandidate({
    required this.messageId,
    required this.subject,
    required this.sender,
    required this.snippet,
    required this.suggestedTitle,
    required this.suggestedDueUtc,
    required this.suggestedType,
  });

  final String messageId;
  final String subject;
  final String sender;
  final String snippet;
  final String suggestedTitle;
  final DateTime suggestedDueUtc;
  final TodoType suggestedType;
}

typedef GmailLlmExtractor = Future<GmailScheduleCandidate?> Function(
  GmailMessageSummary message,
);

abstract interface class GmailSuggestionService {
  Future<List<GmailScheduleCandidate>> fetchCandidates({
    int days = 14,
    int maxResults = 50,
    Set<String> processedMessageIds = const {},
    GmailLlmExtractor? llmExtractor,
  });
}

class HttpGmailSuggestionService implements GmailSuggestionService {
  HttpGmailSuggestionService({
    required http.Client client,
    required CloudEndpoints endpoints,
  }) : _client = client,
       _endpoints = endpoints;

  final http.Client _client;
  final CloudEndpoints _endpoints;

  String get _base => '${_endpoints.gmailBase}/gmail/v1/users/me/messages';

  @override
  Future<List<GmailScheduleCandidate>> fetchCandidates({
    int days = 14,
    int maxResults = 50,
    Set<String> processedMessageIds = const {},
    GmailLlmExtractor? llmExtractor,
  }) async {
    final listUri = Uri.parse(_base).replace(
      queryParameters: {
        'q': 'newer_than:${days}d',
        'maxResults': '$maxResults',
      },
    );
    final listResp = await _client.get(listUri);
    if (listResp.statusCode < 200 || listResp.statusCode >= 300) {
      throw GoogleApiException(
        listResp.statusCode,
        'Gmail 목록 조회 실패 (HTTP ${listResp.statusCode})',
      );
    }

    final listData = jsonDecode(listResp.body) as Map<String, dynamic>;
    final rawMessages = (listData['messages'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();

    final candidates = <GmailScheduleCandidate>[];
    for (final item in rawMessages) {
      final id = item['id'] as String?;
      if (id == null || processedMessageIds.contains(id)) continue;

      final msgUri = Uri.parse('$_base/${Uri.encodeComponent(id)}')
          .replace(queryParameters: {'format': 'metadata'});
      final msgResp = await _client.get(msgUri);
      if (msgResp.statusCode < 200 || msgResp.statusCode >= 300) continue;

      final msgJson = jsonDecode(msgResp.body) as Map<String, dynamic>;
      final summary = _parseSummary(id, msgJson);

      GmailScheduleCandidate? candidate;
      if (llmExtractor != null) {
        try {
          candidate = await llmExtractor(summary);
        } catch (_) {
          candidate = null;
        }
      }
      candidate ??= extractWithRegex(summary, now: DateTime.now());
      if (candidate != null) {
        candidates.add(candidate);
      }
    }
    return candidates;
  }

  static GmailMessageSummary _parseSummary(
    String id,
    Map<String, dynamic> json,
  ) {
    final payload = json['payload'] as Map<String, dynamic>?;
    final headers = (payload?['headers'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
    String? header(String name) {
      for (final h in headers) {
        if ((h['name'] as String?)?.toLowerCase() == name.toLowerCase()) {
          return h['value'] as String?;
        }
      }
      return null;
    }

    return GmailMessageSummary(
      id: id,
      subject: header('Subject') ?? '(제목 없음)',
      sender: header('From') ?? '',
      snippet: json['snippet'] as String? ?? '',
      dateHeader: header('Date'),
    );
  }

  /// Deterministic Korean/English date-time regex heuristic fallback.
  static GmailScheduleCandidate? extractWithRegex(
    GmailMessageSummary msg, {
    required DateTime now,
  }) {
    final text = '${msg.subject} ${msg.snippet}';
    final hasScheduleKeyword = RegExp(
      r'(회의|미팅|마감|예약|일정|제출|수업|meeting|deadline|appointment)',
      caseSensitive: false,
    ).hasMatch(text);
    if (!hasScheduleKeyword) return null;

    final isTodo = RegExp(
      r'(마감|제출|deadline)',
      caseSensitive: false,
    ).hasMatch(text);

    DateTime? parsedDate;
    final monthDayMatch = RegExp(r'(\d{1,2})\s*월\s*(\d{1,2})\s*일')
        .firstMatch(text);
    if (monthDayMatch != null) {
      final month = int.parse(monthDayMatch.group(1)!);
      final day = int.parse(monthDayMatch.group(2)!);
      var year = now.year;
      if (month < now.month - 1) year += 1;
      parsedDate = DateTime(year, month, day, 9, 0);
    } else if (text.contains('모레')) {
      final d = now.add(const Duration(days: 2));
      parsedDate = DateTime(d.year, d.month, d.day, 9, 0);
    } else if (text.contains('내일') ||
        RegExp(r'\btomorrow\b', caseSensitive: false).hasMatch(text)) {
      final d = now.add(const Duration(days: 1));
      parsedDate = DateTime(d.year, d.month, d.day, 9, 0);
    } else if (text.contains('오늘') ||
        RegExp(r'\btoday\b', caseSensitive: false).hasMatch(text)) {
      parsedDate = DateTime(now.year, now.month, now.day, 9, 0);
    }

    if (parsedDate == null) return null;

    final timeMatch = RegExp(r'(오전|오후)?\s*(\d{1,2})\s*시(?:\s*(\d{1,2})\s*분)?')
        .firstMatch(text);
    if (timeMatch != null) {
      final ampm = timeMatch.group(1);
      var hour = int.parse(timeMatch.group(2)!);
      final minute = int.tryParse(timeMatch.group(3) ?? '') ?? 0;
      if (ampm == '오후' && hour < 12) hour += 12;
      if (ampm == '오전' && hour == 12) hour = 0;
      parsedDate = DateTime(
        parsedDate.year,
        parsedDate.month,
        parsedDate.day,
        hour,
        minute,
      );
    }

    return GmailScheduleCandidate(
      messageId: msg.id,
      subject: msg.subject,
      sender: msg.sender,
      snippet: msg.snippet,
      suggestedTitle: msg.subject,
      suggestedDueUtc: parsedDate.toUtc(),
      suggestedType: isTodo ? TodoType.todo : TodoType.schedule,
    );
  }
}
