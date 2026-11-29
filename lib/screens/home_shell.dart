import 'package:flutter/material.dart';

import '../models.dart';
import '../updater.dart';
import '../widgets.dart';
import 'driver_screens.dart';
import 'manager_screens.dart';
import 'owner_screens.dart';
import 'papers_screen.dart';
import 'settings_screen.dart';

class _Tab {
  final String label;
  final IconData icon;
  final Widget page;
  const _Tab(this.label, this.icon, this.page);
}

/// Barre d'onglets différente selon le rôle.
class HomeShell extends StatefulWidget {
  final Profile me;
  const HomeShell({super.key, required this.me});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => Updater.checkAndPrompt(context));
  }

  List<_Tab> get _tabs {
    final me = widget.me;
    final settings = _Tab('Réglages', Icons.tune, SettingsScreen(me: me));
    if (me.isDriver) {
      return [
        _Tab('Aujourd\'hui', Icons.today_outlined, TodayScreen(driver: me, viewer: me)),
        _Tab('Dettes', Icons.event_busy_outlined, LedgerScreen(driver: me, viewer: me)),
        _Tab('Signaler', Icons.campaign_outlined, MyReportsScreen(me: me)),
        _Tab('Papiers', Icons.badge_outlined, PapersScreen(member: me, viewer: me)),
        settings,
      ];
    }
    if (me.isAdmin) {
      return [
        _Tab('À valider', Icons.fact_check_outlined, ValidationScreen(me: me)),
        _Tab('Chauffeurs', Icons.groups_outlined, MembersScreen(me: me)),
        settings,
      ];
    }
    return [
      _Tab('Tableau', Icons.space_dashboard_outlined, DashboardScreen(me: me)),
      _Tab('Voitures', Icons.local_taxi_outlined, VehiclesScreen(me: me)),
      _Tab('Équipe', Icons.groups_outlined, MembersScreen(me: me)),
      _Tab('À valider', Icons.fact_check_outlined, ValidationScreen(me: me)),
      settings,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final tabs = _tabs;
    final i = _index.clamp(0, tabs.length - 1);
    return Scaffold(
      appBar: AppBar(
        title: const FlotteLogo(),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(child: Muted('${widget.me.fullName} · ${widget.me.roleLabel}')),
          ),
        ],
      ),
      body: IndexedStack(index: i, children: tabs.map((t) => t.page).toList()),
      bottomNavigationBar: NavigationBar(
        selectedIndex: i,
        onDestinationSelected: (v) => setState(() => _index = v),
        destinations: tabs.map((t) => NavigationDestination(icon: Icon(t.icon), label: t.label)).toList(),
      ),
    );
  }
}
