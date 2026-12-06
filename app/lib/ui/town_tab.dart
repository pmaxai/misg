import 'dart:math' as math;

import 'package:flame/game.dart' hide Game;
import 'package:game_core/game_core.dart';
import 'package:material_ui/material_ui.dart';

import '../flame/town_game.dart';
import '../game/format.dart';
import '../game/game_scope.dart';
import 'common.dart';
import 'empire_page.dart';
import 'names.dart';
import 'trade_sections.dart';

/// The town: isometric view, construction, citizens, sites and buildings.
class TownTab extends StatefulWidget {
  const TownTab({super.key, required this.active});

  final bool active;

  @override
  State<TownTab> createState() => _TownTabState();
}

class _TownTabState extends State<TownTab> {
  TownViewGame? _game;

  @override
  void didUpdateWidget(TownTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    final game = _game;
    if (game != null && oldWidget.active != widget.active) {
      widget.active ? game.resumeEngine() : game.pauseEngine();
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = GameScope.of(context);
    final view = controller.view;
    final town = controller.town;
    final names = Names(context.l10n, context.lang, view);
    final game = _game ??= TownViewGame(
      art: GameScope.artOf(context),
      view: view,
      townId: town.id,
      onTapBuilding: (id) => showBuildingSheet(context, id),
    );
    game
      ..view = view
      ..townId = town.id
      ..names = {for (final b in view.content.buildings.keys) b: names.building(b)};

    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        _TownHeader(townName: town.name),
        SizedBox(
          height: 220,
          child: Semantics(
            label: context.l10n.buildings,
            child: GestureDetector(
              onTapUp: (details) => game.tapAt(details.localPosition),
              child: GameWidget(game: game),
            ),
          ),
        ),
        if (!town.outpost) const _FirstStepsSection(),
        const _ConstructionSection(),
        if (town.outpost) const _OutpostSection() else ...[
          const _CitizensSection(),
          const _SitesSection(),
        ],
        if (town.level('market') > 0) const MarketSection(),
        if (town.level('market') > 0 || view.routesFrom(town).isNotEmpty) const TradeRoutesSection(),
        const _BuildingsSection(),
      ],
    );
  }
}

class _TownHeader extends StatelessWidget {
  const _TownHeader({required this.townName});

  final String townName;

  @override
  Widget build(BuildContext context) {
    final controller = GameScope.of(context);
    final game = controller.view;
    final town = controller.town;
    final happiness = game.happiness(town);
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final towns = game.state.towns.values.toList();
    final corruption = game.corruption(town);
    final threat = game.pirateThreat()[town.id];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(townName, style: theme.textTheme.titleLarge, overflow: TextOverflow.ellipsis),
                    ),
                    if (game.isCapital(town) && towns.length > 1) ...[
                      const SizedBox(width: 6),
                      Icon(Icons.star, size: 16, color: theme.colorScheme.primary, semanticLabel: l10n.capitalBadge),
                    ],
                  ],
                ),
                Text(
                  [
                    if (town.outpost) l10n.outpost,
                    if (!town.outpost) ...[
                      l10n.happiness(happiness.total.round().toString()),
                      l10n.growthPerHour(formatRate(town.growthPerHour, context.lang)),
                    ],
                    if (corruption > 0) l10n.corruptionValue((corruption * 100).round().toString()),
                  ].join(' · '),
                  style: theme.textTheme.bodySmall,
                ),
                if (threat != null)
                  Text(
                    l10n.pirateThreat(threat.perDay.toStringAsFixed(1)),
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error),
                  ),
              ],
            ),
          ),
          if (towns.length > 1)
            PopupMenuButton<String>(
              tooltip: l10n.switchTown,
              icon: const Icon(Icons.swap_vert),
              onSelected: controller.selectTown,
              itemBuilder: (_) => [
                for (final t in towns) PopupMenuItem(value: t.id, child: Text(t.name)),
              ],
            ),
          IconButton(
            tooltip: l10n.empireTitle,
            icon: const Icon(Icons.dashboard),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const EmpirePage())),
          ),
          IconButton(
            tooltip: l10n.renameTown,
            icon: const Icon(Icons.edit),
            onPressed: () => _rename(context, townName),
          ),
        ],
      ),
    );
  }

  Future<void> _rename(BuildContext context, String current) async {
    final controller = GameScope.read(context);
    final text = TextEditingController(text: current);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.renameTown),
        content: TextField(
          controller: text,
          autofocus: true,
          maxLength: 24,
          decoration: InputDecoration(labelText: context.l10n.townName),
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(context.l10n.cancel)),
          FilledButton(onPressed: () => Navigator.pop(context, text.text), child: Text(context.l10n.save)),
        ],
      ),
    );
    text.dispose();
    if (name != null && context.mounted) {
      reportResult(context, controller.run((t) => RenameTownCommand(t, controller.town.id, name)));
    }
  }
}

