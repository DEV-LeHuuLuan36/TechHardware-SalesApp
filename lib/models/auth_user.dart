class AuthUser {
  final String id;
  final String username;
  final String email;
  final String fullName;
  final String role;
  final bool isActive;

  const AuthUser({
    required this.id,
    required this.username,
    required this.email,
    required this.fullName,
    required this.role,
    required this.isActive,
  });

  bool get isSales => role == 'SALES';

  /// Parse tu JSON tra ve boi /auth/login.user va /auth/me.
  ///
  /// Dung try/catch cho tung field de neu field thieu -> AuthException
  /// (errorCode = BAD_RESPONSE), KHONG crash app.
  factory AuthUser.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    if (id == null) {
      throw const FormatException('AuthUser response thieu truong "id"');
    }
    return AuthUser(
      id: id.toString(),
      username: _readString(json, 'username'),
      email: _readString(json, 'email'),
      fullName: _readString(json, 'full_name'),
      role: _readString(json, 'role'),
      isActive: json['is_active'] is bool ? json['is_active'] as bool : true,
    );
  }

  static String _readString(Map<String, dynamic> json, String key) {
    final v = json[key];
    if (v == null) return '';
    return v.toString();
  }
}
