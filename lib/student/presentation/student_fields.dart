import '../../core/widgets/app_date_picker_field.dart';
import 'package:flutter/material.dart';

import '../../core/widgets/app_select_field.dart';
import '../domain/student_clearance.dart';

String? validateStudentId(String? value) {
  final text = value?.trim() ?? '';
  return text.length < 3 || text.length > 40
      ? 'Enter your Student ID (3–40 characters).'
      : null;
}

typedef BirthdateField = AppDatePickerField;

class StudentSelectField extends StatelessWidget {
  const StudentSelectField({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.enabled = true,
    this.otherController,
  });
  final String label;
  final String? value;
  final List<StudentOption> options;
  final ValueChanged<String?> onChanged;
  final bool enabled;
  final TextEditingController? otherController;

  @override
  Widget build(BuildContext context) => AppSelectField<String>(
    key: ValueKey('$label:$value'),
    initialValue: value,
    label: label,
    options: options
        .map(
          (o) => AppSelectOption(
            value: o.id,
            label: o.label,
            requiresText: o.requiresOther,
          ),
        )
        .toList(),
    onChanged: enabled ? onChanged : null,
    otherController: otherController,
    validator: (value) =>
        value == null ? 'Choose ${label.toLowerCase()}.' : null,
  );
}
