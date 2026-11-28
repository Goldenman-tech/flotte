import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../api.dart';
import '../format.dart';
import '../ledger.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';

/// Écran « Aujourd'hui » : versement du jour, dettes, total, actions.
/// [viewer] peut être le chauffeur lui-même, un admin ou le propriétaire.
class TodayScreen extends StatelessWidget {
  final Profile driver, viewer;
  const TodayScreen({super.key, required this.driver, required this.viewer});

  @override
  Widget build(BuildContext context) {
    return AsyncList<(LedgerResult, List<Map<String, dynamic>>)>(
      load: () async => (await Api.ledgerFor(driver), await Api.payments(driverId: driver.id, limit: 10)),
      builder: (context, data, reload) {
        final (ledger, recent) = data;
        final fc = context.fc;
        final today = DateTime.now();
        final rest = ledger.todayTarget == 0 && ledger.todayRemaining == 0;

        Future<void> open(Widget page) async {
          final changed = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => page));
          if (changed == true) reload();
        }

        return ListView(padding: const EdgeInsets.all(16), children: [
          Muted('Aujourd\'hui · ${dateLong(today)}', size: 13),
          const SizedBox(height: 10),
          if (rest)
            Tile(
              child: Column(children: [
                Icon(Icons.wb_sunny_outlined, color: fc.gold, size: 34),
                const SizedBox(height: 8),
                const Text('Bon repos', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Muted('Cette journée vous appartient. Aucune saisie demandée.', align: TextAlign.center, size: 13),
                if (ledger.openDebt > 0) ...[
                  const SizedBox(height: 12),
                  Text('Dettes en retard : ${fcfa(ledger.openDebt)}', style: TextStyle(color: fc.debt)),
                ],
              ]),
            )
          else
            Tile(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _line(context, 'Versement du ${dayName(today.weekday)}', money(ledger.todayTarget)),
                if (ledger.todayTarget - ledger.todayRemaining > 0 && ledger.todayRemaining > 0)
                  _line(context, 'Déjà versé aujourd\'hui',
                      '- ${money(ledger.todayTarget - ledger.todayRemaining)}', color: fc.ok),
                if (ledger.openDebt > 0)
                  _line(context, 'Dettes en retard (${ledger.openDebts.length})', '+ ${money(ledger.openDebt)}',
                      color: fc.debt),
                if (ledger.advance > 0) _line(context, 'Avance disponible', money(ledger.advance), color: fc.ok),
                Divider(height: 20, color: fc.border),
                Row(children: [
                  const Expanded(child: Text('Total à verser', style: TextStyle(fontWeight: FontWeight.w600))),
                  Text(fcfa(ledger.totalDue),
                      style: TextStyle(color: fc.gold, fontSize: 24, fontWeight: FontWeight.w700)),
                ]),
                if (ledger.totalDue == 0) ...[
                  const SizedBox(height: 6),
                  Text('Tout est réglé pour aujourd\'hui.', style: TextStyle(color: fc.ok)),
                ],
              ]),
            ),
          const SizedBox(height: 14),
          if (!rest || ledger.openDebt > 0)
            FilledButton.icon(
              icon: const Icon(Icons.payments_outlined),
              label: Text(ledger.totalDue > 0 ? 'Verser ${money(ledger.totalDue)}' : 'Faire un versement'),
              onPressed: () => open(PaymentForm(driver: driver, by: viewer, suggested: ledger.totalDue)),
            ),
          const SizedBox(height: 14),
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 0.95,
            children: [
              ActionTile(
                icon: Icons.local_gas_station_outlined,
                label: 'Dépense',
                onTap: () => open(ExpenseForm(driver: driver, by: viewer)),
              ),
              ActionTile(
                icon: Icons.report_gmailerrorred_outlined,
                label: 'Incident',
                color: fc.debt,
                onTap: () => open(ReportForm(author: viewer, kind: 'incident')),
              ),
              ActionTile(
                icon: Icons.forum_outlined,
                label: 'Doléance',
                onTap: () => open(ReportForm(author: viewer, kind: 'doleance')),
              ),
            ],
          ),
          SectionTitle('Derniers versements'),
          if (recent.isEmpty) const Muted('Aucun versement pour l\'instant.'),
          ...recent.map((p) => Padding(padding: const EdgeInsets.only(bottom: 8), child: PaymentTile(p))),
          const AppFooter(),
        ]);
      },
    );
  }

  Widget _line(BuildContext context, String label, String value, {Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Expanded(child: Text(label, style: TextStyle(color: color))),
          Text(value, style: TextStyle(color: color, fontWeight: FontWeight.w500)),
        ]),
      );
}

