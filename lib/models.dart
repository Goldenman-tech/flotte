import 'format.dart';

const defaultSchedule = {1: 0, 2: 12000, 3: 12000, 4: 12000, 5: 12000, 6: 10000, 7: 0};

class Profile {
  final String id, ownerId, role, fullName, loginId;
  final String? phone, vehicleId, idNumber, idPhotoPath, licensePhotoPath;
  final bool active, mustChangePassword, profileCompleted;
  final Map<int, int> schedule;
  final DateTime startDate;
  final DateTime? birthDate;
  final Map<String, dynamic> extra;

  const Profile({
    required this.id,
    required this.ownerId,
    required this.role,
    required this.fullName,
    required this.loginId,
    this.phone,
    this.vehicleId,
    required this.active,
    required this.mustChangePassword,
    required this.schedule,
    required this.startDate,
    this.idNumber,
    this.idPhotoPath,
    this.licensePhotoPath,
    this.profileCompleted = true,
    this.birthDate,
    this.extra = const {},
  });

  bool get isOwner => role == 'owner';
  bool get isAdmin => role == 'admin';
  bool get isDriver => role == 'driver';
  bool get isManager => isOwner || isAdmin;

  String get roleLabel => switch (role) {
        'owner' => 'Propriétaire',
        'admin' => 'Administrateur',
        _ => 'Chauffeur',
      };

  String get initials {
    final parts = fullName.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    return parts.take(2).map((p) => p[0].toUpperCase()).join();
  }

  factory Profile.fromMap(Map<String, dynamic> m) {
    final raw = (m['schedule'] as Map?) ?? {};
    final sched = <int, int>{...defaultSchedule};
    raw.forEach((k, v) => sched[int.parse(k.toString())] = (v as num).toInt());
    return Profile(
      id: m['id'] as String,
      ownerId: m['owner_id'] as String,
      role: m['role'] as String,
      fullName: m['full_name'] as String,
      loginId: m['login_id'] as String,
      phone: m['phone'] as String?,
      vehicleId: m['vehicle_id'] as String?,
      active: (m['active'] as bool?) ?? true,
      mustChangePassword: (m['must_change_password'] as bool?) ?? false,
      schedule: sched,
      startDate: m['start_date'] != null ? parseDate(m['start_date'] as String) : DateTime.now(),
      idNumber: m['id_number'] as String?,
      idPhotoPath: m['id_photo_path'] as String?,
      licensePhotoPath: m['license_photo_path'] as String?,
      profileCompleted: (m['profile_completed'] as bool?) ?? true,
      birthDate: m['birth_date'] != null ? parseDate(m['birth_date'] as String) : null,
      extra: (m['extra'] as Map?)?.cast<String, dynamic>() ?? const {},
    );
  }
}

int asInt(dynamic v) => v == null ? 0 : (v as num).toInt();
