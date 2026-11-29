import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../badges.dart';
import '../format.dart';
import '../ledger.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';
import 'driver_screens.dart';
import 'papers_screen.dart';
import 'profile_setup.dart';
import 'thread_screen.dart';

// =====================================================================
// Validation à trois niveaux : versements, dépenses ; signalements
// =====================================================================

class ValidationScreen extends StatelessWidget {
  final Profile me;
  const ValidationScreen({super.key, required this.me});
  @override
  Widget build(BuildContext context) {
    final tabs = [
      const Tab(text: 'Versements'),
      const Tab(text: 'Dépenses'),
      if (me.isTop) const Tab(text: 'Signalements'),
    ];
    return DefaultTabController(
      length: tabs.length,
      child: Column(children: [
        TabBar(
          labelColor: context.fc.gold,
          indicatorColor: context.fc.gold,
          unselectedLabelColor: context.fc.muted,
          tabs: tabs,
        ),
        Expanded(
          child: TabBarView(children: [
            _DecisionList(me: me, table: 'payments'),
            _DecisionList(me: me, table: 'expenses'),
            if (me.isTop) _OpenReports(me: me),
          ]),
        ),
      ]),
    );
  }
}

// ignore: must_be_immutable
class _DecisionList extends StatelessWidget {
  final Profile me;
  final String table;
  _DecisionList({required this.me, required this.table});
  Map<String, int> _unread = {};

  bool get _isPay => table == 'payments';

  Widget _tile(BuildContext context, Map<String, dynamic> r, Map<String, String> names, Future<void> Function() reload) =>
      DecisionTile(
        me: me,
        table: table,
        row: r,
        names: names,
        onChanged: reload,
        unread: _unread[r['id']] ?? 0,
        onDiscuss: _isPay
            ? null
            : () async {
                await openExpenseThread(context, me, r, names);
                reload();
              },
      );

  @override
  Widget build(BuildContext context) =>
      AsyncList<(List<Map<String, dynamic>>, List<Map<String, dynamic>>, Map<String, String>)>(
        load: () async {
          final since = DateTime.now().subtract(const Duration(days: 14));
          final all = _isPay ? await Api.payments(from: since) : await Api.expenses(from: since);
          final names = await Api.names();
          _unread = _isPay ? {} : await Api.unreadThreads('expense');
          Badges.instance.seen([for (final r in all) '${_isPay ? 'payment' : 'expense-item'}:${r['id']}']);
          return (
            all.where((r) => r['status'] == 'pending').toList(),
            all.where((r) => r['status'] != 'pending').toList(),
            names,
          );
        },
        builder: (context, data, reload) {
          final (pending, done, names) = data;
          return ListView(padding: const EdgeInsets.all(16), children: [
            SectionTitle('En attente (${pending.length})'),
            if (pending.isEmpty)
              EmptyState(
                icon: Icons.task_alt,
                title: 'Rien en attente',
                body: _isPay ? 'Les nouveaux versements arriveront ici.' : 'Les nouvelles dépenses arriveront ici.',
              ),
            ...pending.map((r) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _tile(context, r, names, reload),
                )),
            if (done.isNotEmpty) const SectionTitle('Déjà décidés (14 derniers jours)'),
            ...done.map((r) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _tile(context, r, names, reload),
                )),
          ]);
        },
      );
}

/// Un versement ou une dépense, avec les décisions des trois niveaux et les boutons.
class DecisionTile extends StatelessWidget {
  final Profile me;
  final String table;
  final Map<String, dynamic> row;
  final Map<String, String> names;
  final VoidCallback onChanged;
  final VoidCallback? onDiscuss;
  final int unread;
  const DecisionTile({
    super.key,
    required this.me,
    required this.table,
    required this.row,
    required this.names,
    required this.onChanged,
    this.onDiscuss,
    this.unread = 0,
  });

  bool get _isPay => table == 'payments';

