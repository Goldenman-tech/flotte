import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api.dart';
import '../format.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';

/// « Mes informations » : nom d'utilisateur, téléphone, naissance, carte d'identité, permis.
/// Obligatoire pour un nouveau chauffeur à sa première connexion ([forced]),
/// puis modifiable depuis les Réglages.
class ProfileSetupScreen extends StatefulWidget {
  final Profile me;
  final bool forced;
  final VoidCallback? onDone;
  const ProfileSetupScreen({super.key, required this.me, this.forced = false, this.onDone});
  @override
  State<ProfileSetupScreen> createState() => _ProfileSetupScreenState();
}

class _ProfileSetupScreenState extends State<ProfileSetupScreen> {
  late final _username = TextEditingController(text: widget.me.loginId.toLowerCase());
  late final _phone = TextEditingController(text: widget.me.phone ?? '');
  late final _idNumber = TextEditingController(text: widget.me.idNumber ?? '');
  late DateTime? _birth = widget.me.birthDate;
  PickedPhoto? _idPhoto, _licensePhoto;
  final _form = GlobalKey<FormState>();
  bool _busy = false;

  bool get _isDriver => widget.me.isDriver;
  DateTime get _maxBirth {
    final n = DateTime.now();
    return DateTime(n.year - 18, n.month, n.day);
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    if (_birth == null) {
      showError(context, 'Choisissez votre date de naissance.');
      return;
    }
    if (_idPhoto == null && widget.me.idPhotoPath == null) {
      showError(context, 'Prenez la photo de votre carte d\'identité.');
      return;
    }
    if (_isDriver && _licensePhoto == null && widget.me.licensePhotoPath == null) {
      showError(context, 'Prenez la photo de votre permis de conduire.');
      return;
    }
    setState(() => _busy = true);
    try {
      final wanted = _username.text.trim().toLowerCase();
      if (wanted != widget.me.loginId.toLowerCase()) {
        await Api.changeMyUsername(wanted);
      }
      final idPath = _idPhoto != null ? await Api.uploadPhoto(widget.me, 'identite', _idPhoto!.bytes) : null;
      final licPath =
          _licensePhoto != null ? await Api.uploadPhoto(widget.me, 'identite', _licensePhoto!.bytes) : null;
      await Api.completeMyProfile(
        phone: _phone.text.replaceAll(' ', ''),
        birthDate: _birth!,
        idNumber: _idNumber.text.trim(),
        idPhotoPath: idPath,
        licensePhotoPath: licPath,
      );
      if (!mounted) return;
      showOk(context,
          wanted != widget.me.loginId.toLowerCase() ? 'Enregistré. Connectez-vous désormais avec « $wanted ».' : 'Enregistré');
      if (widget.onDone != null) {
        widget.onDone!();
      } else {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final canRename = !widget.me.isOwner;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mes informations'),
        automaticallyImplyLeading: !widget.forced,
        actions: [if (widget.forced) TextButton(onPressed: Api.signOut, child: const Text('Quitter'))],
      ),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          if (widget.forced)
            Tile(
              child: Row(children: [
                Icon(Icons.badge_outlined, color: fc.gold),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text('Bienvenue ! Complétez vos informations pour commencer à utiliser Flotte.'),
                ),
              ]),
            ),
          if (canRename) ...[
            const SectionTitle('Nom d\'utilisateur'),
            TextFormField(
              controller: _username,
              autocorrect: false,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9._-]')),
                LengthLimitingTextInputFormatter(30),
              ],
              decoration: const InputDecoration(
                labelText: 'Nom d\'utilisateur',
                helperText: 'Pour vous connecter. Lettres, chiffres, point ou tiret.',
                prefixIcon: Icon(Icons.alternate_email),
              ),
              validator: (v) {
                final s = (v ?? '').trim().toLowerCase();
                if (s == widget.me.loginId.toLowerCase()) return null;
                if (!RegExp(r'^[a-z0-9][a-z0-9._-]{2,29}$').hasMatch(s)) return '3 caractères minimum';
                if (RegExp(r'^(chf|adm)-').hasMatch(s)) return 'Ce début de nom est réservé';
                return null;
              },
            ),
          ],
          const SectionTitle('Coordonnées'),
          TextFormField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9 ]'))],
            decoration: const InputDecoration(labelText: 'Téléphone', hintText: '6 90 12 34 56'),
            validator: (v) => RegExp(r'^\d{9}$').hasMatch((v ?? '').replaceAll(' ', '')) ? null : 'Numéro à 9 chiffres',
          ),
          const SizedBox(height: 12),
          DateField(
            label: 'Date de naissance',
            value: _birth ?? DateTime(_maxBirth.year - 12),
            empty: _birth == null,
            firstDate: DateTime(1940),
            lastDate: _maxBirth,
            onChanged: (d) => setState(() => _birth = d),
          ),
          const SectionTitle('Pièces'),
          TextFormField(
            controller: _idNumber,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(labelText: 'Numéro de la carte d\'identité'),
            validator: (v) => (v ?? '').trim().length < 4 ? 'Entrez le numéro de votre carte' : null,
          ),
          const SizedBox(height: 12),
          PhotoField(
            label: widget.me.idPhotoPath != null
                ? 'Carte d\'identité (déjà fournie, toucher pour remplacer)'
                : 'Photo de la carte d\'identité',
            onChanged: (b) => _idPhoto = b,
          ),
          if (widget.me.idPhotoPath != null)
            Align(
              alignment: Alignment.centerLeft,
              child: PhotoButton(widget.me.idPhotoPath, label: 'Voir ma carte d\'identité'),
            ),
          if (_isDriver) ...[
            const SizedBox(height: 10),
            PhotoField(
              label: widget.me.licensePhotoPath != null
                  ? 'Permis (déjà fourni, toucher pour remplacer)'
                  : 'Photo du permis de conduire',
              onChanged: (b) => _licensePhoto = b,
            ),
            if (widget.me.licensePhotoPath != null)
              Align(
                alignment: Alignment.centerLeft,
                child: PhotoButton(widget.me.licensePhotoPath, label: 'Voir mon permis'),
              ),
          ],
          const SizedBox(height: 22),
          FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Envoi…' : 'Enregistrer')),
          const AppFooter(),
        ]),
      ),
    );
  }
}

/// Bloc lecture seule des informations d'identité (vu par l'admin et le propriétaire).
class IdentityCard extends StatelessWidget {
  final Profile m;
  const IdentityCard(this.m, {super.key});
  @override
  Widget build(BuildContext context) {
    if (!m.profileCompleted) {
      return Tile(
        child: Row(children: [
          Icon(Icons.hourglass_empty, color: context.fc.gold),
          const SizedBox(width: 10),
          const Expanded(child: Text('Pas encore rempli. Le chauffeur le fera à sa première connexion.')),
        ]),
      );
    }
    Widget line(String a, String? b) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [Expanded(child: Muted(a, size: 13)), Text(b ?? '—')]),
        );
    return Tile(
      child: Column(children: [
        line('Téléphone', m.phone),
        line('Date de naissance', m.birthDate != null ? dateLong(m.birthDate!) : null),
        line('Carte d\'identité', m.idNumber),
        Row(children: [
          Expanded(child: _Labeled('Carte d\'identité', PhotoButton(m.idPhotoPath))),
          if (m.isDriver) Expanded(child: _Labeled('Permis', PhotoButton(m.licensePhotoPath))),
        ]),
      ]),
    );
  }
}

class _Labeled extends StatelessWidget {
  final String label;
  final Widget child;
  const _Labeled(this.label, this.child);
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: 6),
        Muted(label),
        child,
      ]);
}
