import 'package:game_core/game_core.dart';
import 'package:material_ui/material_ui.dart';

import '../game/format.dart';
import '../game/game_scope.dart';
import 'common.dart';
import 'names.dart';

/// Every town at a glance (ECO-11) and every running timer (PRG-09).
class EmpirePage extends StatelessWidget {
  const EmpirePage({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = GameScope.of(context);
    final game = controller.view;
    final l10n = context.l10n;
    final lang = context.lang;
    final names = Names(l10n, lang, game);
    final theme = Theme.of(context);

    final timers = runningTimers(game, names);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.empireTitle)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(l10n.townsOf('${game.townCount}', '${game.maxTowns}')),
          ),
          for (final town in game.state.towns.values)
            Card(
              margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
              child: InkWell(
                onTap: () {
                  controller.selectTown(town.id);
                  Navigator.pop(context);
                },
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(child: Text(town.name, style: theme.textTheme.titleMedium)),
                          if (game.isCapital(town)) Chip(label: Text(l10n.capitalBadge)),
                        ],
                      ),
                      CostChips(cost: {
                        for (final r in game.content.townResources)
                          if (const {'wood', 'stone', 'iron'}.contains(r) || (town.resources[r] ?? 0) >= 1)
                            r: (town.resources[r] ?? 0).floor(),
                      }),
                      const SizedBox(height: 4),
                      Text(
                        [
                          if (town.outpost) l10n.outpost,
                          if (!town.outpost) ...[
                            l10n.citizensOf('${town.citizens.floor()}', '${game.citizenCap(town).floor()}'),
                            l10n.happiness(game.happiness(town).total.round().toString()),
                          ],
                          if (game.corruption(town) > 0)
                            l10n.corruptionValue((game.corruption(town) * 100).round().toString()),
                        ].join(' · '),
                        style: theme.textTheme.bodySmall,
                      ),
                      if (town.buildQueue.isNotEmpty)
                        Text(
                          '${names.building(town.buildQueue.first.buildingId)} · '
                          '${l10n.finishesIn(formatDuration(town.buildQueue.first.endAt - game.now))}',
                          style: theme.textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          Section(
            title: l10n.empireTimers,
            children: [
              if (timers.isEmpty) Text(l10n.noTimers),
              for (final timer in timers)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  leading: Icon(timer.icon),
                  title: Text(timer.text),
                  trailing: Text(formatDuration(timer.time - game.now)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Every running timer across all towns, soonest first (PRG-09).
List<({int time, String text, IconData icon})> runningTimers(Game game, Names names) {
  final l10n = names.l10n;
  final timers = <({int time, String text, IconData icon})>[];
  for (final town in game.state.towns.values) {
    for (final o in town.buildQueue) {
      timers.add((
        time: o.endAt,
        text: l10n.timerBuild(names.building(o.buildingId), '${o.targetLevel}', town.name),
        icon: Icons.construction,
      ));
    }
    for (final o in town.recruitQueue) {
      timers.add((
        time: o.endAt,
        text: l10n.timerRecruit('${o.count - o.delivered}', names.unit(o.unitId), town.name),
        icon: Icons.groups,
      ));
    }
    for (final o in town.shipQueue) {
      timers.add((
        time: o.endAt,
        text: l10n.timerRecruit('${o.count - o.delivered}', names.ship(o.unitId), town.name),
        icon: Icons.sailing,
      ));
    }
  }
  for (final route in game.state.tradeRoutes) {
    final to = game.state.towns[route.toId];
    timers.add((
      time: route.nextAt,
      text: l10n.routeSummary(names.goods({for (final e in route.goods.entries) e.key: e.value.toDouble()}),
          to?.name ?? '', formatDuration(route.intervalMs)),
      icon: Icons.sync_alt,
    ));
  }
  for (final site in game.state.sites.values) {
    final ends = site.upgradeEndsAt;
    if (ends != null) {
      timers.add((time: ends, text: l10n.timerSite(names.site(site.defId), '${site.level + 1}'), icon: Icons.forest));
    }
  }
  for (final m in game.state.movements) {
    if (m.isPlayers || game.isSpotted(m)) {
      timers.add((
        time: m.arriveAt,
        text: names.movementTitle(m),
        icon: m.isIncomingAttack ? Icons.warning_amber : Icons.directions_walk,
      ));
    }
  }
  timers.sort((a, b) => a.time.compareTo(b.time));
  return timers;
}
