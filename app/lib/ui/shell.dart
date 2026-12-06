import 'package:material_ui/material_ui.dart';

import '../game/game_controller.dart';
import '../game/game_scope.dart';
import 'army_tab.dart';
import 'common.dart';
import 'map_tab.dart';
import 'more_tab.dart';
import 'names.dart';
import 'research_tab.dart';
import 'resource_bar.dart';
import 'town_tab.dart';

/// The main screen of an open world: resource bar, five tabs, bottom navigation (ART-07).
class GameShell extends StatefulWidget {
  const GameShell({super.key});

  @override
  State<GameShell> createState() => _GameShellState();
}

class _GameShellState extends State<GameShell> {
  int _tab = 0;
  bool _showingAway = false;

  @override
  Widget build(BuildContext context) {
    final controller = GameScope.of(context);
    final game = controller.view;
    final l10n = context.l10n;
    final names = Names(l10n, context.lang, game);
    controller.describeEvent = (event, view) => Names(l10n, names.lang, view).notification(event);

    if (controller.pendingAway != null && !_showingAway) {
      _showingAway = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _showAway(context, controller));
    }

    final alerts = game.incomingAttacks.length + game.unreadReports;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const ResourceBar(),
            Expanded(
              child: IndexedStack(
                index: _tab,
                children: [
                  TownTab(active: _tab == 0),
                  MapTab(active: _tab == 1),
                  const ArmyTab(),
                  const ResearchTab(),
                  const MoreTab(),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: [
          NavigationDestination(icon: const Icon(Icons.castle), label: l10n.tabTown),
          NavigationDestination(icon: const Icon(Icons.map), label: l10n.tabMap),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: alerts > 0,
              label: Text('$alerts'),
              backgroundColor: game.incomingAttacks.isNotEmpty ? Theme.of(context).colorScheme.error : null,
              child: const Icon(Icons.shield),
            ),
            label: l10n.tabArmy,
          ),
          NavigationDestination(icon: const Icon(Icons.science), label: l10n.tabResearch),
          NavigationDestination(icon: const Icon(Icons.menu), label: l10n.tabMore),
        ],
      ),
    );
  }

  Future<void> _showAway(BuildContext context, GameController controller) async {
    final summary = controller.takeAwaySummary();
    if (summary == null || !context.mounted) {
      _showingAway = false;
      return;
    }
    final l10n = context.l10n;
    final names = Names(l10n, context.lang, controller.view);
    final lines = [
      for (final b in summary.buildings) l10n.awayBuilding(names.building(b.buildingId), '${b.level}'),
      for (final e in summary.units.entries) l10n.awayUnits('${e.value}', names.unit(e.key)),
      if (summary.newReports > 0) l10n.awayReports('${summary.newReports}'),
    ];
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.awayTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (lines.isEmpty) Text(l10n.awayNothing),
            for (final line in lines)
              Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Text('• $line')),
          ],
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(context), child: Text(l10n.ok))],
      ),
    );
    _showingAway = false;
  }
}
