import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/application/auth_controller.dart';
import '../../auth/domain/staff_profile.dart';
import '../../core/config/supabase_provider.dart';

// A signatory needs a live, Admin-issued Registrar release delegation.
// The server repeats this check when issuing the PIN and saving the release.
final releaseAuthorityProvider = FutureProvider.autoDispose<bool>((ref) async {
  final access = ref.watch(authControllerProvider);
  final profile = access.profile;
  if (profile == null ||
      !profile.isActive ||
      profile.mustChangePassword ||
      access.isRecovery ||
      profile.role == StaffRole.admin) {
    return false;
  }
  if (profile.role == StaffRole.registrar) return true;
  final db = ref.watch(supabaseClientProvider);
  return db != null && await db.rpc('can_release_clearances') == true;
});
