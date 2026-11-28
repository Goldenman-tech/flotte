import 'package:flutter/material.dart';

import '../api.dart';
import '../theme.dart';
import '../widgets.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _id = TextEditingController();
  final _pw = TextEditingController();
  final _form = GlobalKey<FormState>();
  bool _busy = false, _hide = true;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await Api.signIn(_id.text, _pw.text);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Form(
            key: _form,
            child: ListView(padding: const EdgeInsets.all(24), children: [
              const SizedBox(height: 40),
              const FlotteLogo(big: true),
              const SizedBox(height: 40),
              TextFormField(
                controller: _id,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Nom d\'utilisateur ou identifiant',
                  hintText: 'CHF-0001, votre nom d\'utilisateur ou e-mail',
                  prefixIcon: Icon(Icons.badge_outlined),
                ),
                validator: (v) => (v ?? '').trim().isEmpty ? 'Entrez votre identifiant' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _pw,
                obscureText: _hide,
                decoration: InputDecoration(
                  labelText: 'Mot de passe ou code',
                  prefixIcon: const Icon(Icons.lock_outline),
                  suffixIcon: IconButton(
                    icon: Icon(_hide ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                    onPressed: () => setState(() => _hide = !_hide),
                  ),
                ),
                validator: (v) => (v ?? '').isEmpty ? 'Entrez votre mot de passe' : null,
                onFieldSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _busy ? null : _submit,
                child: _busy
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Entrer'),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () =>
                    Navigator.push(context, MaterialPageRoute(builder: (_) => const ForgotPasswordScreen())),
                child: const Text('Mot de passe oublié'),
              ),
              TextButton(
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const OwnerSignupScreen())),
                child: const Text('Créer un compte propriétaire'),
              ),
              const SizedBox(height: 24),
              const AppFooter(),
            ]),
          ),
        ),
      );
}

class OwnerSignupScreen extends StatefulWidget {
  const OwnerSignupScreen({super.key});
  @override
  State<OwnerSignupScreen> createState() => _OwnerSignupScreenState();
}

class _OwnerSignupScreenState extends State<OwnerSignupScreen> {
  final _name = TextEditingController();
  final _mail = TextEditingController();
  final _pw = TextEditingController();
  final _pw2 = TextEditingController();
  final _form = GlobalKey<FormState>();
  bool _busy = false;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await Api.signUpOwner(_name.text, _mail.text, _pw.text);
      if (!mounted) return;
      if (sb.auth.currentSession == null) {
        // Confirmation d'e-mail activée côté Supabase.
        showOk(context, 'Compte créé. Confirmez votre e-mail, puis connectez-vous.');
      }
      Navigator.pop(context);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Compte propriétaire')),
        body: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.all(20), children: [
            const Muted(
              'Votre e-mail sert à récupérer votre mot de passe à tout moment. '
              'Ensuite, vous créerez vos administrateurs et chauffeurs dans l\'application.',
              size: 13,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Nom complet'),
              validator: (v) => (v ?? '').trim().length < 2 ? 'Entrez votre nom' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _mail,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'E-mail'),
              validator: (v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch((v ?? '').trim()) ? null : 'E-mail invalide',
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _pw,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Mot de passe (8 caractères minimum)'),
              validator: (v) => (v ?? '').length < 8 ? '8 caractères minimum' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _pw2,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Confirmer le mot de passe'),
              validator: (v) => v != _pw.text ? 'Les mots de passe ne correspondent pas' : null,
            ),
            const SizedBox(height: 20),
            FilledButton(onPressed: _busy ? null : _submit, child: const Text('Créer mon compte')),
          ]),
        ),
      );
}

/// Récupération du mot de passe du propriétaire par code reçu par e-mail.
/// Les administrateurs et chauffeurs, eux, demandent une réinitialisation à leur responsable.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});
  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _mail = TextEditingController();
  bool _sent = false, _busy = false;

  Future<void> _send() async {
    if (!_mail.text.contains('@')) {
      showError(context, 'Entrez l\'e-mail de votre compte propriétaire.');
      return;
    }
    setState(() => _busy = true);
    try {
      await Api.sendRecoveryLink(_mail.text);
      setState(() => _sent = true);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Mot de passe oublié')),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          Tile(
            child: Row(children: [
              Icon(Icons.info_outline, color: context.fc.gold),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Chauffeur ou administrateur : demandez à votre propriétaire ou administrateur '
                  'de réinitialiser votre mot de passe.',
                ),
              ),
            ]),
          ),
          const SectionTitle('Propriétaire'),
          TextField(
            controller: _mail,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(labelText: 'E-mail du compte propriétaire'),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _busy ? null : _send,
            child: Text(_sent ? 'Renvoyer le lien' : 'Recevoir un lien par e-mail'),
          ),
          if (_sent) ...[
            const SizedBox(height: 16),
            Tile(
              child: Row(children: [
                Icon(Icons.mark_email_read_outlined, color: context.fc.ok),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'E-mail envoyé. Ouvrez-le sur CE téléphone et touchez le lien : '
                    'Flotte s\'ouvrira pour choisir un nouveau mot de passe.',
                  ),
                ),
              ]),
            ),
          ],
        ]),
      );
}

class ChangePasswordScreen extends StatefulWidget {
  final bool forced;
  final VoidCallback? onDone;
  const ChangePasswordScreen({super.key, this.forced = false, this.onDone});
  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  final _pw = TextEditingController();
  final _pw2 = TextEditingController();
  final _form = GlobalKey<FormState>();
  bool _busy = false;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await Api.changeMyPassword(_pw.text);
      if (!mounted) return;
      showOk(context, 'Mot de passe changé');
      if (widget.onDone != null) {
        widget.onDone!();
      } else {
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Nouveau mot de passe'),
          automaticallyImplyLeading: !widget.forced,
          actions: [
            if (widget.forced) TextButton(onPressed: Api.signOut, child: const Text('Quitter')),
          ],
        ),
        body: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.all(20), children: [
            if (widget.forced)
              const Muted(
                'Pour votre sécurité, choisissez votre propre mot de passe. '
                'Personne d\'autre ne le connaîtra.',
                size: 13,
              ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _pw,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Nouveau mot de passe (6 caractères minimum)'),
              validator: (v) => (v ?? '').length < 6 ? '6 caractères minimum' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _pw2,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Confirmer'),
              validator: (v) => v != _pw.text ? 'Les mots de passe ne correspondent pas' : null,
            ),
            const SizedBox(height: 20),
            FilledButton(onPressed: _busy ? null : _submit, child: const Text('Enregistrer')),
          ]),
        ),
      );
}
