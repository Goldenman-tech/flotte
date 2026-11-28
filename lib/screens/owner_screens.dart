import 'package:flutter/material.dart';

import '../api.dart';
import '../format.dart';
import '../ledger.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';
import 'driver_screens.dart';

// =====================================================================
// Tableau de bord du propriétaire
// =====================================================================

class _DashData {
  final int paid, pending, expenses, invested, totalPaid, totalExpenses, openReports;
  final List<(Profile, LedgerResult)> debtors;
  final List<Map<String, dynamic>> recent;
  const _DashData(this.paid, this.pending, this.expenses, this.invested, this.totalPaid, this.totalExpenses,
      this.openReports, this.debtors, this.recent);
}

class DashboardScreen extends StatefulWidget {
  final Profile me;
  const DashboardScreen({super.key, required this.me});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);

  Future<_DashData> _load() async {
    final from = _month;
    final to = DateTime(_month.year, _month.month + 1, 0);
    final results = await Future.wait([
      Api.payments(from: from, to: to, excludeRejected: true),
      Api.expenses(from: from, to: to),
      Api.costs(),
      sb.from('payments').select('amount').eq('status', 'validated'),
      sb.from('expenses').select('amount').eq('status', 'validated'),
      Api.reports(status: 'ouvert'),
      Api.members(role: 'driver'),
    ]);
    final pay = results[0] as List<Map<String, dynamic>>;
    final exp = results[1] as List<Map<String, dynamic>>;
    int sum(List rows) => rows.fold(0, (a, r) => a + asInt(r['amount']));

    final drivers = (results[6] as List<Profile>).where((d) => d.active).toList();
    final debtors = <(Profile, LedgerResult)>[];
    await Future.wait(drivers.map((d) async {
      final l = await Api.ledgerFor(d);
      if (l.openDebt > 0) debtors.add((d, l));
    }));
    debtors.sort((a, b) => b.$2.openDebt.compareTo(a.$2.openDebt));

    return _DashData(
      sum(pay.where((p) => p['status'] == 'validated').toList()),
      sum(pay.where((p) => p['status'] == 'pending').toList()),
      sum(exp.where((e) => e['status'] == 'validated').toList()),
      sum(results[2] as List),
      sum(results[3] as List),
      sum(results[4] as List),
      (results[5] as List).length,
      debtors,
      pay.take(5).toList(),
    );
  }

  @override
  Widget build(BuildContext context) => AsyncList<_DashData>(
        key: ValueKey(_month),
        load: _load,
        builder: (context, d, reload) {
          final fc = context.fc;
          final net = d.paid - d.expenses;
          final recovered = d.totalPaid - d.totalExpenses;
          final roi = d.invested > 0 ? (recovered / d.invested).clamp(0.0, 1.0) : 0.0;
          return ListView(padding: const EdgeInsets.all(16), children: [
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
                onPressed: _month.isBefore(DateTime(DateTime.now().year, DateTime.now().month))
                    ? () => setState(() => _month = DateTime(_month.year, _month.month + 1))
                    : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ]),
            Tile(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Muted('Bénéfice net du mois'),
                Text(fcfa(net),
                    style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: net >= 0 ? fc.gold : fc.debt)),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: _stat(context, 'Versements validés', money(d.paid))),
                  Expanded(child: _stat(context, 'Dépenses', money(d.expenses))),
                ]),
                if (d.pending > 0) ...[
                  const SizedBox(height: 8),
                  Text('${fcfa(d.pending)} en attente de validation', style: TextStyle(color: fc.gold, fontSize: 12)),
                ],
              ]),
            ),
            const SectionTitle('Retour sur investissement'),
            Tile(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: _stat(context, 'Investi', money(d.invested))),
                  Expanded(child: _stat(context, 'Récupéré', money(recovered))),
                ]),
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: roi,
                    minHeight: 8,
                    color: fc.gold,
                    backgroundColor: fc.border,
                  ),
                ),
                const SizedBox(height: 6),
                Muted(d.invested > 0
                    ? 'Amorti à ${(roi * 100).round()} %'
                    : 'Ajoutez les dépenses de départ dans l\'onglet Voitures.'),
              ]),
            ),
            SectionTitle('Chauffeurs en retard (${d.debtors.length})'),
            if (d.debtors.isEmpty) Text('Tous les chauffeurs sont à jour.', style: TextStyle(color: fc.ok)),
            ...d.debtors.map((e) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Tile(
                    borderColor: fc.debt.withValues(alpha: 0.4),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => Scaffold(
                          appBar: AppBar(title: Text('Dettes · ${e.$1.fullName}')),
                          body: LedgerScreen(driver: e.$1, viewer: widget.me),
                        ),
                      ),
                    ),
                    child: Row(children: [
                      Avatar(e.$1.initials),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(e.$1.fullName, style: const TextStyle(fontWeight: FontWeight.w600)),
                          Muted('Depuis le ${dateShort(e.$2.openDebts.first.date)} · '
                              '${e.$2.openDebts.length} date${e.$2.openDebts.length > 1 ? 's' : ''}'),
                        ]),
                      ),
                      Text('- ${money(e.$2.openDebt)}', style: TextStyle(color: fc.debt, fontWeight: FontWeight.w700)),
                    ]),
                  ),
                )),
            if (d.openReports > 0) ...[
              const SizedBox(height: 8),
              Tile(
                child: Row(children: [
                  Icon(Icons.report_gmailerrorred_outlined, color: fc.debt),
                  const SizedBox(width: 10),
                  Expanded(child: Text('${d.openReports} signalement${d.openReports > 1 ? 's' : ''} à traiter')),
                  const Muted('Onglet À valider'),
                ]),
              ),
            ],
            const SectionTitle('Derniers versements du mois'),
            if (d.recent.isEmpty) const Muted('Aucun versement ce mois-ci.'),
            ...d.recent.map((p) => Padding(padding: const EdgeInsets.only(bottom: 8), child: PaymentTile(p, showDriver: true))),
            const AppFooter(),
          ]);
        },
      );

  Widget _stat(BuildContext context, String label, String value) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [Muted(label), Text(value, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600))],
      );
}

