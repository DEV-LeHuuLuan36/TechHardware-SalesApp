import "package:flutter/material.dart";
import "package:sales_app/theme/app_palette.dart";

class PasswordField extends StatefulWidget {
  final TextEditingController controller;

  /// Label shown as a floating label inside the field. Optional;
  /// most callers render their own label above the field instead.
  final String? labelText;

  /// Hint shown inside the field when empty. Falls back to labelText.
  final String? hintText;
  final bool enabled;
  final String? errorText;
  final TextInputAction textInputAction;
  final void Function(String)? onFieldSubmitted;
  final void Function(String)? onSubmitted;
  final FormFieldValidator<String>? validator;

  const PasswordField({
    super.key,
    required this.controller,
    this.labelText,
    this.hintText,
    this.enabled = true,
    this.errorText,
    this.textInputAction = TextInputAction.done,
    this.onFieldSubmitted,
    this.onSubmitted,
    this.validator,
  });

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _hidden = true;

  void _toggle() {
    if (!widget.enabled) return;
    final ctrl = widget.controller;
    final selection = ctrl.selection;
    setState(() => _hidden = !_hidden);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ctrl.selection = selection;
    });
  }

  @override
  Widget build(BuildContext context) {
    final canShow = !_hidden;
    return TextFormField(
      controller: widget.controller,
      enabled: widget.enabled,
      obscureText: _hidden,
      autocorrect: false,
      enableSuggestions: false,
      keyboardType: TextInputType.visiblePassword,
      textInputAction: widget.textInputAction,
      onFieldSubmitted: widget.onFieldSubmitted ?? widget.onSubmitted,
      validator: widget.validator,
      style: const TextStyle(color: AppPalette.textPrimary),
      decoration: InputDecoration(
        labelText: widget.labelText,
        hintText: widget.hintText,
        errorText: widget.errorText,
        border: const OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
          borderSide: BorderSide(color: AppPalette.borderStrong, width: 1.2),
        ),
        enabledBorder: const OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
          borderSide: BorderSide(color: AppPalette.borderStrong, width: 1.2),
        ),
        focusedBorder: const OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
          borderSide: BorderSide(color: AppPalette.brandBlue, width: 1.5),
        ),
        errorBorder: const OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
          borderSide: BorderSide(color: AppPalette.danger, width: 1.2),
        ),
        focusedErrorBorder: const OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
          borderSide: BorderSide(color: AppPalette.danger, width: 1.5),
        ),
        filled: true,
        fillColor: AppPalette.surfaceElevated,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 18,
        ),
        labelStyle: const TextStyle(color: AppPalette.textMuted),
        floatingLabelStyle: const TextStyle(color: AppPalette.brandBlue),
        hintStyle: const TextStyle(color: AppPalette.textMuted),
        suffixIcon: Semantics(
          label: canShow ? "Ẩn mật khẩu" : "Hiện mật khẩu",
          button: true,
          child: IconButton(
            icon: Icon(
              canShow ? Icons.visibility_off : Icons.visibility,
              color: AppPalette.textMuted,
              size: 22,
            ),
            tooltip: canShow ? "Ẩn mật khẩu" : "Hiện mật khẩu",
            onPressed: widget.enabled ? _toggle : null,
          ),
        ),
      ),
    );
  }
}
