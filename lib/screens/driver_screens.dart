import 'package:flutter/material.dart';

import '../api.dart';
import '../badges.dart';
import '../format.dart';
import '../ledger.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';
import 'manager_screens.dart';
import 'thread_screen.dart';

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
                badgeKey: driver.id == viewer.id ? 'd_depense' : null,
                onTap: () => open(Scaffold(
                  appBar: AppBar(title: const Text('Dépenses')),
                  body: MyExpensesScreen(driver: driver, viewer: viewer),
                )),
              ),
              ActionTile(
                icon: Icons.report_gmailerrorred_outlined,
                label: 'Incident',
                color: fc.debt,
                badgeKey: driver.id == viewer.id ? 'd_incident' : null,
                onTap: () => open(driver.id == viewer.id
                    ? Scaffold(
                        appBar: AppBar(title: const Text('Incidents')),
                        body: MyReportsScreen(me: viewer, kinds: const {'incident'}),
                      )
                    : ReportForm(author: viewer, kind: 'incident')),
              ),
              ActionTile(
                icon: Icons.forum_outlined,
                label: 'Doléance',
                badgeKey: driver.id == viewer.id ? 'd_doleance' : null,
                onTap: () => open(driver.id == viewer.id
                    ? Scaffold(
                        appBar: AppBar(title: const Text('Doléances et suggestions')),
                        body: MyReportsScreen(me: viewer, kinds: const {'doleance', 'suggestion', 'commentaire'}),
                      )
                    : ReportForm(author: viewer, kind: 'doleance')),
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
  final DateTime? initialDate;
  const PaymentForm({super.key, required this.driver, required this.by, this.suggested = 0, this.initialDate});
  @override
  State<PaymentForm> createState() => _PaymentFormState();
}

class _PaymentFormState extends State<PaymentForm> {
  late final _amount = TextEditingController(text: widget.suggested > 0 ? '${widget.suggested}' : '');
  final _ref = TextEditingController();
  final _note = TextEditingController();
  final _form = GlobalKey<FormState>();
  String _method = 'especes';
  late DateTime _date = widget.initialDate ?? DateTime.now();
  List<PickedPhoto> _photos = [];
  bool _busy = false;

  bool get _mobile => _method != 'especes';

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    if (_mobile && _photos.isEmpty && !widget.by.isManager) {
      showError(context, 'Ajoutez la capture d\'écran ou la photo de la preuve de transfert.');
      return;
    }
    setState(() => _busy = true);
    try {
      final photos = await Api.uploadPhotos(widget.by, 'versements', _photos);
      await Api.addPayment(
        driver: widget.driver,
        amount: int.parse(_amount.text),
        method: _method,
        reference: _ref.text.trim().isEmpty ? null : _ref.text.trim(),
        note: _note.text.trim().isEmpty ? null : _note.text.trim(),
        photos: photos,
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
            if (widget.by.canPickPastDates) ...[
              const SizedBox(height: 12),
              DateField(value: _date, onChanged: (d) => setState(() => _date = d)),
            ],
            const SizedBox(height: 12),
            MultiPhotoField(
              label: _mobile ? 'Capture ou photo de la preuve (obligatoire)' : 'Photos (facultatif)',
              onChanged: (p) => _photos = p,
            ),
            const SizedBox(height: 12),
            TextField(controller: _note, decoration: const InputDecoration(labelText: 'Commentaire (facultatif)'), maxLines: 2),
            const SizedBox(height: 20),
            FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Envoi…' : 'Envoyer le versement')),
          ]),
        ),
      );
}

/// Choix d'une catégorie : boutons connus + « Autre » avec un nom libre (mémorisé ensuite).
class CategoryPicker extends StatefulWidget {
  final List<String> base;
  final ValueChanged<String> onChanged;
  const CategoryPicker({super.key, required this.base, required this.onChanged});
  @override
  State<CategoryPicker> createState() => _CategoryPickerState();
}

class _CategoryPickerState extends State<CategoryPicker> {
  late String _selected = widget.base.first;
  final _other = TextEditingController();
  List<String> _known = [];
  bool _otherMode = false;

