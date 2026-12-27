import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/config/supabase_provider.dart';
import '../../student/data/student_repository.dart';

final attachmentRepositoryProvider = Provider(
  (ref) => AttachmentRepository(ref.watch(supabaseClientProvider)),
);

class AttachmentRepository {
  AttachmentRepository(this.client);
  final SupabaseClient? client;
  Future<Map<String, dynamic>> call(
    String action, {
    String? reference,
    String? id,
    XFile? file,
    String? comment,
  }) async {
    if (client == null) throw StateError('Unavailable');
    final body = <String, dynamic>{
      if (reference != null) 'reference': reference,
      if (reference != null)
        'device_id': await SupabaseStudentRepository.attachmentDeviceId,
      if (id != null) 'attachment_id': id,
      if (comment != null) 'comment': comment,
    };
    final response = await client!.functions.invoke(
      'request-attachments',
      queryParameters: {'action': action},
      body: body,
      files: file == null
          ? null
          : [
              MultipartFile.fromBytes(
                'file',
                await file.readAsBytes(),
                filename: file.name,
              ),
            ],
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<List<Map<String, dynamic>>> list({
    String? reference,
    String? requestId,
  }) async {
    if (reference != null) {
      final result = await call('list', reference: reference);
      return (result['files'] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    }
    if (client == null) throw StateError('Unavailable');
    return await client!
        .from('request_attachments')
        .select('id,original_name,size,created_at')
        .eq('request_id', requestId!)
        .eq('state', 'ready')
        .order('created_at');
  }
}
