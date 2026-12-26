import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/app_select_field.dart';
import '../../core/widgets/app_date_picker_field.dart';
import '../../core/widgets/responsive_layout.dart';

/// Presentation only: retain the original controls, validators and callbacks.
List<Widget> setupFormFields(BuildContext context, List<Widget> children) {
  if (sizeClass(context) != AppSizeClass.expanded) return children;
  const help = {
    'Position owner':
        'Choose the current holder of the office being delegated.',
    'Delegate':
        'Choose an active staff member who has completed password setup.',
    'Start date (local midnight)':
        'The delegation begins at midnight on this date.',
    'End date (exclusive, local midnight)':
        'Authority ends at midnight at the start of this date.',
    'Stable code':
        'Use lowercase letters and underscores. Saved codes identify existing records.',
    'Name': 'The label shown when staff select this hold type.',
    'New version':
        'Use a new version identifier; earlier accepted versions remain in history.',
    'Terms and conditions':
        'Students read and accept this text before submitting.',
    'Data privacy notice':
        'Explain how the school uses and protects student information.',
    'Display order': 'Lower numbers appear first in the list.',
    'Label': 'The option students see on the request form.',
    'PIN grace minutes': 'Zero requires a new PIN for every approval.',
    'Inactivity timeout (minutes)':
        'Staff are signed out after this many inactive minutes on web.',
  };
  return [
    for (final child in children)
      if (child is SizedBox && child.height == 12)
        const SizedBox(height: 16)
      else if (child is AppTextField ||
          child is AppSelectField ||
          child is AppDatePickerField)
        Builder(
          builder: (context) {
            final label = child is AppTextField
                ? child.label
                : child is AppSelectField
                ? child.label
                : (child as AppDatePickerField).label;
            return Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  child,
                  const SizedBox(height: 6),
                  Text(
                    help[label] ?? 'Set $label for this configuration.',
                    style: AppTheme.requestMetadata,
                  ),
                ],
              ),
            );
          },
        )
      else
        child,
  ];
}
