import "package:flutter/foundation.dart";
import "package:flutter/material.dart";
import "package:sales_app/theme/app_palette.dart";
import "package:flutter/services.dart";
import "package:sales_app/models/auth_user.dart";
import "package:sales_app/services/auth_service.dart";
import "package:sales_app/services/remember_login_service.dart";
import "package:sales_app/screens/chat_screen.dart";
import "package:sales_app/theme/app_design.dart";
import "package:sales_app/widgets/password_field.dart";

class LoginScreen extends StatefulWidget {
  final AuthService authService;
  final RememberLoginService rememberService;
  final void Function(AuthUser user)? onLoginSuccess;

  /// BUG-FIX (B-1): the router supplies a builder for the
  /// post-login route so it can attach an `onLogout` callback that
  /// drops the entire route stack and rebuilds LoginScreen with a
  /// fresh _LoginScreenState. The default is the chat screen
  /// without the callback (back-compat with tests).
  final Widget Function(AuthUser user, AuthService authService)?
  chatScreenBuilder;

  /// Logout epoch snapshot taken when the screen mounts. A late
  /// in-flight restore that resolves to a different epoch is
  /// ignored, so the freshly mounted screen after logout is never
  /// auto-filled from cache.
  final ValueListenable<int>? authEpoch;

  const LoginScreen({
    super.key,
    required this.authService,
    required this.rememberService,
    this.onLoginSuccess,
    this.chatScreenBuilder,
    this.authEpoch,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  bool _loading = false;
  bool _remember = false;
  String? _error;
  String? _networkError;
  bool _disposed = false;

  int? _mountEpoch;

  @override
  void initState() {
    super.initState();
    final ep = widget.authEpoch;
    if (ep != null) {
      _mountEpoch = ep.value;
      ep.addListener(_onEpochChanged);
    }
    _restoreRemembered();
  }

  void _onEpochChanged() {
    if (!mounted) return;
    final ep = widget.authEpoch;
    if (ep == null) return;
    if (_mountEpoch != null && ep.value != _mountEpoch) {
      setState(() {
        _usernameController.clear();
        _passwordController.clear();
        _error = null;
        _networkError = null;
        _loading = false;
      });
    }
  }

  Future<void> _restoreRemembered() async {
    final remembered = await widget.rememberService.read();
    if (_disposed || !mounted) return;
    final ep = widget.authEpoch;
    if (ep != null && _mountEpoch != null && ep.value != _mountEpoch) {
      return;
    }
    if (remembered != null) {
      setState(() {
        _usernameController.text = remembered.username;
        _remember = true;
      });
    }
  }

  @override
  void dispose() {
    _disposed = true;
    final ep = widget.authEpoch;
    if (ep != null) {
      ep.removeListener(_onEpochChanged);
    }
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _onRememberChanged(bool? value) async {
    final next = value ?? false;
    if (next == _remember) return;
    setState(() => _remember = next);
    if (!next) {
      try {
        await widget.rememberService.clear();
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        if (_usernameController.text.isNotEmpty) {
          _passwordController.clear();
        }
      });
    }
  }

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _loading = true;
      _error = null;
      _networkError = null;
    });

