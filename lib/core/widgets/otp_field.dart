import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_theme.dart';
import 'design_widgets.dart';

class OtpField extends StatefulWidget {
  const OtpField({super.key, required this.onChanged, required this.enabled});
  final ValueChanged<String> onChanged;
  final bool enabled;
  @override
  State<OtpField> createState() => _OtpFieldState();
}

class _OtpFieldState extends State<OtpField> {
  final _digits = List.generate(6, (_) => TextEditingController());
  final _focus = List.generate(6, (_) => FocusNode());
  @override
  void dispose() {
    for (final c in _digits) {
      c.dispose();
    }
    for (final f in _focus) {
      f.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (var i = 0; i < 6; i++) ...[
        if (i > 0) const SizedBox(width: AppTheme.otpGap),
        Expanded(
          child: SizedBox(
            height: AppTheme.otpHeight,
            child: Focus(
              onKeyEvent: (_, event) {
                if (event is KeyDownEvent &&
                    event.logicalKey == LogicalKeyboardKey.backspace &&
                    _digits[i].text.isEmpty &&
                    i > 0) {
                  _digits[i - 1].clear();
                  _focus[i - 1].requestFocus();
                  widget.onChanged(_digits.map((c) => c.text).join());
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: AppFocusRing(
                child: TextField(
                  controller: _digits[i],
                  focusNode: _focus[i],
                  enabled: widget.enabled,
                  textAlign: TextAlign.center,
                  textAlignVertical: TextAlignVertical.center,
                  style: AppTheme.otpDigit,
                  keyboardType: TextInputType.number,
                  autofillHints: i == 0
                      ? const [AutofillHints.oneTimeCode]
                      : null,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(6),
                  ],
                  decoration: AppTheme.otpDecoration.copyWith(
                    semanticCounterText: 'Code digit ${i + 1}',
                  ),
                  onChanged: (value) {
                    if (value.length > 1) {
                      final start = value.length == 6 ? 0 : i;
                      for (var j = 0; j < value.length && start + j < 6; j++) {
                        _digits[start + j].text = value[j];
                      }
                      _focus[(start + value.length).clamp(0, 5)].requestFocus();
                    } else if (value.isNotEmpty && i < 5) {
                      _focus[i + 1].requestFocus();
                    }
                    widget.onChanged(_digits.map((c) => c.text).join());
                  },
                ),
              ),
            ),
          ),
        ),
      ],
    ],
  );
}