class PaymentTile extends StatelessWidget {
  final Map<String, dynamic> p;
  final bool showDriver;
  const PaymentTile(this.p, {super.key, this.showDriver = false});
  @override
  Widget build(BuildContext context) {
    final d = p['driver'] as Map?;
    return Tile(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(showDriver && d != null ? d['full_name'] as String : fcfa(asInt(p['amount'])),
                style: const TextStyle(fontWeight: FontWeight.w600)),
            Muted('${dateShort(parseDate(p['pay_date'] as String))} · ${paymentMethods[p['method']] ?? p['method']}'
                '${p['reference'] != null ? ' · ${p['reference']}' : ''}'),
            if (p['status'] == 'rejected' && p['reject_reason'] != null)
              Text('Motif : ${p['reject_reason']}', style: TextStyle(color: context.fc.debt, fontSize: 12)),
          ]),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          if (showDriver) Text(money(asInt(p['amount'])), style: const TextStyle(fontWeight: FontWeight.w600)),
          StatusChip(p['status'] as String),
        ]),
      ]),
    );
  }
}

/// Onglet « Dettes » : chaque date en retard en rouge, les dettes payées en vert barré.
class LedgerScreen extends StatelessWidget {
  final Profile driver, viewer;
  const LedgerScreen({super.key, required this.driver, required this.viewer});

  @override
  Widget build(BuildContext context) => AsyncList<LedgerResult>(
        load: () => Api.ledgerFor(driver),
        builder: (context, l, reload) {
          final fc = context.fc;
          final open = l.openDebts.reversed.toList();
          final paid = l.debts.where((d) => !d.isOpen).toList().reversed.toList();
          return ListView(padding: const EdgeInsets.all(16), children: [
            Tile(
              borderColor: l.openDebt > 0 ? fc.debt.withValues(alpha: 0.6) : null,
              child: Row(children: [
                Icon(l.openDebt > 0 ? Icons.event_busy_outlined : Icons.verified_outlined,
                    color: l.openDebt > 0 ? fc.debt : fc.ok, size: 30),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(l.openDebt > 0 ? 'Total des dettes' : 'Aucune dette',
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    Muted(l.openDebt > 0
                        ? '${open.length} date${open.length > 1 ? 's' : ''} en retard'
                        : 'Tous les versements sont à jour'),
                  ]),
                ),
                if (l.openDebt > 0)
                  Text(money(l.openDebt), style: TextStyle(color: fc.debt, fontSize: 22, fontWeight: FontWeight.w700)),
              ]),
            ),
            if (l.advance > 0) ...[
              const SizedBox(height: 8),
              Tile(
                child: Row(children: [
                  Icon(Icons.savings_outlined, color: fc.ok),
                  const SizedBox(width: 12),
                  const Expanded(child: Text('Avance pour les prochains jours')),
                  Text(money(l.advance), style: TextStyle(color: fc.ok, fontWeight: FontWeight.w600)),
                ]),
              ),
            ],
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: Muted(
                'Chaque versement rembourse d\'abord la dette la plus ancienne, puis le versement du jour.',
              ),
            ),
            if (open.isNotEmpty) const SectionTitle('Dates en retard'),
            ...open.map((d) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Tile(
                    borderColor: fc.debt.withValues(alpha: 0.5),
                    child: Row(children: [
                      Icon(Icons.event_busy_outlined, color: fc.debt),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(dateLong(d.date),
                            style: TextStyle(color: fc.debt, fontWeight: FontWeight.w600)),
                      ),
                      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text(money(d.left), style: TextStyle(color: fc.debt, fontWeight: FontWeight.w700)),
                        if (d.left != d.amount) Muted('sur ${money(d.amount)}'),
                      ]),
                    ]),
                  ),
                )),
            if (paid.isNotEmpty) const SectionTitle('Dettes remboursées'),
            ...paid.map((d) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Tile(
                    child: Row(children: [
                      Icon(Icons.check_circle_outline, color: fc.ok),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(dateShort(d.date),
                            style: TextStyle(color: fc.ok, decoration: TextDecoration.lineThrough)),
                      ),
                      Muted('${money(d.amount)} · payée le ${dateShort(d.paidOn!)}'),
                    ]),
                  ),
                )),
            const AppFooter(),
          ]);
        },
      );
}