// =====================================================================
// Voitures et investissements
// =====================================================================

class VehiclesScreen extends StatelessWidget {
  final Profile me;
  const VehiclesScreen({super.key, required this.me});

  @override
  Widget build(BuildContext context) =>
      AsyncList<(List<Map<String, dynamic>>, List<Map<String, dynamic>>, List<Map<String, dynamic>>)>(
        load: () async {
          final r = await Future.wait([
            Api.vehicles(),
            Api.costs(),
            sb.from('payments').select('vehicle_id, amount').eq('status', 'validated'),
          ]);
          return (r[0], r[1], r[2]);
        },
        builder: (context, data, reload) {
          final (vehicles, costs, pays) = data;
          final fc = context.fc;
          int total(List<Map<String, dynamic>> rows, String id) =>
              rows.where((r) => r['vehicle_id'] == id).fold(0, (a, r) => a + asInt(r['amount']));

          return ListView(padding: const EdgeInsets.all(16), children: [
            FilledButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Ajouter une voiture'),
              onPressed: () async {
                final ok = await Navigator.push<bool>(
                    context, MaterialPageRoute(builder: (_) => VehicleForm(me: me)));
                if (ok == true) reload();
              },
            ),
            const SizedBox(height: 8),
            if (vehicles.isEmpty)
              const EmptyState(
                icon: Icons.local_taxi_outlined,
                title: 'Ajoutez votre première voiture',
                body: 'Puis notez tout ce qu\'elle vous a coûté pour démarrer : achat, vignette, carte grise, carte bleue…',
              ),
            ...vehicles.map((v) {
              final invested = total(costs, v['id'] as String);
              final earned = total(pays, v['id'] as String);
              final roi = invested > 0 ? (earned / invested).clamp(0.0, 1.0) : 0.0;
              return Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Tile(
                  onTap: () async {
                    await Navigator.push(
                        context, MaterialPageRoute(builder: (_) => VehicleDetailScreen(me: me, vehicle: v)));
                    reload();
                  },
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Icon(Icons.local_taxi_outlined, color: fc.gold),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text('${v['name']}${v['plate'] != null ? ' · ${v['plate']}' : ''}',
                            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                      ),
                      Icon(Icons.chevron_right, color: fc.muted),
                    ]),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(child: Muted('Investi : ${fcfa(invested)}')),
                      Muted('Versé : ${fcfa(earned)}'),
                    ]),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(value: roi, minHeight: 6, color: fc.gold, backgroundColor: fc.border),
                    ),
                    const SizedBox(height: 4),
                    Muted(invested > 0 ? 'Amortie à ${(roi * 100).round()} %' : 'Aucune dépense de départ notée'),
                  ]),
                ),
              );
            }),
          ]);
        },
      );
}

