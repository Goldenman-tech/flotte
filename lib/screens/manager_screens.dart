import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../format.dart';
import '../ledger.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';
import 'driver_screens.dart';
import 'profile_setup.dart';

// =====================================================================
// Validation : versements, dépenses, signalements
// =====================================================================

class ValidationScreen extends StatelessWidget {
  final Profile me;
  const ValidationScreen({super.key, required this.me});
  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 3,
        child: Column(children: [
          TabBar(
            labelColor: context.fc.gold,
            indicatorColor: context.fc.gold,
            unselectedLabelColor: context.fc.muted,
            tabs: const [Tab(text: 'Versements'), Tab(text: 'Dépenses'), Tab(text: 'Signalements')],
          ),
          Expanded(
            child: TabBarView(children: [
              _PendingList(me: me, table: 'payments'),
              _PendingList(me: me, table: 'expenses'),
              _OpenReports(me: me),
            ]),
          ),
        ]),
      );
}

class _PendingList extends StatelessWidget {
  final Profile me;
  final String table;
  const _PendingList({required this.me, required this.table});

  bool get _isPay => table == 'payments';

  Future<void> _reject(BuildContext context, Map<String, dynamic> r, Future<void> Function() reload) async {
    final c = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Rejeter'),
        content: TextField(controller: c, decoration: const InputDecoration(labelText: 'Motif (visible par le chauffeur)')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
          TextButton(onPressed: () => Navigator.pop(context, c.text.trim()), child: const Text('Rejeter')),
        ],
      ),
    );
    if (reason == null) return;
    try {
      await Api.review(table, r['id'] as String, me, false, reason: reason.isEmpty ? null : reason);
      reload();
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) => AsyncList<List<Map<String, dynamic>>>(
        load: () => _isPay ? Api.payments(status: 'pending') : Api.expenses(status: 'pending'),
        builder: (context, rows, reload) {
          final fc = context.fc;
          if (rows.isEmpty) {
            return ListView(children: [
              EmptyState(
                icon: Icons.task_alt,
                title: 'Rien à valider',
                body: _isPay ? 'Les versements des chauffeurs arriveront ici.' : 'Les dépenses des chauffeurs arriveront ici.',
              ),
            ]);
          }
          return ListView(padding: const EdgeInsets.all(16), children: [
            ...rows.map((r) {
              final d = r['driver'] as Map?;
              final date = parseDate((_isPay ? r['pay_date'] : r['exp_date']) as String);
              final sub = _isPay
                  ? '${paymentMethods[r['method']] ?? r['method']}${r['reference'] != null ? ' · réf. ${r['reference']}' : ''}'
                  : r['category'] as String;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Tile(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(
                        child: Text(d?['full_name'] as String? ?? '?',
                            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                      ),
                      Text(fcfa(asInt(r['amount'])),
                          style: TextStyle(color: fc.gold, fontWeight: FontWeight.w700, fontSize: 16)),
                    ]),
                    Muted('${dateShort(date)} · ${timeOf(r['created_at'] as String)} · $sub'),
                    if (r['note'] != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(r['note'] as String)),
                    Row(children: [
                      PhotoButton(r['photo_path'] as String?),
                      if (r['photo_path'] == null) const Muted('Sans photo'),
                      const Spacer(),
                      TextButton(
                        onPressed: () => _reject(context, r, reload),
                        child: Text('Rejeter', style: TextStyle(color: fc.debt)),
                      ),
                      const SizedBox(width: 4),
                      FilledButton(
                        style: FilledButton.styleFrom(minimumSize: const Size(100, 40)),
                        onPressed: () async {
                          try {
                            await Api.review(table, r['id'] as String, me, true);
                            reload();
                          } catch (e) {
                            if (context.mounted) showError(context, e);
                          }
                        },
                        child: const Text('Valider'),
                      ),
                    ]),
                  ]),
                ),
              );
            }),
          ]);
        },
      );
}

