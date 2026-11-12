import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/application/auth_controller.dart';

/// Close this photo sheet if the session expires, enters recovery or changes
/// accounts while the gallery/crop/upload is open. Never pop an unrelated page.
class PhotoSessionGuard extends ConsumerWidget {
  const PhotoSessionGuard({
    super.key,
    required this.ownerId,
    required this.child,
  });
  final String ownerId;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(authControllerProvider);
    if (access.status != AccessStatus.ready ||
        access.isRecovery ||
        access.profile?.id != ownerId ||
        access.profile?.mustChangePassword != false) {
      final route = ModalRoute.of(context);
      final navigator = Navigator.of(context);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted && route != null && route.isActive) {
          navigator.removeRoute(route);
        }
      });
    }
    return child;
  }
}
