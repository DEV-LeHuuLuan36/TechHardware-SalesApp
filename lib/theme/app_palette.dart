/// Shared dark palette for the Sales Copilot mobile app.
///
/// Every value here is byte-for-byte identical to the Admin Web theme
/// (`frontend/admin-web/src/styles/design-tokens.css` + Tailwind config),
/// as actually rendered on http://127.0.0.1:5174. Changing these colours
/// only happens after the Admin side has been updated first.
library;

import "package:flutter/material.dart";

class AppPalette {
  AppPalette._();

  static const Color background = Color(0xFF020617);
  static const Color surface = Color(0xFF0F172A);
  static const Color surfaceElevated = Color(
    0xFF1E293B,
  );
  static const Color surfaceHover = Color(0xFF334155);

  static const Color border = Color(0xFF1E293B);
  static const Color borderStrong = Color(0xFF334155);

  static const Color textPrimary = Color(0xFFF1F5F9);
  static const Color textStrong = Color(0xFFFFFFFF);
  static const Color textSecondary = Color(0xFFCBD5E1);
  static const Color textMuted = Color(0xFF94A3B8);
  static const Color textSubtle = Color(0xFF64748B);

  static const Color brandBlue = Color(0xFF2563EB);
  static const Color brandBlueHover = Color(0xFF1D4ED8);
  static const Color brandBlueSoft = Color(
    0x142563EB,
  );
  static const Color brandCyan = Color(0xFF06B6D4);
  static const Color brandCyanText = Color(0xFF22D3EE);

  static const Color success = Color(0xFF10B981);
  static const Color warning = Color(0xFFF59E0B);
  static const Color danger = Color(0xFFEF4444);
  static const Color dangerText = Color(0xFFF87171);

  static const Color brandIndigo = brandBlue;
  static const Color brandViolet = brandBlue;
  static const Color brandAmber = warning;
  static const Color brandEmerald = success;
  static const Color brandRose = danger;
  static const Color successText = brandCyanText;
}