class VehicleForm extends StatefulWidget {
  final Profile me;
  final Map<String, dynamic>? vehicle;
  const VehicleForm({super.key, required this.me, this.vehicle});
  @override
  State<VehicleForm> createState() => _VehicleFormState();
}

class _VehicleFormState extends State<VehicleForm> {
  late final _name = TextEditingController(text: widget.vehicle?['name'] as String? ?? '');
  late final _kind = TextEditingController(text: widget.vehicle?['kind'] as String? ?? '');
  late final _plate = TextEditingController(text: widget.vehicle?['plate'] as String? ?? '');
  late final _year = TextEditingController(text: widget.vehicle?['year']?.toString() ?? '');
  final _form = GlobalKey<FormState>();
  bool _busy = false;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final data = {
      'name': _name.text.trim(),
      'kind': _kind.text.trim().isEmpty ? null : _kind.text.trim(),
      'plate': _plate.text.trim().isEmpty ? null : _plate.text.trim().toUpperCase(),
      'year': int.tryParse(_year.text),
    };
    try {
      if (widget.vehicle == null) {
        await Api.addVehicle(widget.me.ownerId, data);
      } else {
        await Api.updateVehicle(widget.vehicle!['id'] as String, data);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.vehicle == null ? 'Nouvelle voiture' : 'Modifier la voiture')),
        body: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Nom / modèle', hintText: 'Toyota Yaris'),
              validator: (v) => (v ?? '').trim().isEmpty ? 'Entrez le nom de la voiture' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _kind,
              decoration: const InputDecoration(labelText: 'Type', hintText: 'Berline, minibus…'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _plate,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(labelText: 'Immatriculation', hintText: 'LT 482 AB'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _year,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Année'),
            ),
            const SizedBox(height: 20),
            FilledButton(onPressed: _busy ? null : _submit, child: const Text('Enregistrer')),
          ]),
        ),
      );
}

class VehicleDetailScreen extends StatefulWidget {
  final Profile me;
  final Map<String, dynamic> vehicle;
  const VehicleDetailScreen({super.key, required this.me, required this.vehicle});
  @override
  State<VehicleDetailScreen> createState() => _VehicleDetailScreenState();
}

