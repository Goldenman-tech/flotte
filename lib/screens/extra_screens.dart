import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:shared_preferences/shared_preferences.dart';

import '../api.dart';
import '../config.dart';
import '../format.dart';
import '../ledger.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';
import 'driver_screens.dart';
import 'manager_screens.dart';
import 'owner_screens.dart';

// =====================================================================
// Calendrier : toutes les actions jour par jour + saisie des jours passés
// =====================================================================

class _Event {
  final String type; // versement, depense, incident, message, compte, voiture
  final DateTime day;
  final String title;
  final String subtitle;
  final int? amount;
  final String? status;
  final Map<String, dynamic> row;
  const _Event(this.type, this.day, this.title, this.subtitle, this.row, {this.amount, this.status});
}

const _typeLabels = {
  'versement': 'Versements',
  'depense': 'Dépenses',
  'incident': 'Incidents',
  'message': 'Doléances / suggestions',
  'compte': 'Comptes',
  'voiture': 'Voitures',
};

Color _typeColor(BuildContext context, String t) => switch (t) {
      'versement' => context.fc.gold,
      'depense' => const Color(0xFFD85A30),
      'incident' => context.fc.debt,
      'message' => const Color(0xFF378ADD),
      _ => context.fc.muted,
    };

class CalendarScreen extends StatefulWidget {
  final Profile me;
  const CalendarScreen({super.key, required this.me});
  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime _day = dayOnly(DateTime.now());
  final Set<String> _types = {..._typeLabels.keys};
  String? _driverFilter;
  int _version = 0;

  Future<(List<_Event>, List<Profile>, List<Map<String, dynamic>>, Map<String, String>)> _load() async {
    final me = widget.me;
    final from = _month;
    final to = DateTime(_month.year, _month.month + 1, 0);
    final toNext = to.add(const Duration(days: 1));
    final names = await Api.names();
    final pays = await Api.payments(from: from, to: to, driverId: me.isDriver ? me.id : null);
    final exps = await Api.expenses(from: from, to: to, driverId: me.isDriver ? me.id : null);
    final reps = me.isDriver || me.isTop
        ? await sb
            .from('reports')
            .select('*, author:profiles!reports_author_id_fkey(full_name, login_id)')
            .gte('created_at', from.toUtc().toIso8601String())
            .lt('created_at', toNext.toUtc().toIso8601String())
        : <Map<String, dynamic>>[];
    final members = me.isDriver ? <Profile>[] : (await Api.members()).where((m) => m.id != me.id).toList();
    final vehicles = me.isDriver ? <Map<String, dynamic>>[] : await Api.vehicles();
    final ev = <_Event>[];
    for (final p in pays) {
      ev.add(_Event('versement', parseDate(p['pay_date'] as String), (p['driver'] as Map?)?['full_name'] as String? ?? '—',
          paymentMethods[p['method']] ?? '', p, amount: asInt(p['amount']), status: p['status'] as String));
    }
    for (final e in exps) {
      ev.add(_Event('depense', parseDate(e['exp_date'] as String), e['category'] as String,
          (e['driver'] as Map?)?['full_name'] as String? ?? 'saisi par ${names[e['created_by']] ?? '—'}', e,
          amount: asInt(e['amount']), status: e['status'] as String));
    }
    for (final r in reps) {
      ev.add(_Event(r['kind'] == 'incident' ? 'incident' : 'message', dayOnly(DateTime.parse(r['created_at'] as String).toLocal()),
          '${reportKinds[r['kind']]} · ${(r['author'] as Map?)?['full_name'] ?? ''}', r['body'] as String, r,
          status: r['status'] as String));
    }
    if (members.isNotEmpty) {
      final created = await sb
          .from('profiles')
          .select('id, created_at')
          .gte('created_at', from.toUtc().toIso8601String())
          .lt('created_at', toNext.toUtc().toIso8601String());
      final byId = {for (final m in members) m.id: m};
      for (final r in created) {
        final m = byId[r['id']];
        if (m == null) continue;
        final d = dayOnly(DateTime.parse(r['created_at'] as String).toLocal());
        ev.add(_Event('compte', d, 'Nouveau compte : ${m.fullName}', '${m.roleLabel} · ${m.loginId}', {'id': m.id}));
      }
    }
    for (final v in vehicles) {
      final d = dayOnly(DateTime.parse(v['created_at'] as String).toLocal());
      if (d.isBefore(from) || d.isAfter(to)) continue;
      ev.add(_Event('voiture', d, 'Nouvelle voiture : ${v['name']}', '${v['plate'] ?? ''} · ajoutée par ${names[v['created_by']] ?? '—'}', v));
    }
    final drivers = members.where((m) => m.isDriver).toList();
    return (ev, drivers, vehicles, names);
  }

