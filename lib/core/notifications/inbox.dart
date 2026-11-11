import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/application/auth_controller.dart';
import '../../auth/domain/staff_profile.dart';
import '../config/supabase_provider.dart';

class InboxItem {
  InboxItem(this.data);
  final Map<String, dynamic> data;
  String get id => data['id'] as String;
  String get type => data['type'] as String;
  String get title => data['title'] as String;
  String get body => data['body'] as String;
  String? get requestId => data['request_id'] as String?;
  DateTime get created =>
      DateTime.parse(data['created_at'] as String).toLocal();
  bool get unread => data['read_at'] == null;
}

String inboxDestination(StaffRole role, InboxItem item) {
  if (role == StaffRole.staff) {
    return item.requestId != null && item.type == 'step_reached'
        ? '/staff/request/${Uri.encodeComponent(item.requestId!)}'
        : '/staff';
  }
  if (role == StaffRole.registrar) {
    return switch (item.type) {
      'new_request' => '/registrar',
      'ready_for_confirmation' => '/registrar/final',
      _ => '/registrar/requests',
    };
  }
  return '/admin/requests';
}

final inboxOwnerProvider = Provider<String?>((ref) {
  final state = ref.watch(authControllerProvider);
  return state.status == AccessStatus.ready &&
          !state.isRecovery &&
          state.profile?.isActive == true &&
          !state.profile!.mustChangePassword
      ? state.profile!.id
      : null;
});

// The stream is scoped to the signed-in profile and disposed on account change.
// Realtime updates the complete inbox, including read markers on other devices.
final inboxProvider = StreamProvider.autoDispose<List<InboxItem>>((ref) {
  final owner = ref.watch(inboxOwnerProvider);
  final client = ref.watch(supabaseClientProvider);
  if (owner == null || client == null) return Stream.value([]);
  return client
      .from('in_app_notifications')
      .stream(primaryKey: ['id'])
      .eq('recipient_profile_id', owner)
      .order('created_at', ascending: false)
      .map((rows) => rows.map(InboxItem.new).toList());
});

final unreadInboxProvider = Provider<int>(
  (ref) =>
      ref
          .watch(inboxProvider)
          .asData
          ?.value
          .where((item) => item.unread)
          .length ??
      0,
);

final inboxLookupProvider = Provider<Future<InboxItem?> Function(String)>((
  ref,
) {
  final owner = ref.watch(inboxOwnerProvider);
  final client = ref.watch(supabaseClientProvider);
  return (id) async {
    if (owner == null || client == null) return null;
    final row = await client
        .from('in_app_notifications')
        .select()
        .eq('id', id)
        .eq('recipient_profile_id', owner)
        .maybeSingle();
    return row == null ? null : InboxItem(row);
  };
});

// Capture this action before navigating: switching tabs disposes the inbox's
// WidgetRef. The recipient filter and RLS still protect account changes.
final inboxReadActionProvider = Provider<Future<void> Function(String? id)>((
  ref,
) {
  final owner = ref.watch(inboxOwnerProvider);
  final client = ref.watch(supabaseClientProvider);
  return (id) async {
    if (owner == null || client == null) return;
    var query = client
        .from('in_app_notifications')
        .update({'read_at': DateTime.now().toUtc().toIso8601String()})
        .eq('recipient_profile_id', owner)
        .isFilter('read_at', null);
    if (id != null) query = query.eq('id', id);
    await query;
  };
});

Future<void> markInboxRead(WidgetRef ref, {String? id}) =>
    ref.read(inboxReadActionProvider)(id);
