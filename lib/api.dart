import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';
import 'format.dart';
import 'ledger.dart';
import 'models.dart';

SupabaseClient get sb => Supabase.instance.client;

/// Tous les accès au serveur (Supabase, offre gratuite).
class Api {
  // ---------------- Comptes ----------------

  /// "CHF-0001" -> "chf-0001@flotte.app" ; un e-mail reste tel quel.
  static String toEmail(String id) {
    final t = id.trim();
    return t.contains('@') ? t.toLowerCase() : '${t.toLowerCase()}@${Config.memberDomain}';
  }

  static Future<void> signIn(String id, String password) =>
      sb.auth.signInWithPassword(email: toEmail(id), password: password);

  static Future<void> signUpOwner(String name, String email, String password) async {
    await sb.auth.signUp(
      email: email.trim().toLowerCase(),
      password: password,
      data: {'signup': 'owner', 'full_name': name.trim()},
    );
  }

  /// Envoie un e-mail avec un lien ; le toucher sur le téléphone rouvre l'application.
  static Future<void> sendRecoveryLink(String email) => sb.auth.resetPasswordForEmail(
        email.trim().toLowerCase(),
        redirectTo: Config.authRedirect,
      );

  static Future<void> changeMyPassword(String newPassword) async {
    await sb.auth.updateUser(UserAttributes(password: newPassword));
    await sb.rpc('password_changed');
  }

  static Future<void> signOut() => sb.auth.signOut();

  /// Le chauffeur choisit son nom d'utilisateur (sert ensuite à se connecter).
  static Future<String> changeMyUsername(String username) async =>
      (await sb.rpc('change_my_username', params: {'p_username': username})) as String;

  static Future<void> completeMyProfile({
    required String phone,
    required DateTime birthDate,
    required String idNumber,
    String? idPhotoPath,
    String? licensePhotoPath,
    Map<String, dynamic> extra = const {},
  }) =>
      sb.rpc('complete_my_profile', params: {
        'p_phone': phone,
        'p_birth_date': sqlDate(birthDate),
        'p_id_number': idNumber,
        'p_id_photo': idPhotoPath,
        'p_license_photo': licensePhotoPath,
        'p_extra': extra,
      });

  static Future<Profile?> myProfile() async {
    final u = sb.auth.currentUser;
    if (u == null) return null;
    final r = await sb.from('profiles').select().eq('id', u.id).maybeSingle();
    return r == null ? null : Profile.fromMap(r);
  }

  static Future<Profile> profile(String id) async =>
      Profile.fromMap(await sb.from('profiles').select().eq('id', id).single());

  static Future<List<Profile>> members({String? role}) async {
    var q = sb.from('profiles').select();
    if (role != null) q = q.eq('role', role);
    final rows = await q.order('full_name');
    return rows.map(Profile.fromMap).toList();
  }

  static Future<({String id, String loginId})> createMember({
    required String fullName,
    required String phone,
    required String password,
    required String role,
    String? vehicleId,
    String? managerId,
  }) async {
    final r = await sb.rpc('create_member', params: {
      'p_full_name': fullName,
      'p_phone': phone,
      'p_password': password,
      'p_role': role,
      'p_vehicle': vehicleId,
      'p_manager': managerId,
    }) as Map;
    return (id: r['id'] as String, loginId: r['login_id'] as String);
  }

  static Future<void> setManager(String memberId, String? managerId) =>
      sb.rpc('set_member_manager', params: {'p_member': memberId, 'p_manager': managerId});

  static Future<void> resetPassword(String memberId, String password) =>
      sb.rpc('reset_member_password', params: {'p_member': memberId, 'p_password': password});

  static Future<void> updateMember(
    Profile m, {
    String? fullName,
    String? phone,
    String? vehicleId,
    bool clearVehicle = false,
    Map<int, int>? schedule,
    bool? active,
  }) =>
      sb.rpc('update_member', params: {
        'p_member': m.id,
        'p_full_name': fullName ?? m.fullName,
        'p_phone': phone ?? m.phone,
        'p_vehicle': clearVehicle ? null : (vehicleId ?? m.vehicleId),
        'p_schedule': (schedule ?? m.schedule).map((k, v) => MapEntry(k.toString(), v)),
        'p_active': active ?? m.active,
      });

