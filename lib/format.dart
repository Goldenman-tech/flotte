const _days = ['lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi', 'dimanche'];
const _daysShort = ['lun.', 'mar.', 'mer.', 'jeu.', 'ven.', 'sam.', 'dim.'];
const _months = [
  'janvier', 'février', 'mars', 'avril', 'mai', 'juin',
  'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre'
];
const _monthsShort = [
  'janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin',
  'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.'
];

/// 12000 -> "12 000"
String money(num v) {
  final neg = v < 0;
  final s = v.abs().round().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(' ');
    b.write(s[i]);
  }
  return '${neg ? '-' : ''}$b';
}

String fcfa(num v) => '${money(v)} FCFA';

String dayName(int isoWeekday) => _days[isoWeekday - 1];
String dayShort(int isoWeekday) => _daysShort[isoWeekday - 1];
String monthName(int m) => _months[m - 1];

/// "mar. 1 déc."
String dateShort(DateTime d) => '${_daysShort[d.weekday - 1]} ${d.day} ${_monthsShort[d.month - 1]}';

/// "mardi 1 décembre 2026"
String dateLong(DateTime d) => '${_days[d.weekday - 1]} ${d.day} ${_months[d.month - 1]} ${d.year}';

/// Date SQL "2026-12-01"
String sqlDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime parseDate(String s) {
  final p = s.substring(0, 10).split('-').map(int.parse).toList();
  return DateTime(p[0], p[1], p[2]);
}

String timeOf(String iso) {
  final d = DateTime.parse(iso).toLocal();
  return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

const paymentMethods = {
  'especes': 'Espèces',
  'orange_money': 'Orange Money',
  'mtn_momo': 'MTN MoMo',
};

const expenseCategories = [
  'Carburant',
  'Lavage',
  'Réparation',
  'Pièce détachée',
  'Pneu',
  'Police / amende',
  'Stationnement',
  'Autre',
];

const costCategories = [
  'Achat de la voiture',
  'Vignette',
  'Carte grise',
  'Carte bleue',
  'Assurance',
  'Visite technique',
  'Licence / stationnement',
  'Peinture et équipement taxi',
  'Dépannage',
  'Démarrage de l\'activité',
  'Entretien',
  'Autre',
];

const reportKinds = {
  'incident': 'Incident',
  'doleance': 'Doléance',
  'suggestion': 'Suggestion',
  'commentaire': 'Commentaire',
};
