import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Keep validation errors visible even when the keyboard covers a long form.
bool validateAppForm(GlobalKey<FormState> form) {
  final invalid = form.currentState!.validateGranularly();
  if (invalid.isEmpty) return true;
  FocusManager.instance.primaryFocus?.unfocus();
  Scrollable.ensureVisible(invalid.first.context, duration: AppTheme.motion);
  return false;
}
