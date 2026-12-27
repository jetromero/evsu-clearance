import 'design_widgets.dart';
import 'primary_button.dart';
import 'package:flutter/material.dart';

/// Persistent labels above themed inputs, shared by text and select fields.
class AppField extends StatelessWidget {
  const AppField({super.key, required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(label, style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: 6),
      AppFocusRing(child: child),
    ],
  );
}

class AppTextField extends StatelessWidget {
  const AppTextField({
    super.key,
    required this.label,
    required this.controller,
    this.enabled = true,
    this.validator,
    this.onChanged,
    this.keyboardType,
    this.textInputAction,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.obscureText = false,
    this.maxLength,
    this.maxLines = 1,
    this.textCapitalization = TextCapitalization.none,
    this.autofillHints,
    this.suffixIcon,
    this.onSubmitted,
  });

  final VoidCallback? onSubmitted;
  final String label;
  final TextEditingController controller;
  final bool enabled, autocorrect, enableSuggestions, obscureText;
  final FormFieldValidator<String>? validator;
  final ValueChanged<String>? onChanged;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final int? maxLength;
  final int maxLines;
  final TextCapitalization textCapitalization;
  final Iterable<String>? autofillHints;
  final Widget? suffixIcon;

  @override
  Widget build(BuildContext context) => AppField(
    label: label,
    child: Semantics(
      label: label,
      child: TextFormField(
        controller: controller,
        onFieldSubmitted: maxLines != 1
            ? null
            : (_) {
                if (onSubmitted != null) {
                  onSubmitted!();
                  return;
                }
                final form = Form.maybeOf(context);
                if (form == null) return;
                PrimaryButton? action;
                void visit(Element element) {
                  if (element.widget is PrimaryButton) {
                    final button = element.widget as PrimaryButton;
                    if (button.onPressed != null && !button.isLoading) {
                      action = button;
                    }
                  }
                  element.visitChildren(visit);
                }

                (form.context as Element).visitChildren(visit);
                action?.onPressed?.call();
              },
        onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
        enabled: enabled,
        validator: validator,
        onChanged: onChanged,
        keyboardType: keyboardType,
        textInputAction: textInputAction,
        autocorrect: autocorrect,
        enableSuggestions: enableSuggestions,
        obscureText: obscureText,
        maxLength: maxLength,
        maxLines: maxLines,
        textCapitalization: textCapitalization,
        autofillHints: autofillHints,
        style: Theme.of(context).textTheme.bodyLarge,
        decoration: InputDecoration(suffixIcon: suffixIcon, counterText: ''),
      ),
    ),
  );
}
