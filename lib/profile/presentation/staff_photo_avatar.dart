import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/domain/staff_profile.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/design_widgets.dart';
import '../data/profile_photo_repository.dart';

/// Used only by staff-facing screens. The underlying bucket is private.
class StaffPhotoAvatar extends ConsumerWidget {
  const StaffPhotoAvatar({
    super.key,
    required this.profile,
    this.radius = AppTheme.listAvatarRadius,
  });
  final StaffProfile profile;
  final double radius;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = profile.photoPath;
    final url = path == null
        ? null
        : ref.watch(profilePhotoUrlProvider(path)).asData?.value;
    return AppAvatar(
      name: profile.fullName,
      radius: radius,
      admin: profile.role == StaffRole.admin,
      photo: url == null ? null : NetworkImage(url),
    );
  }
}