  @override
  Widget build(BuildContext context) {
    final me = widget.me;
    return Scaffold(
      appBar: AppBar(title: const Text('Calendrier')),
      body: AsyncList<(List<_Event>, List<Profile>, List<Map<String, dynamic>>, Map<String, String>)>(
        key: ValueKey('$_month-$_version'),
        load: _load,
        builder: (context, data, reload) {
          final (all, drivers, vehicles, names) = data;
          final events = all
              .where((e) => _types.contains(e.type))
              .where((e) => _driverFilter == null || e.row['driver_id'] == _driverFilter || e.row['author_id'] == _driverFilter)
              .toList();
          final byDay = <DateTime, List<_Event>>{};
          for (final e in events) {
            byDay.putIfAbsent(e.day, () => []).add(e);
          }
          final dayEvents = byDay[_day] ?? [];
          final isPast = _day.isBefore(dayOnly(DateTime.now()));
          return ListView(padding: const EdgeInsets.all(12), children: [
            Row(children: [
              IconButton(
                onPressed: () => setState(() => _month = DateTime(_month.year, _month.month - 1)),
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Text('${monthName(_month.month)} ${_month.year}',
                    textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
              ),
              IconButton(
                onPressed: () => setState(() => _month = DateTime(_month.year, _month.month + 1)),
                icon: const Icon(Icons.chevron_right),
              ),
            ]),
            _MonthGrid(
              month: _month,
              selected: _day,
              byDay: byDay,
              onTap: (d) => setState(() => _day = d),
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 4, children: [
              for (final t in _typeLabels.keys)
                if (!(me.isDriver && (t == 'compte' || t == 'voiture')))
                  FilterChip(
                    avatar: CircleAvatar(radius: 5, backgroundColor: _typeColor(context, t)),
                    label: Text(_typeLabels[t]!, style: const TextStyle(fontSize: 12)),
                    selected: _types.contains(t),
                    onSelected: (v) => setState(() => v ? _types.add(t) : _types.remove(t)),
                  ),
            ]),
            if (drivers.isNotEmpty) ...[
              const SizedBox(height: 8),
              DropdownButtonFormField<String?>(
                value: _driverFilter,
                decoration: const InputDecoration(labelText: 'Chauffeur', isDense: true),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('Tous les chauffeurs')),
                  ...drivers.map((d) => DropdownMenuItem<String?>(value: d.id, child: Text(d.fullName))),
                ],
                onChanged: (v) => setState(() => _driverFilter = v),
              ),
            ],
            SectionTitle(dateLong(_day)),
            if (me.canPickPastDates && (isPast || _day == dayOnly(DateTime.now()))) ...[
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.payments_outlined, size: 18),
                    label: const Text('Versement'),
                    onPressed: drivers.isEmpty
                        ? null
                        : () async {
                            final d = await _pickDriver(context, drivers);
                            if (d == null || !context.mounted) return;
                            await Navigator.push(context,
                                MaterialPageRoute(builder: (_) => PaymentForm(driver: d, by: me, initialDate: _day)));
                            setState(() => _version++);
                          },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.receipt_long_outlined, size: 18),
                    label: const Text('Dépense'),
                    onPressed: vehicles.isEmpty
                        ? null
                        : () async {
                            final v = await _pickVehicle(context, vehicles);
                            if (v == null || !context.mounted) return;
                            await Navigator.push(context,
                                MaterialPageRoute(builder: (_) => CostForm(me: me, vehicleId: v, initialDate: _day)));
                            setState(() => _version++);
                          },
                  ),
                ),
              ]),
              const SizedBox(height: 8),
            ],
            if (dayEvents.isEmpty) const Muted('Rien ce jour-là.'),
            ...dayEvents.map((e) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Tile(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    onTap: () => _open(context, e, names),
                    child: Row(children: [
                      Container(width: 4, height: 38, color: _typeColor(context, e.type)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(e.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                          Muted(e.subtitle),
                        ]),
                      ),
                      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        if (e.amount != null) Text(money(e.amount!), style: const TextStyle(fontWeight: FontWeight.w700)),
                        if (e.status != null) StatusChip(e.status!),
                      ]),
                    ]),
                  ),
                )),
            const AppFooter(),
          ]);
        },
      ),
    );
  }

  Future<void> _open(BuildContext context, _Event e, Map<String, String> names) async {
    final me = widget.me;
    if (e.type == 'depense') {
      await openExpenseThread(context, me, e.row, names);
    } else if (e.type == 'incident' || e.type == 'message') {
      await openReportThread(context, me, e.row);
    } else if (e.type == 'versement' && me.isManager) {
      await showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (ctx) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          child: DecisionTile(
            me: me,
            table: 'payments',
            row: e.row,
            names: names,
            onChanged: () => Navigator.pop(ctx),
          ),
        ),
      );
    } else {
      return;
    }
    if (mounted) setState(() => _version++);
  }
}