  @override
  void initState() {
    super.initState();
    _known = List.of(widget.base);
    Api.usedCategories().then((used) {
      if (!mounted) return;
      setState(() {
        for (final c in used) {
          if (!_known.any((k) => k.toLowerCase() == c.toLowerCase()) && c != 'Autre') _known.insert(_known.length - 1, c);
        }
      });
    }).catchError((_) {});
    widget.onChanged(_selected);
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _known.map((c) {
            final isOther = c == 'Autre';
            final selected = isOther ? _otherMode : (!_otherMode && _selected == c);
            return ChoiceChip(
              avatar: isOther ? const Icon(Icons.edit_outlined, size: 16) : null,
              label: Text(isOther ? 'Autre…' : c),
              selected: selected,
              onSelected: (_) => setState(() {
                _otherMode = isOther;
                if (!isOther) {
                  _selected = c;
                  widget.onChanged(c);
                } else {
                  widget.onChanged(_other.text.trim());
                }
              }),
            );
          }).toList(),
        ),
        if (_otherMode) ...[
          const SizedBox(height: 12),
          TextFormField(
            controller: _other,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Nom de la dépense',
              hintText: 'Habillage de l\'intérieur de la voiture',
            ),
            onChanged: (v) => widget.onChanged(v.trim()),
            validator: (v) => _otherMode && (v ?? '').trim().length < 2 ? 'Écrivez le nom de la dépense' : null,
          ),
        ],
      ]);
}

/// Dépense faite par le chauffeur (carburant, réparation…), ou saisie pour lui.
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
  String _cat = '';
  DateTime _date = DateTime.now();
  List<PickedPhoto> _photos = [];
  bool _busy = false;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    if (_cat.length < 2) {
      showError(context, 'Choisissez ou écrivez le type de dépense.');
      return;
    }
    if (widget.driver.vehicleId == null) {
      showError(context, 'Aucune voiture n\'est affectée à ce chauffeur.');
      return;
    }
    setState(() => _busy = true);
    try {
      final photos = await Api.uploadPhotos(widget.by, 'depenses', _photos);
      await Api.addExpense(
        ownerId: widget.driver.ownerId,
        driver: widget.driver,
        category: _cat,
        amount: int.parse(_amount.text),
        note: _note.text.trim().isEmpty ? null : _note.text.trim(),
        photos: photos,
        date: _date,
      );
      if (!mounted) return;
      showOk(context, widget.by.isManager ? 'Dépense enregistrée' : 'Dépense envoyée pour validation');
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
            CategoryPicker(base: expenseCategories, onChanged: (c) => _cat = c),
            const SizedBox(height: 14),
            AmountField(controller: _amount),
            if (widget.by.canPickPastDates) ...[
              const SizedBox(height: 12),
              DateField(value: _date, onChanged: (d) => setState(() => _date = d)),
            ],
            const SizedBox(height: 12),
            MultiPhotoField(label: 'Photos : reçu, facture, panne…', onChanged: (p) => _photos = p),
            const SizedBox(height: 12),
            TextField(controller: _note, decoration: const InputDecoration(labelText: 'Commentaire (facultatif)'), maxLines: 3),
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
  List<PickedPhoto> _photos = [];
  bool _busy = false;

  Future<void> _submit() async {
    if (_body.text.trim().length < 3) {
      showError(context, 'Décrivez ce qui s\'est passé.');
      return;
    }
    setState(() => _busy = true);
    try {
      final photos = await Api.uploadPhotos(widget.author, 'signalements', _photos);
      await Api.addReport(widget.author, _kind, _body.text.trim(), photos);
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
          MultiPhotoField(label: 'Photos (accident, panne, document…)', onChanged: (p) => _photos = p),
          const SizedBox(height: 20),
          FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Envoi…' : 'Envoyer')),
        ]),
      );
}

