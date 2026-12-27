import 'design_widgets.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'app_text_field.dart';
import 'primary_button.dart';
import 'section_header.dart';

class AppSelectOption<T> {
  const AppSelectOption({
    required this.value,
    required this.label,
    this.requiresText = false,
  });

  final T value;
  final String label;
  final bool requiresText;
}

/// A normal form field whose options live in a scrollable bottom sheet.
/// Optional free text is committed with the selection, never on dismissal.
class AppSelectField<T> extends FormField<T> {
  AppSelectField({
    super.key,
    required this.label,
    super.initialValue,
    required this.options,
    required this.onChanged,
    FormFieldValidator<T>? validator,
    this.otherController,
    this.otherLabel = 'Other reason',
  }) : super(
         enabled: onChanged != null,
         validator: (value) {
           final error = validator?.call(value);
           if (error != null) return error;
           final needsText = options.any(
             (o) => o.value == value && o.requiresText,
           );
           return needsText && (otherController?.text.trim().isEmpty ?? true)
               ? 'Please explain your reason.'
               : null;
         },
         builder: (field) => (field as _AppSelectFieldState<T>)._buildField(),
       );

  final String label;
  final List<AppSelectOption<T>> options;
  final ValueChanged<T?>? onChanged;
  final TextEditingController? otherController;
  final String otherLabel;

  @override
  FormFieldState<T> createState() => _AppSelectFieldState<T>();
}

class _AppSelectFieldState<T> extends FormFieldState<T> {
  bool _focused = false;
  @override
  AppSelectField<T> get widget => super.widget as AppSelectField<T>;

  @override
  void didUpdateWidget(covariant AppSelectField<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Parent resets (for example, changing student type) also clear the field.
    if (widget.initialValue != oldWidget.initialValue) {
      setValue(widget.initialValue);
    }
  }

  Future<void> _open() async {
    FocusScope.of(context).unfocus();
    setState(() => _focused = true);
    if (MediaQuery.sizeOf(context).width >= AppTheme.expandedBreakpoint) {
      final box = context.findRenderObject() as RenderBox;
      final overlay =
          Navigator.of(context).overlay!.context.findRenderObject()
              as RenderBox;
      final top = box.localToGlobal(
        Offset(0, box.size.height),
        ancestor: overlay,
      );
      final picked = await showMenu<T>(
        context: context,
        constraints: BoxConstraints(
          minWidth: box.size.width,
          maxWidth: box.size.width,
          maxHeight: 320,
        ),
        position: RelativeRect.fromLTRB(
          top.dx,
          top.dy,
          overlay.size.width - top.dx - box.size.width,
          0,
        ),
        items: [
          for (final option in widget.options)
            PopupMenuItem(value: option.value, child: Text(option.label)),
        ],
      );
      if (mounted && picked != null) {
        if (widget.options.any((o) => o.value == picked && o.requiresText)) {
          final draft = await showAppBottomSheet<_SelectResult<T>>(
            context: context,
            isScrollControlled: true,
            builder: (_) => _SelectSheet<T>(
              title: widget.label,
              options: widget.options,
              selected: picked,
              otherText: widget.otherController?.text ?? '',
              otherLabel: widget.otherLabel,
            ),
          );
          if (mounted && draft != null) {
            didChange(draft.value);
            widget.onChanged!(draft.value);
            widget.otherController?.text = draft.otherText;
          }
        } else {
          didChange(picked);
          widget.onChanged!(picked);
        }
      }
      if (mounted) {
        setState(() => _focused = false);
      }
      return;
    }
    final result = await showAppBottomSheet<_SelectResult<T>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      builder: (_) => _SelectSheet<T>(
        title: widget.label,
        options: widget.options,
        selected: value,
        otherText: widget.otherController?.text ?? '',
        otherLabel: widget.otherLabel,
      ),
    );
    if (!mounted) return;
    setState(() => _focused = false);
    if (result == null || !widget.enabled) return;
    didChange(result.value);
    // Existing callbacks can clear stale text before the new draft is saved.
    widget.onChanged!(result.value);
    widget.otherController?.text = result.otherText;
  }

  Widget _buildField() {
    final selected = widget.options.where((o) => o.value == value).firstOrNull;
    final type = Theme.of(context).textTheme;
    return AppField(
      label: widget.label,
      child: Semantics(
        label: widget.label,
        value: selected?.label ?? 'Choose an option',
        button: true,
        enabled: widget.enabled,
        child: InkWell(
          onTap: widget.enabled ? _open : null,
          customBorder: Theme.of(context).inputDecorationTheme.enabledBorder,
          child: InputDecorator(
            isFocused: _focused,
            isEmpty: false,
            decoration: InputDecoration(
              enabled: widget.enabled,
              errorText: errorText,
              suffixIcon: const Icon(Icons.expand_more),
            ),
            child: Text(
              selected?.label ?? 'Choose an option',
              style: selected == null || !widget.enabled
                  ? Theme.of(context).inputDecorationTheme.hintStyle
                  : type.bodyLarge,
            ),
          ),
        ),
      ),
    );
  }
}

class _SelectResult<T> {
  const _SelectResult(this.value, [this.otherText = '']);
  final T value;
  final String otherText;
}

class _SelectSheet<T> extends StatefulWidget {
  const _SelectSheet({
    required this.title,
    required this.options,
    required this.selected,
    required this.otherText,
    required this.otherLabel,
  });
  final String title, otherText, otherLabel;
  final List<AppSelectOption<T>> options;
  final T? selected;

  @override
  State<_SelectSheet<T>> createState() => _SelectSheetState<T>();
}

class _SelectSheetState<T> extends State<_SelectSheet<T>> {
  final _form = GlobalKey<FormState>();
  late T? _selected = widget.selected;
  late final _other = TextEditingController(text: widget.otherText);

  @override
  void dispose() {
    _other.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final needsText = widget.options.any(
      (o) => o.value == _selected && o.requiresText,
    );
    return AnimatedPadding(
      duration: AppTheme.motion,
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: AppTheme.screenPadding,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: SectionHeader(title: widget.title, compact: true),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final option in widget.options) ...[
                        ListTile(
                          minTileHeight: AppTheme.selectRowHeight,
                          selected: option.value == _selected,
                          title: Text(option.label),
                          trailing: option.value == _selected
                              ? const Icon(Icons.check)
                              : null,
                          onTap: () {
                            if (option.requiresText) {
                              setState(() => _selected = option.value);
                            } else {
                              Navigator.pop(
                                context,
                                _SelectResult(option.value),
                              );
                            }
                          },
                        ),
                        const SizedBox(height: 8),
                      ],
                      if (widget.options.isEmpty)
                        const Text('No options available.'),
                      if (needsText) ...[
                        const SizedBox(height: 4),
                        Form(
                          key: _form,
                          child: AppTextField(
                            label: widget.otherLabel,
                            controller: _other,
                            maxLength: 2000,
                            maxLines: 2,
                            validator: (text) => (text?.trim().isEmpty ?? true)
                                ? 'Please explain your reason.'
                                : null,
                          ),
                        ),
                        const SizedBox(height: 12),
                        PrimaryButton(
                          label: 'Done',
                          onPressed: () {
                            if (_form.currentState!.validate()) {
                              Navigator.pop(
                                context,
                                _SelectResult(_selected as T, _other.text),
                              );
                            }
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
