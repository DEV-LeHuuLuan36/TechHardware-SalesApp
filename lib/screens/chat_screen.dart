import "dart:async";
import "package:flutter/material.dart";
import "package:flutter/services.dart";
import "package:http/http.dart" as http;
import "package:sales_app/models/auth_user.dart";
import "package:sales_app/services/auth_service.dart";
import "package:sales_app/services/chat_service.dart";
import "package:sales_app/services/sse_parser.dart";
import "package:sales_app/theme/app_design.dart";
import "package:sales_app/theme/app_palette.dart";

enum _StreamStatus { idle, streaming, error }

enum ChatMenuAction { newConversation, logout, toggleLanguage }

PreferredSizeWidget buildChatAppBar({
  required ValueChanged<ChatMenuAction> onAction,
  required bool busy,
  bool isEnglish = false,
}) {
  return AppBar(
    backgroundColor: panelBackground,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    scrolledUnderElevation: 0,
    automaticallyImplyLeading: false,
    centerTitle: true,
    toolbarHeight: 64,
    title: const Text(
      "Trợ lý Sales",
      style: TextStyle(
        color: primaryText,
        fontSize: 18,
        fontWeight: FontWeight.w600,
      ),
    ),
    actions: [
      Padding(
        padding: const EdgeInsets.only(right: 12),
        child: Center(
          child: PopupMenuButton<ChatMenuAction>(
            tooltip: "Mở menu",
            position: PopupMenuPosition.under,
            offset: const Offset(0, 8),
            color: panelBackground,
            surfaceTintColor: Colors.transparent,
            constraints: const BoxConstraints(minWidth: 208, maxWidth: 280),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: outlineColor),
            ),
            onSelected: onAction,
            itemBuilder: (_) => [
              PopupMenuItem(
                value: ChatMenuAction.newConversation,
                enabled: !busy,
                child: Row(
                  children: [
                    Icon(
                      Icons.add_comment_outlined,
                      color: primaryText,
                      size: 22,
                    ),
                    const SizedBox(width: 12),
                    Flexible(
                      child: Text(
                        "Hội thoại mới",
                        style: TextStyle(color: primaryText),
                      ),
                    ),
                  ],
                ),
              ),
              const PopupMenuDivider(height: 1),
              PopupMenuItem(
                value: ChatMenuAction.toggleLanguage,
                child: Row(
                  children: [
                    const Icon(
                      Icons.translate_rounded,
                      color: primaryText,
                      size: 22,
                    ),
                    const SizedBox(width: 12),
                    Flexible(
                      child: Text(
                        isEnglish ? "Tiếng Việt" : "English",
                        style: const TextStyle(color: primaryText),
                      ),
                    ),
                  ],
                ),
              ),
              const PopupMenuDivider(height: 1),
              PopupMenuItem(
                value: ChatMenuAction.logout,
                child: Row(
                  children: [
                    Icon(Icons.logout_rounded, color: dangerColor, size: 22),
                    const SizedBox(width: 12),
                    Flexible(
                      child: Text(
                        "Đăng xuất",
                        style: TextStyle(color: dangerColor),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            child: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: AppPalette.surfaceElevated,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppPalette.borderStrong),
              ),
              child: const Icon(
                Icons.menu_rounded,
                color: primaryText,
                size: 18,
              ),
            ),
          ),
        ),
      ),
    ],
  );
}


class SendStopButton extends StatelessWidget {
  final bool busy;
  final bool canSend;
  final VoidCallback onSend;
  final VoidCallback onStop;

  const SendStopButton({
    super.key,
    required this.busy,
    required this.canSend,
    required this.onSend,
    required this.onStop,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = busy || canSend;
    final label = busy ? "Dừng trả lời" : "Gửi tin nhắn";

    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: label,
        child: Opacity(
          opacity: enabled ? 1.0 : 0.45,
          child: SizedBox.square(
            dimension: 48,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: busy ? sendStopRed : null,
                gradient: busy ? null : primaryGradient,
              ),
              child: Material(
                color: Colors.transparent,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: enabled ? (busy ? onStop : onSend) : null,
                  child: Center(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 150),
                      child: busy
                          ? Container(
                              key: const ValueKey("stop"),
                              width: 18,
                              height: 18,
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            )
                          : const Icon(
                              Icons.arrow_upward_rounded,
                              key: ValueKey("send"),
                              color: Colors.white,
                              size: 28,
                            ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}


class ChatScreen extends StatefulWidget {
  final AuthUser user;
  final AuthService authService;
  final http.Client? httpClient;
  final SseIdleTimeoutConfig? idleConfig;
  final VoidCallback? onLogout;

  /// Lets the root swap the app language from the overflow menu
  /// without restarting the app.
  final ValueChanged<bool>? onLocaleChanged;

  const ChatScreen({
    super.key,
    required this.user,
    required this.authService,
    this.httpClient,
    this.idleConfig,
    this.onLogout,
    this.onLocaleChanged,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

/// Function picked from the composer's "Chức năng" sheet.
///
/// [qa] is the DEFAULT — no explicit entry, nothing highlighted; the
/// operator just asks a question and gets a grounded answer. [reply]
/// drafts a customer reply, [marketing] writes a full post. The
/// marketing target product is resolved through the CONVERSATION, not
/// a picker.
enum _Function { qa, reply, marketing }

class _ChatScreenState extends State<ChatScreen> {
  final _inputController = TextEditingController();
  final _scrollController = ScrollController();

  ChatService? _chatService;
  StreamSubscription<SseEvent>? _streamSub;

  final List<_ChatBubbleData> _bubbles = [];
  _StreamStatus _status = _StreamStatus.idle;
  bool _receivedFinal = false;
  bool _sawGenerating = false;
  bool _streamingActive = false;

  /// Moi luot chat co 1 turn id tang dan. Moi event tu ChatService
  /// gui kem turnId; neu khong khop `_activeTurn` -> loai (event muon
  /// den sau Stop / Hoi thoai moi / Dang xuat).
  int _turnId = 0;
  int _activeTurn = 0;

  /// Selected function. Defaults to plain Q&A — no explicit "Tra cứu"
  /// choice, nothing highlighted.
  _Function _function = _Function.qa;

  /// Voice for the drafting functions. Q&A has no tone (the answer is
  /// whatever the grounded data supports).
  String _tone = 'friendly';

  /// In-flight draft generation (non-streaming POST /content/consult).
  bool _drafting = false;

  bool get _isBusy => _status == _StreamStatus.streaming || _drafting;

  ChatService _ensureChatService() {
    final existing = _chatService;
    if (existing != null) return existing;
    final created = ChatService(
      tokenGetter: () async {
        final t = await widget.authService.getToken();
        return t ?? "";
      },
      httpClient: widget.httpClient,
      idleConfig: widget.idleConfig,
    );
    _chatService = created;
    return created;
  }

  @override
  void initState() {
    super.initState();
    _welcome();
  }

  @override
  void dispose() {
    _streamSub?.cancel();
    _streamSub = null;
    _chatService?.close();
    _chatService = null;
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _welcome() {
    setState(() {
      _bubbles.add(
        _ChatBubbleData.assistant("Xin chào! Bạn muốn tra cứu sản phẩm nào?"),
      );
    });
  }

  void _startNewConversation() {
    if (_status == _StreamStatus.streaming) {
      _stop(silent: true);
    }
    final cs = _chatService;
    if (cs != null) cs.startNewConversation();
    setState(() {
      _bubbles.clear();
      _welcome();
      _status = _StreamStatus.idle;
      _streamingActive = false;
      _receivedFinal = false;
      _sawGenerating = false;
    });
  }

  void _send() {
    if (_isBusy) return;
    final text = _inputController.text.trim();
    if (text.isEmpty) return;

    if (_function == _Function.reply) {
      _sendDraft(text, inferType: true);
      return;
    }
    if (_function == _Function.marketing) {
      _sendDraft(text, inferType: false);
      return;
    }

    final cs = _ensureChatService();
    final myTurn = ++_turnId;
    _activeTurn = myTurn;

    setState(() {
      _bubbles.add(_ChatBubbleData.user(text));
      _status = _StreamStatus.streaming;
      _streamingActive = true;
      _sawGenerating = false;
      _receivedFinal = false;
    });
    _inputController.clear();
    _scrollToBottom(force: true);

    _streamSub?.cancel();
    _streamSub = cs
        .ask(text, tone: _tone)
        .listen(
          (ev) {
            if (myTurn != _activeTurn) return;
            _onEvent(ev, myTurn);
          },
          onError: (e) {
            if (myTurn != _activeTurn) return;
            _onError("NETWORK_ERROR", e.toString());
          },
          onDone: () {
            if (myTurn != _activeTurn) return;
            _onStreamDone(myTurn);
          },
          cancelOnError: true,
        );
  }

  /// Generate a content draft through POST /content/consult.
  ///
  /// Non-streaming, so there is no SSE lifecycle here — but it shares
  /// the same turn discipline: a draft that arrives after the operator
  /// pressed Stop or switched conversation is discarded rather than
  /// appended to the wrong chat.
  Future<void> _sendDraft(String text, {required bool inferType}) async {
    final cs = _ensureChatService();
    final myTurn = ++_turnId;
    _activeTurn = myTurn;

    setState(() {
      _bubbles.add(_ChatBubbleData.user(text));
      _drafting = true;
    });
    _inputController.clear();
    _scrollToBottom(force: true);

    try {
      final draft = await cs.generateDraft(
        message: text,
        contentType: inferType ? 'customer_reply' : 'marketing_post',
        tone: _tone,
        inferType: inferType,
        productId: null,
        topic: inferType ? null : text,
      );
      if (!mounted || myTurn != _activeTurn) return;
      setState(() {
        _bubbles.add(
          _ChatBubbleData.draft(
            draft.content,
            draftId: draft.id,
            contentType: draft.contentType,
            generated: draft.contentGenerated,
            specWarnings: draft.specWarnings,
            outcome: draft.outcome,
          ),
        );
        _drafting = false;
      });
      _scrollToBottom();
    } on ContentDraftException catch (e) {
      if (!mounted || myTurn != _activeTurn) return;
      setState(() => _drafting = false);
      _showError(_vietnameseError(e.code, e.detail));
    } catch (e) {
      if (!mounted || myTurn != _activeTurn) return;
      setState(() => _drafting = false);
      _showError(_vietnameseError("NETWORK_ERROR", e.toString()));
    }
  }

  /// Copy an assistant answer or draft to the clipboard.
  ///
  /// `stripMarkdown` = true cho draft (content/marketing) vì backend
  /// trả về markdown nhẹ. QA `content` đã là plain text rồi nên
  /// không cần xử lý. Hai quy tắc quan trọng:
  ///   - Tuyệt đối không lấy marker, badge, suy luận: chỉ text cuối
  ///     đã kiểm chứng (`b.content`).
  ///   - Thất bại: báo snackbar ngắn, không đổi `copied` sang ✓.
  Future<void> _copy(String text, int bubbleId, bool stripMarkdown) async {
    final cleaned = stripMarkdown ? stripMarkdownToPlain(text) : text;
    if (cleaned.trim().isEmpty) {
      _showError('Không có nội dung để sao chép.');
      return;
    }
    try {
      await Clipboard.setData(ClipboardData(text: cleaned));
      if (!mounted) return;
        setState(() {
        final idx = _bubbles.indexWhere((b) => b.id == bubbleId);
        if (idx >= 0) _bubbles[idx] = _bubbles[idx].withCopied(true);
      });
      await Future<void>.delayed(const Duration(milliseconds: 2000));
      if (!mounted) return;
          setState(() {
        final idx = _bubbles.indexWhere((b) => b.id == bubbleId);
        if (idx >= 0) _bubbles[idx] = _bubbles[idx].withCopied(false);
      });
    } catch (_) {
      if (!mounted) return;
      _showError('Không sao chép được. Bạn thử lại hoặc kiểm tra quyền.');
    }
  }

  /// Đổi mã loại nội dung backend suy luận sang nhãn hiển thị cho Sales.
  /// Dùng cho badge xanh bên trong draft bubble; ánh xạ tương ứng với
  /// i18n key của Sales Web.
  String _labelForContentType(String key) {
    switch (key) {
      case 'customer_reply':
        return 'Trả lời khách';
      case 'quote_email':
        return 'Báo giá';
      case 'cskh_script':
        return 'CSKH';
      case 'consult':
        return 'Tư vấn';
      case 'marketing_post':
        return 'Bài đăng';
      case 'marketing_desc':
        return 'Mô tả SP';
      default:
        return key;
    }
  }

  /// Lưu đánh giá 👍/👎 cho một bản nháp. Optimistic update bằng setState
  /// rồi gọi PATCH `/content/{draftId}/feedback`. Toggle off gửi null.
  Future<void> _onDraftFeedback(
    int bubbleId,
    String draftId,
    String? previous,
    String? rating,
  ) async {
    final next = (previous == rating) ? null : rating;
          setState(() {
      final idx = _bubbles.indexWhere((b) => b.id == bubbleId);
      if (idx >= 0) {
        _bubbles[idx] = _bubbles[idx].copyWith(feedbackRating: next);
      }
    });
    try {
      await _ensureChatService().submitDraftFeedback(draftId, next);
    } catch (e) {
      if (!mounted) return;
          setState(() {
        final idx = _bubbles.indexWhere((b) => b.id == bubbleId);
        if (idx >= 0) {
          _bubbles[idx] = _bubbles[idx].copyWith(feedbackRating: previous);
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Không lưu được đánh giá. Thử lại nhé.')),
      );
    }
  }

  void _stop({bool silent = false}) {
    final stoppedTurn = _turnId;
    _activeTurn = ++_turnId;

    _streamSub?.cancel();
    _streamSub = null;
    _chatService?.cancel();

    if (!mounted) return;
          setState(() {
      if (!_receivedFinal && !silent) {
        _bubbles.add(
          _ChatBubbleData.assistant(
            "Đã dừng theo yêu cầu của bạn.",
            badgeLabel: "Đã dừng",
          ),
        );
      }
      _status = _StreamStatus.idle;
      _streamingActive = false;
      _sawGenerating = false;
      _receivedFinal = false;
    });
    _scrollToBottom();
    assert(stoppedTurn >= 0);
  }

  void _onEvent(SseEvent event, int myTurn) {
    if (myTurn != _activeTurn) return;
    switch (event.type) {
      case SseEventType.queued:
        break;
      case SseEventType.generating:
        _sawGenerating = true;
        if (!_streamingActive) {
          if (mounted) setState(() => _streamingActive = true);
        }
        break;
      case SseEventType.citations:
        break;
      case SseEventType.finalAnswer:
        _receivedFinal = true;
        final finalized = _finalizeAssistantContent(event);
        if (!mounted) return;
        final bubbleId = _nextBubbleId();
        setState(() {
          _bubbles.add(
            _ChatBubbleData.assistant(
            finalized.text,
            badgeLabel: finalized.badge,
              messageId: event.messageId,
              id: bubbleId,
            ),
          );
          _status = _StreamStatus.idle;
          _streamingActive = false;
        });
        _scrollToBottom();
        _loadSources(bubbleId, event.messageId, event.citations);
        break;
      case SseEventType.error:
        _onError(
          event.errorCode ?? "INTERNAL_ERROR",
          event.errorMessage ?? "Có lỗi xảy ra.",
        );
        break;
      case SseEventType.done:
      case SseEventType.unknown:
      case SseEventType.status:
        break;
    }
  }

  /// Cấp id cho bubble trước khi thêm vào list, để tải nguồn về đúng
  /// câu sau khi `setState` đã hoàn tất.
  int _nextBubbleId() => _ChatBubbleData._next();

  /// Nạp nguồn cho một câu trả lời.
  ///
  /// Ưu tiên nguồn đính kèm ngay trong SSE; khi rỗng thì đọc lại theo
  /// `messageId` (GET /messages/{id}/citations) để lấy đúng metadata của
  /// chính câu đó. Không tự dựng nguồn từ dữ liệu hiện tại.
  Future<void> _loadSources(
    int bubbleId,
    String? messageId,
    List<Map<String, dynamic>>? inlineCitations,
  ) async {
    if (messageId == null || messageId.isEmpty) {
      _patchBubble(bubbleId, (b) => b.copyWith(sourcesResolved: true));
      return;
    }
    if (inlineCitations != null && inlineCitations.isNotEmpty) {
      _patchBubble(
        bubbleId,
        (b) => b.copyWith(sources: inlineCitations, sourcesResolved: true),
      );
      return;
    }
    try {
      final sources = await _ensureChatService().fetchCitations(messageId);
      if (!mounted) return;
      _patchBubble(
        bubbleId,
        (b) => b.copyWith(sources: sources, sourcesResolved: true),
      );
    } catch (_) {
      if (!mounted) return;
      _patchBubble(bubbleId, (b) => b.copyWith(sourcesResolved: true));
    }
  }

  /// Cập nhật một bubble theo id, bỏ qua nếu bubble không còn trong list
  /// (người dùng đã bấm "Hội thoại mới" trong lúc request về).
  void _patchBubble(
    int bubbleId,
    _ChatBubbleData Function(_ChatBubbleData) fn,
  ) {
    if (!mounted) return;
    setState(() {
      final idx = _bubbles.indexWhere((b) => b.id == bubbleId);
      if (idx >= 0) _bubbles[idx] = fn(_bubbles[idx]);
    });
  }

  /// Mở / đóng panel nguồn của đúng một câu. Panel nằm ngay dưới câu
  /// đó nên việc mở câu này không ảnh hưởng panel của câu khác.
  void _toggleSources(int bubbleId) {
    final idx = _bubbles.indexWhere((b) => b.id == bubbleId);
    if (idx < 0) return;
    final bubble = _bubbles[idx];
    if (bubble.sourcesOpen) {
      _patchBubble(bubbleId, (b) => b.copyWith(sourcesOpen: false));
      return;
    }
    if (bubble.sources == null) {
      _patchBubble(bubbleId, (b) => b.copyWith(sourcesOpen: true));
      _loadSources(bubbleId, bubble.messageId, bubble.citations);
      return;
    }
    _patchBubble(bubbleId, (b) => b.copyWith(sourcesOpen: true));
  }

  void _onError(String code, String message) {
    final userMessage = _vietnameseError(code, message);
    if (!mounted) return;
    setState(() {
      _status = _StreamStatus.error;
      _streamingActive = false;
    });
    _showError(userMessage);
  }

  /// Map error code -> thong bao tieng Viet de hieu, KHONG thay
  /// noi dung loi ky thuat thanh "khong co du lieu san pham".
  String _vietnameseError(String code, String raw) {
    switch (code) {
      case "NETWORK_ERROR":
        return "Mất kết nối mạng. Vui lòng kiểm tra và thử lại.";
      case "STREAM_ERROR":
        return "Phản hồi bị gián đoạn. Vui lòng thử lại.";
      case "TOKEN_EXPIRED":
        return "Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.";
      case "BAD_REQUEST":
        return "Yêu cầu không hợp lệ. Vui lòng thử lại sau.";
      case "HTTP_ERROR":
        return "Máy chủ đang gặp sự cố. Vui lòng thử lại sau.";
      case "SNAPSHOT_NOT_BUILT":
        return "Dữ liệu tri thức chưa sẵn sàng. Vui lòng thử lại sau.";
      case "CONTEXT_BUDGET_EXCEEDED":
        return "Câu hỏi quá dài. Vui lòng rút gọn và thử lại.";
      case "INTERNAL_ERROR":
      default:
        if (raw.isNotEmpty && raw.length < 200) {
          return "Có lỗi xảy ra. Vui lòng thử lại.";
        }
        return "Có lỗi xảy ra. Vui lòng thử lại.";
    }
  }

  void _onStreamDone(int myTurn) {
    if (myTurn != _activeTurn) return;
    if (!mounted) return;
    if (_receivedFinal) {
      setState(() {
        _status = _StreamStatus.idle;
        _streamingActive = false;
        _sawGenerating = false;
      });
      return;
    }
    setState(() {
      _status = _StreamStatus.idle;
      _streamingActive = false;
    });
  }

  void _showError(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: const Color(0xFFEF4444),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  /// Markdown nhẹ (heading / list / bold-italic / inline-code / link) →
  /// văn bản thuần để dán vào Zalo / email dễ đọc. Giữ xuống dòng và
  /// danh sách; bỏ các marker markdown. Không phải HTML stripper — chỉ
  /// dùng cho output của model ở dạng `**` / `*` / `#` / `` ` `` / `[]()`.
  ///
  /// Lưu ý: phải dùng `[ \t]` cho khoảng trắng đầu dòng, không phải
  /// `\s` — nếu không, `\n` (xuống dòng) sẽ bị nuốt vào marker và làm
  /// mất dòng trống phân cách trước `>` / heading / list.
  String stripMarkdownToPlain(String input) {
    if (input.isEmpty) return '';
    var s = input;
    s = s.replaceAll(RegExp(r'`([^`]+)`'), r'$1');
    s = s.replaceAllMapped(RegExp(r'\*\*([^*]+)\*\*'), (m) => m.group(1)!);
    s = s.replaceAllMapped(
      RegExp(r'(^|[^*])\*([^*]+)\*(?!\*)'),
      (m) => '${m.group(1)}${m.group(2)}',
    );
    s = s.replaceAllMapped(RegExp(r'__([^_]+)__'), (m) => m.group(1)!);
    s = s.replaceAllMapped(
      RegExp(r'(^|[^_])_([^_]+)_(?!_)'),
      (m) => '${m.group(1)}${m.group(2)}',
    );
    s = s.replaceAllMapped(
      RegExp(r'\[([^\]]+)\]\((https?:\/\/[^)\s]+)\)'),
      (m) => '${m.group(1)} (${m.group(2)})',
    );
    s = s.replaceAll(RegExp(r'^[ \t]{0,3}#{1,6}[ \t]+', multiLine: true), '');
    s = s.replaceAll(RegExp(r'^[ \t]{0,3}>[ \t]?', multiLine: true), '');
    s = s.replaceAll(
      RegExp(r'^[ \t]{0,3}(?:-|\*|\+|\d+\.)[ \t]+', multiLine: true),
      '',
    );
    s = s
        .split('\n')
        .map((l) => l.replaceAll(RegExp(r'[ \t]+$'), ''))
        .join('\n');
    s = s.replaceAll(RegExp(r'\n{3,}'), '\n\n');
    return s.trim();
  }

  /// Cuộn xuống cuối danh sách — nhưng chỉ khi người dùng đang ở gần
  /// cuối hoặc vừa gửi câu hỏi. Nếu họ đang đọc phía trên thì tin nhắn
  /// mới không được kéo họ xuống.
  void _scrollToBottom({bool force = false}) {
    if (!force && !_isNearBottom()) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  /// Cách mép dưới bao nhiêu pixel thì coi như "đang đọc cuối".
  bool _isNearBottom([double tolerance = 160]) {
    if (!_scrollController.hasClients) return true;
    final pos = _scrollController.position;
    return pos.maxScrollExtent - pos.pixels <= tolerance;
  }

  Future<void> _logout() async {
    _streamSub?.cancel();
    _streamSub = null;
    _chatService?.close();
    _chatService = null;
    await widget.authService.logout();
    if (!mounted) return;
    if (widget.onLogout != null) {
      widget.onLogout!();
    } else {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  void _handleMenu(ChatMenuAction action) {
    switch (action) {
      case ChatMenuAction.newConversation:
        _startNewConversation();
        break;
      case ChatMenuAction.logout:
        _logout();
        break;
      case ChatMenuAction.toggleLanguage:
        widget.onLocaleChanged?.call(
          Localizations.localeOf(context).languageCode == 'en',
        );
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isBusy = _isBusy;
    final isEnglish = Localizations.localeOf(context).languageCode == 'en';

    return Scaffold(
      backgroundColor: pageBackground,
      appBar: buildChatAppBar(
        onAction: _handleMenu,
        busy: isBusy,
        isEnglish: isEnglish,
      ),
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        top: false,
        child: Column(
        children: [
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: _bubbles.length + (_drafting ? 1 : 0),
              itemBuilder: (context, i) {
                  if (i >= _bubbles.length) {
                    return _buildDraftingBubble();
                  }
                final b = _bubbles[i];
                  final isLastAssistant =
                      i == _bubbles.length - 1 && b.role == "assistant";
                  return _buildBubble(b, isLastAssistant: isLastAssistant);
              },
            ),
          ),
            _buildComposer(),
          ],
        ),
      ),
    );
  }

  Widget _buildBubble(_ChatBubbleData b, {required bool isLastAssistant}) {
    final isUser = b.role == "user";
    final align = isUser ? Alignment.centerRight : Alignment.centerLeft;
    final bg = isUser ? userBubble : assistantBubble;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Align(
        alignment: align,
        child: Container(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.85,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: bg,
            borderRadius: BorderRadius.circular(20),
            border: isUser ? null : Border.all(color: outlineColor, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
              if (isLastAssistant &&
                  !_receivedFinal &&
                  _sawGenerating &&
                  b.content.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(bottom: 4),
                  child: _TypingIndicator(),
                ),
          if (b.badgeLabel != null) ...[
            Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  margin: const EdgeInsets.only(bottom: 6),
              decoration: BoxDecoration(
                color: b.badgeLabel!.contains("hiệu chỉnh")
                        ? const Color(0xFFF59E0B).withValues(alpha: 0.20)
                        : const Color(0x142563EB),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                b.badgeLabel!,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: b.badgeLabel!.contains("hiệu chỉnh")
                          ? const Color(0xFFF59E0B)
                          : const Color(0xFF2563EB),
                ),
              ),
            ),
          ],
              if (b.contentType != null && b.generated != null) ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  margin: const EdgeInsets.only(bottom: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    _labelForContentType(b.contentType!),
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF10B981),
                    ),
                  ),
                ),
              ],
              Builder(
                builder: (_) {
                  final rawEmpty = b.content.isEmpty;
                  final placeholder = rawEmpty
                      ? "Mình chưa có dữ liệu phù hợp. Bạn mô tả thêm để mình tra cứu nhé."
                      : null;
                  return Text(
                    rawEmpty ? placeholder! : b.content,
                    style: const TextStyle(
                      color: primaryText,
                      fontSize: 16,
                      height: 1.4,
                    ),
                  );
                },
              ),

              if (!isUser &&
                  b.draftId != null &&
                  b.specWarnings != null &&
                  b.specWarnings!.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.35),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
            Text(
                        "Cảnh báo thông số",
                        style: TextStyle(
                fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFFF59E0B),
                        ),
                      ),
                      const SizedBox(height: 4),
                      for (final w in b.specWarnings!)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            w,
                            style: const TextStyle(
                              fontSize: 11,
                              height: 1.35,
                              color: secondaryText,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],

              if (!isUser &&
                  b.content.isNotEmpty &&
                  (b.messageId != null || b.draftId != null))
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _CopyIconButton(
                            copied: b.copied,
                            onTap: () =>
                                _copy(b.content, b.id, b.draftId != null),
                          ),
                          const SizedBox(width: 4),
                          _FeedbackBar(
                            rating: b.feedbackRating,
                            onRate: b.draftId != null
                                ? (r) => _onDraftFeedback(
                                    b.id,
                                    b.draftId!,
                                    b.feedbackRating,
                                    r,
                                  )
                                : (r) => _onFeedback(b.id, b.messageId!, r),
                          ),
                          if (b.messageId != null && b.sourcesResolved) ...[
                            const SizedBox(width: 4),
                            _SourcesToggle(
                              open: b.sourcesOpen,
                              count: b.sources?.length ?? 0,
                              onTap: () => _toggleSources(b.id),
                            ),
                          ],
                        ],
                      ),
                      if (b.sourcesOpen)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: _SourcesPanel(sources: b.sources),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Bubble "đang soạn" cho lần sinh nội dung chưa xong.
  ///
  /// POST /content/consult không streaming, nên không có event nào để
  /// render dần. Hiện 3 chấm động để Sales biết hệ thống còn đang xử
  /// lý, tránh tưởng là treo.
  Widget _buildDraftingBubble() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: assistantBubble,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: outlineColor, width: 1),
          ),
          child: const _TypingIndicator(),
        ),
      ),
    );
  }

  Future<void> _onFeedback(
    int bubbleId,
    String messageId,
    String? rating,
  ) async {
    setState(() {
      final idx = _bubbles.indexWhere((b) => b.id == bubbleId);
      if (idx >= 0) {
        _bubbles[idx] = _bubbles[idx].withFeedback(rating);
      }
    });
    try {
      await _ensureChatService().submitFeedback(messageId, rating);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text("Không lưu được đánh giá. Vui lòng thử lại."),
          backgroundColor: const Color(0xFFEF4444),
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.all(16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      );
      setState(() {
        final idx = _bubbles.indexWhere((b) => b.id == bubbleId);
        if (idx >= 0) {
          _bubbles[idx] = _bubbles[idx].withFeedback(null);
        }
      });
    }
  }

  Widget _buildComposer() {
    final isBusy = _isBusy;
    final canSend = _inputController.text.trim().isNotEmpty;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            decoration: BoxDecoration(
              color: panelBackground,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: outlineColor),
            ),
            padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
      child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
        children: [
                _ComposerIconButton(
                  icon: Icons.tune_rounded,
                  tooltip: 'Chức năng',
                  active: _function != _Function.qa,
                  onTap: _openFunctionSheet,
                ),
          Expanded(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
            child: TextField(
              controller: _inputController,
                      minLines: 1,
                      maxLines: 4,
                      style: const TextStyle(color: primaryText, fontSize: 15),
                      decoration: InputDecoration(
                        hintText: _function == _Function.qa
                            ? 'Nhập câu hỏi...'
                            : (_function == _Function.reply
                                  ? 'Dán câu hỏi của khách...'
                                  : 'Nhập yêu cầu viết bài...'),
                        hintStyle: const TextStyle(
                          color: secondaryText,
                          fontSize: 15,
                        ),
                border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        disabledBorder: InputBorder.none,
                        errorBorder: InputBorder.none,
                        focusedErrorBorder: InputBorder.none,
                filled: false,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 12,
              ),
                      ),
                      onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _send(),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                SendStopButton(
                  busy: isBusy,
                  canSend: canSend,
                  onSend: _send,
                  onStop: () => _stop(),
                ),
              ],
            ),
          ),
          if (_bubbles.any((b) => b.role == 'user'))
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 4, right: 4),
              child: Text(
                'Trợ lý Sales là AI và có thể mắc sai sót. '
                'Vui lòng kiểm tra lại thông tin trước khi sử dụng.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 11,
                  height: 1.35,
                  color: AppPalette.textSubtle,
                ),
              ),
          ),
        ],
      ),
    );
  }

  /// Mở sheet "Chức năng" — MỘT sheet duy nhất, chọn chế độ ngay tại
  /// đó. Không mở sheet con chồng lên sheet Cấu hình như trước.
  ///
  /// Chỉ ghi vào state cục bộ: không tự gửi request, không xoá bản nháp
  /// và không đụng tới các tin nhắn đang xem.
  Future<void> _openFunctionSheet() async {
    final picked = await showModalBottomSheet<_FunctionSheetResult>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) =>
          _FunctionSheet(initialFunction: _function, initialTone: _tone),
    );
    if (!mounted || picked == null) return;
    setState(() {
      _function = picked.function;
      _tone = picked.tone;
    });
  }

  /// Bien SSE `event: final` thanh (text, badge) de hien thi.
  ///
  /// QUY TAC:
  ///   - Raw answer tu server (ke ca "" cho NO_DATA) giu nguyen.
  ///     KHONG tu bien thanh mau nao khac.
  ///   - Badge chi hien khi outcome la thong bao cho NGUOI DUNG:
  ///     so da sua, va can chon them thong tin.
  ///   - FALLBACK / FULL_CONTEXT / DOS_RAG la chi so ky thuat, chi
  ///     con trong log backend - khong hien tren Sales.
  ({String text, String? badge}) _finalizeAssistantContent(SseEvent ev) {
    final raw = (ev.answer ?? "").trim();
    final outcome = (ev.outcome ?? "").toUpperCase();

    if (outcome == "CORRECTED") {
      return (text: raw, badge: "Đã hiệu chỉnh số liệu");
    }
    if (outcome == "NEEDS_CLARIFICATION") {
      return (
        text: raw.isEmpty
            ? "Bạn vui lòng chọn thêm thông tin để mình tra cứu chính xác."
            : raw,
        badge: "Cần chọn thêm",
      );
    }
    return (text: raw, badge: null);
  }
}