/// Dépenses d'un chauffeur, chacune avec sa discussion.
class MyExpensesScreen extends StatelessWidget {
  final Profile driver, viewer;
  const MyExpensesScreen({super.key, required this.driver, required this.viewer});
  @override
  Widget build(BuildContext context) =>
      AsyncList<(List<Map<String, dynamic>>, Map<String, int>, Map<String, String>)>(
        load: () async => (
          await Api.expenses(driverId: driver.id),
          await Api.unreadThreads('expense'),
          await Api.names(),
        ),
        builder: (context, data, reload) {
          final (rows, unread, names) = data;
          return ListView(padding: const EdgeInsets.all(16), children: [
            FilledButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Nouvelle dépense'),
              onPressed: () async {
                final ok = await Navigator.push<bool>(
                    context, MaterialPageRoute(builder: (_) => ExpenseForm(driver: driver, by: viewer)));
                if (ok == true) reload();
              },
            ),
            const SectionTitle('Dépenses'),
            if (rows.isEmpty)
              const EmptyState(icon: Icons.receipt_long_outlined, title: 'Aucune dépense pour l\'instant'),
            ...rows.map((r) {
              final n = unread[r['id']] ?? 0;
              final photos = photosOf(r);
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Tile(
                  borderColor: n > 0 ? context.fc.gold : null,
                  onTap: () async {
                    await openExpenseThread(context, viewer, r, names);
                    reload();
                  },
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text(r['category'] as String, style: const TextStyle(fontWeight: FontWeight.w600))),
                      Text(money(asInt(r['amount'])), style: const TextStyle(fontWeight: FontWeight.w700)),
                    ]),
                    Muted(dateShort(parseDate(r['exp_date'] as String))),
                    if (r['note'] != null) Text(r['note'] as String, style: const TextStyle(fontSize: 13)),
                    const SizedBox(height: 4),
                    Row(children: [
                      StatusChip(r['status'] as String),
                      const Spacer(),
                      if (n > 0) ...[
                        Icon(Icons.chat_bubble, size: 14, color: context.fc.gold),
                        const SizedBox(width: 4),
                        CountDot(n),
                      ] else
                        Muted('Discuter', size: 11),
                    ]),
                    if (photos.isNotEmpty) ...[const SizedBox(height: 6), PhotosView(photos, size: 48)],
                  ]),
                ),
              );
            }),
          ]);
        },
      );
}

/// Signalements de la personne (incidents, doléances, suggestions…), chacun avec sa discussion.
class MyReportsScreen extends StatelessWidget {
  final Profile me;
  final Set<String>? kinds;
  const MyReportsScreen({super.key, required this.me, this.kinds});
  @override
  Widget build(BuildContext context) => AsyncList<(List<Map<String, dynamic>>, Map<String, int>)>(
        load: () async => (await Api.reports(authorId: me.id), await Api.unreadThreads('report')),
        builder: (context, data, reload) {
          final (all, unread) = data;
          final rows = kinds == null ? all : all.where((r) => kinds!.contains(r['kind'])).toList();
          final defaultKind = kinds == null ? 'incident' : kinds!.first;
          return ListView(padding: const EdgeInsets.all(16), children: [
            FilledButton.icon(
              icon: const Icon(Icons.add),
              label: Text(kinds?.length == 1 ? 'Nouvel ${reportKinds[defaultKind]!.toLowerCase()}' : 'Nouveau signalement'),
              onPressed: () async {
                final ok = await Navigator.push<bool>(
                    context, MaterialPageRoute(builder: (_) => ReportForm(author: me, kind: defaultKind)));
                if (ok == true) reload();
              },
            ),
            const SectionTitle('Mes messages'),
            if (rows.isEmpty)
              const EmptyState(
                icon: Icons.forum_outlined,
                title: 'Rien à signaler',
                body: 'Incidents, doléances et suggestions apparaîtront ici, avec les réponses.',
              ),
            ...rows.map((r) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: InkWell(
                    onTap: () async {
                      await openReportThread(context, me, r);
                      reload();
                    },
                    child: ReportTile(
                      r,
                      action: Row(children: [
                        const Spacer(),
                        if ((unread[r['id']] ?? 0) > 0) ...[
                          Icon(Icons.chat_bubble, size: 14, color: context.fc.gold),
                          const SizedBox(width: 4),
                          CountDot(unread[r['id']]!),
                        ] else
                          const Muted('Toucher pour discuter', size: 11),
                      ]),
                    ),
                  ),
                )),
          ]);
        },
      );
}