Future<Profile?> _pickDriver(BuildContext context, List<Profile> drivers) => showModalBottomSheet<Profile>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => ListView(shrinkWrap: true, children: [
        const Padding(padding: EdgeInsets.all(12), child: Text('Pour quel chauffeur ?')),
        ...drivers.map((d) => ListTile(title: Text(d.fullName), subtitle: Text(d.loginId), onTap: () => Navigator.pop(ctx, d))),
      ]),
    );

Future<String?> _pickVehicle(BuildContext context, List<Map<String, dynamic>> vehicles) => showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => ListView(shrinkWrap: true, children: [
        const Padding(padding: EdgeInsets.all(12), child: Text('Pour quelle voiture ?')),
        ...vehicles.map((v) => ListTile(
              title: Text('${v['name']}'),
              subtitle: Text('${v['plate'] ?? ''}'),
              onTap: () => Navigator.pop(ctx, v['id'] as String),
            )),
      ]),
    );

class _MonthGrid extends StatelessWidget {
  final DateTime month, selected;
  final Map<DateTime, List<_Event>> byDay;
  final ValueChanged<DateTime> onTap;
  const _MonthGrid({required this.month, required this.selected, required this.byDay, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final first = DateTime(month.year, month.month, 1);
    final days = DateTime(month.year, month.month + 1, 0).day;
    final lead = first.weekday - 1;
    final today = dayOnly(DateTime.now());
    final cells = <Widget>[
      for (final d in ['L', 'M', 'M', 'J', 'V', 'S', 'D'])
        Center(child: Text(d, style: TextStyle(color: fc.muted, fontSize: 12))),
      for (var i = 0; i < lead; i++) const SizedBox.shrink(),
      for (var n = 1; n <= days; n++)
        Builder(builder: (context) {
          final d = DateTime(month.year, month.month, n);
          final ev = byDay[d] ?? const [];
          final types = ev.map((e) => e.type).toSet().take(4).toList();
          final sel = d == selected;
          return InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => onTap(d),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                color: sel ? fc.gold.withValues(alpha: 0.22) : null,
                border: d == today ? Border.all(color: fc.gold) : null,
              ),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text('$n', style: TextStyle(fontWeight: sel ? FontWeight.w700 : FontWeight.w400)),
                const SizedBox(height: 3),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  for (final t in types)
                    Container(
                      width: 5,
                      height: 5,
                      margin: const EdgeInsets.symmetric(horizontal: 1),
                      decoration: BoxDecoration(color: _typeColor(context, t), shape: BoxShape.circle),
                    ),
                ]),
              ]),
            ),
          );
        }),
    ];
    return GridView.count(
      crossAxisCount: 7,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      childAspectRatio: 1,
      children: cells,
    );
  }
}

// =====================================================================
// Journal des actions (propriétaire : super administrateurs ou tout le monde)
// =====================================================================

const _actionLabels = {
  'creation_compte': 'Création de compte',
  'modification_compte': 'Modification de compte',
  'reinitialisation_mot_de_passe': 'Mot de passe réinitialisé',
  'changement_responsable': 'Changement de responsable',
  'changement_identifiant': 'Nouveau nom d\'utilisateur',
  'informations_personnelles': 'Informations personnelles',
  'payments_insert': 'Versement saisi',
  'payments_update': 'Versement validé / modifié',
  'payments_delete': 'Versement supprimé',
  'expenses_insert': 'Dépense saisie',
  'expenses_update': 'Dépense validée / modifiée',
  'vehicles_insert': 'Voiture ajoutée',
  'vehicles_update': 'Voiture modifiée',
  'vehicles_delete': 'Voiture supprimée',
  'profiles_update': 'Fiche de compte modifiée',
  'reports_update': 'Signalement traité',
  'member_documents_insert': 'Document ajouté',
  'member_documents_update': 'Document modifié',
  'member_documents_delete': 'Document supprimé',
  'vehicle_documents_insert': 'Papier du véhicule ajouté',
  'vehicle_documents_update': 'Papier du véhicule modifié',
  'vehicle_documents_delete': 'Papier du véhicule supprimé',
};

