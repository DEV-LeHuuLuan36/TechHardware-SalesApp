library;

class ApiPaths {
  ApiPaths._();

  /// Tiền tố chung cho mọi API route. Backend mount mọi router
  /// dưới BASE_PREFIX = "/api/v1" (xem backend/app/main.py).
  static const String basePrefix = '/api/v1';

  static const String authLogin = '$basePrefix/auth/login';
  static const String authMe = '$basePrefix/auth/me';

  static const String assistantAskStream = '$basePrefix/assistant/ask/stream';

  /// Tra cứu trích dẫn của một message cụ thể.
  static String assistantCitations(String messageId) =>
      '$basePrefix/assistant/messages/$messageId/citations';

  /// Ghi nhận/clear đánh giá 👍/👎 của Sales cho một message.
  /// rating: 'up' | 'down' | null.
  static String assistantMessageFeedback(String messageId) =>
      '$basePrefix/assistant/messages/$messageId/feedback';

  /// Sinh 1 bản nháp nội dung (trả lời khách hàng / báo giá / CSKH /
  /// marketing). Body gửi kèm ``infer_content_type: true`` để backend
  /// tự nhận ra loại nội dung từ câu chữ khách vừa nhắn.
  static const String contentConsult = '$basePrefix/content/consult';

  /// Sửa bản nháp đã sinh (Sales chỉnh tay rồi lưu).
  static String contentPatch(String draftId) =>
      '$basePrefix/content/consult/$draftId';

  /// Ghi nhận/clear đánh giá 👍/👎 cho một bản nháp.
  static String contentFeedback(String draftId) =>
      '$basePrefix/content/consult/$draftId/feedback';

  /// Danh sách sản phẩm hợp lệ cho chế độ Marketing (Active + còn
  /// hàng + đã duyệt tài liệu). Combobox chỉ gọi endpoint này khi
  /// người dùng thực sự mở nó ra.
  static const String contentProducts = '$basePrefix/content/products';

  static const String health = '$basePrefix/health';

  /// Toàn bộ đường dẫn app ĐƯỢC PHÉP gọi. Test allowlist sẽ dựa vào đây.
  static const List<String> all = [
    authLogin,
    authMe,
    assistantAskStream,
    contentConsult,
    contentProducts,
    health,
  ];
}