class _TypingIndicator extends StatefulWidget {
  const _TypingIndicator();

  @override
  State<_TypingIndicator> createState() => _TypingIndicatorState();
}

class _TypingIndicatorState extends State<_TypingIndicator>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 1200),
      vsync: this,
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(3, (i) {
        return AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final delay = i * 0.2;
            final value = ((_controller.value - delay) % 1.0);
            final opacity = (value < 0.5 ? value * 2 : 2 - value * 2).clamp(
              0.3,
              1.0,
            );
            return Container(
              margin: const EdgeInsets.symmetric(horizontal: 2),
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: secondaryText.withValues(alpha: opacity),
                shape: BoxShape.circle,
              ),
            );
          },
        );
      }),
    );
  }
}


class _ChatBubbleData {
  final int id;
  final String role;
  final String content;
  final List<Map<String, dynamic>>? citations;
  final String? badgeLabel;

  /// Mongo message_id để submit feedback. Chỉ có trên assistant bubble.
  final String? messageId;

  /// Đánh giá hiện tại: 'up' | 'down' | null
  final String? feedbackRating;

  /// `generated_contents._id` — dùng cho PATCH và feedback.
  final String? draftId;

  /// Loại nội dung BACKEND đã dùng. Ở chế độ "Trả lời khách hàng"
  /// đây là loại được suy ra từ câu chữ khách, không phải loại mà
  /// người dùng chọn — nhờ vậy Sales thấy đúng thứ mình nhận được.
  final String? contentType;