String _journalDetail(Map<String, dynamic> d) {
  final after = d['apres'] is Map ? d['apres'] as Map : null;
  final before = d['avant'] is Map ? d['avant'] as Map : null;
  final parts = <String>[];
  if (d['compte'] != null) parts.add('${d['compte']}');
  if (d['nom'] != null) parts.add('${d['nom']}');
  final row = after ?? before;
  if (row != null) {
    if (row['amount'] != null) {
      final a0 = before?['amount'];
      final a1 = after?['amount'];
      parts.add(a0 != null && a1 != null && a0 != a1 ? '${money(a0 as num)} → ${money(a1 as num)}' : money(row['amount'] as num));
    }
    if (row['category'] != null) parts.add('${row['category']}');
    if (row['name'] != null) parts.add('${row['name']}');
    if (row['status'] != null && before?['status'] != after?['status']) {
      parts.add('statut : ${before?['status'] ?? '—'} → ${after?['status'] ?? '—'}');
    }
    for (final l in ['owner', 'sa', 'admin']) {
      if (before?['${l}_decision'] != after?['${l}_decision']) {
        parts.add('décision ${l == 'sa' ? 'super admin' : (l == 'owner' ? 'propriétaire' : 'admin')} : ${after?['${l}_decision'] ?? 'annulée'}');
      }
    }
    if (row['pay_date'] != null && before?['pay_date'] != after?['pay_date'] && before != null && after != null) {
      parts.add('date : ${before['pay_date']} → ${after['pay_date']}');
    }
  }
  return parts.join(' · ');
}

class JournalScreen extends StatefulWidget {
  final Profile me;
  const JournalScreen({super.key, required this.me});
  @override
  State<JournalScreen> createState() => _JournalScreenState();
}

class _JournalScreenState extends State<JournalScreen> {
  bool _onlySa = true;

  @override
  Widget build(BuildContext context) {
    final me = widget.me;
    return Scaffold(
      appBar: AppBar(title: Text(me.isOwner ? 'Journal des actions' : 'Mes actions')),
      body: AsyncList<List<Map<String, dynamic>>>(
        key: ValueKey(_onlySa),
        load: () async => ((await sb.rpc('journal', params: {'p_only_superadmins': _onlySa, 'p_limit': 400})) as List)
            .cast<Map<String, dynamic>>(),
        builder: (context, rows, reload) => ListView(padding: const EdgeInsets.all(16), children: [
          if (me.isOwner)
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('Super administrateurs')),
                ButtonSegment(value: false, label: Text('Tout le monde')),
              ],
              selected: {_onlySa},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() => _onlySa = s.first),
            ),
          const SizedBox(height: 8),
          if (rows.isEmpty) const EmptyState(icon: Icons.history, title: 'Aucune action enregistrée'),
          ...rows.map((r) {
            final at = DateTime.parse(r['created_at'] as String).toLocal();
            final details = r['details'] is Map ? (r['details'] as Map).cast<String, dynamic>() : <String, dynamic>{};
            return Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Tile(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(
                      child: Text(_actionLabels[r['action']] ?? '${r['action']}',
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                    ),
                    Muted('${dateShort(at)} · ${timeOf(r['created_at'] as String)}', size: 11),
                  ]),
                  Muted('${r['actor_name'] ?? 'Système'}${r['actor_role'] != null ? ' · ${roleName(r['actor_role'] as String)}' : ''}'),
                  if (_journalDetail(details).isNotEmpty) Text(_journalDetail(details), style: const TextStyle(fontSize: 13)),
                ]),
              ),
            );
          }),
        ]),
      ),
    );
  }
}

// =====================================================================
// Papiers originaux du véhicule (propriétaire et super administrateur)
// =====================================================================

class VehiclePapersScreen extends StatelessWidget {
  final Profile me;
  final Map<String, dynamic> vehicle;
  const VehiclePapersScreen({super.key, required this.me, required this.vehicle});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('Papiers · ${vehicle['name']}')),
        body: AsyncList<List<Map<String, dynamic>>>(
          load: () => sb.from('vehicle_documents').select().eq('vehicle_id', vehicle['id'] as String).order('name'),
          builder: (context, rows, reload) {
            final fc = context.fc;
            Future<void> edit([Map<String, dynamic>? d]) async {
              final ok = await Navigator.push<bool>(
                  context, MaterialPageRoute(builder: (_) => _VehicleDocForm(me: me, vehicle: vehicle, doc: d)));
              if (ok == true) reload();
            }

            return ListView(padding: const EdgeInsets.all(16), children: [
              const Muted('Visibles uniquement par le propriétaire et le super administrateur.'),
              const SizedBox(height: 10),
              FilledButton.icon(icon: const Icon(Icons.add), label: const Text('Ajouter un papier'), onPressed: () => edit()),
              const SizedBox(height: 8),
              if (rows.isEmpty)
                const EmptyState(
                  icon: Icons.folder_open_outlined,
                  title: 'Aucun papier',
                  body: 'Carte grise, vignette, assurance, visite technique, carte bleue…',
                ),
              ...rows.map((d) {
                final exp = d['expires_on'] != null ? parseDate(d['expires_on'] as String) : null;
                final left = exp?.difference(dayOnly(DateTime.now())).inDays;
                final warn = left != null && left <= 30;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Tile(
                    borderColor: warn ? fc.debt.withValues(alpha: 0.6) : null,
                    onTap: () => edit(d),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Icon(Icons.description_outlined, color: fc.gold),
                        const SizedBox(width: 10),
                        Expanded(child: Text(d['name'] as String, style: const TextStyle(fontWeight: FontWeight.w600))),
                        if (exp != null)
                          Text(
                            left! < 0 ? 'expiré' : (left <= 30 ? 'expire dans $left j' : 'jusqu\'au ${dateShort(exp)}'),
                            style: TextStyle(color: warn ? fc.debt : fc.muted, fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                      ]),
                      if (d['number'] != null) Text('N° ${d['number']}', style: TextStyle(color: fc.gold)),
                      const SizedBox(height: 6),
                      PhotosView(photosOf(d), size: 56),
                    ]),
                  ),
                );
              }),
            ]);
          },
        ),
      );
}