class _VehicleDetailScreenState extends State<VehicleDetailScreen> {
  late Map<String, dynamic> v = widget.vehicle;
  final _listKey = GlobalKey<AsyncListState<List<Map<String, dynamic>>>>();

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Scaffold(
      appBar: AppBar(
        title: Text('${v['name']}'),
        actions: [
          IconButton(
            tooltip: 'Modifier',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () async {
              final ok = await Navigator.push<bool>(
                  context, MaterialPageRoute(builder: (_) => VehicleForm(me: widget.me, vehicle: v)));
              if (ok == true) {
                final fresh = await sb.from('vehicles').select().eq('id', v['id'] as String).single();
                setState(() => v = fresh);
              }
            },
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: Theme.of(context).colorScheme.primary,
        foregroundColor: Gold.onGold,
        icon: const Icon(Icons.add),
        label: const Text('Ajouter une dépense'),
        onPressed: () async {
          final ok = await Navigator.push<bool>(
              context, MaterialPageRoute(builder: (_) => CostForm(me: widget.me, vehicleId: v['id'] as String)));
          if (ok == true) _listKey.currentState?.reload();
        },
      ),
      body: AsyncList<List<Map<String, dynamic>>>(
        key: _listKey,
        load: () => Api.costs(vehicleId: v['id'] as String),
        builder: (context, rows, reload) {
          final byCat = <String, int>{};
          for (final r in rows) {
            byCat[r['category'] as String] = (byCat[r['category']] ?? 0) + asInt(r['amount']);
          }
          final total = byCat.values.fold(0, (a, b) => a + b);
          return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: [
            Tile(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Muted([v['plate'], v['kind'], v['year']].where((e) => e != null).join(' · ')),
                const SizedBox(height: 6),
                const Muted('Total investi'),
                Text(fcfa(total), style: TextStyle(color: fc.gold, fontSize: 26, fontWeight: FontWeight.w700)),
              ]),
            ),
            if (byCat.isNotEmpty) const SectionTitle('Par catégorie'),
            if (byCat.isNotEmpty)
              Tile(
                child: Column(children: [
                  for (final e in byCat.entries)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(children: [Expanded(child: Text(e.key)), Text(money(e.value))]),
                    ),
                ]),
              ),
            const SectionTitle('Toutes les dépenses'),
            if (rows.isEmpty)
              const EmptyState(
                icon: Icons.receipt_long_outlined,
                title: 'Aucune dépense notée',
                body: 'Achat, vignette, carte grise, carte bleue, dépannage, démarrage de l\'activité…',
              ),
            ...rows.map((r) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Tile(
                    padding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(r['category'] as String, style: const TextStyle(fontWeight: FontWeight.w500)),
                          Muted('${dateShort(parseDate(r['cost_date'] as String))}'
                              '${r['label'] != null ? ' · ${r['label']}' : ''}'),
                        ]),
                      ),
                      Text(money(asInt(r['amount'])), style: const TextStyle(fontWeight: FontWeight.w600)),
                      IconButton(
                        tooltip: 'Supprimer',
                        icon: Icon(Icons.delete_outline, color: fc.muted, size: 20),
                        onPressed: () async {
                          final yes = await showDialog<bool>(
                            context: context,
                            builder: (_) => AlertDialog(
                              title: const Text('Supprimer cette dépense ?'),
                              content: Text('${r['category']} · ${fcfa(asInt(r['amount']))}\n'
                                  'La suppression reste visible dans le journal.'),
                              actions: [
                                TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
                                TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Supprimer')),
                              ],
                            ),
                          );
                          if (yes != true) return;
                          try {
                            await Api.deleteCost(r['id'] as String);
                            reload();
                          } catch (e) {
                            if (context.mounted) showError(context, e);
                          }
                        },
                      ),
                    ]),
                  ),
                )),
          ]);
        },
      ),
    );
  }
}

class CostForm extends StatefulWidget {
  final Profile me;
  final String vehicleId;
  const CostForm({super.key, required this.me, required this.vehicleId});
  @override
  State<CostForm> createState() => _CostFormState();
}

class _CostFormState extends State<CostForm> {
  final _amount = TextEditingController();
  final _label = TextEditingController();
  final _form = GlobalKey<FormState>();
  String _cat = costCategories.first;
  DateTime _date = DateTime.now();
  bool _busy = false;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await Api.addCost(widget.me.ownerId, widget.vehicleId, _cat,
          _label.text.trim().isEmpty ? null : _label.text.trim(), int.parse(_amount.text), _date);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Dépense de la voiture')),
        body: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: costCategories
                  .map((c) => ChoiceChip(label: Text(c), selected: _cat == c, onSelected: (_) => setState(() => _cat = c)))
                  .toList(),
            ),
            const SizedBox(height: 14),
            AmountField(controller: _amount),
            const SizedBox(height: 12),
            TextField(controller: _label, decoration: const InputDecoration(labelText: 'Détail (facultatif)')),
            const SizedBox(height: 12),
            DateField(value: _date, onChanged: (d) => setState(() => _date = d)),
            const SizedBox(height: 20),
            FilledButton(onPressed: _busy ? null : _submit, child: const Text('Enregistrer')),
          ]),
        ),
      );
}