  /// Bản AI sinh. Khác [content] khi Sales đã sửa tay.
  final String? generated;

  /// Cảnh báo thông số (BR-09) — chỉ có ở 2 loại marketing.
  final List<String>? specWarnings;

  /// Trạng thái Rule Engine của lần sinh nội dung.
  final String? outcome;

  /// Đã copy vào clipboard (đổi icon trong 1.5 giây).
  final bool copied;

  /// Nguồn của CHÍNH câu trả lời này, đọc theo messageId nên thuộc đúng
  /// câu và đúng phiên bản dữ liệu đã dùng.
  final List<Map<String, dynamic>>? sources;

  /// Đang mở panel nguồn của câu này (mỗi câu độc lập).
  final bool sourcesOpen;

  /// true = đã biết chắc là không có nguồn (lời chào, lỗi …) → ẩn nút.
  final bool sourcesResolved;

  _ChatBubbleData._(
    this.id,
    this.role,
    this.content,
    this.citations,
    this.badgeLabel,
    this.messageId,
    this.feedbackRating, {
    this.draftId,
    this.contentType,
    this.generated,
    this.specWarnings,
    this.outcome,
    this.copied = false,
    this.sources,
    this.sourcesOpen = false,
    this.sourcesResolved = false,
  });

  static int _nextId = 1;
  static int _next() => _nextId++;

