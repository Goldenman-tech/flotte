/// Calcul des dettes d'un chauffeur.
///
/// Règle :
/// 1. Chaque versement rembourse d'abord les dettes, de la plus ancienne à la plus récente.
/// 2. Ce qui reste remplit le versement attendu du jour.
/// 3. S'il manque de l'argent à la fin d'une journée, une dette est créée à cette date.
/// 4. Ce qui dépasse tout ce qui est dû devient une avance, déduite des jours suivants.
/// Un jour à 0 (ex. dimanche) ne crée jamais de dette.
library;

DateTime dayOnly(DateTime d) => DateTime(d.year, d.month, d.day);

class DebtEntry {
  final DateTime date;
  final int amount;
  int left;
  DateTime? paidOn;
  DebtEntry(this.date, this.amount) : left = amount;
  bool get isOpen => left > 0;
}

class LedgerPayment {
  final DateTime date;
  final int amount;
  const LedgerPayment(this.date, this.amount);
}

class LedgerResult {
  final List<DebtEntry> debts;
  final int advance;
  final int todayTarget;
  final int todayRemaining;
  const LedgerResult(this.debts, this.advance, this.todayTarget, this.todayRemaining);

  int get openDebt => debts.fold(0, (a, d) => a + d.left);
  int get totalDue => openDebt + todayRemaining;
  List<DebtEntry> get openDebts => debts.where((d) => d.isOpen).toList();
}

/// [schedule] : jour ISO (1 = lundi ... 7 = dimanche) -> montant attendu.
LedgerResult computeLedger({
  required Map<int, int> schedule,
  required DateTime start,
  required List<LedgerPayment> payments,
  DateTime? now,
}) {
  final today = dayOnly(now ?? DateTime.now());
  final startDay = dayOnly(start);
  final byDay = <DateTime, int>{};
  var first = startDay;
  for (final p in payments) {
    final d = dayOnly(p.date);
    if (d.isAfter(today)) continue;
    byDay[d] = (byDay[d] ?? 0) + p.amount;
    if (d.isBefore(first)) first = d;
  }

  final debts = <DebtEntry>[];
  var advance = 0, todayTarget = 0, todayRemaining = 0;

  for (var d = first; !d.isAfter(today); d = DateTime(d.year, d.month, d.day + 1)) {
    final target = d.isBefore(startDay) ? 0 : (schedule[d.weekday] ?? 0);
    var rest = byDay[d] ?? 0;

    // 1. Les dettes les plus anciennes d'abord
    for (final e in debts) {
      if (rest <= 0) break;
      if (!e.isOpen) continue;
      final pay = rest < e.left ? rest : e.left;
      e.left -= pay;
      rest -= pay;
      if (e.left == 0) e.paidOn = d;
    }

    // 2. L'avance éventuelle, puis le versement du jour
    final useAdvance = advance < target ? advance : target;
    advance -= useAdvance;
    final need = target - useAdvance;
    final pay = rest < need ? rest : need;
    rest -= pay;
    final missing = need - pay;

    // 3. Manque -> dette datée (sauf aujourd'hui : la journée n'est pas finie)
    if (d == today) {
      todayTarget = target;
      todayRemaining = missing;
    } else if (missing > 0) {
      debts.add(DebtEntry(d, missing));
    }

    // 4. Surplus -> avance
    advance += rest;
  }

  return LedgerResult(debts, advance, todayTarget, todayRemaining);
}
