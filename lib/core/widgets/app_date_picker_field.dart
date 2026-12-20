import 'package:flutter/material.dart';
import 'app_text_field.dart';
import '../../student/domain/student_clearance.dart';

class AppDatePickerField extends StatelessWidget {
  const AppDatePickerField({
    super.key,
    required this.value,
    required this.onChanged,
    this.enabled = true,
    this.label = 'Birthdate',
    this.required = true,
    this.lastDate,
  });
  final DateTime? value;
  final ValueChanged<DateTime> onChanged;
  final bool enabled;
  final String label;
  final bool required;
  final DateTime? lastDate;

  @override
  Widget build(BuildContext context) => FormField<DateTime>(
    key: ValueKey(value),
    initialValue: value,
    validator: (date) =>
        required && date == null ? 'Choose your ${label.toLowerCase()}.' : null,
    builder: (field) => AppField(
      label: label,
      child: Semantics(
        label: label,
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
                        (lastDate == null
                            ? DateTime(today.year - 18, today.month, today.day)
                            : today),
                    firstDate: DateTime(1900),
                    lastDate: lastDate ?? today,
                    helpText: 'Choose ${label.toLowerCase()}',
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