/// Formulaire de versement.
class PaymentForm extends StatefulWidget {
  final Profile driver, by;
  final int suggested;
  const PaymentForm({super.key, required this.driver, required this.by, this.suggested = 0});
  @override
  State<PaymentForm> createState() => _PaymentFormState();
}

class _PaymentFormState extends State<PaymentForm> {
  late final _amount = TextEditingController(text: widget.suggested > 0 ? '${widget.suggested}' : '');
  final _ref = TextEditingController();
  final _note = TextEditingController();
  final _form = GlobalKey<FormState>();
  String _method = 'especes';
  DateTime _date = DateTime.now();
  Uint8List? _photo;
  bool _busy = false;

  bool get _mobile => _method != 'especes';

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    if (_mobile && _photo == null && !widget.by.isManager) {
      showError(context, 'Prenez une photo de la preuve de transfert.');
      return;
    }
    setState(() => _busy = true);
    try {
      final path = _photo != null ? await Api.uploadPhoto(widget.by, 'versements', _photo!) : null;
      await Api.addPayment(
        driver: widget.driver,
        by: widget.by,
        amount: int.parse(_amount.text),
        method: _method,
        reference: _ref.text.trim().isEmpty ? null : _ref.text.trim(),
        note: _note.text.trim().isEmpty ? null : _note.text.trim(),
        photoPath: path,
        date: _date,
      );
      if (!mounted) return;
      showOk(context, widget.by.isManager ? 'Versement enregistré' : 'Versement envoyé pour validation');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('Versement · ${widget.driver.fullName}')),
        body: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            AmountField(controller: _amount, label: 'Montant versé'),
            const SizedBox(height: 14),
            SegmentedButton<String>(
              segments: paymentMethods.entries
                  .map((e) => ButtonSegment(value: e.key, label: Text(e.value, style: const TextStyle(fontSize: 12))))
                  .toList(),
              selected: {_method},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() => _method = s.first),
            ),
            if (_mobile) ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: _ref,
                decoration: const InputDecoration(labelText: 'Référence de la transaction'),
                validator: (v) => (v ?? '').trim().isEmpty ? 'Entrez la référence' : null,
              ),
            ],
            if (widget.by.isManager) ...[
              const SizedBox(height: 12),
              DateField(value: _date, onChanged: (d) => setState(() => _date = d)),
            ],
            const SizedBox(height: 12),
            PhotoField(label: _mobile ? 'Photo de la preuve (obligatoire)' : 'Photo (facultatif)', onChanged: (b) => _photo = b),
            const SizedBox(height: 12),
            TextField(controller: _note, decoration: const InputDecoration(labelText: 'Commentaire (facultatif)'), maxLines: 2),
            const SizedBox(height: 20),
            FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Envoi…' : 'Envoyer le versement')),
          ]),
        ),
      );
}

/// Dépense faite par le chauffeur (carburant, réparation…).
class ExpenseForm extends StatefulWidget {
  final Profile driver, by;
  const ExpenseForm({super.key, required this.driver, required this.by});
  @override
  State<ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends State<ExpenseForm> {
  final _amount = TextEditingController();
  final _note = TextEditingController();
  final _form = GlobalKey<FormState>();
  String _cat = expenseCategories.first;
  DateTime _date = DateTime.now();
  Uint8List? _photo;
  bool _busy = false;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      final path = _photo != null ? await Api.uploadPhoto(widget.by, 'depenses', _photo!) : null;
      await Api.addExpense(
        driver: widget.driver,
        by: widget.by,
        category: _cat,
        amount: int.parse(_amount.text),
        note: _note.text.trim().isEmpty ? null : _note.text.trim(),
        photoPath: path,
        date: _date,
      );
      if (!mounted) return;
      showOk(context, 'Dépense enregistrée');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Nouvelle dépense')),
        body: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: expenseCategories
                  .map((c) => ChoiceChip(label: Text(c), selected: _cat == c, onSelected: (_) => setState(() => _cat = c)))
                  .toList(),
            ),
            const SizedBox(height: 14),
            AmountField(controller: _amount),
            const SizedBox(height: 12),
            DateField(value: _date, onChanged: (d) => setState(() => _date = d)),
            const SizedBox(height: 12),
            PhotoField(label: 'Photo du reçu', onChanged: (b) => _photo = b),
            const SizedBox(height: 12),
            TextField(controller: _note, decoration: const InputDecoration(labelText: 'Détail (facultatif)'), maxLines: 2),
            const SizedBox(height: 20),
            FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Envoi…' : 'Enregistrer')),
          ]),
        ),
      );
}