  /// Noms visibles (id -> nom), pour afficher « saisi par … ».
  static Future<Map<String, String>> names() async {
    final rows = await sb.from('profiles').select('id, full_name');
    return {for (final r in rows) r['id'] as String: r['full_name'] as String};
  }

  // ---------------- Véhicules ----------------

  static Future<List<Map<String, dynamic>>> vehicles() => sb.from('vehicles').select().order('name');

  static Future<void> addVehicle(String ownerId, Map<String, dynamic> data) =>
      sb.from('vehicles').insert({...data, 'owner_id': ownerId});

  static Future<void> updateVehicle(String id, Map<String, dynamic> data) =>
      sb.from('vehicles').update(data).eq('id', id);

  // ---------------- Versements ----------------

  static const _driverJoin = '*, driver:profiles!payments_driver_id_fkey(full_name, login_id)';

  static Future<List<Map<String, dynamic>>> payments({
    String? driverId,
    String? status,
    DateTime? from,
    DateTime? to,
    bool excludeRejected = false,
    int? limit,
  }) {
    var q = sb.from('payments').select(_driverJoin);
    if (driverId != null) q = q.eq('driver_id', driverId);
    if (status != null) q = q.eq('status', status);
    if (excludeRejected) q = q.neq('status', 'rejected');
    if (from != null) q = q.gte('pay_date', sqlDate(from));
    if (to != null) q = q.lte('pay_date', sqlDate(to));
    final o = q.order('pay_date', ascending: false).order('created_at', ascending: false);
    return limit != null ? o.limit(limit) : o;
  }

  /// La décision (selon le rôle de la personne) est posée par le serveur.
  static Future<void> addPayment({
    required Profile driver,
    required int amount,
    required String method,
    String? reference,
    String? note,
    List<PhotoRef> photos = const [],
    DateTime? date,
  }) =>
      sb.from('payments').insert({
        'owner_id': driver.ownerId,
        'driver_id': driver.id,
        'vehicle_id': driver.vehicleId,
        'pay_date': sqlDate(date ?? DateTime.now()),
        'amount': amount,
        'method': method,
        'reference': reference,
        'note': note,
        'photos': photos.map((p) => p.toJson()).toList(),
      });

  /// Valider ('validated'), invalider ('rejected') ou annuler sa décision (null).
  static Future<void> decide(String table, String id, String? decision, {String? reason}) =>
      sb.rpc('decide', params: {'p_table': table, 'p_id': id, 'p_decision': decision, 'p_reason': reason});

  /// Correction d'un versement ou d'une dépense (propriétaire ; super admin si autorisé).
  static Future<void> editMoney(String table, String id,
          {required int amount, required DateTime date, String? note, String? category}) =>
      sb.rpc('edit_money', params: {
        'p_table': table,
        'p_id': id,
        'p_amount': amount,
        'p_date': sqlDate(date),
        'p_note': note,
        'p_category': category,
      });

  static Future<bool> saCanEditPast(String ownerId) async {
    final r = await sb.from('fleet_settings').select('sa_can_edit_past').eq('owner_id', ownerId).maybeSingle();
    return (r?['sa_can_edit_past'] as bool?) ?? true;
  }

  static Future<void> setSaCanEditPast(String ownerId, bool value) => sb.from('fleet_settings').upsert({
        'owner_id': ownerId,
        'sa_can_edit_past': value,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });

  /// Dettes et versement du jour d'un chauffeur.
  static Future<LedgerResult> ledgerFor(Profile driver) async {
    final rows = await sb
        .from('payments')
        .select('pay_date, amount')
        .eq('driver_id', driver.id)
        .neq('status', 'rejected');
    return computeLedger(
      schedule: driver.schedule,
      start: driver.startDate,
      payments: rows.map((r) => LedgerPayment(parseDate(r['pay_date'] as String), asInt(r['amount']))).toList(),
    );
  }

