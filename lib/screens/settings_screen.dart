import 'package:flutter/material.dart';

import '../api.dart';
import '../models.dart';
import '../theme.dart';
import '../updater.dart';
import '../widgets.dart';
import 'auth_screens.dart';
import 'profile_setup.dart';

class SettingsScreen extends StatelessWidget {
  final Profile me;
  const SettingsScreen({super.key, required this.me});

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final tc = ThemeController.instance;
    const labels = {
      ThemeChoice.auto: ('Automatique', 'Suit le réglage du téléphone', Icons.brightness_auto_outlined),
      ThemeChoice.hour: ('Selon l\'heure', 'Jour de 6 h à 18 h, nuit ensuite', Icons.schedule_outlined),
      ThemeChoice.day: ('Jour', 'Blanc et or', Icons.wb_sunny_outlined),
      ThemeChoice.night: ('Nuit', 'Carbone et or', Icons.dark_mode_outlined),
    };
    return ListView(padding: const EdgeInsets.all(16), children: [
      Tile(
        child: Row(children: [
          Avatar(me.initials),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(me.fullName, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
              Muted(me.roleLabel),
              SelectableText('Identifiant : ${me.loginId}', style: TextStyle(color: fc.gold, fontSize: 13)),
            ]),
          ),
        ]),
      ),
      const SectionTitle('Affichage'),
      ListenableBuilder(
        listenable: tc,
        builder: (context, _) => Tile(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(children: [
            for (final e in labels.entries)
              ListTile(
                leading: Icon(e.value.$3, color: tc.choice == e.key ? fc.gold : fc.muted),
                title: Text(e.value.$1),
                subtitle: Text(e.value.$2, style: TextStyle(color: fc.muted, fontSize: 12)),
                trailing: tc.choice == e.key ? Icon(Icons.check_circle, color: fc.gold) : null,
                onTap: () => tc.set(e.key),
              ),
          ]),
        ),
      ),
      if (me.isOwner) ...[
        const SectionTitle('Droits du super administrateur'),
        Tile(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: FetchOnce<bool>(
            load: () => Api.saCanEditPast(me.ownerId),
            builder: (context, initial) {
              var value = initial;
              return StatefulBuilder(
                builder: (context, setLocal) => SwitchListTile(
                  value: value,
                  title: const Text('Corriger les versements et dépenses passés'),
                  subtitle: Text('Toutes les corrections restent visibles dans le journal.',
                      style: TextStyle(color: fc.muted, fontSize: 12)),
                  onChanged: (v) async {
                    setLocal(() => value = v);
                    try {
                      await Api.setSaCanEditPast(me.ownerId, v);
                    } catch (e) {
                      setLocal(() => value = !v);
                      if (context.mounted) showError(context, e);
                    }
                  },
                ),
              );
            },
          ),
        ),
      ],
      const SectionTitle('Compte'),
      if (me.isDriver) ...[
        OutlinedButton.icon(
          icon: const Icon(Icons.badge_outlined),
          label: const Text('Mes informations et nom d\'utilisateur'),
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ProfileSetupScreen(me: me))),
        ),
        const SizedBox(height: 8),
      ],
      OutlinedButton.icon(
        icon: const Icon(Icons.password_outlined),
        label: const Text('Changer mon mot de passe'),
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ChangePasswordScreen())),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        icon: const Icon(Icons.system_update_outlined),
        label: const Text('Rechercher une mise à jour'),
        onPressed: () => Updater.checkAndPrompt(context, manual: true),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(foregroundColor: fc.debt, side: BorderSide(color: fc.debt.withValues(alpha: 0.6))),
        icon: const Icon(Icons.logout),
        label: const Text('Se déconnecter'),
        onPressed: Api.signOut,
      ),
      const SizedBox(height: 12),
      const AppFooter(),
    ]);
  }
}