/// Incident, doléance, suggestion ou commentaire.
class ReportForm extends StatefulWidget {
  final Profile author;
  final String kind;
  const ReportForm({super.key, required this.author, this.kind = 'incident'});
  @override
  State<ReportForm> createState() => _ReportFormState();
}

class _ReportFormState extends State<ReportForm> {
  late String _kind = widget.kind;
  final _body = TextEditingController();
  Uint8List? _photo;
  bool _busy = false;

  Future<void> _submit() async {
    if (_body.text.trim().length < 3) {
      showError(context, 'Décrivez ce qui s\'est passé.');
      return;
    }
    setState(() => _busy = true);
    try {
      final path = _photo != null ? await Api.uploadPhoto(widget.author, 'signalements', _photo!) : null;
      await Api.addReport(widget.author, _kind, _body.text.trim(), path);
      if (!mounted) return;
      showOk(context, 'Envoyé');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(reportKinds[_kind]!)),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Wrap(
            spacing: 8,
            children: reportKinds.entries
                .map((e) => ChoiceChip(
                    label: Text(e.value), selected: _kind == e.key, onSelected: (_) => setState(() => _kind = e.key)))
                .toList(),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _body,
            maxLines: 6,
            decoration: InputDecoration(
              labelText: _kind == 'incident' ? 'Que s\'est-il passé ? Où ?' : 'Votre message',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 12),
          PhotoField(label: 'Photo (accident, panne, document…)', onChanged: (b) => _photo = b),
          const SizedBox(height: 20),
          FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Envoi…' : 'Envoyer')),
        ]),
      );
}

/// Onglet « Signaler » du chauffeur : ses messages et leur suivi.
class MyReportsScreen extends StatelessWidget {
  final Profile me;
  const MyReportsScreen({super.key, required this.me});
  @override
  Widget build(BuildContext context) => AsyncList<List<Map<String, dynamic>>>(
        load: () => Api.reports(authorId: me.id),
        builder: (context, rows, reload) => ListView(padding: const EdgeInsets.all(16), children: [
          FilledButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Nouveau signalement'),
            onPressed: () async {
              final ok = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => ReportForm(author: me)));
              if (ok == true) reload();
            },
          ),
          const SectionTitle('Mes messages'),
          if (rows.isEmpty)
            const EmptyState(
              icon: Icons.forum_outlined,
              title: 'Rien à signaler',
              body: 'Incidents, doléances et suggestions apparaîtront ici.',
            ),
          ...rows.map((r) => Padding(padding: const EdgeInsets.only(bottom: 8), child: ReportTile(r))),
        ]),
      );
}

class ReportTile extends StatelessWidget {
  final Map<String, dynamic> r;
  final Widget? action;
  const ReportTile(this.r, {super.key, this.action});
  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final incident = r['kind'] == 'incident';
    final author = r['author'] as Map?;
    return Tile(
      borderColor: incident && r['status'] == 'ouvert' ? fc.debt.withValues(alpha: 0.5) : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(incident ? Icons.report_gmailerrorred_outlined : Icons.forum_outlined,
              color: incident ? fc.debt : fc.gold, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${reportKinds[r['kind']]}${author != null ? ' · ${author['full_name']}' : ''}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          StatusChip(r['status'] as String),
        ]),
        const SizedBox(height: 6),
        Text(r['body'] as String),
        const SizedBox(height: 4),
        Row(children: [
          Muted('${dateShort(DateTime.parse(r['created_at'] as String).toLocal())} · ${timeOf(r['created_at'] as String)}'),
          const Spacer(),
          PhotoButton(r['photo_path'] as String?),
        ]),
        if (action != null) action!,
      ]),
    );
  }
}