  // ---------------- Dépenses (compte unique par voiture) ----------------

  static const _expJoin = '*, driver:profiles!expenses_driver_id_fkey(full_name, login_id)';

  static Future<List<Map<String, dynamic>>> expenses({
    String? driverId,
    String? vehicleId,
    String? status,
    String? kind,
    DateTime? from,
    DateTime? to,
  }) {
    var q = sb.from('expenses').select(_expJoin);
    if (driverId != null) q = q.eq('driver_id', driverId);
    if (vehicleId != null) q = q.eq('vehicle_id', vehicleId);
    if (status != null) q = q.eq('status', status);
    if (kind != null) q = q.eq('kind', kind);
    if (from != null) q = q.gte('exp_date', sqlDate(from));
    if (to != null) q = q.lte('exp_date', sqlDate(to));
    return q.order('exp_date', ascending: false).order('created_at', ascending: false);
  }

  /// Dépense d'un chauffeur ([driver]) ou d'une voiture sans chauffeur ([vehicleId], propriétaire / super admin).
  static Future<void> addExpense({
    required String ownerId,
    Profile? driver,
    String? vehicleId,
    required String category,
    required int amount,
    String kind = 'exploitation',
    String? note,
    List<PhotoRef> photos = const [],
    DateTime? date,
  }) =>
      sb.from('expenses').insert({
        'owner_id': ownerId,
        'driver_id': driver?.id,
        'vehicle_id': vehicleId ?? driver?.vehicleId,
        'exp_date': sqlDate(date ?? DateTime.now()),
        'category': category,
        'amount': amount,
        'kind': kind,
        'note': note,
        'photos': photos.map((p) => p.toJson()).toList(),
      });

  /// Catégories déjà utilisées dans la flotte (pour les proposer comme boutons).
  static Future<List<String>> usedCategories() async {
    final rows = await sb.from('expenses').select('category').limit(500);
    final seen = <String>{};
    for (final r in rows) {
      final c = (r['category'] as String?)?.trim();
      if (c != null && c.isNotEmpty) seen.add(c);
    }
    return seen.toList()..sort();
  }

  /// Le chauffeur a-t-il déjà versé pour cette voiture avant [date] ? (sinon : investissement de départ)
  static Future<bool> vehicleHasPaymentsBefore(String vehicleId, DateTime date) async {
    final rows = await sb
        .from('payments')
        .select('id')
        .eq('vehicle_id', vehicleId)
        .lte('pay_date', sqlDate(date))
        .neq('status', 'rejected')
        .limit(1);
    return rows.isNotEmpty;
  }

  // ---------------- Signalements ----------------

  static const _repJoin = '*, author:profiles!reports_author_id_fkey(full_name, login_id)';

  static Future<List<Map<String, dynamic>>> reports({String? authorId, String? status}) {
    var q = sb.from('reports').select(_repJoin);
    if (authorId != null) q = q.eq('author_id', authorId);
    if (status != null) q = q.eq('status', status);
    return q.order('created_at', ascending: false);
  }

  static Future<void> addReport(Profile author, String kind, String body, List<PhotoRef> photos) =>
      sb.from('reports').insert({
        'owner_id': author.ownerId,
        'author_id': author.id,
        'vehicle_id': author.vehicleId,
        'kind': kind,
        'body': body,
        'photos': photos.map((p) => p.toJson()).toList(),
      });

  static Future<void> setReportStatus(String id, String status) =>
      sb.from('reports').update({'status': status}).eq('id', id);

  // ---------------- Papiers du chauffeur ----------------

  static Future<List<Map<String, dynamic>>> documents(String memberId) =>
      sb.from('member_documents').select().eq('member_id', memberId).order('created_at');

