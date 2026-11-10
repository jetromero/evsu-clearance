import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_select_field.dart';
import '../../core/widgets/list_filter_chips.dart';
import '../../core/widgets/primary_button.dart';
import '../../core/widgets/section_header.dart';
import '../../student/domain/student_clearance.dart';

/// Shared search/filter header; selectors stay in the filter bottom sheet.
class RequestListHeader extends StatelessWidget {
  const RequestListHeader({
    super.key,
    required this.search,
    required this.onSearch,
    required this.terms,
    required this.termId,
    required this.studentType,
    required this.onFilters,
    required this.statusOptions,
    required this.status,
    required this.onStatus,
  });
  final TextEditingController search;
  final VoidCallback onSearch;
  final List<Map<String, dynamic>> terms;
  final String termId, status;
  final StudentKind? studentType;
  final void Function(String termId, StudentKind? kind) onFilters;
  final Map<String, String> statusOptions;
  final ValueChanged<String> onStatus;

  Future<void> _filters(BuildContext context) async {
    FocusScope.of(context).unfocus();
    final result =
        await showModalBottomSheet<({String termId, StudentKind? kind})>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          builder: (_) =>
              _RequestFilters(terms: terms, termId: termId, kind: studentType),
        );
    if (result != null) onFilters(result.termId, result.kind);
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: AppTheme.requestHeaderPadding,
        child: Row(
          children: [
            Expanded(
              child: SizedBox(
                height: AppTheme.requestSearchHeight,
                child: TextFormField(
                  controller: search,
                  onChanged: (_) => onSearch(),
                  onTapOutside: (_) =>
                      FocusManager.instance.primaryFocus?.unfocus(),
                  textInputAction: TextInputAction.search,
                  autocorrect: false,
                  style: Theme.of(context).textTheme.bodyLarge,
                  decoration: AppTheme.requestSearchDecoration(
                    context,
                    suffixIcon: search.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear search',
                            icon: const Icon(Icons.close),
                            onPressed: () {
                              search.clear();
                              onSearch();
                            },
                          ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            IconButton(
              tooltip: 'Filter requests',
              onPressed: () => _filters(context),
              icon: Badge(
                isLabelVisible:
                    studentType != null ||
                    termId != terms.first['academic_term_id'],
                child: const Icon(Icons.tune),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      Padding(
        padding: AppTheme.requestHeaderPadding,
        child: ListFilterChips<String>(
          fadeEdges: true,
          options: statusOptions,
          value: status,
          onChanged: onStatus,
        ),
      ),
    ],
  );
}

class _RequestFilters extends StatefulWidget {
  const _RequestFilters({
    required this.terms,
    required this.termId,
    required this.kind,
  });
  final List<Map<String, dynamic>> terms;
  final String termId;
  final StudentKind? kind;
  @override
  State<_RequestFilters> createState() => _RequestFiltersState();
}

class _RequestFiltersState extends State<_RequestFilters> {
  late String _termId = widget.termId;
  late StudentKind? _kind = widget.kind;
  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: SingleChildScrollView(
      padding: AppTheme.screenPadding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader(title: 'Filter requests', compact: true),
          const SizedBox(height: 16),
          AppSelectField<String>(
            label: 'Academic term',
            initialValue: _termId,
            options: [
              for (final term in widget.terms)
                AppSelectOption(
                  value: term['academic_term_id'] as String,
                  label: term['term_name'] as String,
                ),
            ],
            onChanged: (value) => setState(() => _termId = value!),
          ),
          const SizedBox(height: 12),
          AppSelectField<String>(
            label: 'Student type',
            initialValue: _kind?.name ?? 'all',
            options: [
              const AppSelectOption(value: 'all', label: 'All student types'),
              for (final kind in StudentKind.values.where(
                (kind) => kind != StudentKind.exempt,
              ))
                AppSelectOption(
                  value: kind.name,
                  label: kind == StudentKind.returnee ? 'Returnee' : kind.label,
                ),
            ],
            onChanged: (value) => setState(
              () => _kind = value == 'all'
                  ? null
                  : StudentKind.values.byName(value!),
            ),
          ),
          const SizedBox(height: 16),
          PrimaryButton(
            label: 'Apply filters',
            onPressed: () =>
                Navigator.pop(context, (termId: _termId, kind: _kind)),
          ),
          TextButton(
            onPressed: () => setState(() {
              _termId = widget.terms.first['academic_term_id'] as String;
              _kind = null;
            }),
            child: const Text('Reset filters'),
          ),
        ],
      ),
    ),
  );
}
