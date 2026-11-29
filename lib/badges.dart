import 'dart:async';

import 'package:flutter/material.dart';

import 'api.dart';

/// Chiffres de notification (nouveaux messages, éléments à valider, nouveautés).
/// Se rafraîchit toutes les 30 secondes et après chaque action.
class Badges extends ChangeNotifier {
  Badges._();
  static final instance = Badges._();

  Map<String, int> counts = {};
  Timer? _timer;

  int of(String key) => counts[key] ?? 0;

  void start() {
    _timer?.cancel();
    refresh();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => refresh());
  }

  void stop() {
    _timer?.cancel();
    counts = {};
  }

  Future<void> refresh() async {
    try {
      counts = await Api.badges();
      notifyListeners();
    } catch (_) {}
  }

  /// Marque comme vu puis rafraîchit les chiffres.
  Future<void> seen(List<String> keys) async {
    try {
      await Api.markSeen(keys);
    } catch (_) {}
    await refresh();
  }
}

/// Icône avec pastille dorée (chiffre).
class BadgeIcon extends StatelessWidget {
  final IconData icon;
  final String? badgeKey;
  final int? count;
  final double size;
  final Color? color;
  const BadgeIcon(this.icon, {super.key, this.badgeKey, this.count, this.size = 24, this.color});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Badges.instance,
        builder: (context, _) {
          final n = count ?? (badgeKey == null ? 0 : Badges.instance.of(badgeKey!));
          final i = Icon(icon, size: size, color: color);
          if (n <= 0) return i;
          return Badge(
            backgroundColor: const Color(0xFFE24B4A),
            textColor: Colors.white,
            label: Text(n > 99 ? '99+' : '$n'),
            child: i,
          );
        },
      );
}

/// Petite pastille rouge avec un chiffre, à placer dans une liste.
class CountDot extends StatelessWidget {
  final int count;
  const CountDot(this.count, {super.key});
  @override
  Widget build(BuildContext context) => count <= 0
      ? const SizedBox.shrink()
      : Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(color: const Color(0xFFE24B4A), borderRadius: BorderRadius.circular(10)),
          child: Text(count > 99 ? '99+' : '$count',
              style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
        );
}