  static Future<void> saveDocument({
    String? id,
    required Profile member,
    required String name,
    String? number,
    required List<PhotoRef> photos,
    String category = 'autre',
  }) {
    final data = {
      'owner_id': member.ownerId,
      'member_id': member.id,
      'category': category,
      'name': name,
      'number': number,
      'photos': photos.map((p) => p.toJson()).toList(),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    return id == null
        ? sb.from('member_documents').insert(data)
        : sb.from('member_documents').update(data).eq('id', id);
  }

  static Future<void> deleteDocument(String id) => sb.from('member_documents').delete().eq('id', id);

  // ---------------- Discussions, chat, pastilles ----------------

  /// kind : 'expense', 'report', 'member' (avec [ref]) ou 'chat' (avec [other]).
  static Future<List<Map<String, dynamic>>> messages(String kind, {String? ref, String? other}) async {
    final r = await sb.rpc('get_messages', params: {'p_kind': kind, 'p_ref': ref, 'p_other': other});
    return (r as List).cast<Map<String, dynamic>>();
  }

  static Future<void> sendMessage(String kind,
          {String? ref, String? other, required String body, List<PhotoRef> photos = const []}) =>
      sb.rpc('send_message', params: {
        'p_kind': kind,
        'p_ref': ref,
        'p_other': other,
        'p_body': body,
        'p_photos': photos.map((p) => p.toJson()).toList(),
      });

  static Future<void> markSeen(List<String> keys) async {
    if (keys.isEmpty) return;
    await sb.rpc('mark_seen', params: {'p_keys': keys});
  }

  static Future<Map<String, int>> badges() async {
    final r = await sb.rpc('my_badges');
    final m = (r as Map).cast<String, dynamic>();
    return m.map((k, v) => MapEntry(k, (v as num).toInt()));
  }

  /// Discussions de ce type qui ont des messages non lus : id -> nombre.
  static Future<Map<String, int>> unreadThreads(String kind) async {
    final r = await sb.rpc('unread_threads', params: {'p_kind': kind}) as List;
    return {for (final x in r) x['ref_id'] as String: (x['n'] as num).toInt()};
  }

  static Future<List<Map<String, dynamic>>> chatContacts() async =>
      ((await sb.rpc('chat_contacts')) as List).cast<Map<String, dynamic>>();

  // ---------------- Photos ----------------

  static Future<String> uploadPhoto(Profile who, String folder, Uint8List bytes) async {
    final path = '${who.ownerId}/$folder/${who.id}_${DateTime.now().microsecondsSinceEpoch}.jpg';
    await sb.storage.from('photos').uploadBinary(
          path,
          bytes,
          fileOptions: const FileOptions(contentType: 'image/jpeg'),
        );
    return path;
  }

  static Future<List<PhotoRef>> uploadPhotos(Profile who, String folder, List<PickedPhoto> photos) async {
    final out = <PhotoRef>[];
    for (final p in photos) {
      out.add(PhotoRef(await uploadPhoto(who, folder, p.bytes), p.source));
    }
    return out;
  }

  static Future<String> photoUrl(String path) => sb.storage.from('photos').createSignedUrl(path, 3600);
}

/// Message d'erreur lisible en français.
String errorText(Object e) {
  if (e is AuthException) {
    final m = e.message.toLowerCase();
    if (m.contains('invalid login')) return 'Identifiant ou mot de passe incorrect.';
    if (m.contains('already registered')) return 'Cet e-mail a déjà un compte.';
    if (m.contains('token') || m.contains('otp')) return 'Code invalide ou expiré.';
    if (m.contains('password')) return 'Mot de passe refusé (6 caractères minimum).';
    if (m.contains('rate limit')) return 'Trop de tentatives. Réessayez dans quelques minutes.';
    return e.message;
  }
  if (e is PostgrestException) return e.message;
  if (e is StorageException) return 'Photo : ${e.message}';
  final s = e.toString();
  if (s.contains('SocketException') || s.contains('ClientException')) {
    return 'Pas de connexion internet. Réessayez.';
  }
  return s;
}