  Future<void> _decide(BuildContext context, String? decision) async {
    String? reason;
    if (decision == 'rejected') {
      final c = TextEditingController();
      reason = await showDialog<String>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Invalider'),
          content: TextField(controller: c, decoration: const InputDecoration(labelText: 'Motif (visible par le chauffeur)')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
            TextButton(onPressed: () => Navigator.pop(context, c.text.trim()), child: const Text('Invalider')),
          ],
        ),
      );
      if (reason == null) return;
    }
    try {
      await Api.decide(table, row['id'] as String, decision, reason: (reason ?? '').isEmpty ? null : reason);
      onChanged();
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  /// Corriger montant, date, commentaire (le journal garde l'ancienne valeur).
  Future<void> _edit(BuildContext context) async {
    final amount = TextEditingController(text: '${asInt(row['amount'])}');
    final note = TextEditingController(text: row['note'] as String? ?? '');
    var date = parseDate((_isPay ? row['pay_date'] : row['exp_date']) as String);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Corriger'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            AmountField(controller: amount),
            const SizedBox(height: 10),
            DateField(value: date, onChanged: (d) => setLocal(() => date = d)),
            const SizedBox(height: 10),
            TextField(controller: note, decoration: const InputDecoration(labelText: 'Commentaire')),
            const SizedBox(height: 8),
            const Muted('L\'ancienne valeur reste visible dans le journal.'),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Enregistrer')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final a = int.tryParse(amount.text) ?? 0;
    if (a <= 0) {
      if (context.mounted) showError(context, 'Montant invalide');
      return;
    }
    try {
      await Api.editMoney(table, row['id'] as String,
          amount: a, date: date, note: note.text.trim().isEmpty ? null : note.text.trim());
      onChanged();
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final d = row['driver'] as Map?;
    final date = parseDate((_isPay ? row['pay_date'] : row['exp_date']) as String);
    final who = d?['full_name'] as String? ?? names[row['created_by']] ?? '—';
    final sub = _isPay
        ? '${paymentMethods[row['method']] ?? row['method']}${row['reference'] != null ? ' · réf. ${row['reference']}' : ''}'
        : '${row['category']}${row['kind'] == 'depart' ? ' · investissement de départ' : ''}';
    final decisions = decisionsOf(row);
    final mine = decisions.firstWhere((x) => x.level == decisionLevel(me));
    final status = row['status'] as String;
    return Tile(
      borderColor: status == 'pending' ? fc.gold.withValues(alpha: 0.5) : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(who, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15))),
          Text(fcfa(asInt(row['amount'])), style: TextStyle(color: fc.gold, fontWeight: FontWeight.w700, fontSize: 16)),
        ]),
        Muted('${dateShort(date)} · ${timeOf(row['created_at'] as String)} · $sub'),
        if (row['note'] != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(row['note'] as String)),
        const SizedBox(height: 6),
        PhotosView(photosOf(row), size: 56),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 4, children: [
          for (final x in decisions)
            _DecisionChip(x, names[x.by]),
          StatusChip(status),
        ]),
        if (status == 'rejected' && row['reject_reason'] != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('Motif : ${row['reject_reason']}', style: TextStyle(color: fc.debt, fontSize: 12)),
          ),
        const SizedBox(height: 4),
        if (onDiscuss != null)
          TextButton.icon(
            onPressed: onDiscuss,
            icon: Icon(unread > 0 ? Icons.chat_bubble : Icons.chat_bubble_outline, size: 18),
            label: Row(mainAxisSize: MainAxisSize.min, children: [
              const Text('Discuter / commenter'),
              if (unread > 0) ...[const SizedBox(width: 6), CountDot(unread)],
            ]),
          ),
        Row(children: [
          if (me.isTop)
            IconButton(
              tooltip: 'Corriger le montant ou la date',
              icon: Icon(Icons.edit_outlined, size: 20, color: context.fc.muted),
              onPressed: () => _edit(context),
            ),
          if (mine.value != null)
            TextButton(onPressed: () => _decide(context, null), child: const Text('Annuler ma décision')),
          const Spacer(),
          if (mine.value != 'rejected')
            TextButton(
              onPressed: () => _decide(context, 'rejected'),
              child: Text('Invalider', style: TextStyle(color: fc.debt)),
            ),
          const SizedBox(width: 4),
          if (mine.value != 'validated')
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(96, 40)),
              onPressed: () => _decide(context, 'validated'),
              child: const Text('Valider'),
            ),
        ]),
      ]),
    );
  }
}

