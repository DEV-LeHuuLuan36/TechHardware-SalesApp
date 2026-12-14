import "package:sales_app/services/secure_store.dart";

class RememberedCredentials {
  final String username;
  final String password;
  const RememberedCredentials({required this.username, required this.password});
}

class RememberLoginService {
  static const _userKey = "remember_username";
  static const _passKey = "remember_password";

  final SecureStore _storage;
  RememberLoginService({SecureStore? store})
    : _storage = store ?? FlutterSecureStore();

  Future<void> save(String username, String password) async {
    await _storage.write(_userKey, username);
    await _storage.write(_passKey, password);
  }

  Future<void> clear() async {
    await _storage.delete(_userKey);
    await _storage.delete(_passKey);
  }

  Future<RememberedCredentials?> read() async {
    String? u;
    String? p;
    try {
      u = await _storage.read(_userKey);
      p = await _storage.read(_passKey);
    } catch (_) {
      return null;
    }
    if (u == null || p == null || u.isEmpty || p.isEmpty) return null;
    return RememberedCredentials(username: u, password: p);
  }

  Future<bool> isRemembered() async {
    final c = await read();
    return c != null;
  }
}