class _VehicleDocForm extends StatefulWidget {
  final Profile me;
  final Map<String, dynamic> vehicle;
  final Map<String, dynamic>? doc;
  const _VehicleDocForm({required this.me, required this.vehicle, this.doc});
  @override
  State<_VehicleDocForm> createState() => _VehicleDocFormState();
}

class _VehicleDocFormState extends State<_VehicleDocForm> {
  late final _name = TextEditingController(text: widget.doc?['name'] as String? ?? '');
  late final _number = TextEditingController(text: widget.doc?['number'] as String? ?? '');
  late DateTime? _exp = widget.doc?['expires_on'] != null ? parseDate(widget.doc!['expires_on'] as String) : null;
  late List<PhotoRef> _kept = widget.doc == null ? [] : photosOf(widget.doc!);
  List<PickedPhoto> _new = [];
  final _form = GlobalKey<FormState>();
  bool _busy = false;

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      final added = await Api.uploadPhotos(widget.me, 'vehicules', _new);
      final data = {
        'owner_id': widget.me.ownerId,
        'vehicle_id': widget.vehicle['id'],
        'name': _name.text.trim(),
        'number': _number.text.trim().isEmpty ? null : _number.text.trim(),
        'expires_on': _exp == null ? null : sqlDate(_exp!),
        'photos': [..._kept, ...added].map((p) => p.toJson()).toList(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };
      if (widget.doc == null) {
        await sb.from('vehicle_documents').insert(data);
      } else {
        await sb.from('vehicle_documents').update(data).eq('id', widget.doc!['id'] as String);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Supprimer ce papier ?'),
        content: Text(_name.text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Supprimer')),
        ],
      ),
    );
    if (yes != true) return;
    try {
      await sb.from('vehicle_documents').delete().eq('id', widget.doc!['id'] as String);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(widget.doc == null ? 'Nouveau papier' : 'Papier du véhicule'),
          actions: [
            if (widget.doc != null) IconButton(tooltip: 'Supprimer', icon: const Icon(Icons.delete_outline), onPressed: _delete),
          ],
        ),
        body: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final n in ['Carte grise', 'Vignette', 'Assurance', 'Visite technique', 'Carte bleue', 'Licence'])
                ActionChip(label: Text(n), onPressed: () => setState(() => _name.text = n)),
            ]),
            const SizedBox(height: 10),
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Nom du papier'),
              validator: (v) => (v ?? '').trim().length < 2 ? 'Entrez le nom' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(controller: _number, decoration: const InputDecoration(labelText: 'Numéro (facultatif)')),
            const SizedBox(height: 12),
            Tile(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Row(children: [
                Icon(Icons.event_outlined, color: context.fc.gold),
                const SizedBox(width: 10),
                Expanded(child: Text(_exp == null ? 'Date d\'expiration (facultatif)' : 'Expire le ${dateLong(_exp!)}')),
                TextButton(
                  onPressed: () async {
                    final d = await showDatePicker(
                      context: context,
                      initialDate: _exp ?? DateTime.now(),
                      firstDate: DateTime(2015),
                      lastDate: DateTime(2045),
                    );
                    if (d != null) setState(() => _exp = d);
                  },
                  child: const Text('Choisir'),
                ),
                if (_exp != null) IconButton(onPressed: () => setState(() => _exp = null), icon: const Icon(Icons.close)),
              ]),
            ),
            if (_kept.isNotEmpty) ...[
              const SectionTitle('Photos enregistrées'),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (var i = 0; i < _kept.length; i++)
                  Stack(children: [
                    PhotosView([_kept[i]], size: 72),
                    Positioned(
                      right: 0,
                      top: 0,
                      child: InkWell(
                        onTap: () => setState(() => _kept.removeAt(i)),
                        child: const Icon(Icons.cancel, color: Colors.white, size: 20),
                      ),
                    ),
                  ]),
              ]),
            ],
            const SizedBox(height: 12),
            MultiPhotoField(label: 'Photos (recto, verso…)', onChanged: (p) => _new = p),
            const SizedBox(height: 20),
            FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Envoi…' : 'Enregistrer')),
          ]),
        ),
      );
}

