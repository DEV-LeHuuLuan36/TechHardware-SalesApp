import "dart:async";
import "dart:convert";
import "package:http/http.dart" as http;
import "package:sales_app/core/api_paths.dart";
import "package:sales_app/core/app_config.dart";
import "package:sales_app/services/sse_parser.dart";

/// 1 turn chat: 1 user message + (optional) assistant response.
class ChatMessage {
  final String role;
  final String content;
  const ChatMessage({required this.role, required this.content});
  Map<String, dynamic> toJson() => {"role": role, "content": content};
}

class SseIdleTimeoutConfig {
  /// Default idle-window budget for one SSE turn. The server
  /// emits a ``: ping`` heartbeat every
  /// ``settings.ASSISTANT_HEARTBEAT_SECONDS`` (15 s); the FE
  /// budget MUST be strictly greater than two consecutive
  /// heartbeats (so a single dropped packet does not abort the
  /// turn) and MUST also cover the cold-model load on the first
  /// request after the daemon has been idle (15-30 s on the
  /// dev workstation, much longer on phones). 90 s = 6× the
  /// 15 s heartbeat, with comfortable headroom for a slow load.
  final Duration idleTimeout;

  /// Hard cap on the total wall-clock time one SSE turn can run.
  /// Independent of the idle window so a stream that keeps
  /// emitting small chunks every second cannot pin a connection
  /// forever. 300 s = 5 minutes, which is the same envelope the
  /// backend itself uses for its Ollama call.
  final Duration totalTimeout;
  const SseIdleTimeoutConfig({
    this.idleTimeout = const Duration(seconds: 90),
    this.totalTimeout = const Duration(seconds: 300),
  });
}

class ChatService {
  final Future<String> Function() _tokenGetter;
  final http.Client _httpClient;
  final SseIdleTimeoutConfig _idleConfig;
  final bool _ownsHttpClient;

  /// Conversation id hien tai (server-allocated). Null khi chua co
  /// luot nao thanh cong hoac vua goi `startNewConversation()`.
  String? conversationId;

  /// User bam "Hoi thoai moi" -> luot tiep theo se yeu cau server
  /// cap conversation_id moi.
  bool _resetRequested = false;

  /// Per-turn cancel handle. Set khi `ask` bat dau request, clear
  /// khi stream dong binh thuong hoac da duoc huy.
  StreamController<List<int>>? _idleController;

  /// Counter tang moi khi cancel hoac start turn moi. Event nao
  /// emit sau khi counter thay doi duoc xem la "late" va bi loai.
  int _turnEpoch = 0;

  ChatService({
    required this._tokenGetter,
    http.Client? httpClient,
    SseIdleTimeoutConfig? idleConfig,
  }) : _httpClient = httpClient ?? http.Client(),
       _idleConfig = idleConfig ?? const SseIdleTimeoutConfig(),
       _ownsHttpClient = httpClient == null;

  /// Yeu cau luot tiep theo la mot cuoc hoi thoai moi (xoa id cu
  /// va de server cap id moi).
  void startNewConversation() {
    _resetRequested = true;
    conversationId = null;
  }

  /// Huy in-flight request. An toan khi khong co request nao.
  /// Dam bao late event khong duoc yield ra `ask` stream.
  void cancel() {
    _turnEpoch++;
    _idleController?.close();
    _idleController = null;
  }

