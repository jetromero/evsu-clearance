import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../core/widgets/design_widgets.dart';
import '../../core/widgets/file_upload_tile.dart';
import '../../core/widgets/inline_message.dart';
import '../../core/widgets/section_header.dart';
import '../data/attachment_repository.dart';

class AttachmentsSection extends ConsumerStatefulWidget {
  const AttachmentsSection({
    super.key,
    this.reference,
    this.requestId,
    this.canModify = false,
  });
  final String? reference;
  final String? requestId;
  final bool canModify;
  @override
  ConsumerState<AttachmentsSection> createState() => _AttachmentsSectionState();
}

class _AttachmentsSectionState extends ConsumerState<AttachmentsSection> {
  List<Map<String, dynamic>> _files = [];
  bool _loading = true, _busy = false;
  String? _error, _name;
  AttachmentRepository get repository => ref.read(attachmentRepositoryProvider);
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final files = await repository.list(
        reference: widget.reference,
        requestId: widget.requestId,
      );
      if (mounted) {
        setState(() {
          _files = files;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not load attachments. Try again.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await work();
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Could not complete this action. Check your connection and try again.',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _name = null;
        });
      }
    }
  }

  Future<void> _add() async {
    // Start the native/browser picker directly from the user's click.
    await _run(() async {
      final file = await openFile(
        acceptedTypeGroups: [
          const XTypeGroup(
            label: 'Photos and PDFs',
            extensions: ['jpg', 'jpeg', 'png', 'pdf'],
            mimeTypes: ['image/jpeg', 'image/png', 'application/pdf'],
          ),
        ],
      );
      if (file == null || !mounted) return;
      if (await file.length() > 5242880 || await file.length() == 0) {
        setState(() => _error = 'Choose a non-empty file up to 5 MB.');
        return;
      }
      setState(() => _name = file.name);
      await repository.call('upload', reference: widget.reference, file: file);
      await _load();
    });
  }

  Future<void> _open(Map<String, dynamic> file) => _run(() async {
    final result = await repository.call(
      widget.reference == null ? 'staff-view' : 'view',
      reference: widget.reference,
      id: file['id'] as String,
    );
    if (!mounted) return;
    await showAttachmentPreview(
      context,
      result['url'] as String,
      file['original_name'] as String,
    );
  });
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionHeader(
        title: widget.reference == null ? 'Attachments' : 'Add proof',
        compact: true,
      ),
      const SizedBox(height: 12),
      if (_loading) const LinearProgressIndicator(),
      if (_error != null) ...[
        InlineMessage(_error!, isError: true),
        TextButton(
          onPressed: _busy ? null : _load,
          child: const Text('Refresh attachments'),
        ),
      ],
      if (!_loading && _files.isEmpty)
        Text('No attachments yet.', style: AppTheme.requestProgram),
      for (final file in _files)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(
            (file['original_name'] as String).toLowerCase().endsWith('.pdf')
                ? Icons.picture_as_pdf_outlined
                : Icons.image_outlined,
          ),
          title: Text(
            file['original_name'] as String,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text('${((file['size'] as num) / 1024).ceil()} KB'),
          onTap: _busy ? null : () => _open(file),
          trailing: widget.canModify
              ? AppIconButton(
                  icon: const Icon(Icons.close),
                  tooltip: 'Remove ${file['original_name']}',
                  onPressed: _busy
                      ? null
                      : () => _run(() async {
                          final result = await repository.call(
                            'remove',
                            reference: widget.reference,
                            id: file['id'] as String,
                          );
                          await _load();
                          if (result['queued'] == true && mounted) {
                            setState(
                              () => _error =
                                  'Removal queued. Refresh attachments shortly.',
                            );
                          }
                        }),
                )
              : null,
        ),
      if (widget.canModify) ...[
        const SizedBox(height: 12),
        FileUploadTile(
          onAdd: _files.length >= 10 || _loading ? null : _add,
          busy: _busy,
          fileName: _name,
        ),
        if (_files.length >= 10)
          const InlineMessage(
            'Maximum 10 files. Remove a file before adding another.',
          ),
      ],
    ],
  );
}

Future<void> showAttachmentPreview(
  BuildContext context,
  String url,
  String name,
) async {
  final uri = Uri.parse(url);
  // An explicit second click for PDFs avoids browser popup blocking after the
  // asynchronous authorization call. The signed URL is kept only in memory.
  await showAppBottomSheet<void>(
    context: context,
    builder: (context) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SectionHeader(title: name, compact: true),
        const SizedBox(height: 16),
        if (!name.toLowerCase().endsWith('.pdf') &&
            !uri.path.toLowerCase().endsWith('.pdf'))
          SizedBox(
            height: 320,
            child: InteractiveViewer(
              child: Image.network(
                uri.toString(),
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const InlineMessage(
                  'Preview expired or unavailable. Close and open it again.',
                  isError: true,
                ),
              ),
            ),
          ),
        TextButton(
          onPressed: () async {
            if (!await launchUrl(
                  uri,
                  webOnlyWindowName: '_blank',
                  mode: LaunchMode.externalApplication,
                ) &&
                context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Could not open file. Close and try again.'),
                ),
              );
            }
          },
          child: const Text('Open file in viewer'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}