  factory _ChatBubbleData.user(String text) =>
      _ChatBubbleData._(_next(), "user", text, null, null, null, null);

  factory _ChatBubbleData.assistant(
    String text, {
    List<Map<String, dynamic>>? citations,
    String? badgeLabel,
    String? messageId,
    String? feedbackRating,
    int? id,
  }) => _ChatBubbleData._(
    id ?? _next(),
    "assistant",
    text,
    citations,
    badgeLabel,
    messageId,
    feedbackRating,
  );

  /// Một bản nháp nội dung do Sales dùng để gửi khách.
  ///
  /// Không gắn `messageId`: bản nháp đánh giá qua
  /// `/content/consult/{id}/feedback`, không phải endpoint của assistant.
  factory _ChatBubbleData.draft(
    String text, {
    required String draftId,
    required String contentType,
    required String generated,
    List<String> specWarnings = const [],
    String outcome = "OK",
  }) => _ChatBubbleData._(
    _next(),
    "assistant",
    text,
    null,
    null,
    null,
    null,
    draftId: draftId,
    contentType: contentType,
    generated: generated,
    specWarnings: specWarnings,
    outcome: outcome,
  );

  /// Tạo bản sao với feedback rating mới.
  _ChatBubbleData withFeedback(String? rating) {
    return copyWith(feedbackRating: rating);
  }