  Stream<SseEvent> ask(String question, {String tone = "friendly"}) async* {
    final myEpoch = ++_turnEpoch;
    final token = await _tokenGetter();
    final uri = Uri.parse(
      "${AppConfig.apiBaseUrl}${ApiPaths.assistantAskStream}",
    );

    final body = <String, dynamic>{"query": question, "tone": tone};
    if (conversationId != null && !_resetRequested) {
      body["conversation_id"] = conversationId;
    }
    _resetRequested = false;

    final request = http.Request("POST", uri);
    request.headers["Content-Type"] = "application/json";
    request.headers["Authorization"] = "Bearer $token";
    request.body = jsonEncode(body);

    http.StreamedResponse resp;
    try {
      resp = await _httpClient.send(request);
    } catch (e) {
      if (myEpoch != _turnEpoch) return;
      yield SseEvent.error(
        "NETWORK_ERROR",
        "Không thể kết nối máy chủ. Vui lòng kiểm tra mạng và thử lại.",
      );
      return;
    }
    if (myEpoch != _turnEpoch) {
      try {
        await resp.stream.drain<void>();
      } catch (_) {}
      return;
    }
    if (resp.statusCode == 401) {
      yield SseEvent.error("TOKEN_EXPIRED", "Phiên đăng nhập đã hết hạn.");
      return;
    }
    if (resp.statusCode == 422) {
      String detail = "";
      try {
        final bodyBytes = await resp.stream.toBytes();
        detail = utf8.decode(bodyBytes);
      } catch (_) {}
      yield SseEvent.error(
        "BAD_REQUEST",
        "Yêu cầu không hợp lệ. Chi tiết: $detail",
      );
      return;
    }
    if (resp.statusCode != 200) {
      yield SseEvent.error(
        "HTTP_ERROR",
        "Máy chủ phản hồi lỗi (${resp.statusCode}). Vui lòng thử lại.",
      );
      return;
    }

    final watched = _withIdleWatchdog(resp.stream, myEpoch);

    try {
      await for (final ev in parseSse(watched)) {
        if (myEpoch != _turnEpoch) return;
        if (ev.type == SseEventType.finalAnswer &&
            ev.conversationId != null &&
            ev.conversationId!.isNotEmpty) {
          conversationId = ev.conversationId;
        }
        yield ev;
      }
    } catch (e) {
      if (myEpoch != _turnEpoch) return;
      yield SseEvent.error(
        "NETWORK_ERROR",
        "Mất kết nối khi đang nhận phản hồi. Vui lòng thử lại.",
      );
    } finally {
      _idleController = null;
    }
  }

  /// Idle watchdog wrapper. Tra ve BROADCAST stream. Source duoc
  /// pipe vao controller chi khi controller co listener dau tien
  /// (qua `onListen`). Tranh mat data neu listener den cham hon
  /// source emit.
  ///
  /// Two timers run in parallel:
  ///   * ``idleTimeout`` resets every time we receive any byte
  ///     (heartbeats included). 30 s was the previous default but
  ///     it was lower than the cold-model load + heartbeat
  ///     jitter, so the FE killed the turn on the first slow
  ///     request. 90 s (6× the 15 s server heartbeat) is the
  ///     new default.
  ///   * ``totalTimeout`` is the absolute wall-clock cap. A
  ///     stream that keeps dribbling bytes (one per second) for
  ///     5 minutes is also a failure; we surface it as
  ///     ``NETWORK_ERROR / total_timeout`` so the FE can show a
  ///     distinct message and the operator can investigate the
  ///     backend.
  Stream<List<int>> _withIdleWatchdog(Stream<List<int>> source, int epoch) {
    final controller = StreamController<List<int>>.broadcast();
    StreamSubscription<List<int>>? sourceSub;
    Timer? idleWatchdog;
    Timer? totalWatchdog;
    final start = DateTime.now();
    var closed = false;

    void closeWithError(String code, String message) {
      if (closed) return;
      closed = true;
      idleWatchdog?.cancel();
      totalWatchdog?.cancel();
      try {
        controller.add(
          utf8.encode(
            "event: error\n"
            "data: {\"code\":\"$code\",\"message\":\"$message\"}\n\n",
          ),
        );
      } catch (_) {}
      controller.close();
    }

    void scheduleIdle() {
      idleWatchdog?.cancel();
      idleWatchdog = Timer(_idleConfig.idleTimeout, () {
        if (closed) return;
        if (epoch != _turnEpoch) {
          closed = true;
          controller.close();
          return;
        }
        closeWithError("NETWORK_ERROR", "Kết nối bị ngắt. Vui lòng thử lại.");
      });
    }

    controller.onListen = () {
      sourceSub = source.listen(
        (chunk) {
          if (closed) return;
          controller.add(chunk);
          scheduleIdle();
        },
        onError: (Object e, StackTrace st) {
          if (closed) return;
          closed = true;
          idleWatchdog?.cancel();
          totalWatchdog?.cancel();
          controller.addError(e, st);
          controller.close();
        },
        onDone: () {
          if (closed) return;
          closed = true;
          idleWatchdog?.cancel();
          totalWatchdog?.cancel();
          controller.close();
        },
        cancelOnError: false,
      );
      scheduleIdle();
      totalWatchdog = Timer(_idleConfig.totalTimeout, () {
        if (closed) return;
        if (epoch != _turnEpoch) {
          closed = true;
          controller.close();
          return;
        }
        closeWithError(
          "NETWORK_ERROR",
          "Yêu cầu vượt quá thời gian cho phép. Vui lòng thử lại.",
        );
      });
    };

    controller.onCancel = () {
      closed = true;
      idleWatchdog?.cancel();
      totalWatchdog?.cancel();
      try {
        sourceSub?.cancel();
      } catch (_) {}
    };

    assert(start.isBefore(DateTime.now().add(const Duration(seconds: 1))));

    _idleController = controller;
    return controller.stream;
  }

