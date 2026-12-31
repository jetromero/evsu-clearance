import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../../core/config/supabase_provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/account_scaffold.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/primary_button.dart';
import '../../core/widgets/secondary_button.dart';
import '../../core/widgets/section_header.dart';
import '../../core/widgets/inline_message.dart';
import '../../core/widgets/approver_line.dart';
import '../../student/domain/student_clearance.dart';
import 'completed_claim_section.dart';
import 'release_section.dart';
import '../data/release_authority.dart';

class VerifyQrScreen extends ConsumerStatefulWidget {
  const VerifyQrScreen({super.key});
  @override
  ConsumerState<VerifyQrScreen> createState() => _VerifyQrScreenState();
}

class _VerifyQrScreenState extends ConsumerState<VerifyQrScreen> {
  final _reference = TextEditingController();
  bool _busy = false, _camera = false;
  Map<String, dynamic>? _result;
  String? _error;
  @override
  void dispose() {
    _reference.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    if (_busy) return;
    ref.invalidate(releaseAuthorityProvider);
    setState(() {
      _busy = true;
      _camera = false;
      _result = null;
      _error = null;
    });
    try {
      final db = ref.read(supabaseClientProvider);
      if (db == null) throw StateError('Unavailable');
      final data = await db.rpc(
        'verify_qr',
        params: {'p_reference': _reference.text.trim()},
      );
      if (mounted) {
        setState(() => _result = Map<String, dynamic>.from(data as Map));
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Could not verify QR. Check your connection and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AccountScaffold(
    title: 'Verify QR',
    alwaysShowBack: true,
    busy: _busy,
    child: RefreshIndicator(
      onRefresh: _verify,
      child: ListView(
        padding: AppTheme.screenPadding,
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppTheme.studentContentMaxWidth,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SectionHeader(title: 'Verify QR'),
                  AppTextField(
                    label: 'Reference number',
                    onSubmitted: _busy ? null : _verify,
                    controller: _reference,
                    enabled: !_busy,
                    autocorrect: false,
                    textCapitalization: TextCapitalization.characters,
                    onChanged: (_) => setState(() {
                      _result = null;
                      _error = null;
                    }),
                  ),
                  const SizedBox(height: 12),
                  PrimaryButton(
                    label: 'Verify reference',
                    isLoading: _busy,
                    onPressed: _busy ? null : _verify,
                  ),
                  if (kIsWeb ||
                      defaultTargetPlatform == TargetPlatform.android ||
                      defaultTargetPlatform == TargetPlatform.iOS ||
                      defaultTargetPlatform == TargetPlatform.macOS)
                    SecondaryButton(
                      label: _camera ? 'Stop camera' : 'Scan QR with camera',
                      onPressed: _busy
                          ? null
                          : () => setState(() => _camera = !_camera),
                    ),
                  if (_camera)
                    SizedBox(
                      height: 280,
                      child: MobileScanner(
                        errorBuilder: (_, _) => const InlineMessage(
                          'Camera unavailable or permission denied. Use reference entry above.',
                        ),
                        onDetect: (capture) {
                          final value = capture.barcodes.firstOrNull?.rawValue;
                          if (value != null && !_busy && _camera) {
                            _reference.text = value;
                            _verify();
                          }
                        },
                      ),
                    ),
                  if (_error != null) InlineMessage(_error!, isError: true),
                  if (_result != null)
                    QrVerifyResult(data: _result!, onRefresh: _verify),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class QrVerifyResult extends StatelessWidget {
  const QrVerifyResult({super.key, required this.data, this.onRefresh});
  final Map<String, dynamic> data;
  final VoidCallback? onRefresh;
  @override
  Widget build(BuildContext context) {
    final released = data['released'] == true;
    final valid = data['valid'] == true;
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(
            valid ? Icons.verified_outlined : Icons.cancel_outlined,
            size: 48,
            color: valid ? AppTheme.success : AppTheme.error,
          ),
          SectionHeader(
            title: released && valid
                ? 'Already released'
                : valid
                ? 'Valid clearance'
                : 'Not valid',
          ),
          if (data['student_name'] != null) ...[
            Text('Student: ${data['student_name']}'),
            SelectableText('Reference: ${data['reference_code']}'),
            Text('Status: ${data['status']}'),
            Text(
              'Completion date: ${displayDate(data['completed_at'] as String?)}',
            ),
            if (released)
              Text('Released: ${displayDate(data['released_at'] as String?)}'),
            for (final a in data['approvers'] as List? ?? [])
              ApproverLine(data: Map<String, dynamic>.from(a as Map)),
            const SizedBox(height: 24),
            const SectionHeader(title: 'Claim instructions', compact: true),
            if ((data['completed_comments'] as List? ?? []).isEmpty)
              const Text('No completed-request comments.'),
            CompletedComments(
              comments: data['completed_comments'] as List? ?? [],
            ),
            if (data['can_release'] == true)
              ReleaseSection(
                requestId: data['request_id'] as String,
                onChanged: onRefresh,
              ),
          ],
        ],
      ),
    );
  }
}