/// Ouvre la discussion d'une dépense (détail + décisions en haut).
Future<void> openExpenseThread(
    BuildContext context, Profile me, Map<String, dynamic> row, Map<String, String> names) {
  Badges.instance.seen(['expense-item:${row['id']}']);
  return Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => ThreadScreen(
        me: me,
        kind: 'expense',
        ref: row['id'] as String,
        title: 'Dépense · ${row['category']}',
        header: (context, reload) => _ExpenseHeader(me: me, id: row['id'] as String, names: names, onChanged: reload),
      ),
    ),
  );
}

class _ExpenseHeader extends StatelessWidget {
  final Profile me;
  final String id;
  final Map<String, String> names;
  final VoidCallback onChanged;
  const _ExpenseHeader({required this.me, required this.id, required this.names, required this.onChanged});
  @override
  Widget build(BuildContext context) => FetchOnce<Map<String, dynamic>>(
        load: () => sb.from('expenses').select('*, driver:profiles!expenses_driver_id_fkey(full_name, login_id)').eq('id', id).single(),
        builder: (context, r) {
          if (me.isManager) {
            return DecisionTile(me: me, table: 'expenses', row: r, names: names, onChanged: onChanged);
          }
          return Tile(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(r['category'] as String, style: const TextStyle(fontWeight: FontWeight.w600))),
                Text(fcfa(asInt(r['amount'])), style: TextStyle(color: context.fc.gold, fontWeight: FontWeight.w700)),
              ]),
              Muted(dateLong(parseDate(r['exp_date'] as String))),
              if (r['note'] != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(r['note'] as String)),
              const SizedBox(height: 6),
              PhotosView(photosOf(r), size: 64),
              const SizedBox(height: 6),
              StatusChip(r['status'] as String),
              if (r['status'] == 'rejected' && r['reject_reason'] != null)
                Text('Motif : ${r['reject_reason']}', style: TextStyle(color: context.fc.debt, fontSize: 12)),
            ]),
          );
        },
      );
}

/// Ouvre la discussion d'un signalement (détail + état en haut).
Future<void> openReportThread(BuildContext context, Profile me, Map<String, dynamic> row) {
  Badges.instance.seen(['report-item:${row['id']}']);
  return Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => ThreadScreen(
        me: me,
        kind: 'report',
        ref: row['id'] as String,
        title: reportKinds[row['kind']] ?? 'Signalement',
        header: (context, reload) => FetchOnce<Map<String, dynamic>>(
          load: () => sb
              .from('reports')
              .select('*, author:profiles!reports_author_id_fkey(full_name, login_id)')
              .eq('id', row['id'] as String)
              .single(),
          builder: (context, r) {
            Future<void> set(String status) async {
              try {
                await Api.setReportStatus(r['id'] as String, status);
                reload();
              } catch (e) {
                if (context.mounted) showError(context, e);
              }
            }

            return ReportTile(
              r,
              action: me.isTop && r['author_id'] != me.id
                  ? Wrap(alignment: WrapAlignment.end, spacing: 4, children: [
                      if (r['status'] != 'traite')
                        TextButton.icon(
                          icon: const Icon(Icons.check, size: 18),
                          label: const Text('Traité'),
                          onPressed: () => set('traite'),
                        ),
                      if (r['status'] != 'ouvert')
                        TextButton(onPressed: () => set('ouvert'), child: const Text('Laisser ouvert')),
                      if (r['status'] != 'rejete')
                        TextButton(
                          onPressed: () => set('rejete'),
                          child: Text('Rejeter', style: TextStyle(color: context.fc.debt)),
                        ),
                    ])
                  : null,
            );
          },
        ),
      ),
    ),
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
          
        ]),
        PhotosView(photosOf(r), size: 56),
        if (action != null) action!,
      ]),
    );
  }
}