  void close() {
    cancel();
    if (_ownsHttpClient) {
      _httpClient.close();
    }
  }

  /// Gửi đánh giá 👍/👎 cho một message đã hoàn tất.
  ///
  /// rating: 'up' | 'down' | null (null = xóa đánh giá)
  ///
  /// Backend endpoint: POST /assistant/messages/{id}/feedback
  /// Trả về {"ok": true, "message_id": "..."}
  Future<void> submitFeedback(String messageId, String? rating) async {
    final token = await _tokenGetter();
    final uri = Uri.parse(
      "${AppConfig.apiBaseUrl}/api/v1/assistant/messages/$messageId/feedback",
    );
    final body = rating != null ? '{"rating":"$rating"}' : '{"rating":null}';
    final resp = await _httpClient.post(
      uri,
      headers: {
        "Content-Type": "application/json",
        "Authorization": "Bearer $token",
      },
      body: body,
    );
    if (resp.statusCode != 200) {
      throw Exception("Feedback failed: ${resp.statusCode}");
    }
  }

  /// Tải trích dẫn (nguồn) của một câu trả lời đã hoàn tất.
  ///
  /// Endpoint: GET /assistant/messages/{id}/citations. Nguồn được đọc
  /// theo chính message đó nên thuộc đúng câu trả lời và đúng phiên bản
  /// dữ liệu đã dùng; không đọc dữ liệu hiện tại để gán vào.
  Future<List<Map<String, dynamic>>> fetchCitations(String messageId) async {
    final token = await _tokenGetter();
    final uri = Uri.parse(
      "${AppConfig.apiBaseUrl}${ApiPaths.assistantCitations(messageId)}",
    );
    final resp = await _httpClient.get(
      uri,
      headers: {"Authorization": "Bearer $token"},
    );
    if (resp.statusCode != 200) return const [];
    final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
    if (decoded is! Map) return const [];
    final items = decoded['citations'];
    if (items is! List) return const [];
    return items
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList(growable: false);
  }

  /// Sinh một bản nháp nội dung.
  ///
  /// [inferType] bật chế độ "Trả lời khách hàng": client gửi loại
  /// mặc định `customer_reply` + `infer_content_type: true`, backend
  /// đọc câu chữ rồi tự chọn đúng template (trả lời / báo giá số
  /// lượng lớn / kịch bản CSKH) và trả về `content_type` nó đã dùng.
  /// Với Marketing, client tự chỉ định loại bài nên `inferType` là
  /// false và [productId] là bắt buộc.
  Future<ContentDraft> generateDraft({
    required String message,
    String contentType = 'customer_reply',
    String tone = 'friendly',
    bool inferType = false,
    String? productId,
    String? topic,
  }) async {
    final token = await _tokenGetter();
    final uri = Uri.parse("${AppConfig.apiBaseUrl}${ApiPaths.contentConsult}");
    final body = <String, dynamic>{'content_type': contentType, 'tone': tone};
    if (inferType) {
      body['infer_content_type'] = true;
      body['source_query'] = message;
    } else if (productId != null) {
      body['product_id'] = productId;
      body['topic'] = topic ?? message;
    } else {
      body['source_query'] = message;
    }

    final resp = await _httpClient.post(
      uri,
      headers: {
        "Content-Type": "application/json",
        "Authorization": "Bearer $token",
      },
      body: jsonEncode(body),
    );
    if (resp.statusCode == 401) {
      throw const ContentDraftException('TOKEN_EXPIRED');
    }
    if (resp.statusCode != 200) {
      throw ContentDraftException('HTTP_ERROR', detail: _errorDetail(resp));
    }
    final json = jsonDecode(resp.body) as Map<String, dynamic>;
    return ContentDraft.fromJson(json);
  }

