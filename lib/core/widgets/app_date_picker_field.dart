import 'package:flutter/material.dart';
import 'app_text_field.dart';
import '../../student/domain/student_clearance.dart';

class AppDatePickerField extends StatelessWidget {
  const AppDatePickerField({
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
