import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../auth/application/auth_controller.dart';
import '../auth/domain/staff_profile.dart';
import '../core/config/supabase_provider.dart';

final deficiencyProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String>((ref, id) async {
      final profile = ref.watch(authControllerProvider).profile;
      final db = ref.watch(supabaseClientProvider);
      if (profile == null || db == null) {
        throw StateError('Sign in to view deficiencies.');
      }
      final result = Map<String, dynamic>.from(
        await db.rpc('list_request_deficiencies', params: {'p_request_id': id})
            as Map,
      );
      result['deficiencies'] = await db
          .from('request_holds')
          .select()
          .eq('request_id', id)
          .order('created_at');
      result['comments'] = await db
          .from('request_comments')
          .select()
          .eq('request_id', id)
          .order('created_at');
      final types = await db
          .from('deficiency_types')
          .select()
          .eq('is_active', true)
          .order('name');
      final permissions = await db.from('deficiency_type_positions').select();
      result['types'] = types
          .where(
            (t) =>
                profile.role != StaffRole.staff ||
                permissions.any(
                  (p) =>
                      p['type'] == t['code'] &&
                      p['position_id'] == profile.positionId,
                ),
          )
          .toList();
      for (final hold in result['deficiencies'] as List) {
        hold['type_name'] =
            types
                .where((t) => t['code'] == hold['type'])
                .firstOrNull?['name'] ??
            hold['type'];
      }
      result['allowed'] = permissions
          .where((p) => p['position_id'] == profile.positionId)
          .map((p) => p['type'])
          .toList();
      return result;
    });