class _DecisionChip extends StatelessWidget {
  final Decision d;
  final String? byName;
  const _DecisionChip(this.d, this.byName);
  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final (icon, color) = switch (d.value) {
      'validated' => (Icons.check, fc.ok),
      'rejected' => (Icons.close, fc.debt),
      _ => (Icons.remove, fc.muted),
    };
    return Tooltip(
      message: byName ?? '',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.5)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 3),
          Text(d.levelLabel, style: TextStyle(fontSize: 11, color: color)),
        ]),
      ),
    );
  }
}

class _OpenReports extends StatelessWidget {
  final Profile me;
  const _OpenReports({required this.me});
  @override
  Widget build(BuildContext context) => AsyncList<(List<Map<String, dynamic>>, Map<String, int>)>(
        load: () async => (await Api.reports(), await Api.unreadThreads('report')),
        builder: (context, data, reload) {
          final (rows, unread) = data;
          if (rows.isEmpty) {
            return ListView(children: const [
              EmptyState(icon: Icons.forum_outlined, title: 'Aucun signalement', body: 'Incidents et doléances arriveront ici.'),
            ]);
          }
          Future<void> set(String id, String status) async {
            try {
              await Api.setReportStatus(id, status);
              reload();
            } catch (e) {
              if (context.mounted) showError(context, e);
            }
          }

          return ListView(padding: const EdgeInsets.all(16), children: [
            ...rows.map((r) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: ReportTile(
                    r,
                    action: Wrap(alignment: WrapAlignment.end, spacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      if ((unread[r['id']] ?? 0) > 0) CountDot(unread[r['id']]!),
                      TextButton.icon(
                        icon: const Icon(Icons.chat_bubble_outline, size: 18),
                        label: const Text('Répondre'),
                        onPressed: () async {
                          await openReportThread(context, me, r);
                          reload();
                        },
                      ),
                      if (r['status'] != 'traite')
                        TextButton.icon(
                          icon: const Icon(Icons.check, size: 18),
                          label: const Text('Traité'),
                          onPressed: () => set(r['id'] as String, 'traite'),
                        ),
                      if (r['status'] != 'ouvert')
                        TextButton(onPressed: () => set(r['id'] as String, 'ouvert'), child: const Text('Rouvrir')),
                      if (r['status'] != 'rejete')
                        TextButton(
                          onPressed: () => set(r['id'] as String, 'rejete'),
                          child: Text('Rejeter', style: TextStyle(color: context.fc.debt)),
                        ),
                    ]),
                  ),
                )),
          ]);
        },
      );
}

// =====================================================================
// Équipe : super administrateurs, administrateurs, chauffeurs
// =====================================================================

class MembersScreen extends StatelessWidget {
  final Profile me;
  const MembersScreen({super.key, required this.me});