  /// Lưu bản Sales tự sửa.
  Future<void> saveDraft(String draftId, String content) async {
    final token = await _tokenGetter();
    final uri = Uri.parse(
      "${AppConfig.apiBaseUrl}${ApiPaths.contentPatch(draftId)}",
    );
    final resp = await _httpClient.patch(
      uri,
      headers: {
        "Content-Type": "application/json",
        "Authorization": "Bearer $token",
      },
      body: jsonEncode({'content': content}),
    );
    if (resp.statusCode == 401) {
      throw const ContentDraftException('TOKEN_EXPIRED');
    }
    if (resp.statusCode != 200) {
      throw ContentDraftException('HTTP_ERROR', detail: _errorDetail(resp));
    }
  }

  /// Gửi 👍/👎 cho một bản nháp (null = xóa đánh giá).
  ///
  /// Dùng chung quy tắc với [submitFeedback] của câu trả lời: bấm
  /// lại nút đang chọn là bỏ đánh giá, bấm nút kia là đổi đánh giá.
  /// Ghi đè chứ không cộng dồn, nên bấm nhanh không sinh bản ghi
  /// trùng.
  Future<void> submitDraftFeedback(String draftId, String? rating) async {
    final token = await _tokenGetter();
    final uri = Uri.parse(
      "${AppConfig.apiBaseUrl}${ApiPaths.contentFeedback(draftId)}",
    );
    final body = rating != null ? '{"rating":"$rating"}' : '{"rating":null}';
    final resp = await _httpClient.post(
      uri,
      headers: {
        "Content-Type": "application/json",
        "Authorization": "Bearer $token",
      },
      body: body,
    );
    if (resp.statusCode != 200) {
      throw ContentDraftException('HTTP_ERROR', detail: _errorDetail(resp));
    }
  }

  /// Trích `detail` ra khỏi body lỗi của FastAPI để log/debug.
  static String _errorDetail(http.Response resp) {
    try {
      final json = jsonDecode(resp.body) as Map<String, dynamic>;
      final detail = json['detail'];
      if (detail is String) return detail;
      return jsonEncode(detail);
    } catch (_) {
      return '';
    }
  }
}

/// Một bản nháp nội dung trả về từ POST /content/consult.
class ContentDraft {
  final String id;
  final String contentType;
  final String content;
  final String contentGenerated;
  final List<String> specWarnings;
  final String outcome;
  final String? feedbackRating;

  const ContentDraft({
    required this.id,
    required this.contentType,
    required this.content,
    required this.contentGenerated,
    required this.specWarnings,
    required this.outcome,
    this.feedbackRating,
  });

  factory ContentDraft.fromJson(Map<String, dynamic> json) {
    List<String> warnings = const [];
    final raw = json['spec_warnings'];
    if (raw is List) {
      warnings = raw.map((e) => e.toString()).toList();
    }
    return ContentDraft(
      id: (json['id'] ?? '').toString(),
      contentType: (json['content_type'] ?? '').toString(),
      content: (json['content'] ?? '').toString(),
      contentGenerated: (json['content_generated'] ?? '').toString(),
      specWarnings: warnings,
      outcome: (json['outcome'] ?? 'OK').toString(),
      feedbackRating: json['feedback_rating']?.toString(),
    );
  }
}

/// Một sản phẩm trong danh sách chọn của chế độ Marketing.
class MarketingProduct {
  final String id;
  final String name;
  final String brand;
  final String? variantLabel;
  final double? listPrice;

  const MarketingProduct({
    required this.id,
    required this.name,
    required this.brand,
    this.variantLabel,
    this.listPrice,
  });

  /// Nhãn hiển thị: "Apple · iPhone 18 Pro · 256GB".
  String get label {
    final parts = <String>[];
    if (brand.isNotEmpty) parts.add(brand);
    parts.add(name);
    if (variantLabel != null && variantLabel!.isNotEmpty) {
      parts.add(variantLabel!);
    }
    return parts.join(' · ');
  }

  factory MarketingProduct.fromJson(Map<String, dynamic> json) {
    final price = json['list_price'];
    return MarketingProduct(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      brand: (json['brand'] ?? '').toString(),
      variantLabel: json['variant_label']?.toString(),
      listPrice: price is num ? price.toDouble() : null,
    );
  }
}

/// Lỗi có mã để UI hiển thị đúng thông báo tiếng Việt.
class ContentDraftException implements Exception {
  final String code;
  final String detail;

  const ContentDraftException(this.code, {this.detail = ''});

  @override
  String toString() {
    if (detail.isEmpty) return 'ContentDraftException($code)';
    return 'ContentDraftException($code: $detail)';
  }
}
