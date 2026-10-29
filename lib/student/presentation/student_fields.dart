import 'package:flutter/material.dart';

import '../../core/widgets/app_select_field.dart';
import '../../core/widgets/app_text_field.dart';
import '../domain/student_clearance.dart';

String? validateStudentId(String? value) {
  final text = value?.trim() ?? '';
  return text.length < 3 || text.length > 40
      ? 'Enter your Student ID (3–40 characters).'
      : null;
}

class BirthdateField extends StatelessWidget {
  const BirthdateField({
    super.key,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });
  final DateTime? value;
  final ValueChanged<DateTime> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) => FormField<DateTime>(
    key: ValueKey(value),
    initialValue: value,
    validator: (date) => date == null ? 'Choose your birthdate.' : null,
    builder: (field) => AppField(
      label: 'Birthdate',
      child: Semantics(
        label: 'Birthdate',
        button: true,
        child: InkWell(
          onTap: !enabled
              ? null
              : () async {
                  final today = DateUtils.dateOnly(DateTime.now());
                  final date = await showDatePicker(
                    context: context,
                    initialDate:
                        value ??
                        DateTime(today.year - 18, today.month, today.day),
                    firstDate: DateTime(1900),
                    lastDate: today,
                    helpText: 'Choose your birthdate',
                  );
                  if (date != null) {
                    field.didChange(date);
                    onChanged(date);
                  }
                },
          child: InputDecorator(
            decoration: InputDecoration(
              enabled: enabled,
              errorText: field.errorText,
              suffixIcon: const Icon(Icons.calendar_month),
            ),
            child: Text(
              value == null ? 'Choose date' : displayDate(dateOnly(value!)),
            ),
          ),
        ),
      ),
    ),
  );
}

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
