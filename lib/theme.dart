import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Palette Carbone & Or.
class Gold {
  static const gold = Color(0xFFD4AF37); // or (mode nuit)
  static const goldDay = Color(0xFFC9A227); // or des boutons (mode jour)
  static const goldText = Color(0xFF8A6D1A); // or foncé lisible au soleil
  static const onGold = Color(0xFF2A1F00);

  static const nightBg = Color(0xFF0E0E0E);
  static const nightSurface = Color(0xFF171612);
  static const nightBorder = Color(0xFF2E2A1E);

  static const dayBg = Color(0xFFFFFFFF);
  static const daySurface = Color(0xFFFBF8EF);
  static const dayBorder = Color(0xFFE6DFC8);
}

/// Couleurs de sens (dette, à jour, texte discret) selon le mode.
@immutable
class FlotteColors extends ThemeExtension<FlotteColors> {
  final Color gold, debt, ok, muted, border, surface;
  const FlotteColors({
    required this.gold,
    required this.debt,
    required this.ok,
    required this.muted,
    required this.border,
    required this.surface,
  });

  static const night = FlotteColors(
    gold: Gold.gold,
    debt: Color(0xFFF09595),
    ok: Color(0xFF97C459),
    muted: Color(0xFF9A988F),
    border: Gold.nightBorder,
    surface: Gold.nightSurface,
  );
  static const day = FlotteColors(
    gold: Gold.goldText,
    debt: Color(0xFFA32D2D),
    ok: Color(0xFF3B6D11),
    muted: Color(0xFF6B6A64),
    border: Gold.dayBorder,
    surface: Gold.daySurface,
  );

  @override
  FlotteColors copyWith({Color? gold, Color? debt, Color? ok, Color? muted, Color? border, Color? surface}) =>
      FlotteColors(
        gold: gold ?? this.gold,
        debt: debt ?? this.debt,
        ok: ok ?? this.ok,
        muted: muted ?? this.muted,
        border: border ?? this.border,
        surface: surface ?? this.surface,
      );

  @override
  FlotteColors lerp(ThemeExtension<FlotteColors>? other, double t) {
    if (other is! FlotteColors) return this;
    return FlotteColors(
      gold: Color.lerp(gold, other.gold, t)!,
      debt: Color.lerp(debt, other.debt, t)!,
      ok: Color.lerp(ok, other.ok, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      border: Color.lerp(border, other.border, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
    );
  }
}

extension FlotteContext on BuildContext {
  FlotteColors get fc => Theme.of(this).extension<FlotteColors>()!;
}

ThemeData buildTheme(Brightness b) {
  final night = b == Brightness.dark;
  final fc = night ? FlotteColors.night : FlotteColors.day;
  final bg = night ? Gold.nightBg : Gold.dayBg;
  final fg = night ? const Color(0xFFF1EFE8) : const Color(0xFF1A1A1A);
  final buttonGold = night ? Gold.gold : Gold.goldDay;

  final scheme = ColorScheme.fromSeed(seedColor: Gold.gold, brightness: b).copyWith(
    primary: buttonGold,
    onPrimary: Gold.onGold,
    secondary: fc.gold,
    surface: bg,
    onSurface: fg,
    error: fc.debt,
    outline: fc.border,
    surfaceContainerHighest: fc.surface,
  );

  final radius = BorderRadius.circular(12);
  return ThemeData(
    useMaterial3: true,
    brightness: b,
    colorScheme: scheme,
    scaffoldBackgroundColor: bg,
    extensions: [fc],
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      foregroundColor: fg,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(color: fg, fontSize: 18, fontWeight: FontWeight.w600),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: buttonGold,
        foregroundColor: Gold.onGold,
        minimumSize: const Size.fromHeight(50),
        shape: RoundedRectangleBorder(borderRadius: radius),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: fc.gold,
        side: BorderSide(color: fc.gold.withValues(alpha: 0.6)),
        minimumSize: const Size.fromHeight(46),
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: fc.gold)),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: fc.surface,
      border: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: fc.border)),
      enabledBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: fc.border)),
      focusedBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: buttonGold, width: 1.5)),
      labelStyle: TextStyle(color: fc.muted),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: night ? Gold.nightSurface : Gold.daySurface,
      indicatorColor: buttonGold.withValues(alpha: 0.25),
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(color: s.contains(WidgetState.selected) ? fc.gold : fc.muted),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(fontSize: 12, color: s.contains(WidgetState.selected) ? fc.gold : fc.muted),
      ),
    ),
    dividerColor: fc.border,
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}

/// Choix du mode : automatique (téléphone), selon l'heure, jour, nuit.
enum ThemeChoice { auto, hour, day, night }

class ThemeController extends ChangeNotifier {
  ThemeController._();
  static final instance = ThemeController._();

  ThemeChoice choice = ThemeChoice.auto;
  Timer? _timer;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    choice = ThemeChoice.values[(p.getInt('theme') ?? 0).clamp(0, ThemeChoice.values.length - 1)];
    _timer = Timer.periodic(const Duration(minutes: 5), (_) {
      if (choice == ThemeChoice.hour) notifyListeners();
    });
  }

  Future<void> set(ThemeChoice c) async {
    choice = c;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setInt('theme', c.index);
  }

  ThemeMode get mode {
    switch (choice) {
      case ThemeChoice.auto:
        return ThemeMode.system;
      case ThemeChoice.day:
        return ThemeMode.light;
      case ThemeChoice.night:
        return ThemeMode.dark;
      case ThemeChoice.hour:
        final h = DateTime.now().hour;
        return (h >= 6 && h < 18) ? ThemeMode.light : ThemeMode.dark;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