  @override
  Widget build(BuildContext context) =>
      AsyncList<(List<Profile>, Map<String, LedgerResult>, List<Map<String, dynamic>>)>(
        load: () async {
          final all = (await Api.members()).where((m) => m.id != me.id && m.role != 'owner').toList();
          final ledgers = <String, LedgerResult>{};
          await Future.wait(all.where((m) => m.isDriver && m.active).map((m) async {
            ledgers[m.id] = await Api.ledgerFor(m);
          }));
          return (all, ledgers, await Api.vehicles());
        },
        builder: (context, data, reload) {
          final (all, ledgers, vehicles) = data;
          final plate = {for (final v in vehicles) v['id'] as String: (v['plate'] ?? v['name']) as String};
          final byId = {for (final m in all) m.id: m};
          final supers = all.where((m) => m.isSuperAdmin).toList();
          final admins = all.where((m) => m.isAdmin).toList();
          final drivers = all.where((m) => m.isDriver).toList();

          Future<void> add(String role) async {
            final ok = await Navigator.push<bool>(
              context,
              MaterialPageRoute(builder: (_) => AddMemberScreen(me: me, role: role, vehicles: vehicles, members: all)),
            );
            if (ok == true) reload();
          }

          String managerLabel(Profile m) {
            if (m.managerId == null) return 'sans responsable';
            if (m.managerId == me.id) return 'rattaché à moi';
            return 'resp. ${byId[m.managerId]?.fullName ?? '—'}';
          }

          Widget tile(Profile m) {
            final fc = context.fc;
            final l = ledgers[m.id];
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Tile(
                onTap: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => MemberDetailScreen(me: me, member: m, vehicles: vehicles, members: all),
                    ),
                  );
                  reload();
                },
                child: Row(children: [
                  Avatar(m.initials),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(m.fullName, style: const TextStyle(fontWeight: FontWeight.w600)),
                      Muted([
                        m.loginId,
                        if (m.vehicleId != null) plate[m.vehicleId] ?? '',
                        if (!m.isSuperAdmin && !me.isAdmin) managerLabel(m),
                      ].join(' · ')),
                    ]),
                  ),
                  if (!m.active)
                    Text('suspendu', style: TextStyle(color: fc.muted, fontSize: 12))
                  else if (m.isDriver && !m.profileCompleted)
                    Text('infos à remplir', style: TextStyle(color: fc.gold, fontSize: 12))
                  else if (l != null)
                    Text(l.openDebt > 0 ? '- ${money(l.openDebt)}' : 'à jour',
                        style: TextStyle(
                            color: l.openDebt > 0 ? fc.debt : fc.ok, fontWeight: FontWeight.w600, fontSize: 13)),
                ]),
              ),
            );
          }

          return ListView(padding: const EdgeInsets.all(16), children: [
            FilledButton.icon(
              icon: const Icon(Icons.person_add_alt_1_outlined),
              label: const Text('Ajouter un chauffeur'),
              onPressed: () => add('driver'),
            ),
            if (me.isTop) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.admin_panel_settings_outlined),
                label: const Text('Ajouter un administrateur'),
                onPressed: () => add('admin'),
              ),
            ],
            if (me.isOwner) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.shield_outlined),
                label: const Text('Ajouter un super administrateur'),
                onPressed: () => add('superadmin'),
              ),
            ],
            if (me.isOwner) SectionTitle('Super administrateurs (${supers.length})'),
            if (me.isOwner && supers.isEmpty) const Muted('Aucun super administrateur.'),
            if (me.isOwner) ...supers.map(tile),
            if (me.isTop) SectionTitle('Administrateurs (${admins.length})'),
            if (me.isTop && admins.isEmpty) const Muted('Aucun administrateur.'),
            if (me.isTop) ...admins.map(tile),
            SectionTitle('Chauffeurs (${drivers.length})'),
            if (drivers.isEmpty) const EmptyState(icon: Icons.groups_outlined, title: 'Ajoutez votre premier chauffeur'),
            ...drivers.map(tile),
          ]);
        },
      );
}

String generatePassword() {
  const chars = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  final r = Random.secure();
  return List.generate(6, (_) => chars[r.nextInt(chars.length)]).join();
}

/// Responsables possibles pour un compte de rôle [role], selon la personne connectée.
List<Profile> managerChoices(Profile me, String role, List<Profile> members) {
  if (role == 'superadmin' || me.isAdmin) return const [];
  if (me.isOwner) {
    return members
        .where((m) => m.active && (role == 'admin' ? m.isSuperAdmin : (m.isSuperAdmin || m.isAdmin)))
        .toList();
  }
  // Super administrateur : lui-même, ou ses administrateurs (pour un chauffeur).
  return [
    me,
    if (role == 'driver') ...members.where((m) => m.active && m.isAdmin && m.managerId == me.id),
  ];
}

