import 'dart:typed_data';

import 'format.dart';

const defaultSchedule = {1: 0, 2: 12000, 3: 12000, 4: 12000, 5: 12000, 6: 10000, 7: 0};

class Profile {
  final String id, ownerId, role, fullName, loginId;
  final String? phone, vehicleId, idNumber, idPhotoPath, licensePhotoPath, managerId;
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
    this.managerId,
    this.profileCompleted = true,
    this.birthDate,
    this.extra = const {},
  });

  bool get isOwner => role == 'owner';
  bool get isSuperAdmin => role == 'superadmin';
  bool get isAdmin => role == 'admin';
  bool get isDriver => role == 'driver';

  /// Propriétaire ou super administrateur : gère toute la flotte (dans son équipe).
  bool get isTop => isOwner || isSuperAdmin;

  /// Peut valider et gérer des chauffeurs.
  bool get isManager => isTop || isAdmin;

  /// Seuls le propriétaire et le super administrateur saisissent les jours passés.
  bool get canPickPastDates => isTop;

  String get roleLabel => roleName(role);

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
      managerId: m['manager_id'] as String?,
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

String roleName(String role) => switch (role) {
      'owner' => 'Propriétaire',
      'superadmin' => 'Super administrateur',
      'admin' => 'Administrateur',
      _ => 'Chauffeur',
    };

int asInt(dynamic v) => v == null ? 0 : (v as num).toInt();

/// Photo enregistrée sur le serveur, avec son origine (anti-fraude).
class PhotoRef {
  final String path;

  /// 'camera' (prise sur le moment) ou 'gallery' (venant de la galerie).
  final String source;
  const PhotoRef(this.path, this.source);

  bool get fromGallery => source == 'gallery';

  Map<String, dynamic> toJson() => {'path': path, 'source': source};
}

/// Photos d'une ligne (colonne `photos` + ancienne colonne `photo_path`).
List<PhotoRef> photosOf(Map<String, dynamic> row) {
  final out = <PhotoRef>[];
  final legacy = row['photo_path'] as String?;
  if (legacy != null) out.add(PhotoRef(legacy, 'camera'));
  final list = row['photos'];
  if (list is List) {
    for (final p in list) {
      if (p is Map && p['path'] is String) out.add(PhotoRef(p['path'] as String, (p['source'] ?? 'camera') as String));
    }
  }
  return out;
}

/// Photo choisie sur le téléphone, pas encore envoyée.
class PickedPhoto {
  final Uint8List bytes;
  final String source;
  const PickedPhoto(this.bytes, this.source);
}

/// Décisions des trois niveaux sur un versement ou une dépense.
class Decision {
  final String level; // admin, sa, owner
  final String? value; // validated, rejected, null
  final String? by;
  final String? reason;
  const Decision(this.level, this.value, this.by, this.reason);

  String get levelLabel => switch (level) {
        'owner' => 'Propriétaire',
        'sa' => 'Super admin',
        _ => 'Admin',
      };
}

List<Decision> decisionsOf(Map<String, dynamic> row) => [
      for (final l in ['admin', 'sa', 'owner'])
        Decision(l, row['${l}_decision'] as String?, row['${l}_by'] as String?, row['${l}_reason'] as String?),
    ];

/// Niveau de décision de la personne connectée.
String decisionLevel(Profile p) => p.isOwner ? 'owner' : (p.isSuperAdmin ? 'sa' : 'admin');
