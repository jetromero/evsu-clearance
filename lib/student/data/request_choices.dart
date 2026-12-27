import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/config/supabase_provider.dart';

class RequestChoices {
  RequestChoices(
    this.documents,
    this.purposes,
    this.version,
    this.terms,
    this.privacy,
  );
  final List<Map<String, dynamic>> documents, purposes;
  final String version, terms, privacy;
}

final requestChoicesProvider = FutureProvider.autoDispose<RequestChoices>((
  ref,
) async {
  final db = ref.watch(supabaseClientProvider);
  if (db == null) throw StateError('Student services are not configured.');
  final documents = await db
      .from('document_types')
      .select()
      .eq('is_active', true)
      .order('sort_order')
      .order('id');
  final purposes = await db
      .from('clearance_purposes')
      .select()
      .eq('is_active', true)
      .order('sort_order')
      .order('id');
  final current = await db
      .from('app_settings')
      .select('value')
      .eq('key', 'current_consent_version')
      .single();
  final version = current['value'] as String;
  final texts = await db
      .from('app_settings')
      .select('value')
      .eq('key', 'consent_texts:$version')
      .single();
  final value = texts['value'] as Map;
  return RequestChoices(
    documents,
    purposes,
    version,
    value['terms'] as String,
    value['privacy'] as String,
  );
});

String requestedDocuments(Map<String, dynamic> data) =>
    ((data['documents'] ?? data['request_documents']) as List? ?? [])
        .map((row) => row['label'])
        .join('; ');
String requestedPurpose(Map<String, dynamic> data) => [
  data['purpose_label'],
  data['purpose_other_text'],
].whereType<String>().where((text) => text.isNotEmpty).join(': ');
