import "package:flutter/material.dart";
import "package:sales_app/theme/app_palette.dart";

/// Page / chat canvas — Admin `bg-slate-950`.
const pageBackground = AppPalette.background;

/// Header band and raised panels — Admin `bg-slate-900`.
const panelBackground = AppPalette.surface;

/// Assistant bubble / input fill — Admin `bg-slate-800`.
const assistantBubble = AppPalette.surfaceElevated;

/// User bubble — Admin primary `bg-blue-600`.
const userBubble = AppPalette.brandBlue;

/// Hairline divider — Admin `border-slate-800`.
const outlineColor = AppPalette.border;

/// Secondary body text — Admin `text-slate-400`.
const secondaryText = AppPalette.textMuted;

/// Primary body text — Admin `text-slate-100`.
const primaryText = AppPalette.textPrimary;

/// Danger text — Admin `text-red-400`.
const dangerColor = AppPalette.dangerText;

/// Stop button — Admin `bg-red-500`.
const sendStopRed = AppPalette.danger;

/// Accent used for focus rings — Admin primary `bg-blue-600`.
const accentCyan = AppPalette.brandBlue;

/// Brand gradient — identical to Admin's `from-blue-600 to-cyan-500`.
const primaryGradient = LinearGradient(
  begin: Alignment.centerLeft,
  end: Alignment.centerRight,
  colors: [Color(0xFF2563EB), Color(0xFF06B6D4)],
);

/// Input decoration matching the approved design spec.
/// Labels sit above the field (not floating), the border is subtle by
/// default and turns primary blue on focus.
InputDecoration loginInputDecoration({
  required String hint,
  required IconData icon,
  Widget? suffix,
  String? errorText,
}) {
  OutlineInputBorder makeBorder(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(16),
    borderSide: BorderSide(color: color, width: 1.2),
  );

  return InputDecoration(
    hintText: hint,
    hintStyle: const TextStyle(color: secondaryText),
    prefixIcon: Icon(icon, color: secondaryText, size: 22),
    suffixIcon: suffix,
    errorText: errorText,
    filled: true,
    fillColor: AppPalette.surfaceElevated,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
    border: makeBorder(AppPalette.borderStrong),
    enabledBorder: makeBorder(AppPalette.borderStrong),
    focusedBorder: makeBorder(AppPalette.brandBlue),
    errorBorder: makeBorder(AppPalette.danger),
    focusedErrorBorder: makeBorder(AppPalette.danger),
    labelStyle: const TextStyle(color: secondaryText),
    floatingLabelStyle: const TextStyle(color: AppPalette.brandBlue),
  );
}
