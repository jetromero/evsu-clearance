import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/application/auth_controller.dart';
import '../../core/config/supabase_provider.dart';
import '../../core/utils/app_error.dart';
import 'request_list_repository.dart';

/// Load the current status and timeline, not a stale list-row snapshot.
/// The RPC restricts private contact details to Admin and Registrar accounts.
final requestDetailProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>?, String>((ref, id) async {
      requestListIdentity(ref.watch(authControllerProvider));
      final client = ref.watch(supabaseClientProvider);
      if (client == null) {
        throw const AppException('Supabase is not configured.');
      }
      final result = await client.rpc(
        'get_executive_request_detail',
        params: {'p_request_id': id},
      );
      return result == null ? null : Map<String, dynamic>.from(result as Map);
    });