// =====================================================================
// Rapports PDF (semaine, mois, 12 mois, période choisie)
// =====================================================================

class _ReportData {
  final List<Map<String, dynamic>> pays, exps, reps;
  final List<Profile> drivers;
  final List<Map<String, dynamic>> vehicles;
  final Map<String, LedgerResult> ledgers;
  const _ReportData(this.pays, this.exps, this.reps, this.drivers, this.vehicles, this.ledgers);
}

class WeeklyReports {
  static bool _running = false;

  /// Semaine (lundi → dimanche) dont le rapport est dû : la dernière dont le dimanche 21 h est passé.
  static (DateTime, DateTime) lastDueWeek(DateTime now) {
    var sunday = dayOnly(now).subtract(Duration(days: now.weekday % 7));
    if (now.weekday == DateTime.sunday && now.hour < 21) sunday = sunday.subtract(const Duration(days: 7));
    return (sunday.subtract(const Duration(days: 6)), sunday);
  }

  /// Crée tout seul le rapport de la semaine (dimanche à partir de 21 h, ou à la prochaine ouverture).
  static Future<void> autoGenerate(BuildContext context, Profile me) async {
    if (_running) return;
    _running = true;
    try {
      final (from, to) = lastDueWeek(DateTime.now());
      final key = 'weekly_${me.id}_${sqlDate(from)}';
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(key) == true) return;
      final file = await generate(me, from, to, 'Semaine du ${dateShort(from)} au ${dateShort(to)}');
      await prefs.setBool(key, true);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          duration: const Duration(seconds: 8),
          content: const Text('Le rapport PDF de la semaine est prêt.'),
          action: SnackBarAction(label: 'Ouvrir', onPressed: () => OpenFilex.open(file.path)),
        ));
      }
    } catch (_) {
      // Pas de connexion : on réessaiera à la prochaine ouverture.
    } finally {
      _running = false;
    }
  }

  static Future<Directory> folder() async {
    final base = await getApplicationDocumentsDirectory();
    final d = Directory('${base.path}/rapports');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static Future<_ReportData> _data(Profile me, DateTime from, DateTime to) async {
    final pays = await Api.payments(from: from, to: to, driverId: me.isDriver ? me.id : null);
    final exps = await Api.expenses(from: from, to: to, driverId: me.isDriver ? me.id : null);
    final reps = me.isDriver || me.isTop
        ? await sb
            .from('reports')
            .select('*, author:profiles!reports_author_id_fkey(full_name, login_id)')
            .gte('created_at', from.toUtc().toIso8601String())
            .lt('created_at', to.add(const Duration(days: 1)).toUtc().toIso8601String())
        : <Map<String, dynamic>>[];
    final drivers = me.isDriver ? [me] : (await Api.members(role: 'driver')).where((d) => d.active).toList();
    final vehicles = await Api.vehicles();
    final ledgers = <String, LedgerResult>{};
    for (final d in drivers) {
      ledgers[d.id] = await Api.ledgerFor(d);
    }
    return _ReportData(pays, exps, reps, drivers, vehicles, ledgers);
  }

  static Future<File> generate(Profile me, DateTime from, DateTime to, String title) async {
    final d = await _data(me, from, to);
    final showMoney = me.isTop; // investissements et bénéfices : propriétaire et super admin seulement
    int sum(Iterable<Map<String, dynamic>> rows) => rows.fold(0, (a, r) => a + asInt(r['amount']));
    final payOk = d.pays.where((p) => p['status'] == 'validated');
    final payWait = d.pays.where((p) => p['status'] == 'pending');
    final payKo = d.pays.where((p) => p['status'] == 'rejected');
    final expRun = d.exps.where((e) => e['status'] == 'validated' && e['kind'] == 'exploitation');
    final expDep = d.exps.where((e) => e['status'] == 'validated' && e['kind'] == 'depart');
    final expWait = d.exps.where((e) => e['status'] == 'pending');
    final net = sum(payOk) - sum(expRun);
    final plate = {for (final v in d.vehicles) v['id'] as String: '${v['name']} ${v['plate'] ?? ''}'.trim()};

    final gold = PdfColor.fromHex('#B8912A');
    pw.Widget h(String t) => pw.Padding(
          padding: const pw.EdgeInsets.only(top: 14, bottom: 6),
          child: pw.Text(t.toUpperCase(), style: pw.TextStyle(color: gold, fontWeight: pw.FontWeight.bold, fontSize: 11)),
        );
    pw.Widget kv(String k, String v, {bool bold = false}) => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 2),
          child: pw.Row(children: [
            pw.Expanded(child: pw.Text(k)),
            pw.Text(v, style: bold ? pw.TextStyle(fontWeight: pw.FontWeight.bold) : null),
          ]),
        );
    pw.Widget table(List<String> headers, List<List<String>> rows) => rows.isEmpty
        ? pw.Text('Aucun.', style: const pw.TextStyle(color: PdfColors.grey700))
        : pw.TableHelper.fromTextArray(
            headers: headers,
            data: rows,
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9),
            cellStyle: const pw.TextStyle(fontSize: 9),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
            cellAlignment: pw.Alignment.centerLeft,
          );
    String st(String s) => switch (s) {
          'validated' => 'validé',
          'rejected' => 'rejeté',
          'traite' => 'traité',
          'rejete' => 'rejeté',
          'ouvert' => 'ouvert',
          _ => 'en attente',
        };

    final doc = pw.Document(title: 'Flotte - $title', author: Config.company);
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      header: (ctx) => pw.Row(children: [
        pw.Text('FLOTTE', style: pw.TextStyle(color: gold, fontWeight: pw.FontWeight.bold, letterSpacing: 3)),
        pw.Spacer(),
        pw.Text(me.isDriver ? 'Rapport chauffeur' : 'Rapport de la flotte', style: const pw.TextStyle(fontSize: 9)),
      ]),
      footer: (ctx) => pw.Row(children: [
        pw.Text('Application de ${Config.company} · créé le ${dateLong(DateTime.now())}',
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
        pw.Spacer(),
        pw.Text('Page ${ctx.pageNumber}/${ctx.pagesCount}', style: const pw.TextStyle(fontSize: 8)),
      ]),
      build: (ctx) => [
        pw.Text(title, style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
        pw.Text('Du ${dateLong(from)} au ${dateLong(to)} · ${me.fullName} (${me.roleLabel})'),
        h('Résumé'),
        kv('Versements validés', fcfa(sum(payOk)), bold: true),
        kv('Versements en attente', fcfa(sum(payWait))),
        kv('Versements rejetés', fcfa(sum(payKo))),
        kv('Dépenses d\'exploitation validées', fcfa(sum(expRun))),
        kv('Dépenses en attente', fcfa(sum(expWait))),
        if (showMoney) kv('Investissements de départ', fcfa(sum(expDep))),
        if (showMoney) kv('Bénéfice net (versements - exploitation)', fcfa(net), bold: true),
        kv('Dettes en cours (aujourd\'hui)', fcfa(d.ledgers.values.fold(0, (a, l) => a + l.openDebt))),
        if (!me.isDriver) ...[
          h('Par chauffeur'),
          table(
            ['Chauffeur', 'Versé (validé)', 'En attente', 'Dépenses', 'Dettes'],
            [
              for (final dr in d.drivers)
                [
                  dr.fullName,
                  money(sum(payOk.where((p) => p['driver_id'] == dr.id))),
                  money(sum(payWait.where((p) => p['driver_id'] == dr.id))),
                  money(sum(expRun.where((e) => e['driver_id'] == dr.id))),
                  money(d.ledgers[dr.id]?.openDebt ?? 0),
                ],
            ],
          ),
        ],
        if (showMoney) ...[
          h('Par voiture'),
          table(
            ['Voiture', 'Versé', 'Exploitation', 'Départ', 'Net'],
            [
              for (final v in d.vehicles)
                [
                  plate[v['id']] ?? '',
                  money(sum(payOk.where((p) => p['vehicle_id'] == v['id']))),
                  money(sum(expRun.where((e) => e['vehicle_id'] == v['id']))),
                  money(sum(expDep.where((e) => e['vehicle_id'] == v['id']))),
                  money(sum(payOk.where((p) => p['vehicle_id'] == v['id'])) -
                      sum(expRun.where((e) => e['vehicle_id'] == v['id']))),
                ],
            ],
          ),
        ],
        if (me.isDriver && (d.ledgers[me.id]?.openDebts.isNotEmpty ?? false)) ...[
          h('Dates en retard'),
          table(['Date', 'Reste à verser'], [
            for (final x in d.ledgers[me.id]!.openDebts) [dateLong(x.date), money(x.left)],
          ]),
        ],
        h('Versements'),
        table(['Date', 'Chauffeur', 'Montant', 'Moyen', 'Statut'], [
          for (final p in d.pays)
            [
              dateShort(parseDate(p['pay_date'] as String)),
              (p['driver'] as Map?)?['full_name'] as String? ?? '',
              money(asInt(p['amount'])),
              paymentMethods[p['method']] ?? '${p['method']}',
              st(p['status'] as String),
            ],
        ]),
        h('Dépenses'),
        table(['Date', 'Voiture', 'Catégorie', 'Type', 'Montant', 'Statut'], [
          for (final e in d.exps.where((e) => showMoney || e['kind'] == 'exploitation'))
            [
              dateShort(parseDate(e['exp_date'] as String)),
              plate[e['vehicle_id']] ?? '',
              '${e['category']}',
              e['kind'] == 'depart' ? 'départ' : 'exploitation',
              money(asInt(e['amount'])),
              st(e['status'] as String),
            ],
        ]),
        if (d.reps.isNotEmpty || me.isDriver || me.isTop) ...[
          h('Incidents, doléances et suggestions'),
          table(['Date', 'Type', 'Auteur', 'Message', 'État'], [
            for (final r in d.reps)
              [
                dateShort(DateTime.parse(r['created_at'] as String).toLocal()),
                reportKinds[r['kind']] ?? '',
                (r['author'] as Map?)?['full_name'] as String? ?? '',
                '${r['body']}',
                st(r['status'] as String),
              ],
          ]),
        ],
      ],
    ));

    final dir = await folder();
    final name = 'Flotte_${me.isDriver ? 'chauffeur_' : ''}${sqlDate(from)}_${sqlDate(to)}.pdf';
    final file = File('${dir.path}/$name');
    await file.writeAsBytes(await doc.save());
    return file;
  }
}

