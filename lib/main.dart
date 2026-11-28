import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'api.dart';
import 'config.dart';
import 'models.dart';
import 'screens/auth_screens.dart';
import 'screens/home_shell.dart';
import 'screens/profile_setup.dart';
import 'theme.dart';
import 'widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ThemeController.instance.load();
  if (Config.isConfigured) {
    await Supabase.initialize(url: Config.supabaseUrl, anonKey: Config.supabaseAnonKey);
  }
  runApp(const FlotteApp());
}

class FlotteApp extends StatelessWidget {
  const FlotteApp({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: ThemeController.instance,
        builder: (_, __) => MaterialApp(
          title: 'Flotte',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(Brightness.light),
          darkTheme: buildTheme(Brightness.dark),
          themeMode: ThemeController.instance.mode,
          locale: const Locale('fr'),
          supportedLocales: const [Locale('fr')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Config.isConfigured ? const AuthGate() : const _NotConfigured(),
        ),
      );
}

/// Choisit l'écran selon la connexion : connexion, changement de mot de passe, ou accueil.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});
  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  late final StreamSubscription<AuthState> _sub;
  Future<Profile?>? _profile;
  bool _recovery = false;

  @override
  void initState() {
    super.initState();
    _profile = _fetch();
    _sub = sb.auth.onAuthStateChange.listen((s) {
      if (s.event == AuthChangeEvent.passwordRecovery) {
        // Lien « mot de passe oublié » touché : choisir un nouveau mot de passe.
        if (mounted) setState(() => _recovery = true);
        return;
      }
      if (s.event == AuthChangeEvent.signedIn ||
          s.event == AuthChangeEvent.signedOut ||
          s.event == AuthChangeEvent.userUpdated) {
        _load();
      }
    });
  }

  Future<Profile?>? _fetch() => sb.auth.currentSession == null ? null : Api.myProfile();

  void _load() {
    if (mounted) setState(() => _profile = _fetch());
  }

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_recovery && sb.auth.currentSession != null) {
      return ChangePasswordScreen(
        forced: true,
        onDone: () {
          _recovery = false;
          _load();
        },
      );
    }
    if (_profile == null) return const LoginScreen();
    return FutureBuilder<Profile?>(
      future: _profile,
      builder: (context, s) {
        if (s.connectionState != ConnectionState.done) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        final p = s.data;
        if (s.hasError || p == null || !p.active) {
          return _Blocked(
            message: s.hasError
                ? errorText(s.error!)
                : p == null
                    ? 'Compte introuvable.'
                    : 'Votre compte est suspendu. Contactez votre propriétaire ou administrateur.',
            onRetry: _load,
          );
        }
        if (p.mustChangePassword) return ChangePasswordScreen(forced: true, onDone: _load);
        if (p.isDriver && !p.profileCompleted) return ProfileSetupScreen(me: p, forced: true, onDone: _load);
        return HomeShell(me: p);
      },
    );
  }
}

class _Blocked extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const _Blocked({required this.message, required this.onRetry});
  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              const FlotteLogo(big: true),
              const SizedBox(height: 24),
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 24),
              OutlinedButton(onPressed: onRetry, child: const Text('Réessayer')),
              const SizedBox(height: 8),
              TextButton(onPressed: Api.signOut, child: const Text('Se déconnecter')),
              const Spacer(),
              const AppFooter(),
            ]),
          ),
        ),
      );
}

class _NotConfigured extends StatelessWidget {
  const _NotConfigured();
  @override
  Widget build(BuildContext context) => const Scaffold(
        body: SafeArea(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              FlotteLogo(big: true),
              SizedBox(height: 24),
              Text(
                'Cette version n\'est pas reliée au serveur.\n'
                'Ajoutez SUPABASE_URL et SUPABASE_ANON_KEY dans les secrets GitHub, puis recompilez.',
                textAlign: TextAlign.center,
              ),
              Spacer(),
              AppFooter(),
            ]),
          ),
        ),
      );
}