  /// Tạo bản sao với override tùy ý. Mọi trường không được override
  /// (kể cả nguồn của câu) được giữ nguyên.
  _ChatBubbleData copyWith({
    String? feedbackRating,
    bool? copied,
    List<Map<String, dynamic>>? sources,
    bool? sourcesOpen,
    bool? sourcesResolved,
  }) {
    return _ChatBubbleData._(
      id,
      role,
      content,
      citations,
      badgeLabel,
      messageId,
      feedbackRating ?? this.feedbackRating,
      draftId: draftId,
      contentType: contentType,
      generated: generated,
      specWarnings: specWarnings,
      outcome: outcome,
      copied: copied ?? this.copied,
      sources: sources ?? this.sources,
      sourcesOpen: sourcesOpen ?? this.sourcesOpen,
      sourcesResolved: sourcesResolved ?? this.sourcesResolved,
    );
  }

  _ChatBubbleData withCopied(bool value) {
    return copyWith(copied: value);
  }

  /// Nhãn tiếng Việt cho `contentType` do backend trả về.
  String? get contentTypeLabel {
    switch (contentType) {
      case 'customer_reply':
        return "Trả lời khách hàng";
      case 'quote_email':
        return "Báo giá số lượng lớn";
      case 'cskh_script':
        return "Kịch bản chăm sóc khách hàng";
      case 'marketing_post':
        return "Bài đăng sản phẩm";
      case 'marketing_description':
        return "Mô tả sản phẩm";
      default:
        return null;
    }
  }

