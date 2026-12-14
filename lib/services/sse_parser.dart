import 'dart:async';
import 'dart:convert';

enum SseEventType {
  finalAnswer,
  done,
  error,
  queued,
  generating,
  status,
  citations,
  unknown,
}

class SseEvent {
  final SseEventType type;
  final int? queuePosition;
  final String? answer;
  final List<Map<String, dynamic>>? citations;
  final String? errorMessage;
  final String? errorCode;
  final String? stage;
  final String? mode;
  final int? snapshotVersion;

  /// Outcome tu `event: final.response.outcome`: "OK" | "FALLBACK" |
  /// "CORRECTED" | "NO_DATA" | "NEEDS_CLARIFICATION". Null neu khong
  /// phai final.
  final String? outcome;

  /// Server-allocated conversation id (mirrors
  /// `assistant_conversations._id`). Client phai persist qua cac luot
  /// de backend giu state.
  final String? conversationId;

  /// Server-allocated message id (Mongo `_id` cua `messages`).
  final String? messageId;

  final Map<String, dynamic>? raw;

  const SseEvent._({
    required this.type,
    this.queuePosition,
    this.answer,
    this.citations,
    this.errorMessage,
    this.errorCode,
    this.stage,
    this.mode,
    this.snapshotVersion,
    this.outcome,
    this.conversationId,
    this.messageId,
    this.raw,
  });

  factory SseEvent.queued(int pos) =>
      SseEvent._(type: SseEventType.queued, queuePosition: pos);

  factory SseEvent.generating() =>
      const SseEvent._(type: SseEventType.generating);

  factory SseEvent.finalAnswer(
    String answer, {
    List<Map<String, dynamic>>? citations,
    String? outcome,
    String? conversationId,
    String? messageId,
    Map<String, dynamic>? raw,
  }) => SseEvent._(
    type: SseEventType.finalAnswer,
    answer: answer,
    citations: citations,
    outcome: outcome,
    conversationId: conversationId,
    messageId: messageId,
    raw: raw,
  );

  factory SseEvent.error(String code, String message) => SseEvent._(
    type: SseEventType.error,
    errorCode: code,
    errorMessage: message,
  );

  factory SseEvent.done() => const SseEvent._(type: SseEventType.done);

  factory SseEvent.status(String stage, String mode, int snapshotVersion) =>
      SseEvent._(
        type: SseEventType.status,
        stage: stage,
        mode: mode,
        snapshotVersion: snapshotVersion,
      );

  factory SseEvent.citations(List<Map<String, dynamic>> items) =>
      SseEvent._(type: SseEventType.citations, citations: items);

  factory SseEvent.unknown(Map<String, dynamic> raw) =>
      SseEvent._(type: SseEventType.unknown, raw: raw);
}

/// Parse byte stream thanh `Stream<SseEvent>`. Khong dong stream tu
/// parser - caller quyet dinh lifecycle.
///
/// `byteStream` PHAI LA broadcast stream (hoac single-subscription
/// chua tung duoc listen). Parser tu tao broadcast controller ben
/// trong va pipe byte stream qua UTF-8 decoder.
Stream<SseEvent> parseSse(Stream<List<int>> byteStream) async* {
  final controller = StreamController<SseEvent>();
  final stringStream = byteStream.transform(utf8.decoder);
  final buffer = StringBuffer();
  var seenDone = false;

  void flush() {
    final text = buffer.toString();
    final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    var cursor = 0;
    while (true) {
      final boundary = normalized.indexOf('\n\n', cursor);
      if (boundary < 0) break;
      final block = normalized.substring(cursor, boundary);
      cursor = boundary + 2;
      final ev = parseSseBlock(block);
      if (ev == null) continue;
      if (ev.type == SseEventType.done) seenDone = true;
      controller.add(ev);
    }
    buffer
      ..clear()
      ..write(normalized.substring(cursor));
  }

  final sub = stringStream.listen(
    (chunk) {
      buffer.write(chunk);
      flush();
    },
    onError: (Object e, StackTrace st) {
      controller.add(SseEvent.error('NETWORK_ERROR', e.toString()));
      if (!controller.isClosed) controller.close();
    },
    onDone: () {
      final leftover = buffer.toString().trim();
      if (leftover.isNotEmpty) {
        final ev = parseSseBlock(leftover);
        if (ev != null) {
          if (ev.type == SseEventType.done) seenDone = true;
          controller.add(ev);
        }
      }
      if (!seenDone) controller.add(SseEvent.done());
      if (!controller.isClosed) controller.close();
    },
    cancelOnError: false,
  );

  controller.onCancel = () {
    try {
      sub.cancel();
    } catch (_) {}
  };

  yield* controller.stream;
}

