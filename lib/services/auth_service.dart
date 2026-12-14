import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:sales_app/core/api_paths.dart';
import 'package:sales_app/core/app_config.dart';
import 'package:sales_app/models/auth_user.dart';
import 'package:sales_app/services/secure_store.dart';

/// Error codes mirror backend behavior:
///   - INVALID_CREDENTIALS: 401 at login (bad password)
///   - WRONG_ROLE:           200 + role != SALES
///   - TOKEN_EXPIRED:        401 at /auth/me (wipes token)
///   - TUNNEL_FORBIDDEN:     403 (keeps token)
///   - RATE_LIMITED:         429 (keeps token)
///   - SERVER_ERROR:         5xx or other
class AuthException implements Exception {
  final String message;
  final String errorCode;
  final int statusCode;

  const AuthException({
    required this.message,
    required this.errorCode,
    required this.statusCode,
  });

  @override
  String toString() => 'AuthException($errorCode, $statusCode): $message';
}

class AuthService {
  static const _tokenKey = 'auth_token';

  final SecureStore _storage;
  final http.Client _httpClient;

  AuthService({SecureStore? storage, http.Client? httpClient})
    : _storage = storage ?? FlutterSecureStore(),
      _httpClient = httpClient ?? http.Client();

  Uri _uri(String path) => Uri.parse('${AppConfig.apiBaseUrl}$path');

  /// POST /api/v1/auth/login with body `{"username": ..., "password": ...}`.
  /// Header Content-Type: application/json is required (FastAPI returns
  /// 422 without it).
  ///
  /// 200 OK: stores token, calls /auth/me, role != SALES => wipe token
  /// and throw WRONG_ROLE.
  /// 401 (wrong password): throw INVALID_CREDENTIALS, token NOT stored.
  /// 403, 429: corresponding exception, token NOT stored.
  Future<AuthUser> login(String username, String password) async {
    final uri = _uri(ApiPaths.authLogin);

    final resp = await _httpClient.post(
      uri,
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode({'username': username, 'password': password}),
    );

    if (resp.statusCode == 429) {
      throw AuthException(
        message: 'Ban da dang nhap qua nhieu lan. Vui long doi.',
        errorCode: 'RATE_LIMITED',
        statusCode: 429,
      );
    }

    if (resp.statusCode == 403) {
      throw AuthException(
        message: 'Cloudflare Tunnel khong cho phep truy cap.',
        errorCode: 'TUNNEL_FORBIDDEN',
        statusCode: 403,
      );
    }

    if (resp.statusCode != 200) {
      String msg = 'Dang nhap that bai';
      String code = 'SERVER_ERROR';
      if (resp.statusCode == 401) {
        msg = 'Sai username hoac mat khau.';
        code = 'INVALID_CREDENTIALS';
      } else {
        try {
          final j = jsonDecode(resp.body);
          if (j is Map && j['error'] is Map) {
            msg = j['error']['message']?.toString() ?? msg;
          }
        } catch (_) {}
      }
      throw AuthException(
        message: msg,
        errorCode: code,
        statusCode: resp.statusCode,
      );
    }

    final j = jsonDecode(resp.body) as Map<String, dynamic>;
    final token = j['access_token'] as String?;
    if (token == null) {
      throw const AuthException(
        message: 'Khong nhan duoc token tu may chu.',
        errorCode: 'SERVER_ERROR',
        statusCode: 200,
      );
    }

    await _storage.write(_tokenKey, token);

    try {
      final user = await me();
      if (!user.isSales) {
        await _storage.delete(_tokenKey);
        throw const AuthException(
          message: 'tai khoan nay dung tren web',
          errorCode: 'WRONG_ROLE',
          statusCode: 200,
        );
      }
      return user;
    } on AuthException catch (e) {
      if (e.errorCode == 'TOKEN_EXPIRED') {
        await _storage.delete(_tokenKey);
      }
      rethrow;
    }
  }

  /// GET /api/v1/auth/me with Bearer token.
  /// 401: throw TOKEN_EXPIRED + delete token
  /// 403: throw TUNNEL_FORBIDDEN + keep token
  /// 429: throw RATE_LIMITED + keep token
  Future<AuthUser> me() async {
    final token = await _storage.read(_tokenKey);
    if (token == null) {
      throw const AuthException(
        message: 'Chua dang nhap.',
        errorCode: 'TOKEN_EXPIRED',
        statusCode: 401,
      );
    }

    final resp = await _httpClient.get(
      _uri(ApiPaths.authMe),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (resp.statusCode == 401) {
      await _storage.delete(_tokenKey);
      throw const AuthException(
        message: 'Phien dang nhap da het han. Vui long dang nhap lai.',
        errorCode: 'TOKEN_EXPIRED',
        statusCode: 401,
      );
    }

    if (resp.statusCode == 403) {
      throw AuthException(
        message: 'Cloudflare Tunnel khong cho phep.',
        errorCode: 'TUNNEL_FORBIDDEN',
        statusCode: 403,
      );
    }

    if (resp.statusCode == 429) {
      throw AuthException(
        message: 'Qua nhieu request.',
        errorCode: 'RATE_LIMITED',
        statusCode: 429,
      );
    }

    if (resp.statusCode != 200) {
      throw AuthException(
        message: 'Loi lay thong tin nguoi dung: ${resp.statusCode}',
        errorCode: 'SERVER_ERROR',
        statusCode: resp.statusCode,
      );
    }

    final j = jsonDecode(resp.body) as Map<String, dynamic>;
    return AuthUser.fromJson(j);
  }

  /// Delete token only (logout). Remembered credentials are preserved.
  Future<void> logout() => _storage.delete(_tokenKey);

  /// Read current token.
  Future<String?> getToken() => _storage.read(_tokenKey);

  /// Quick check for already-logged-in sessions.
  Future<bool> isLoggedIn() async {
    final token = await _storage.read(_tokenKey);
    return token != null;
  }

  void close() => _httpClient.close();
}