  /// Nhãn giọng văn hiện tại (chỉ hiển thị trên bản nháp).
  ///
  /// Chỉ ba giọng văn được chọn được trên cả Sales Web và Android.
  /// Server có thể trả về nhãn cũ cho bản ghi lịch sử, nên các giá trị
  /// đó vẫn hiển thị đúng thay vì rơi về "Thân thiện" sai lệch.
  String toneLabel(String tone) {
    switch (tone) {
      case 'formal':
        return "Trang trọng";
      case 'concise':
        return "Ngắn gọn";
      case 'persuasive':
        return "Thuyết phục";
      case 'informative':
        return "Thông tin";
      case 'playful':
        return "Vui nhộn";
      case 'friendly':
      default:
        return "Thân thiện";
    }
  }
}

/// Nút mũi tên nguồn, nằm cuối hàng hành động.
///
/// Mũi tên lên khi nguồn đang thu gọn, xuống khi đang mở. Cùng kích
/// thước 32px với các nút còn lại nên hàng không nhảy bố cục.
class _SourcesToggle extends StatelessWidget {
  final bool open;
  final int count;
  final VoidCallback onTap;

  const _SourcesToggle({
    required this.open,
    required this.count,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: open ? 'Ẩn nguồn' : 'Xem nguồn',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 32,
          height: 32,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: open ? AppPalette.brandBlueSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: open ? AppPalette.brandBlue : AppPalette.borderStrong,
            ),
          ),
          child: Icon(
            open
                ? Icons.keyboard_arrow_down_rounded
                : Icons.keyboard_arrow_up_rounded,
            size: 18,
            color: open ? AppPalette.brandBlue : AppPalette.textMuted,
            semanticLabel: 'Nguồn',
          ),
        ),
      ),
    );
  }
}