class AddMemberScreen extends StatefulWidget {
  final Profile me;
  final String role;
  final List<Map<String, dynamic>> vehicles;
  final List<Profile> members;
  const AddMemberScreen({
    super.key,
    required this.me,
    required this.role,
    required this.vehicles,
    required this.members,
  });
  @override
  State<AddMemberScreen> createState() => _AddMemberScreenState();
}

class _AddMemberScreenState extends State<AddMemberScreen> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _pw = TextEditingController();
  final _form = GlobalKey<FormState>();
  String? _vehicle;
  late String? _manager = widget.me.isSuperAdmin ? widget.me.id : null;
  bool _busy = false;

  bool get _driver => widget.role == 'driver';

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      final r = await Api.createMember(
        fullName: _name.text.trim(),
        phone: _phone.text.replaceAll(' ', ''),
        password: _pw.text.trim(),
        role: widget.role,
        vehicleId: _vehicle,
        managerId: _manager,
      );
      if (!mounted) return;
      await showCredentials(context, _name.text.trim(), _phone.text.replaceAll(' ', ''), r.loginId, _pw.text.trim());
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final choices = managerChoices(widget.me, widget.role, widget.members);
    final title = switch (widget.role) {
      'superadmin' => 'Nouveau super administrateur',
      'admin' => 'Nouvel administrateur',
      _ => 'Nouveau chauffeur',
    };
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          TextFormField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Nom complet'),
            validator: (v) => (v ?? '').trim().length < 2 ? 'Entrez le nom' : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _pw,
            decoration: InputDecoration(
              labelText: 'Code d\'accès (6 caractères minimum)',
              suffixIcon: IconButton(
                tooltip: 'Générer',
                icon: const Icon(Icons.casino_outlined),
                onPressed: () => setState(() => _pw.text = generatePassword()),
              ),
            ),
            validator: (v) => (v ?? '').trim().length < 6 ? '6 caractères minimum, ou générez-en un' : null,
          ),
          const SizedBox(height: 8),
          const Muted(
            'Pas besoin d\'e-mail ni de téléphone. La personne se connecte avec l\'identifiant affiché '
            'et ce code, puis choisit son nom d\'utilisateur et son mot de passe.',
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'Téléphone (facultatif, pour envoyer le code)'),
            validator: (v) {
              final s = (v ?? '').replaceAll(' ', '');
              return s.isEmpty || RegExp(r'^\d{9}$').hasMatch(s) ? null : 'Numéro à 9 chiffres';
            },
          ),
          if (choices.isNotEmpty) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              value: _manager,
              decoration: const InputDecoration(labelText: 'Responsable'),
              items: [
                if (widget.me.isOwner)
                  const DropdownMenuItem<String?>(value: null, child: Text('Sans responsable (pour l\'instant)')),
                ...choices.map((m) => DropdownMenuItem<String?>(
                      value: m.id,
                      child: Text(m.id == widget.me.id ? 'Moi-même' : '${m.fullName} · ${m.roleLabel}'),
                    )),
              ],
              onChanged: (v) => setState(() => _manager = v),
            ),
          ],
          if (_driver) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              value: _vehicle,
              decoration: const InputDecoration(labelText: 'Voiture affectée'),
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('Aucune pour l\'instant')),
                ...widget.vehicles.map((v) => DropdownMenuItem<String?>(
                      value: v['id'] as String,
                      child: Text('${v['plate'] ?? ''} · ${v['name']}'),
                    )),
              ],
              onChanged: (v) => setState(() => _vehicle = v),
            ),
            const SizedBox(height: 12),
            Tile(
              child: Row(children: [
                Icon(Icons.calendar_month_outlined, color: context.fc.gold),
                const SizedBox(width: 10),
                const Expanded(
                  child: Muted(
                    'Versement par défaut : mar. à ven. 12 000 · sam. 10 000 · dim. et lun. sans versement. '
                    'Modifiable ensuite dans la fiche du chauffeur.',
                  ),
                ),
              ]),
            ),
          ],
          const SizedBox(height: 12),
          Muted(switch (widget.role) {
            'superadmin' =>
              'Le super administrateur gère la flotte comme vous (administrateurs, chauffeurs, voitures, validations), '
                  'dans les limites de son équipe. Vous seul pouvez le créer ou le résilier.',
            'admin' => 'L\'administrateur crée et gère ses chauffeurs et valide leurs versements et dépenses. '
                'Il ne voit pas les investissements.',
            _ => 'Le chauffeur ne voit que ses propres informations.',
          }),
          const SizedBox(height: 20),
          FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Création…' : 'Créer le compte')),
        ]),
      ),
    );
  }
}