    bool succeeded = false;
    try {
      final user = await widget.authService.login(
        _usernameController.text.trim(),
        _passwordController.text,
      );
      if (!mounted) return;
      succeeded = true;

      try {
        if (_remember) {
          await widget.rememberService.save(
            _usernameController.text.trim(),
            _passwordController.text,
          );
        } else {
          await widget.rememberService.clear();
        }
      } catch (_) {}

      if (!mounted) return;

      final pushFuture = Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) {
            if (widget.onLoginSuccess != null) {
              widget.onLoginSuccess!(user);
            }
            if (widget.chatScreenBuilder != null) {
              return widget.chatScreenBuilder!(user, widget.authService);
            }
            return ChatScreen(user: user, authService: widget.authService);
          },
        ),
      );

      await pushFuture;
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.errorCode == "INVALID_CREDENTIALS"
            ? "Tài khoản hoặc mật khẩu không đúng."
            : e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _networkError =
            "Không thể kết nối máy chủ. Vui lòng kiểm tra mạng và thử lại.";
      });
    } finally {
      if (mounted && !succeeded) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: pageBackground,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth > 480;

            return SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                horizontal: isWide ? 32.0 : 24.0,
                vertical: 24,
              ),
              child: Align(
                alignment: Alignment.center,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: Container(
                            width: 80,
                            height: 80,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(20),
                              boxShadow: [
                                BoxShadow(
                                  color: AppPalette.brandBlue.withValues(
                                    alpha: 0.30,
                                  ),
                                  blurRadius: 20,
                                  offset: const Offset(0, 8),
                                ),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(20),
                              child: Image.asset(
                                "assets/images/app_icon.png",
                                width: 80,
                                height: 80,
                                fit: BoxFit.cover,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),

                        Text(
                          "TechStore",
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(
                                fontSize: 32,
                                fontWeight: FontWeight.bold,
                                color: primaryText,
                              ),
                        ),
                        const SizedBox(height: 6),

                        Text(
                          "Trợ lý tra cứu thiết bị công nghệ",
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: secondaryText, height: 1.5),
                        ),
                        const SizedBox(height: 36),

                        Text(
                          "Đăng nhập",
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(
                                fontSize: 24,
                                fontWeight: FontWeight.bold,
                                color: primaryText,
                              ),
                        ),
                        const SizedBox(height: 20),

                        Text(
                          "Tài khoản",
                          style: const TextStyle(
                            color: secondaryText,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextFormField(
                          controller: _usernameController,
                          style: const TextStyle(color: primaryText),
                          decoration: loginInputDecoration(
                            hint: "Nhập tài khoản",
                            icon: Icons.person_outline,
                          ),
                          autocorrect: false,
                          enableSuggestions: false,
                          textInputAction: TextInputAction.next,
                          enabled: !_loading,
                          validator: (v) {
                            if (v == null || v.trim().isEmpty) {
                              return "Vui lòng nhập tài khoản";
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 16),

                        Text(
                          "Mật khẩu",
                          style: const TextStyle(
                            color: secondaryText,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 8),
                        PasswordField(
                          controller: _passwordController,
                          hintText: "Nhập mật khẩu",
                          enabled: !_loading,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _login(),
                          validator: (v) {
                            if (v == null || v.isEmpty) {
                              return "Vui lòng nhập mật khẩu";
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 16),

                        CheckboxListTile(
                          value: _remember,
                          onChanged: _loading ? null : _onRememberChanged,
                          title: const Text(
                            "Ghi nhớ đăng nhập",
                            style: TextStyle(color: primaryText, fontSize: 14),
                          ),
                          controlAffinity: ListTileControlAffinity.leading,
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                        ),

                        if (_error != null) ...[
                          const SizedBox(height: 12),
                          _ErrorBanner(message: _error!, isNetwork: false),
                        ],
                        if (_networkError != null) ...[
                          const SizedBox(height: 12),
                          _ErrorBanner(
                            message: _networkError!,
                            isNetwork: true,
                          ),
                        ],

                        const SizedBox(height: 24),

                        SizedBox(
                          height: 54,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: primaryGradient,
                              borderRadius: BorderRadius.circular(16),
                              boxShadow: _loading
                                  ? []
                                  : [
                                      BoxShadow(
                                        color: AppPalette.brandBlue.withValues(
                                          alpha: 0.30,
                                        ),
                                        blurRadius: 12,
                                        offset: const Offset(0, 4),
                                      ),
                                    ],
                            ),
                            child: ElevatedButton(
                              onPressed: _loading ? null : _login,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.transparent,
                                foregroundColor: Colors.white,
                                shadowColor: Colors.transparent,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                textStyle: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              child: _loading
                                  ? const SizedBox(
                                      height: 22,
                                      width: 22,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                        valueColor:
                                            AlwaysStoppedAnimation<Color>(
                                              Colors.white,
                                            ),
                                      ),
                                    )
                                  : const Text("Đăng nhập"),
                            ),
                          ),
                        ),

                        const SizedBox(height: 10),
                        AppVersionLabel(),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}


class AppVersionLabel extends StatefulWidget {
  const AppVersionLabel({super.key});

  @override
  State<AppVersionLabel> createState() => _AppVersionLabelState();
}

class _AppVersionLabelState extends State<AppVersionLabel> {
  String _version = "…";
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    _loadVersion();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> _loadVersion() async {
    try {
      final yaml = await rootBundle.loadString("pubspec.yaml");
      final match = RegExp(
        r"^version:\s*(\S+)",
        multiLine: true,
      ).firstMatch(yaml);
      if (_disposed || !mounted) return;
      if (match != null) {
        setState(() => _version = _displayVersion(match.group(1)!));
      }
    } catch (_) {
    }
  }

  /// Strip the build-number suffix from a pubspec version.
  ///
  /// Dart pub allows `version: 1.2.0+3`, where `+3` is the Android
  /// `versionCode` / iOS `CFBundleVersion`. That number is an internal
  /// build counter, not something a user recognises, so the label must
  /// show only `1.2.0`. We drop everything from the `+` onward and
  /// ignore any trailing whitespace the YAML parser left behind.
  static String _displayVersion(String raw) {
    final plus = raw.indexOf('+');
    final cleaned = (plus >= 0 ? raw.substring(0, plus) : raw).trim();
    return cleaned.isEmpty ? raw.trim() : cleaned;
  }

  /// `Phiên bản 1.2.0` in Vietnamese, `Version 1.2.0` in English.
  ///
  /// The prefix follows the app locale, which the host resolves from
  /// the device / browser language (see `AppLocale` in main.dart), so
  /// the label never contradicts the rest of the UI.
  @override
  Widget build(BuildContext context) {
    final localeName = Localizations.localeOf(context).languageCode;
    final prefix = localeName == 'vi' ? 'Phiên bản' : 'Version';
    return Text(
      "$prefix $_version",
      textAlign: TextAlign.center,
      style: const TextStyle(color: secondaryText, fontSize: 12),
    );
  }
}


class _ErrorBanner extends StatelessWidget {
  final String message;
  final bool isNetwork;

  const _ErrorBanner({required this.message, required this.isNetwork});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: isNetwork
            ? const Color(0xFFF59E0B).withValues(alpha: 0.12)
            : dangerColor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isNetwork
              ? const Color(0xFFF59E0B).withValues(alpha: 0.45)
              : dangerColor.withValues(alpha: 0.45),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isNetwork ? Icons.wifi_off : Icons.error_outline,
            size: 18,
            color: isNetwork ? const Color(0xFFF59E0B) : dangerColor,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: primaryText,
                fontSize: 13,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