/// Danh sách nguồn của MỘT câu trả lời.
///
/// Chỉ hiện những gì metadata thực sự có: tên tài liệu / sản phẩm /
/// chính sách, mã phiên bản và phần trích dẫn. Không hiển thị suy luận,
/// prompt, R-block, JSON hay đường dẫn máy chủ.
class _SourcesPanel extends StatelessWidget {
  final List<Map<String, dynamic>>? sources;

  const _SourcesPanel({required this.sources});

  @override
  Widget build(BuildContext context) {
    final items = sources ?? const <Map<String, dynamic>>[];
    if (items.isEmpty) {
      return Text(
        'Chưa có thông tin nguồn cho câu trả lời này.',
        style: const TextStyle(fontSize: 11, color: AppPalette.textSubtle),
      );
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppPalette.surfaceElevated,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppPalette.borderStrong),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final s in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: AppPalette.surfaceHover,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          _sourceTypeLabel((s['source_type'] ?? '').toString()),
                          style: const TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w600,
                            color: AppPalette.textMuted,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _sourceLabel(s),
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppPalette.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if ((s['excerpt'] ?? '').toString().trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        '“${(s['excerpt']).toString().trim()}”',
                        style: const TextStyle(
                          fontSize: 11,
                          height: 1.35,
                          fontStyle: FontStyle.italic,
                          color: AppPalette.textMuted,
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  String _sourceTypeLabel(String type) {
    switch (type) {
      case 'product':
        return 'Sản phẩm';
      case 'document':
        return 'Tài liệu';
      case 'policy':
        return 'Chính sách';
      default:
        return 'Nguồn';
    }
  }

  /// Tên nguồn. `source_label` từ backend đã kèm số phiên bản
  /// (ví dụ "Chung · v1") nên không nối thêm lần nữa.
  String _sourceLabel(Map<String, dynamic> s) {
    final label = (s['source_label'] ?? '').toString().trim();
    if (label.isNotEmpty) return label;
    final title = (s['title'] ?? '').toString().trim();
    final name = title.isNotEmpty
        ? title
        : (s['source_id'] ?? '').toString().trim();
    final version = s['version_no'];
    if (version == null) return name;
    return '$name · v$version';
  }
}

/// Thanh đánh giá 👍/👎 dưới assistant bubble.
class _FeedbackBar extends StatelessWidget {
  final String? rating;
  final void Function(String? r) onRate;

  const _FeedbackBar({required this.rating, required this.onRate});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _FeedbackButton(
          icon: Icons.thumb_up_outlined,
          activeIcon: Icons.thumb_up,
          label: 'Hữu ích',
          isActive: rating == 'up',
          activeColor: const Color(0xFF10B981),
          onTap: () {
            if (rating == 'up') {
              onRate(null);
            } else {
              onRate('up');
            }
          },
        ),
        const SizedBox(width: 4),
        _FeedbackButton(
          icon: Icons.thumb_down_outlined,
          activeIcon: Icons.thumb_down,
          label: 'Chưa hữu ích',
          isActive: rating == 'down',
          activeColor: const Color(0xFFEF4444),
          onTap: () {
            if (rating == 'down') {
              onRate(null);
      } else {
              onRate('down');
            }
          },
        ),
      ],
    );
  }
}

class _FeedbackButton extends StatelessWidget {
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool isActive;
  final Color activeColor;
  final VoidCallback onTap;

  const _FeedbackButton({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.isActive,
    required this.activeColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 32,
          height: 32,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isActive
                ? activeColor.withValues(alpha: 0.15)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isActive
                  ? activeColor.withValues(alpha: 0.4)
                  : outlineColor,
              width: 1,
            ),
          ),
          child: Icon(
            isActive ? activeIcon : icon,
            size: 16,
            color: isActive ? activeColor : secondaryText,
            semanticLabel: label,
          ),
        ),
      ),
    );
  }
}

