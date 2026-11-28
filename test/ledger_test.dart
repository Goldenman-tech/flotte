import 'package:flotte/ledger.dart';
import 'package:flutter_test/flutter_test.dart';

// Calendrier : mar.-ven. 12 000, sam. 10 000, dim. et lun. repos.
const schedule = {1: 0, 2: 12000, 3: 12000, 4: 12000, 5: 12000, 6: 10000, 7: 0};

// Mardi 1er décembre 2026.
final tue = DateTime(2026, 12, 1);
DateTime day(int offset) => DateTime(2026, 12, 1 + offset);

void main() {
  test('10 000 au lieu de 12 000 crée une dette de 2 000 datée', () {
    final l = computeLedger(
      schedule: schedule,
      start: tue,
      payments: [LedgerPayment(tue, 10000)],
      now: day(1),
    );
    expect(l.openDebt, 2000);
    expect(l.openDebts.single.date, tue);
    expect(l.todayRemaining, 12000);
    expect(l.totalDue, 14000);
  });

  test('14 000 le lendemain rembourse la dette puis le jour', () {
    final l = computeLedger(
      schedule: schedule,
      start: tue,
      payments: [LedgerPayment(tue, 10000), LedgerPayment(day(1), 14000)],
      now: day(1),
    );
    expect(l.openDebt, 0);
    expect(l.debts.single.paidOn, day(1));
    expect(l.todayRemaining, 0);
  });

  test('dette de 4 000 + 15 000 versés : nouvelle dette de 1 000', () {
    final l = computeLedger(
      schedule: schedule,
      start: tue,
      payments: [LedgerPayment(tue, 8000), LedgerPayment(day(1), 15000)],
      now: day(2),
    );
    expect(l.debts.length, 2);
    expect(l.debts[0].left, 0); // la dette de 4 000 est remboursée en premier
    expect(l.debts[1].date, day(1));
    expect(l.debts[1].left, 1000);
  });

  test('dimanche et lundi ne créent pas de dette', () {
    // Samedi 5 déc. payé, puis rien dimanche 6 et lundi 7 ; on regarde mardi 8.
    final l = computeLedger(
      schedule: schedule,
      start: day(4),
      payments: [LedgerPayment(day(4), 10000)],
      now: day(7),
    );
    expect(l.openDebt, 0);
    expect(l.todayTarget, 12000);
  });

  test('versement en trop devient une avance', () {
    final l = computeLedger(
      schedule: schedule,
      start: tue,
      payments: [LedgerPayment(tue, 14000)],
      now: day(1),
    );
    expect(l.advance, 0); // l'avance de 2 000 a été utilisée mercredi
    expect(l.todayRemaining, 10000);
  });

  test('journée sans aucun versement = dette complète', () {
    final l = computeLedger(schedule: schedule, start: tue, payments: const [], now: day(2));
    expect(l.openDebt, 24000);
    expect(l.openDebts.length, 2);
  });
}
