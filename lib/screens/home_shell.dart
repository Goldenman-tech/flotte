import 'package:flutter/material.dart';

import '../badges.dart';
import '../models.dart';
import '../updater.dart';
import '../widgets.dart';
import 'driver_screens.dart';
import 'extra_screens.dart';
import 'manager_screens.dart';
import 'owner_screens.dart';
import 'papers_screen.dart';
import 'settings_screen.dart';
import 'thread_screen.dart';

class _Tab {
  final String label;
  final IconData icon;
  final Widget page;

  /// Pastille affichée sur l'onglet.
  final String? badge;

  /// Clé « vu » enregistrée quand on ouvre l'onglet.
  final String? seenKey;
  const _Tab(this.label, this.icon, this.page, {this.badge, this.seenKey});
}

/// Barre d'onglets différente selon le rôle, avec les pastilles de notification.
class HomeShell extends StatefulWidget {
  final Profile me;
  const HomeShell({super.key, required this.me});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _index = 0;
  late final List<_Tab> _tabs = _buildTabs();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Badges.instance.start();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Updater.checkAndPrompt(context);
      _markTab(0);
      WeeklyReports.autoGenerate(context, widget.me);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    Badges.instance.stop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      Badges.instance.refresh();
      WeeklyReports.autoGenerate(context, widget.me);
    }
  }

  void _markTab(int i) {
    final k = _tabs[i].seenKey;
    if (k != null) Badges.instance.seen([k]);
  }

  List<_Tab> _buildTabs() {
    final me = widget.me;
    final messages = _Tab('Messages', Icons.chat_bubble_outline, ChatContactsScreen(me: me), badge: 'chat');
    if (me.isDriver) {
      return [
        _Tab('Aujourd\'hui', Icons.today_outlined, TodayScreen(driver: me, viewer: me), badge: 'd_depense'),
        _Tab('Dettes', Icons.event_busy_outlined, LedgerScreen(driver: me, viewer: me)),
        _Tab('Signaler', Icons.campaign_outlined, MyReportsScreen(me: me), badge: 'signaler'),
        _Tab('Papiers', Icons.badge_outlined, PapersScreen(member: me, viewer: me)),
        messages,
      ];
    }
    if (me.isAdmin) {
      return [
        _Tab('À valider', Icons.fact_check_outlined, ValidationScreen(me: me), badge: 'valider'),
        _Tab('Chauffeurs', Icons.groups_outlined, MembersScreen(me: me), badge: 'equipe', seenKey: 'tab:equipe'),
        messages,
      ];
    }
    return [
      _Tab('Tableau', Icons.space_dashboard_outlined, DashboardScreen(me: me), badge: 'tableau', seenKey: 'tab:tableau'),
      _Tab('Voitures', Icons.local_taxi_outlined, VehiclesScreen(me: me), badge: 'voitures', seenKey: 'tab:voitures'),
      _Tab('Équipe', Icons.groups_outlined, MembersScreen(me: me), badge: 'equipe', seenKey: 'tab:equipe'),
      _Tab('À valider', Icons.fact_check_outlined, ValidationScreen(me: me), badge: 'valider'),
      messages,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final me = widget.me;
    Future<void> open(Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    return Scaffold(
      appBar: AppBar(
        title: const FlotteLogo(),
        actions: [
          IconButton(
            tooltip: 'Calendrier',
            icon: const Icon(Icons.calendar_month_outlined),
            onPressed: () => open(CalendarScreen(me: me)),
          ),
          IconButton(
            tooltip: 'Rapports PDF',
            icon: const Icon(Icons.picture_as_pdf_outlined),
            onPressed: () => open(ReportsScreen(me: me)),
          ),
          if (me.isTop)
            IconButton(
              tooltip: 'Journal',
              icon: BadgeIcon(Icons.history, badgeKey: me.isOwner ? 'journal' : null),
              onPressed: () async {
                await open(JournalScreen(me: me));
                if (me.isOwner) Badges.instance.seen(['tab:journal']);
              },
            ),
          IconButton(
            tooltip: 'Réglages',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => open(Scaffold(appBar: AppBar(title: const Text('Réglages')), body: SettingsScreen(me: me))),
          ),
        ],
      ),
      body: Column(children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: Muted('${me.fullName} · ${me.roleLabel}', align: TextAlign.right),
        ),
        Expanded(child: IndexedStack(index: _index, children: _tabs.map((t) => t.page).toList())),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (v) {
          setState(() => _index = v);
          _markTab(v);
          Badges.instance.refresh();
        },
        destinations: _tabs
            .map((t) => NavigationDestination(icon: BadgeIcon(t.icon, badgeKey: t.badge), label: t.label))
            .toList(),
      ),
    );
  }
}
