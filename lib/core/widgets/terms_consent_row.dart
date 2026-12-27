import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'design_widgets.dart';
import 'section_header.dart';

class TermsConsentRow extends StatelessWidget {
  const TermsConsentRow({
    super.key,
    required this.accepted,
    required this.onChanged,
    required this.terms,
    required this.version,
  });
  final bool accepted;
  final ValueChanged<bool>? onChanged;
  final String terms, version;

  @override
  Widget build(BuildContext context) => FormField<bool>(
    initialValue: accepted,
    validator: (_) => accepted ? null : 'Accept the terms to submit.',
    builder: (field) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: accepted,
          title: const Text('I accept the terms and conditions.'),
          onChanged: onChanged == null
              ? null
              : (value) {
                  field.didChange(value ?? false);
                  onChanged!(value ?? false);
                },
        ),
        AppTextButton(
          isLink: true,
          onPressed: () => showAppBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            builder: (context) => SingleChildScrollView(
              padding: AppTheme.screenPadding,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionHeader(title: 'Terms and conditions ($version)'),
                  const SizedBox(height: 12),
                  Text(terms),
                  AppTextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Close'),
                  ),
                ],
              ),
            ),
          ),
          child: const Text('Read terms'),
        ),
        if (field.hasError)
          Text(field.errorText!, style: AppTheme.errorText(context)),
      ],
    ),
  );
}
