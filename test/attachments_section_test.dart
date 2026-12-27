import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:evsu_clearance/requests/data/attachment_repository.dart';
import 'package:evsu_clearance/requests/presentation/attachments_section.dart';
import 'package:evsu_clearance/core/widgets/file_upload_tile.dart';

class FakeAttachments extends AttachmentRepository {
  FakeAttachments() : super(null);
  bool fail = false;
  int removals = 0;
  @override
  Future<List<Map<String, dynamic>>> list({
    String? reference,
    String? requestId,
  }) async {
    if (fail) throw StateError('offline');
    return removals > 0
        ? []
        : [
            {'id': 'file', 'original_name': 'receipt.pdf', 'size': 1024},
          ];
  }

  @override
  Future<Map<String, dynamic>> call(
    String action, {
    String? reference,
    String? comment,
    String? id,
    dynamic file,
  }) async {
    if (action == 'remove') {
      removals++;
      return {'removed': true};
    }
    return {};
  }
}

void main() {
  testWidgets(
    'Student proof removal refreshes rows; completed files are read only',
    (tester) async {
      final repository = FakeAttachments();
      Widget app(bool editable) => ProviderScope(
        overrides: [attachmentRepositoryProvider.overrideWithValue(repository)],
        child: MaterialApp(
          home: Scaffold(
            body: AttachmentsSection(reference: 'ref', canModify: editable),
          ),
        ),
      );
      await tester.pumpWidget(app(true));
      await tester.pumpAndSettle();
      expect(find.byType(FileUploadTile), findsOneWidget);
      expect(find.text('receipt.pdf'), findsOneWidget);
      await tester.tap(find.byTooltip('Remove receipt.pdf'));
      await tester.pumpAndSettle();
      expect(find.text('receipt.pdf'), findsNothing);
      expect(repository.removals, 1);
      await tester.pumpWidget(app(false));
      await tester.pumpAndSettle();
      expect(find.byType(FileUploadTile), findsNothing);
    },
  );
  testWidgets(
    'Staff details show loading failures with retry and no upload controls',
    (tester) async {
      final repository = FakeAttachments()..fail = true;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            attachmentRepositoryProvider.overrideWithValue(repository),
          ],
          child: const MaterialApp(
            home: Scaffold(body: AttachmentsSection(requestId: 'request')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Could not load attachments. Try again.'),
        findsOneWidget,
      );
      expect(find.byType(FileUploadTile), findsNothing);
      repository.fail = false;
      await tester.tap(find.text('Refresh attachments'));
      await tester.pumpAndSettle();
      expect(find.text('receipt.pdf'), findsOneWidget);
    },
  );
}