class _OpenReports extends StatelessWidget {
  final Profile me;
  const _OpenReports({required this.me});
  @override
  Widget build(BuildContext context) => AsyncList<List<Map<String, dynamic>>>(
        load: () => Api.reports(),
        builder: (context, rows, reload) {
          if (rows.isEmpty) {
            return ListView(children: const [
              EmptyState(icon: Icons.forum_outlined, title: 'Aucun signalement', body: 'Incidents et doléances arriveront ici.'),
            ]);
          }
          return ListView(padding: const EdgeInsets.all(16), children: [
            ...rows.map((r) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: ReportTile(
                    r,
                    action: r['status'] == 'ouvert'
                        ? Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              icon: const Icon(Icons.check, size: 18),
                              label: const Text('Marquer comme traité'),
                              onPressed: () async {
                                try {
                                  await Api.closeReport(r['id'] as String);
                                  reload();
                                } catch (e) {
                                  if (context.mounted) showError(context, e);
                                }
                              },
                            ),
                          )
                        : null,
                  ),
                )),
          ]);
        },
      );
}

// =====================================================================
// Équipe : liste, création, fiche
// =====================================================================

class MembersScreen extends StatelessWidget {
  final Profile me;
  const MembersScreen({super.key, required this.me});

  @override
  Widget build(BuildContext context) => AsyncList<(List<Profile>, Map<String, LedgerResult>, List<Map<String, dynamic>>)>(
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
          final admins = all.where((m) => m.isAdmin).toList();
          final drivers = all.where((m) => m.isDriver).toList();

          Future<void> add(String role) async {
            final ok = await Navigator.push<bool>(
                context, MaterialPageRoute(builder: (_) => AddMemberScreen(me: me, role: role, vehicles: vehicles)));
            if (ok == true) reload();
          }

          Widget tile(Profile m) {
            final fc = context.fc;
            final l = ledgers[m.id];
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Tile(
                onTap: () async {
                  await Navigator.push(context,
                      MaterialPageRoute(builder: (_) => MemberDetailScreen(me: me, member: m, vehicles: vehicles)));
                  reload();
                },
                child: Row(children: [
                  Avatar(m.initials),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(m.fullName, style: const TextStyle(fontWeight: FontWeight.w600)),
                      Muted('${m.loginId}${m.vehicleId != null ? ' · ${plate[m.vehicleId] ?? ''}' : ''}'),
                    ]),
                  ),
                  if (!m.active)
                    Text('suspendu', style: TextStyle(color: fc.muted, fontSize: 12))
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
            if (me.isOwner) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.admin_panel_settings_outlined),
                label: const Text('Ajouter un administrateur'),
                onPressed: () => add('admin'),
              ),
            ],
            if (me.isOwner) SectionTitle('Administrateurs (${admins.length})'),
            if (me.isOwner && admins.isEmpty) const Muted('Aucun administrateur.'),
            if (me.isOwner) ...admins.map(tile),
            SectionTitle('Chauffeurs (${drivers.length})'),
            if (drivers.isEmpty)
              const EmptyState(icon: Icons.groups_outlined, title: 'Ajoutez votre premier chauffeur'),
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

class AddMemberScreen extends StatefulWidget {
  final Profile me;
  final String role;
  final List<Map<String, dynamic>> vehicles;
  const AddMemberScreen({super.key, required this.me, required this.role, required this.vehicles});
  @override
  State<AddMemberScreen> createState() => _AddMemberScreenState();
}

