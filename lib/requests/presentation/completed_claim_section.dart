import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_selector/file_selector.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/app_confirm_dialog.dart';
import '../../core/widgets/file_upload_tile.dart';
import '../../core/widgets/primary_button.dart';
import '../../core/widgets/inline_message.dart';
import '../../core/widgets/section_header.dart';
import '../data/attachment_repository.dart';
import 'attachments_section.dart';

class CompletedClaimSection extends ConsumerStatefulWidget {
  const CompletedClaimSection({
    super.key,
    required this.reference,
    required this.canAdd,
    required this.comments,
  });
  final String reference;
  final bool canAdd;
  final List comments;
  @override
  ConsumerState<CompletedClaimSection> createState() =>
      _CompletedClaimSectionState();
}

class _CompletedClaimSectionState extends ConsumerState<CompletedClaimSection> {
  final _comment = TextEditingController();
  final _form = GlobalKey<FormState>();
  XFile? _file;
  bool _busy = false;
  bool _discard = false;
  String? _error;
  late List _comments;
  @override
  void initState() {
    super.initState();
    _comments = widget.comments;
    _comment.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final file = await openFile(
      acceptedTypeGroups: [
        const XTypeGroup(
          label: 'Photo or PDF',
          extensions: ['jpg', 'jpeg', 'png', 'pdf'],
        ),
      ],
    );
    if (file == null || !mounted) return;
    final size = await file.length();
    if (!mounted) return;
    setState(() {
      if (size > 5242880 || size == 0) {
        _error = 'Choose a non-empty file up to 5 MB.';
      } else {
        _file = file;
        _error = null;
      }
    });
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final repo = ref.read(attachmentRepositoryProvider);
      await repo.call(
        _file == null ? 'completed-comment' : 'completed-upload',
        reference: widget.reference,
        comment: _comment.text.trim(),
        file: _file,
      );
      _comment.clear();
      _file = null;
      final result = await repo.call(
        'completed-list',
        reference: widget.reference,
      );
      if (mounted) {
        setState(() => _comments = result['comments'] as List);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Could not save or refresh. Check Status before retrying; the request may already be released.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SectionHeader(title: 'Someone else will claim', compact: true),
      const Text(
        'Provide your instructions and an authorization letter and valid ID. Use a combined PDF or add another comment for the second file. Your clearance and QR remain non-transferable.',
      ),
      CompletedComments(comments: _comments, reference: widget.reference),
      if (widget.canAdd)
        Form(
          key: _form,
          canPop:
              !_busy && (_discard || (_comment.text.isEmpty && _file == null)),
          onPopInvokedWithResult: (popped, _) async {
            if (popped || _busy) return;
            if (await showAppConfirmDialog(
                  context,
                  title: 'Discard changes?',
                  message: 'Discard your unsaved claim instructions?',
                  confirmLabel: 'Discard',
                ) &&
                mounted) {
              setState(() => _discard = true);
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) Navigator.of(context).pop();
              });
            }
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppTextField(
                label: 'Comment',
                controller: _comment,
                enabled: !_busy,
                maxLines: 3,
                maxLength: 2000,
                validator: (v) => (v ?? '').trim().isEmpty
                    ? 'Enter your claim instructions.'
                    : null,
              ),
              const SizedBox(height: 12),
              FileUploadTile(onAdd: _pick, busy: _busy, fileName: _file?.name),
              if (_file != null)
                ListTile(
                  title: Text(_file!.name),
                  trailing: IconButton(
                    tooltip: 'Remove selected file',
                    onPressed: _busy
                        ? null
                        : () => setState(() => _file = null),
                    icon: const Icon(Icons.close),
                  ),
                ),
              const SizedBox(height: 12),
              PrimaryButton(
                label: 'Save claim instructions',
                isLoading: _busy,
                onPressed: _busy ? null : _save,
              ),
            ],
          ),
        ),
      if (_error != null) InlineMessage(_error!, isError: true),
    ],
  );
}

class CompletedComments extends ConsumerStatefulWidget {
  const CompletedComments({super.key, required this.comments, this.reference});
  final List comments;
  final String? reference;
  @override
  ConsumerState<CompletedComments> createState() => _CompletedCommentsState();
}

class _CompletedCommentsState extends ConsumerState<CompletedComments> {
  bool _busy = false;
  String? _error;
  Future<void> _open(String id) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await ref
          .read(attachmentRepositoryProvider)
          .call(
            widget.reference == null ? 'staff-view' : 'view',
            reference: widget.reference,
            id: id,
          );
      if (mounted) {
        await showAttachmentPreview(
          context,
          result['url'] as String,
          'Claim document',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'File unavailable. Try opening it again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final c in widget.comments) ...[
        const SizedBox(height: 12),
        Text(c['comment'] as String),
        if (c['attachment_id'] != null)
          TextButton.icon(
            onPressed: _busy || c['attachment_available'] != true
                ? null
                : () => _open(c['attachment_id'] as String),
            icon: const Icon(Icons.attach_file),
            label: Text(
              c['attachment_available'] == true
                  ? 'Open authorization / ID attachment'
                  : 'Attachment expired or unavailable',
            ),
          ),
      ],
      if (_busy) const LinearProgressIndicator(),
      if (_error != null) InlineMessage(_error!, isError: true),
    ],
  );
}
