import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:sales_app/models/auth_user.dart';
import 'package:sales_app/screens/chat_screen.dart';
import 'package:sales_app/screens/login_screen.dart';
import 'package:sales_app/services/auth_service.dart';
import 'package:sales_app/services/chat_service.dart';
import 'package:sales_app/services/remember_login_service.dart';
import 'package:sales_app/services/secure_store.dart';
import 'package:sales_app/theme/app_theme.dart';

void main() {
  runApp(const SalesApp());
}

const Duration _kSseIdleTimeout = Duration(
  seconds: int.fromEnvironment('SSE_IDLE_TIMEOUT_SECONDS', defaultValue: 90),
);
const Duration _kSseTotalTimeout = Duration(
  seconds: int.fromEnvironment('SSE_TOTAL_TIMEOUT_SECONDS', defaultValue: 300),
);

/// Locales the app ships strings for.
///
/// Only the language CODE matters: `vi_VN`, `vi-VN`, `vi` all collapse
/// to [AppLocale.vi], and anything else falls back to
/// [AppLocale.en]. The app has always been Vietnamese-first, so an
/// unrecognised system language keeps that default rather than
/// silently switching an operator to English mid-quote.
class AppLocale {
  const AppLocale._(this.code, this.label);

  final String code;

  /// Human label shown by the language switcher.
  final String label;

  static const AppLocale vi = AppLocale._('vi', 'Tiếng Việt');
  static const AppLocale en = AppLocale._('en', 'English');

  static const List<AppLocale> supported = [vi, en];

  /// Resolve the app language from a system locale / browser tag.
  ///
  /// Accepts anything `Locale.toLanguageTag` or `navigator.language`
  /// can produce: `vi`, `vi_VN`, `vi-VN`, `en_GB`, `en-US`. Matching is
  /// prefix-based so regional variants resolve to their base language.
  static AppLocale resolve(String? languageCodeOrTag) {
    if (languageCodeOrTag == null || languageCodeOrTag.isEmpty) return vi;
    final normalized = languageCodeOrTag
        .toLowerCase()
        .replaceAll('-', '_')
        .split('_')
        .first;
    for (final locale in supported) {
      if (locale.code == normalized) return locale;
    }
    return vi;
  }
}

/// Pick the initial app language from the platform.
///
/// On Android/iOS/desktop this is the device's primary locale. On the
/// web build `PlatformDispatcher.instance.locale` already resolves from
/// `navigator.languages`, so the same code path covers both without a
/// `dart:html` import (which does not compile on mobile).
AppLocale _detectLocale() {
  try {
    return AppLocale.resolve(PlatformDispatcher.instance.locale.languageCode);
  } catch (_) {
    return AppLocale.vi;
  }
}

class SalesApp extends StatefulWidget {
  const SalesApp({super.key});

  @override
  State<SalesApp> createState() => _SalesAppState();
}

class _SalesAppState extends State<SalesApp> {
  /// Current app language. Seeded from the device / browser language
  /// and changeable at runtime without restarting the app.
  late AppLocale _locale = _detectLocale();

  void _setLocale(AppLocale next) {
    if (_locale == next) return;
    setState(() => _locale = next);
  }

  @override
  Widget build(BuildContext context) {
    SystemChrome.setSystemUIOverlayStyle(AppTheme.systemUiOverlayStyle);
    return MaterialApp(
      title: 'Sales Assistant',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      theme: AppTheme.build(),
      darkTheme: AppTheme.build(),
      locale: Locale(_locale.code),
      supportedLocales: const [Locale('vi'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: _RootRouter(onLocaleChanged: _setLocale),
    );
  }
}

class _RootRouter extends StatefulWidget {
  /// Lets the root swap the app language without restarting the app.
  final ValueChanged<AppLocale>? onLocaleChanged;

  const _RootRouter({this.onLocaleChanged});

  @override
  State<_RootRouter> createState() => _RootRouterState();
}

class _RootRouterState extends State<_RootRouter> {
  final SecureStore _secureStore = FlutterSecureStore();
  late final AuthService _authService = AuthService(storage: _secureStore);
  late final RememberLoginService _rememberService = RememberLoginService(
    store: _secureStore,
  );

  int _loginKey = 0;

  final ValueNotifier<int> _authEpoch = ValueNotifier<int>(0);

  @override
  void initState() {
    super.initState();
    _secureStore.delete('server_url');
  }

  @override
  void dispose() {
    _authEpoch.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LoginScreen(
      key: ValueKey(_loginKey),
      authService: _authService,
      rememberService: _rememberService,
      authEpoch: _authEpoch,
      chatScreenBuilder: (AuthUser user, AuthService auth) {
        return ChatScreen(
          user: user,
          authService: auth,
          idleConfig: SseIdleTimeoutConfig(
            idleTimeout: _kSseIdleTimeout,
            totalTimeout: _kSseTotalTimeout,
          ),
          onLocaleChanged: (toVietnamese) {
            widget.onLocaleChanged?.call(
              toVietnamese ? AppLocale.vi : AppLocale.en,
            );
          },
          onLogout: () async {
            try {
              await _authService.logout();
            } catch (_) {}
            _authEpoch.value++;
            if (!context.mounted) return;
            setState(() => _loginKey++);
            if (!context.mounted) return;
            Navigator.of(context).popUntil((route) => route.isFirst);
          },
        );
      },
    );
  }
}