/// Parse 1 block SSE (cac dong giua 2 blank line) thanh SseEvent.
/// Tra ve null neu block rong, comment, hoac khong co `event:`/`data:`.
SseEvent? parseSseBlock(String block) {
  if (block.trim().isEmpty) return null;
  String? evType;
  final dataLines = <String>[];
  for (final line in block.split('\n')) {
    if (line.isEmpty) continue;
    if (line.startsWith(':')) continue;
    if (line.startsWith('event:')) {
      evType = line.substring(6).trim();
    } else if (line.startsWith('data:')) {
      var data = line.substring(5);
      if (data.startsWith(' ')) data = data.substring(1);
      dataLines.add(data);
    }
  }
  if (evType == null || dataLines.isEmpty) return null;
  final payload = dataLines.join('\n');
  final j = _tryParseJson(payload);
  if (j == null) return null;
  return sseEventFromJson(evType, j);
}

Map<String, dynamic>? _tryParseJson(String s) {
  if (s.isEmpty) return null;
  try {
    final v = jsonDecode(s);
    if (v is Map<String, dynamic>) return v;
    if (v is Map) return Map<String, dynamic>.from(v);
    return null;
  } catch (_) {
    return null;
  }
}

/// Map 1 event JSON thanh `SseEvent`. Tach rieng de test/co the tai
/// su dung ngoai parser.
SseEvent sseEventFromJson(String evType, Map<String, dynamic> j) {
  switch (evType) {
    case 'queued':
      final pos = _readInt(j['position']) ?? _readInt(j['queue_position']);
      return SseEvent.queued(pos ?? 0);
    case 'generating':
      return SseEvent.generating();
    case 'status':
      final stage = j['stage']?.toString() ?? '';
      final mode = j['mode']?.toString() ?? '';
      final sv = _readInt(j['snapshot_version']) ?? 0;
      return SseEvent.status(stage, mode, sv);
    case 'citations':
      final raw = j['items'];
      final citations = <Map<String, dynamic>>[];
      if (raw is List) {
        for (final c in raw) {
          if (c is Map<String, dynamic>) {
            citations.add(c);
          } else if (c is Map) {
            citations.add(Map<String, dynamic>.from(c));
          }
        }
      }
      return SseEvent.citations(citations);
    case 'final':
      return _finalFromJson(j);
    case 'error':
      return SseEvent.error(
        (j['code'] ?? 'INTERNAL_ERROR').toString(),
        (j['message'] ?? 'Lỗi không xác định').toString(),
      );
    case 'done':
      return SseEvent.done();
    case 'heartbeat':
      return const SseEvent._(type: SseEventType.unknown);
    default:
      return SseEvent.unknown(j);
  }
}

SseEvent _finalFromJson(Map<String, dynamic> j) {
  Map<String, dynamic>? resp;
  if (j['response'] is Map<String, dynamic>) {
    resp = j['response'] as Map<String, dynamic>;
  } else if (j['response'] is Map) {
    resp = Map<String, dynamic>.from(j['response'] as Map);
  }
  final answer = (resp?['answer'] ?? j['answer'] ?? '').toString();
  final citationsRaw = resp?['citations'] ?? j['citations'] ?? [];
  final citations = <Map<String, dynamic>>[];
  if (citationsRaw is List) {
    for (final c in citationsRaw) {
      if (c is Map<String, dynamic>) {
        citations.add(c);
      } else if (c is Map) {
        citations.add(Map<String, dynamic>.from(c));
      }
    }
  }
  final outcome = (resp?['outcome'] ?? j['outcome'] ?? '').toString();
  final convId = (resp?['conversation_id'] ?? j['conversation_id'] ?? '')
      .toString();
  final msgId = (resp?['message_id'] ?? j['message_id'] ?? '').toString();
  return SseEvent.finalAnswer(
    answer,
    citations: citations,
    outcome: outcome.isEmpty ? null : outcome,
    conversationId: convId.isEmpty ? null : convId,
    messageId: msgId.isEmpty ? null : msgId,
    raw: j,
  );
}

int? _readInt(Object? v) {
  if (v == null) return null;
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v);
  return null;
}