class ReportsScreen extends StatefulWidget {
  final Profile me;
  const ReportsScreen({super.key, required this.me});
  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  bool _busy = false;
  int _version = 0;

  Future<void> _make(DateTime from, DateTime to, String title) async {
    setState(() => _busy = true);
    try {
      final f = await WeeklyReports.generate(widget.me, from, to, title);
      setState(() => _version++);
      await OpenFilex.open(f.path);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = dayOnly(now);
    final monday = today.subtract(Duration(days: today.weekday - 1));
    final presets = <(String, DateTime, DateTime)>[
      ('Cette semaine', monday, today),
      ('Semaine dernière', monday.subtract(const Duration(days: 7)), monday.subtract(const Duration(days: 1))),
      ('Ce mois-ci', DateTime(now.year, now.month, 1), today),
      ('Mois dernier', DateTime(now.year, now.month - 1, 1), DateTime(now.year, now.month, 0)),
      ('12 derniers mois', DateTime(now.year - 1, now.month, now.day + 1), today),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Rapports PDF')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Muted(
          widget.me.isTop
              ? 'Rapport complet : versements, dépenses, investissements, bénéfice, dettes, signalements.'
              : widget.me.isAdmin
                  ? 'Rapport de vos chauffeurs : versements, dépenses, dettes (sans investissements ni bénéfices).'
                  : 'Votre rapport : versements, dépenses, dettes et signalements de votre voiture.',
          size: 13,
        ),
        const SizedBox(height: 6),
        const Muted('Le rapport de la semaine se crée tout seul chaque dimanche à partir de 21 h '
            '(ou à la prochaine ouverture de Flotte).'),
        const SectionTitle('Créer un rapport'),
        if (_busy) const LinearProgressIndicator(),
        ...presets.map((p) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.picture_as_pdf_outlined),
                label: Text('${p.$1} (${dateShort(p.$2)} → ${dateShort(p.$3)})'),
                onPressed: _busy ? null : () => _make(p.$2, p.$3, p.$1),
              ),
            )),
        OutlinedButton.icon(
          icon: const Icon(Icons.date_range_outlined),
          label: const Text('Choisir les dates…'),
          onPressed: _busy
              ? null
              : () async {
                  final r = await showDateRangePicker(
                    context: context,
                    firstDate: DateTime(2020),
                    lastDate: today,
                    initialDateRange: DateTimeRange(start: today.subtract(const Duration(days: 30)), end: today),
                  );
                  if (r != null) _make(r.start, r.end, 'Rapport du ${dateShort(r.start)} au ${dateShort(r.end)}');
                },
        ),
        const SectionTitle('Rapports enregistrés'),
        FutureBuilder<List<FileSystemEntity>>(
          key: ValueKey(_version),
          future: WeeklyReports.folder().then((d) => d.list().toList()),
          builder: (context, s) {
            final files = (s.data ?? []).whereType<File>().where((f) => f.path.endsWith('.pdf')).toList()
              ..sort((a, b) => b.path.compareTo(a.path));
            if (files.isEmpty) return const Muted('Aucun rapport pour l\'instant.');
            return Column(children: [
              for (final f in files)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.picture_as_pdf, color: context.fc.gold),
                  title: Text(f.uri.pathSegments.last),
                  onTap: () => OpenFilex.open(f.path),
                ),
            ]);
          },
        ),
        const AppFooter(),
      ]),
    );
  }
}