/// What an outpost yields (SEA-05).
class _OutpostSection extends StatelessWidget {
  const _OutpostSection();

  @override
  Widget build(BuildContext context) {
    final controller = GameScope.of(context);
    final game = controller.view;
    final town = controller.town;
    final l10n = context.l10n;
    final names = Names(l10n, context.lang, game);
    return Section(
      title: l10n.outpost,
      children: [
        Text(l10n.outpostBody(formatAmount(game.balance.outpostProductionPerSitePerHour * game.state.speed, context.lang))),
        if (names.islandInfo(town.regionId) case final info?) Text(info, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

/// A short guided list of first goals (PRG-01, basic version for M1).
class _FirstStepsSection extends StatelessWidget {
  const _FirstStepsSection();

  @override
  Widget build(BuildContext context) {
    final controller = GameScope.of(context);
    final game = controller.view;
    final town = controller.town;
    final l10n = context.l10n;
    final reports = game.state.reports;
    final forest = game.sitesOf(town).where((s) => s.defId == 'forest').map((s) => s.id).toSet();
    bool trained(String unit) =>
        (town.units[unit] ?? 0) > 0 ||
        town.recruitQueue.any((o) => o.unitId == unit) ||
        game.state.movements.any((m) => m.isPlayers && (m.units[unit] ?? 0) > 0) ||
        reports.any((r) => r.kind == ReportKind.raid);
    final steps = [
      (l10n.stepWorkers, town.workers.keys.any(forest.contains)),
      (l10n.stepTownHall, town.level('town_hall') >= 2),
      (l10n.stepScholars, town.scholars > 0),
      (l10n.stepBarracks, town.level('barracks') >= 1),
      (l10n.stepTrain, trained('spearman')),
      (l10n.stepScout, reports.any((r) => r.kind == ReportKind.scout)),
      (l10n.stepRaid, reports.any((r) => r.kind == ReportKind.raid)),
    ];
    final done = steps.where((s) => s.$2).length;
    if (done == steps.length) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    return Section(
      title: l10n.firstSteps,
      trailing: Text(l10n.stepsDone('$done', '${steps.length}'), style: theme.textTheme.bodySmall),
      children: [
        for (final (text, ok) in steps)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                Icon(ok ? Icons.check_circle : Icons.radio_button_unchecked,
                    size: 18, color: ok ? Colors.green.shade700 : theme.colorScheme.outline),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    text,
                    style: ok ? theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.outline) : null,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _ConstructionSection extends StatelessWidget {
  const _ConstructionSection();

  @override
  Widget build(BuildContext context) {
    final controller = GameScope.of(context);
    final game = controller.view;
    final town = controller.town;
    final names = Names(context.l10n, context.lang, game);
    final order = town.buildQueue.isEmpty ? null : town.buildQueue.first;
    return Section(
      title: context.l10n.construction,
      children: [
        if (order == null)
          Text(context.l10n.nothingBuilding)
        else ...[
          Row(
            children: [
              Expanded(
                child: Text('${names.building(order.buildingId)} · ${context.l10n.levelValue('${order.targetLevel}')}'),
              ),
              TextButton(
                onPressed: () => reportResult(context, controller.run((t) => CancelBuildCommand(t, town.id))),
                child: Text(context.l10n.cancel),
              ),
            ],
          ),
          TimeProgress(start: order.startAt, end: order.endAt, now: game.now),
          Text(context.l10n.finishesIn(formatDuration(order.endAt - game.now))),
        ],
      ],
    );
  }
}

class _CitizensSection extends StatelessWidget {
  const _CitizensSection();

  @override
  Widget build(BuildContext context) {
    final controller = GameScope.of(context);
    final game = controller.view;
    final town = controller.town;
    final l10n = context.l10n;
    final h = game.happiness(town);
    final scholarCap = game.scholarCap(town);
    final free = town.idleCitizens;
    return Section(
      title: l10n.citizens,
      children: [
        Text(l10n.citizensOf('${town.citizens.floor()}', '${game.citizenCap(town).floor()}')),
        Text(l10n.idleCitizens('$free')),
        const SizedBox(height: 4),
        Text(
          l10n.happinessBreakdown(
            h.base.round().toString(),
            h.population.round().toString(),
            h.buildings.round().toString(),
            h.tavern.round().toString(),
            h.research.round().toString(),
            h.corruption.round().toString(),
          ),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (town.level('tavern') > 0 && !town.wineServed)
          Text(l10n.tavernNoWine, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        const Divider(),
        Text(l10n.scholars, style: Theme.of(context).textTheme.titleSmall),
        if (scholarCap == 0)
          Text(l10n.noAcademy)
        else
          Row(
            children: [
              Expanded(child: Text(l10n.scholarsOf('${town.scholars}', '$scholarCap'))),
              CountPicker(
                value: town.scholars,
                max: math.min(scholarCap, town.scholars + free),
                onChanged: (v) => reportResult(context, controller.run((t) => SetScholarsCommand(t, town.id, v))),
              ),
            ],
          ),
      ],
    );
  }
}

class _SitesSection extends StatelessWidget {
  const _SitesSection();

  @override
  Widget build(BuildContext context) {
    final controller = GameScope.of(context);
    final game = controller.view;
    final town = controller.town;
    final names = Names(context.l10n, context.lang, game);
    final l10n = context.l10n;
    final sites = game.sitesOf(town)..sort((a, b) => a.defId.compareTo(b.defId));
    return Section(
      title: l10n.resourceSites,
      children: [
        for (final site in sites) ...[
          Builder(builder: (context) {
            final def = game.content.site(site.defId);
            final mine = town.workers[site.id] ?? 0;
            final max = game.maxWorkers(site.id);
            final others = game.workersAt(site.id, exceptTown: town.id);
            final limit = math.min(max - others, mine + town.idleCitizens);
            final needed = def.woodFor(site.level + 1);
            final wood = (town.resources['wood'] ?? 0).floor();
            final give = math.min(needed - site.donated.floor(), wood);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(resourceIcon(def.resource), size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(l10n.siteLevel(names.site(site.defId), '${site.level}'),
                              style: Theme.of(context).textTheme.titleSmall),
                          Text(
                            '${l10n.workersOf('$mine', '$max')} · '
                            '${l10n.productionValue(formatRate(mine * def.productionPerWorkerPerHour * game.state.speed, context.lang))}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: CountPicker(
                    value: mine,
                    max: math.max(mine, limit),
                    onChanged: (v) =>
                        reportResult(context, controller.run((t) => SetWorkersCommand(t, town.id, site.id, v))),
                  ),
                ),
                if (site.upgradeEndsAt != null)
                  Text(l10n.siteUpgrading('${site.level + 1}', formatDuration(site.upgradeEndsAt! - game.now)))
                else if (site.level >= def.maxLevel)
                  Text(l10n.siteMaxLevel)
                else
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          l10n.donateProgress(
                            formatAmount(site.donated, context.lang),
                            formatAmount(needed, context.lang),
                            '${site.level + 1}',
                          ),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      TextButton(
                        onPressed: give > 0
                            ? () => reportResult(
                                context, controller.run((t) => DonateCommand(t, town.id, site.id, give)))
                            : null,
                        child: Text(l10n.donateAmount(formatAmount(math.max(0, give), context.lang))),
                      ),
                    ],
                  ),
                const Divider(),
              ],
            );
          }),
        ],
      ],
    );
  }
}

class _BuildingsSection extends StatelessWidget {
  const _BuildingsSection();

  @override
  Widget build(BuildContext context) {
    final controller = GameScope.of(context);
    final game = controller.view;
    final town = controller.town;
    final names = Names(context.l10n, context.lang, game);
    final l10n = context.l10n;
    return Section(
      title: l10n.buildings,
      children: [
        for (final def in game.content.buildingsBySlot)
          if (game.placementAllowed(town, def))
            ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(names.building(def.id)),
            subtitle: Text(town.level(def.id) == 0 ? l10n.notBuilt : l10n.levelValue('${town.level(def.id)}')),
            trailing: IconButton(
              tooltip: town.level(def.id) == 0 ? l10n.buildFirst : l10n.upgradeTo('${town.level(def.id) + 1}'),
              icon: const Icon(Icons.upgrade),
              onPressed: game.checkBuild(town, def.id) == null
                  ? () => reportResult(context, controller.run((t) => BuildCommand(t, town.id, def.id)))
                  : null,
            ),
            onTap: () => showBuildingSheet(context, def.id),
          ),
      ],
    );
  }
}

/// Details and the upgrade button for one building (two taps from the town).
Future<void> showBuildingSheet(BuildContext context, String buildingId) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _BuildingSheet(buildingId: buildingId),
    );

class _BuildingSheet extends StatelessWidget {
  const _BuildingSheet({required this.buildingId});

  final String buildingId;

  String _effect(BuildContext context, Game game, Town town, BuildingDef def, int level) {
    final l10n = context.l10n;
    final lang = context.lang;
    return switch (def.id) {
      'town_hall' => l10n.effectCitizens(formatAmount(def.effect(BuildingEffects.citizenCap, level), lang)),
      'warehouse' => l10n.effectStorage(formatAmount(def.effect(BuildingEffects.storage, level), lang)),
      'academy' => l10n.effectScholars(formatAmount(def.effect(BuildingEffects.scholarCap, level), lang)),
      'wall' => l10n.effectWall((def.effect(BuildingEffects.defense, level) * 100).round().toString()),
      'chapel' => l10n.effectHappiness(def.effect(BuildingEffects.happiness, level).round().toString()),
      'barracks' => l10n.effectRecruit(((1 - def.effect(BuildingEffects.recruitTime, level, fallback: 1)) * 100)
          .round()
          .toString()),
      'palace' => l10n.effectTowns((1 + def.effect(BuildingEffects.townSlots, level)).round().toString()),
      'governor' => l10n.effectCorruption((def.effect(BuildingEffects.corruptionReduction, level) * 100).round().toString()),
      'tavern' => l10n.effectTavern(
          def.effect(BuildingEffects.tavernHappiness, level).round().toString(),
          formatAmount(def.effect(BuildingEffects.winePerHour, level), lang),
        ),
      'shipyard' => l10n.effectShipyard(
          ((1 - def.effect(BuildingEffects.shipbuildTime, level, fallback: 1)) * 100).round().toString()),
      'port' => l10n.effectPort,
      'market' => l10n.effectMarket(
          formatAmount(def.effect(BuildingEffects.tradeCapacity, level), lang),
          formatAmount(def.effect(BuildingEffects.tradeRoutes, level), lang),
        ),
      'watchtower' => l10n.effectWatchtower(
          (game.balance.raidWarningHours + def.effect(BuildingEffects.warningHours, level)).toStringAsFixed(1),
          formatAmount(def.effect(BuildingEffects.revealBonus, level), lang),
        ),
      _ => '',
    };
  }

  @override
  Widget build(BuildContext context) {
    final controller = GameScope.of(context);
    final game = controller.view;
    final town = controller.town;
    final def = game.content.building(buildingId);
    final names = Names(context.l10n, context.lang, game);
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final level = town.level(buildingId);
    final next = level + 1;
    final error = game.checkBuild(town, buildingId);
    final requirements = [
      for (final e in def.requires.buildings.entries) '${names.building(e.key)} ${e.value}',
      for (final id in def.requires.research) names.tech(id),
    ];
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(names.building(buildingId), style: theme.textTheme.headlineSmall),
            Text(level == 0 ? l10n.notBuilt : l10n.levelValue('$level'), style: theme.textTheme.labelLarge),
            const SizedBox(height: 8),
            Text(tr(def.description, context.lang)),
            const SizedBox(height: 12),
            if (next > def.maxLevel)
              Text(l10n.maxLevelReached)
            else ...[
              Text(l10n.effectNext(_effect(context, game, town, def, next))),
              const SizedBox(height: 8),
              CostChips(cost: def.costFor(next), available: town.resources),
              const SizedBox(height: 6),
              Text(l10n.buildTime(formatDuration(game.buildDuration(town, buildingId)))),
              if (level == 0 && requirements.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  l10n.requiresList(requirements.join(', ')),
                  style: TextStyle(
                    color: error == CommandError.requirementsMissing ? theme.colorScheme.error : null,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton.icon(
                icon: const Icon(Icons.upgrade),
                onPressed: error == null
                    ? () {
                        if (reportResult(context, controller.run((t) => BuildCommand(t, town.id, buildingId)))) {
                          Navigator.pop(context);
                        }
                      }
                    : null,
                label: Text(level == 0 ? l10n.buildFirst : l10n.upgradeTo('$next')),
              ),
              if (error != null && error != CommandError.requirementsMissing)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(errorText(l10n, error), style: TextStyle(color: theme.colorScheme.error)),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