class _AddMemberScreenState extends State<AddMemberScreen> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _pw = TextEditingController();
  final _form = GlobalKey<FormState>();
  String? _vehicle;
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
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(_driver ? 'Nouveau chauffeur' : 'Nouvel administrateur')),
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
              'et ce code, puis choisit son nom d\'utilisateur, son mot de passe et remplit ses informations.',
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
                      'Versement par défaut : mar. à ven. 12 000 · sam. 10 000 · dim. et lun. repos. '
                      'Modifiable ensuite dans la fiche du chauffeur.',
                    ),
                  ),
                ]),
              ),
            ],
            if (!_driver) ...[
              const SizedBox(height: 12),
              const Muted(
                'L\'administrateur peut valider les versements, gérer les chauffeurs et saisir pour eux. '
                'Il ne voit pas vos investissements.',
              ),
            ],
            const SizedBox(height: 20),
            FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Création…' : 'Créer le compte')),
          ]),
        ),
      );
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
  const MemberDetailScreen({super.key, required this.me, required this.member, required this.vehicles});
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
        content: Text('Un nouveau mot de passe sera créé pour ${m.fullName}. L\'ancien ne marchera plus.'),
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
    final yes = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(suspend ? 'Suspendre ${m.fullName} ?' : 'Réactiver ${m.fullName} ?'),
        content: Text(suspend
            ? 'Il ne pourra plus se connecter. Son historique reste enregistré.'
            : 'Il pourra de nouveau se connecter.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(suspend ? 'Suspendre' : 'Réactiver')),
        ],
      ),
    );
    if (yes == true) _do(() => Api.updateMember(m, active: !suspend), suspend ? 'Compte suspendu' : 'Compte réactivé');
  }

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final vName = {for (final v in widget.vehicles) v['id'] as String: '${v['plate'] ?? ''} · ${v['name']}'};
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
                Text('${m.roleLabel}${m.active ? '' : ' · suspendu'}', style: const TextStyle(fontWeight: FontWeight.w600)),
                SelectableText('Identifiant : ${m.loginId}', style: TextStyle(color: fc.gold)),
                if (m.phone != null) Muted('Tél. ${m.phone}'),
              ]),
            ),
          ]),
        ),
        const SectionTitle('Informations personnelles'),
        IdentityCard(m),
        if (m.isDriver) ...[
          const SectionTitle('Activité'),
          Row(children: [
            Expanded(child: ActionTile(icon: Icons.today_outlined, label: 'Sa journée', onTap: () => open(
                Scaffold(appBar: AppBar(title: Text(m.fullName)), body: TodayScreen(driver: m, viewer: widget.me))))),
            const SizedBox(width: 10),
            Expanded(child: ActionTile(icon: Icons.event_busy_outlined, label: 'Ses dettes', onTap: () => open(
                Scaffold(appBar: AppBar(title: Text('Dettes · ${m.fullName}')), body: LedgerScreen(driver: m, viewer: widget.me))))),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: ActionTile(icon: Icons.payments_outlined, label: 'Saisir un versement',
                onTap: () => open(PaymentForm(driver: m, by: widget.me)))),
            const SizedBox(width: 10),
            Expanded(child: ActionTile(icon: Icons.local_gas_station_outlined, label: 'Saisir une dépense',
                onTap: () => open(ExpenseForm(driver: m, by: widget.me)))),
          ]),
          const SectionTitle('Voiture'),
          DropdownButtonFormField<String?>(
            value: m.vehicleId,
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
          SectionTitle('Calendrier de versement', trailing: TextButton(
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
                    Text((m.schedule[d] ?? 0) == 0 ? 'repos' : fcfa(m.schedule[d]!),
                        style: TextStyle(color: (m.schedule[d] ?? 0) == 0 ? fc.muted : null, fontWeight: FontWeight.w500)),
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
          style: OutlinedButton.styleFrom(foregroundColor: m.active ? fc.debt : fc.ok,
              side: BorderSide(color: (m.active ? fc.debt : fc.ok).withValues(alpha: 0.6))),
          icon: Icon(m.active ? Icons.lock_outline : Icons.lock_open_outlined),
          label: Text(m.active ? 'Suspendre le compte' : 'Réactiver le compte'),
          onPressed: _toggleActive,
        ),
        const AppFooter(),
      ]),
    );
  }
}

/// Montant attendu pour chaque jour de la semaine (0 = repos).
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
          const Muted('Mettez 0 pour un jour de repos : aucune saisie demandée et aucune dette ce jour-là.', size: 13),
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