/// Affiche les accès à transmettre (WhatsApp, SMS ou copie).
Future<void> showCredentials(BuildContext context, String name, String phone, String loginId, String password) {
  final msg = 'Bonjour $name, voici vos accès à l\'application Flotte :\n'
      'Identifiant : $loginId\nCode : $password\n'
      'À la première connexion, vous choisirez votre nom d\'utilisateur et votre mot de passe.';
  final hasPhone = phone.isNotEmpty;
  return showDialog(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: Row(children: [
        Icon(Icons.check_circle_outline, color: ctx.fc.ok),
        const SizedBox(width: 8),
        const Text('Accès du compte'),
      ]),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Muted('À transmettre à la personne :'),
        const SizedBox(height: 10),
        SelectableText('Identifiant : $loginId', style: TextStyle(color: ctx.fc.gold, fontWeight: FontWeight.w700, fontSize: 16)),
        SelectableText('Code : $password', style: TextStyle(color: ctx.fc.gold, fontWeight: FontWeight.w700, fontSize: 16)),
        const SizedBox(height: 10),
        const Muted('Notez-les ou envoyez-les. Il choisira son nom d\'utilisateur et son mot de passe à la première connexion.'),
      ]),
      actions: [
        TextButton(
          onPressed: () {
            Clipboard.setData(ClipboardData(text: msg));
            showOk(ctx, 'Copié');
          },
          child: const Text('Copier'),
        ),
        if (hasPhone)
          TextButton(
            onPressed: () => launchUrl(Uri.parse('sms:$phone?body=${Uri.encodeComponent(msg)}')),
            child: const Text('SMS'),
          ),
        TextButton(
          onPressed: () => launchUrl(
            Uri.parse(hasPhone
                ? 'https://wa.me/237$phone?text=${Uri.encodeComponent(msg)}'
                : 'https://wa.me/?text=${Uri.encodeComponent(msg)}'),
            mode: LaunchMode.externalApplication,
          ),
          child: const Text('WhatsApp'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(80, 40)),
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Terminé'),
        ),
      ],
    ),
  );
}

class MemberDetailScreen extends StatefulWidget {
  final Profile me;
  final Profile member;
  final List<Map<String, dynamic>> vehicles;
  final List<Profile> members;
  const MemberDetailScreen({
    super.key,
    required this.me,
    required this.member,
    required this.vehicles,
    required this.members,
  });
  @override
  State<MemberDetailScreen> createState() => _MemberDetailScreenState();
}

class _MemberDetailScreenState extends State<MemberDetailScreen> {
  late Profile m = widget.member;

  Future<void> _refresh() async {
    final p = await Api.profile(m.id);
    if (mounted) setState(() => m = p);
  }

