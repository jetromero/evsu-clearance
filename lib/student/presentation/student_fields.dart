import 'package:flutter/material.dart';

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
    builder: (field) => InkWell(
      onTap: !enabled
          ? null
          : () async {
              final today = DateUtils.dateOnly(DateTime.now());
              final date = await showDatePicker(
                context: context,
                initialDate:
                    value ?? DateTime(today.year - 18, today.month, today.day),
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
          labelText: 'Birthdate',
          enabled: enabled,
          errorText: field.errorText,
          suffixIcon: const Icon(Icons.calendar_month),
        ),
        child: Text(value == null ? 'Choose date' : dateOnly(value!)),
      ),
    ),
  );
}

class StudentDropdown extends StatelessWidget {
  const StudentDropdown({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.enabled = true,
  });
  final String label;
  final String? value;
  final List<StudentOption> options;
  final ValueChanged<String?> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
    key: ValueKey('$label:$value'),
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: options
        .map(
          (o) => DropdownMenuItem(
            value: o.id,
            child: Text(o.label, maxLines: 2, overflow: TextOverflow.ellipsis),
          ),
        )
        .toList(),
    onChanged: enabled ? onChanged : null,
    validator: (value) =>
        value == null ? 'Choose ${label.toLowerCase()}.' : null,
  );
}
