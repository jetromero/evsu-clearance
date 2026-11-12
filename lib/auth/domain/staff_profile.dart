enum StaffRole {
  staff('Signatory', '/staff'),
  registrar('Registrar', '/registrar'),
  admin('Admin', '/admin');

  const StaffRole(this.label, this.homePath);
  final String label;
  final String homePath;
}

class StaffProfile {
  const StaffProfile({
    required this.id,
    required this.fullName,
    required this.email,
    required this.role,
    required this.isActive,
    required this.mustChangePassword,
    this.positionId,
    this.positionName,
    this.departmentId,
    this.departmentName,
    this.photoPath,
    this.promptedForPhoto = true,
  });

  final String id;
  final String fullName;
  final String email;
  final StaffRole role;
  final bool isActive;
  final bool mustChangePassword;
  final String? positionId;
  final String? positionName;
  final String? departmentId;
  final String? departmentName;
  final String? photoPath;
  final bool promptedForPhoto;

  static const selectColumns =
      'id,full_name,email,role,is_active,must_change_password,'
      'position_id,department_id,positions(name),departments(name),photo_path,prompted_for_photo';

  factory StaffProfile.fromJson(Map<String, dynamic> json) => StaffProfile(
    id: json['id'] as String,
    fullName: json['full_name'] as String,
    email: json['email'] as String,
    role: StaffRole.values.byName(json['role'] as String),
    isActive: json['is_active'] as bool,
    mustChangePassword: json['must_change_password'] as bool,
    positionId: json['position_id'] as String?,
    positionName: (json['positions'] as Map?)?['name'] as String?,
    departmentId: json['department_id'] as String?,
    departmentName: (json['departments'] as Map?)?['name'] as String?,
    photoPath: json['photo_path'] as String?,
    promptedForPhoto: json['prompted_for_photo'] as bool? ?? true,
  );
}