  Future<void> _do(Future<void> Function() f, String ok) async {
    try {
      await f();
      await _refresh();
      if (mounted) showOk(context, ok);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _resetPassword() async {
    final pw = generatePassword();
    final yes = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Réinitialiser le mot de passe ?'),
        content: Text('Un nouveau code sera créé pour ${m.fullName}. L\'ancien mot de passe ne marchera plus.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Réinitialiser')),
        ],
      ),
    );
    if (yes != true) return;
    try {
      await Api.resetPassword(m.id, pw);
      if (mounted) await showCredentials(context, m.fullName, m.phone ?? '', m.loginId, pw);
      await _refresh();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _toggleActive() async {
    final suspend = m.active;
    final word = m.isSuperAdmin ? (suspend ? 'Résilier' : 'Réactiver') : (suspend ? 'Suspendre' : 'Réactiver');
    final yes = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('$word ${m.fullName} ?'),
        content: Text(suspend
            ? 'Il ne pourra plus se connecter. Son historique reste enregistré.'
            : 'Il pourra de nouveau se connecter.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(word)),
        ],
      ),
    );
    if (yes == true) _do(() => Api.updateMember(m, active: !suspend), suspend ? 'Compte désactivé' : 'Compte réactivé');
  }

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final me = widget.me;
    final vName = {for (final v in widget.vehicles) v['id'] as String: '${v['plate'] ?? ''} · ${v['name']}'};
    final choices = managerChoices(me, m.role, widget.members.where((x) => x.id != m.id).toList());
    final canReassign = !me.isAdmin && !m.isSuperAdmin;
    Future<void> open(Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    return Scaffold(
      appBar: AppBar(title: Text(m.fullName)),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Tile(
          child: Row(children: [
            Avatar(m.initials),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${m.roleLabel}${m.active ? '' : ' · désactivé'}', style: const TextStyle(fontWeight: FontWeight.w600)),
                SelectableText('Identifiant : ${m.loginId}', style: TextStyle(color: fc.gold)),
                if (m.phone != null) Muted('Tél. ${m.phone}'),
              ]),
            ),
          ]),
        ),
        if (canReassign && choices.isNotEmpty) ...[
          const SectionTitle('Responsable'),
          DropdownButtonFormField<String?>(
            value: choices.any((c) => c.id == m.managerId) ? m.managerId : null,
            decoration: const InputDecoration(labelText: 'Rattaché à'),
            items: [
              if (me.isOwner || m.managerId == null)
                const DropdownMenuItem<String?>(value: null, child: Text('Sans responsable')),
              ...choices.map((c) => DropdownMenuItem<String?>(
                    value: c.id,
                    child: Text(c.id == me.id ? 'Moi-même' : '${c.fullName} · ${c.roleLabel}'),
                  )),
            ],
            onChanged: (v) => _do(() => Api.setManager(m.id, v), 'Responsable mis à jour'),
          ),
        ],
        const SizedBox(height: 8),
        OutlinedButton.icon(
          icon: const Icon(Icons.sticky_note_2_outlined),
          label: const Text('Commentaires internes (responsables)'),
          onPressed: () => open(ThreadScreen(
            me: me,
            kind: 'member',
            ref: m.id,
            title: 'Commentaires · ${m.fullName}',
          )),
        ),
        if (m.isDriver) ...[
          const SectionTitle('Informations personnelles'),
          IdentityCard(m),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.folder_shared_outlined),
            label: const Text('Papiers et autres documents'),
            onPressed: () => open(Scaffold(
              appBar: AppBar(title: Text('Papiers · ${m.fullName}')),
              body: PapersScreen(member: m, viewer: me),
            )),
          ),
          const SectionTitle('Activité'),
          Row(children: [
            Expanded(
                child: ActionTile(
                    icon: Icons.today_outlined,
                    label: 'Sa journée',
                    onTap: () => open(Scaffold(
                        appBar: AppBar(title: Text(m.fullName)), body: TodayScreen(driver: m, viewer: me))))),
            const SizedBox(width: 10),
            Expanded(
                child: ActionTile(
                    icon: Icons.event_busy_outlined,
                    label: 'Ses dettes',
                    onTap: () => open(Scaffold(
                        appBar: AppBar(title: Text('Dettes · ${m.fullName}')),
                        body: LedgerScreen(driver: m, viewer: me))))),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
                child: ActionTile(
                    icon: Icons.payments_outlined,
                    label: 'Saisir un versement',
                    onTap: () => open(PaymentForm(driver: m, by: me)))),
            const SizedBox(width: 10),
            Expanded(
                child: ActionTile(
                    icon: Icons.local_gas_station_outlined,
                    label: 'Saisir une dépense',
                    onTap: () => open(ExpenseForm(driver: m, by: me)))),
          ]),
          const SectionTitle('Voiture'),
          DropdownButtonFormField<String?>(
            value: vName.containsKey(m.vehicleId) ? m.vehicleId : null,
            decoration: const InputDecoration(labelText: 'Voiture affectée'),
            items: [
              const DropdownMenuItem<String?>(value: null, child: Text('Aucune')),
              ...vName.entries.map((e) => DropdownMenuItem<String?>(value: e.key, child: Text(e.value))),
            ],
            onChanged: (v) => _do(
              () => Api.updateMember(m, vehicleId: v, clearVehicle: v == null),
              'Voiture mise à jour',
            ),
          ),
          SectionTitle('Calendrier de versement',
              trailing: TextButton(
                onPressed: () async {
                  final s = await Navigator.push<Map<int, int>>(
                      context, MaterialPageRoute(builder: (_) => ScheduleEditor(initial: m.schedule)));
                  if (s != null) _do(() => Api.updateMember(m, schedule: s), 'Calendrier enregistré');
                },
                child: const Text('Modifier'),
              )),
          Tile(
            child: Column(children: [
              for (var d = 1; d <= 7; d++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(children: [
                    Expanded(child: Text(dayName(d)[0].toUpperCase() + dayName(d).substring(1))),
                    Text((m.schedule[d] ?? 0) == 0 ? 'pas de versement' : fcfa(m.schedule[d]!),
                        style: TextStyle(
                            color: (m.schedule[d] ?? 0) == 0 ? fc.muted : null, fontWeight: FontWeight.w500)),
                  ]),
                ),
            ]),
          ),
        ],
        const SectionTitle('Compte'),
        OutlinedButton.icon(
          icon: const Icon(Icons.key_outlined),
          label: const Text('Réinitialiser le mot de passe'),
          onPressed: _resetPassword,
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
              foregroundColor: m.active ? fc.debt : fc.ok,
              side: BorderSide(color: (m.active ? fc.debt : fc.ok).withValues(alpha: 0.6))),
          icon: Icon(m.active ? Icons.lock_outline : Icons.lock_open_outlined),
          label: Text(m.active
              ? (m.isSuperAdmin ? 'Résilier le compte' : 'Suspendre le compte')
              : 'Réactiver le compte'),
          onPressed: _toggleActive,
        ),
        const AppFooter(),
      ]),
    );
  }
}

/// Montant attendu pour chaque jour de la semaine (0 = pas de versement).
class ScheduleEditor extends StatefulWidget {
  final Map<int, int> initial;
  const ScheduleEditor({super.key, required this.initial});
  @override
  State<ScheduleEditor> createState() => _ScheduleEditorState();
}

class _ScheduleEditorState extends State<ScheduleEditor> {
  late final _c = {
    for (var d = 1; d <= 7; d++) d: TextEditingController(text: '${widget.initial[d] ?? 0}'),
  };

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Calendrier de versement')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          const Muted('Mettez 0 pour un jour sans versement : aucune saisie demandée et aucune dette ce jour-là.',
              size: 13),
          const SizedBox(height: 12),
          for (var d = 1; d <= 7; d++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: TextField(
                controller: _c[d],
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: dayName(d)[0].toUpperCase() + dayName(d).substring(1),
                  suffixText: 'FCFA',
                ),
              ),
            ),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: () => Navigator.pop(context, {for (var d = 1; d <= 7; d++) d: int.tryParse(_c[d]!.text) ?? 0}),
            child: const Text('Enregistrer'),
          ),
        ]),
      );
}