/// Icon-only copy button nằm cùng hàng với 👍/👎.
///
/// Phải có cùng kích thước với [IconButton] thumb để hàng nút không
/// giật khi text "Đã sao chép" đổi sang trạng thái mặc định. Tooltip
/// phục vụ tiếp cận (TalkBack) — đọc "Sao chép" / "Đã sao chép" / "Lỗi
/// sao chép, thử lại" cho người dùng khiếm thị. Width cố định 32px.
class _CopyIconButton extends StatefulWidget {
  final bool copied;
  final VoidCallback onTap;
  const _CopyIconButton({required this.copied, required this.onTap});

  @override
  State<_CopyIconButton> createState() => _CopyIconButtonState();
}

/// Native stand-in for the web's morphicons transition: the glyph
/// cross-fades and scales between copy and check so the button keeps
/// the same shape and hit area in both states. Honours the OS
/// "reduce motion" setting by skipping the animation.
class _CopyIconButtonState extends State<_CopyIconButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    value: widget.copied ? 1.0 : 0.0,
  );

  @override
  void didUpdateWidget(covariant _CopyIconButton old) {
    super.didUpdateWidget(old);
    if (old.copied == widget.copied) return;
    final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (reduce) {
      _ctrl.value = widget.copied ? 1.0 : 0.0;
      return;
    }
    if (widget.copied) {
      _ctrl.forward(from: 0);
    } else {
      _ctrl.reverse();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const success = Color(0xFF10B981);
    return Tooltip(
      message: widget.copied ? 'Đã sao chép' : 'Sao chép',
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 32,
          height: 32,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: widget.copied
                ? success.withValues(alpha: 0.15)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: widget.copied
                  ? success.withValues(alpha: 0.4)
                  : outlineColor,
            ),
          ),
          child: AnimatedBuilder(
            animation: _ctrl,
            builder: (context, _) {
              final t = Curves.easeOutBack.transform(_ctrl.value);
              return Stack(
                alignment: Alignment.center,
                children: [
                  Opacity(
                    opacity: (1 - _ctrl.value).clamp(0.0, 1.0),
                    child: Transform.scale(
                      scale: 1 - 0.3 * _ctrl.value,
                      child: const Icon(
                        Icons.content_copy_outlined,
                        size: 16,
                        color: secondaryText,
                        semanticLabel: 'Sao chép',
                      ),
                    ),
                  ),
                  Opacity(
                    opacity: _ctrl.value.clamp(0.0, 1.0),
                    child: Transform.scale(
                      scale: 0.7 + 0.3 * t,
                      child: const Icon(
                        Icons.check,
                        size: 16,
                        color: success,
                        semanticLabel: 'Đã sao chép',
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Nút nhỏ trong composer mở bottom sheet chức năng. Chỉ tô màu nhấn
/// khi đang chọn chế độ khác Tra cứu.
class _ComposerIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool active;
  final VoidCallback onTap;

  const _ComposerIconButton({
    required this.icon,
    required this.tooltip,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = active ? const Color(0xFF2563EB) : secondaryText;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          child: Icon(icon, size: 20, color: color),
        ),
      ),
    );
  }
}


/// Kết quả bottom sheet chức năng trả về khi người dùng chọn xong.
class _FunctionSheetResult {
  final _Function function;
  final String tone;

  const _FunctionSheetResult(this.function, this.tone);
}

/// Bottom sheet gộp chức năng và giọng văn: đúng ba chế độ, giọng văn
/// chỉ hiện khi chọn Trả lời khách hàng hoặc Marketing. Chọn dòng nào
/// thì áp dụng dòng đó; bấm ra ngoài để đóng thì giữ nguyên chế độ cũ.
class _FunctionSheet extends StatefulWidget {
  final _Function initialFunction;
  final String initialTone;

  const _FunctionSheet({
    required this.initialFunction,
    required this.initialTone,
  });

  @override
  State<_FunctionSheet> createState() => _FunctionSheetState();
}

class _FunctionSheetState extends State<_FunctionSheet> {
  static const List<({_Function value, String label, String hint})> _modes = [
    (
      value: _Function.qa,
      label: 'Tra cứu',
      hint: 'Hỏi đáp theo dữ liệu cửa hàng',
    ),
    (
      value: _Function.reply,
      label: 'Trả lời khách hàng',
      hint: 'Soạn câu trả lời cho khách',
    ),
    (
      value: _Function.marketing,
      label: 'Marketing',
      hint: 'Viết bài đăng sản phẩm',
    ),
  ];

  static const List<({String value, String label})> _tones = [
    (value: 'friendly', label: 'Thân thiện'),
    (value: 'formal', label: 'Trang trọng'),
    (value: 'concise', label: 'Ngắn gọn'),
  ];

  late final _Function _function = widget.initialFunction;
  late String _tone = widget.initialTone;

  void _select(_Function next) {
    Navigator.of(context).pop(_FunctionSheetResult(next, _tone));
  }

  @override
  Widget build(BuildContext context) {
    final showTone = _function != _Function.qa;
    return SafeArea(
      top: false,
      child: Container(
        decoration: const BoxDecoration(
          color: panelBackground,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          border: Border(top: BorderSide(color: outlineColor)),
        ),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: SingleChildScrollView(
      child: Column(
            mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
              decoration: BoxDecoration(
                    color: outlineColor,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Chức năng',
                style: TextStyle(
                  color: primaryText,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              ..._modes.map((m) => _modeRow(m.value, m.label, m.hint)),
              if (showTone) ...[
                const Divider(height: 20, color: outlineColor),
                const Text(
                  'Giọng văn',
                  style: TextStyle(
                    color: primaryText,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _tones
                      .map((t) => _tonePill(t.value, t.label))
                      .toList(),
            ),
          ],
        ],
          ),
        ),
      ),
    );
  }

  Widget _modeRow(_Function value, String label, String hint) {
    final selected = _function == value;
    const accent = Color(0xFF2563EB);
    return InkWell(
      onTap: () => _select(value),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      color: selected ? accent : primaryText,
                      fontSize: 15,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    hint,
                    style: const TextStyle(color: secondaryText, fontSize: 12),
                  ),
                ],
              ),
            ),
            Icon(
              selected ? Icons.check_circle_rounded : Icons.circle_outlined,
              size: 20,
              color: selected ? accent : outlineColor,
            ),
          ],
        ),
      ),
    );
  }

  Widget _tonePill(String value, String label) {
    final selected = _tone == value;
    const accent = Color(0xFF2563EB);
    return InkWell(
      onTap: () => setState(() => _tone = value),
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? accent : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: selected ? accent : outlineColor),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : secondaryText,
            fontSize: 13,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }
}
