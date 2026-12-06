import 'package:flame/game.dart' hide Game;
import 'package:flutter/gestures.dart';
import 'package:game_core/game_core.dart';
import 'package:material_ui/material_ui.dart';

import '../flame/world_map_game.dart';
import '../game/format.dart';
import '../game/game_scope.dart';
import 'common.dart';
import 'goods_sheet.dart';
import 'names.dart';

/// The world map with towns, camps and troop movements (MAP-11).
class MapTab extends StatefulWidget {
  const MapTab({super.key, required this.active});

  final bool active;

  @override
  State<MapTab> createState() => _MapTabState();
}

class _MapTabState extends State<MapTab> {
  WorldMapGame? _game;
  double _lastScale = 1;

  @override
  void didUpdateWidget(MapTab oldWidget) {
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
    final game = _game ?? _create(context, view);
    game
      ..view = view
      ..showFps = controller.services.devTools && controller.settings.showFps;

    return Stack(
      children: [
        Positioned.fill(
          child: Listener(
            onPointerSignal: (event) {
              if (event is PointerScrollEvent) {
                game.zoomBy(event.scrollDelta.dy > 0 ? 0.9 : 1.1, event.localPosition);
              }
            },
            child: GestureDetector(
              onScaleStart: (_) => _lastScale = 1,
              onScaleUpdate: (details) {
                if (details.pointerCount > 1) {
                  game.zoomBy(details.scale / _lastScale, details.localFocalPoint);
                  _lastScale = details.scale;
                }
                game.panBy(details.focalPointDelta);
              },
              onTapUp: (details) => game.tapAt(details.localPosition),
              child: GameWidget(game: game),
            ),
          ),
        ),
        Positioned(
          right: 12,
          bottom: 12,
          child: Column(
            children: [
              FloatingActionButton.small(
                heroTag: 'zoomIn',
                tooltip: '+',
                onPressed: () => game.zoomBy(1.4, Offset(game.size.x / 2, game.size.y / 2)),
                child: const Icon(Icons.add),
              ),
              const SizedBox(height: 8),
              FloatingActionButton.small(
                heroTag: 'zoomOut',
                tooltip: '−',
                onPressed: () => game.zoomBy(1 / 1.4, Offset(game.size.x / 2, game.size.y / 2)),
                child: const Icon(Icons.remove),
              ),
              const SizedBox(height: 8),
              FloatingActionButton.small(
                heroTag: 'home',
                tooltip: context.l10n.mapMyTown,
                onPressed: () {
                  final town = controller.town;
                  game.centerOnTile(town.x, town.y);
                },
                child: const Icon(Icons.my_location),
              ),
            ],
          ),
        ),
      ],
    );
  }

  WorldMapGame _create(BuildContext context, Game view) {
    final game = _game = WorldMapGame(
      worldMap: view.map,
      art: GameScope.artOf(context),
      view: view,
      onTarget: (target) => _showTarget(context, target),
    );
    if (!widget.active) {
      game.pauseEngine();
    }
    return game;
  }

  void _showTarget(BuildContext context, MapTarget target) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => switch (target) {
        CampTarget(:final campId) => CampSheet(campId: campId),
        TownTarget(:final townId) => _OwnTownSheet(townId: townId),
        SiteTarget(:final site) => _siteSheet(context, site),
        TownSiteTarget(:final site) => _TownSiteSheet(siteId: site.id),
        FogTarget(:final x, :final y) => _FogSheet(x: x, y: y),
      },
    );
  }
}

Widget _siteSheet(BuildContext context, MapSite site) {
  final view = GameScope.read(context).view;
  final names = Names(context.l10n, context.lang, view);
  final island = names.islandInfo(site.regionId);
  return _InfoSheet(
    title: names.site(site.defId),
    body: [
      context.l10n.levelValue('${view.state.sites[site.id]?.level ?? 1}'),
      if (island != null) island,
    ].join('\n'),
  );
}

class _InfoSheet extends StatelessWidget {
  const _InfoSheet({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.headlineSmall),
            if (body.isNotEmpty) Text(body),
          ],
        ),
      ),
    );
  }
}

class _OwnTownSheet extends StatelessWidget {
  const _OwnTownSheet({required this.townId});

  final String townId;

  @override
  Widget build(BuildContext context) {
    final controller = GameScope.of(context);
    final town = controller.view.state.towns[townId];
    if (town == null) {
      return const SizedBox.shrink();
    }
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(town.name, style: Theme.of(context).textTheme.headlineSmall),
            Text(context.l10n.yourTown),
            const SizedBox(height: 12),
            if (controller.town.id != townId) ...[
              FilledButton(
                onPressed: () {
                  controller.selectTown(townId);
                  Navigator.pop(context);
                },
                child: Text(context.l10n.switchToTown),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.inventory_2),
                onPressed: () {
                  Navigator.pop(context);
                  showModalBottomSheet<void>(
                    context: context,
                    showDragHandle: true,
                    isScrollControlled: true,
                    builder: (_) => SendGoodsSheet(toTownId: townId),
                  );
                },
                label: Text(context.l10n.sendGoods),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A free town site: who may settle it and the button to send settlers (ECO-09).
class _TownSiteSheet extends StatelessWidget {
  const _TownSiteSheet({required this.siteId});

  final String siteId;

  @override
  Widget build(BuildContext context) {
    final controller = GameScope.of(context);
    final game = controller.view;
    final l10n = context.l10n;
    final site = game.map.findTownSite(siteId);
    if (site == null) {
      return const SizedBox.shrink();
    }
    final names = Names(l10n, context.lang, game);
    final island = names.islandInfo(site.regionId);
    final town = controller.town;
    final distance = WorldMap.distance(town.x, town.y, site.x, site.y);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(site.outpostOnly ? l10n.outpostSite : l10n.freeTownSite,
                style: Theme.of(context).textTheme.headlineSmall),
            if (island != null) Text(island),
            Text(l10n.distanceTiles(distance.toStringAsFixed(1))),
            if (island != null) Text(l10n.bySeaHint, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 8),
            ...[
              Text(site.outpostOnly
                  ? l10n.outpostCost(
                      formatAmount(game.balance.outpostGold, context.lang),
                      '${game.outpostCount + game.outpostsUnderway}',
                      '${game.balance.maxOutposts}',
                    )
                  : l10n.foundTownCost(
                      formatAmount(game.balance.foundTownGold, context.lang),
                      '${game.townCount + game.settlersUnderway}',
                      '${game.maxTowns}',
                    )),
              const SizedBox(height: 12),
              FilledButton.icon(
                icon: const Icon(Icons.home_work),
                onPressed: () {
                  Navigator.pop(context);
                  showModalBottomSheet<void>(
                    context: context,
                    showDragHandle: true,
                    isScrollControlled: true,
                    builder: (_) => SendTroopsSheet(targetId: siteId, mission: Mission.settle),
                  );
                },
                label: Text(site.outpostOnly ? l10n.foundOutpostHere : l10n.foundTownHere),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A barbarian camp: what is known about it, and buttons to scout or raid.
class CampSheet extends StatelessWidget {
  const CampSheet({super.key, required this.campId});

  final String campId;

  @override
  Widget build(BuildContext context) {
    final controller = GameScope.of(context);
    final game = controller.view;
    final camp = game.state.camps[campId];
    final l10n = context.l10n;
    final names = Names(l10n, context.lang, game);
    if (camp == null) {
      return const SizedBox.shrink();
    }
    final town = controller.town;
    final island = names.islandInfo(camp.regionId);
    final distance = WorldMap.distance(town.x, town.y, camp.x, camp.y);
    final route = game.routeTo(town, camp.id, units: const {'spearman': 1});
    final lastScout = game.state.reports
        .where((r) => r.kind == ReportKind.scout && r.defenderId == campId && r.scoutedTroops != null)
        .firstOrNull;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(names.place(camp.id), style: Theme.of(context).textTheme.headlineSmall),
            if (camp.pirate) Text(l10n.pirateBaseBody, style: Theme.of(context).textTheme.bodySmall),
            if (island != null) Text(island),
            Text(route.ok
                ? l10n.tilesAndTime(distance.toStringAsFixed(1), formatDuration(route.duration))
                : l10n.distanceTiles(distance.toStringAsFixed(1))),
            if (route.bySea) Text(l10n.routeBySea(names.place(route.portId!), '${route.ships}')),
            if (!route.ok && island != null) Text(l10n.bySeaHint, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 8),
            if (lastScout != null) ...[
              Text(l10n.lastScout(names.army(lastScout.scoutedTroops!))),
              Text(l10n.timeAgo(formatDuration(game.now - lastScout.time)), style: Theme.of(context).textTheme.bodySmall),
            ] else
              Text(l10n.noScoutYet),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.visibility),
                    onPressed: () => _send(context, Mission.scout),
                    label: Text(l10n.scoutAction),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    icon: const Icon(Icons.flag),
                    onPressed: () => _send(context, Mission.raid),
                    label: Text(l10n.raidAction),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _send(BuildContext context, Mission mission) {
    Navigator.pop(context);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => SendTroopsSheet(targetId: campId, mission: mission),
    );
  }
}

/// Picks troops for a raid, scouting or settling mission and shows the travel time.
class SendTroopsSheet extends StatefulWidget {
  const SendTroopsSheet({super.key, required this.targetId, required this.mission});

  /// A camp for raids and scouting, a town site for settling.
  final String targetId;
  final Mission mission;

  @override
  State<SendTroopsSheet> createState() => _SendTroopsSheetState();
}

class _SendTroopsSheetState extends State<SendTroopsSheet> {
  final Map<String, int> _picked = {};

  @override
  Widget build(BuildContext context) {
    final controller = GameScope.of(context);
    final game = controller.view;
    final town = controller.town;
    final camp = game.state.camps[widget.targetId];
    final site = game.map.findTownSite(widget.targetId);
    final l10n = context.l10n;
    final names = Names(l10n, context.lang, game);
    final target = camp != null ? (camp.x, camp.y) : (site != null ? (site.x, site.y) : null);
    if (target == null) {
      return const SizedBox.shrink();
    }
    bool allowed(String unitId) {
      final def = game.content.unit(unitId);
      return switch (widget.mission) {
        Mission.raid => !def.isCivilian,
        Mission.scout => def.isScout,
        Mission.settle => true,
      };
    }

    final available = {
      for (final e in town.units.entries)
        if (e.value > 0 && allowed(e.key)) e.key: e.value,
    };
    final army = {
      for (final e in _picked.entries)
        if (e.value > 0) e.key: e.value.clamp(0, available[e.key] ?? 0).toInt(),
    };
    final route = army.isEmpty ? null : game.routeTo(town, widget.targetId, units: army);
    final title = switch (widget.mission) {
      Mission.scout => '${l10n.scoutAction} · ${names.place(widget.targetId)}',
      Mission.raid => '${l10n.raidAction} · ${names.place(widget.targetId)}',
      Mission.settle => l10n.settleAction,
    };
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            Text(l10n.chooseTroops),
            if (available.isEmpty) Padding(padding: const EdgeInsets.all(12), child: Text(l10n.noUnits)),
            for (final e in available.entries)
              Row(
                children: [
                  Expanded(child: Text('${names.unit(e.key)} (${e.value})')),
                  CountPicker(
                    value: army[e.key] ?? 0,
                    max: e.value,
                    onChanged: (v) => setState(() => _picked[e.key] = v),
                  ),
                ],
              ),
            const SizedBox(height: 8),
            if (route != null) ...[
              if (route.ok) Text(l10n.travelTime(formatDuration(route.duration))),
              if (route.bySea) Text(l10n.routeBySea(names.place(route.portId!), '${route.ships}')),
              if (!route.ok)
                Text(
                  route.error == CommandError.notEnoughShips
                      ? l10n.routeNeedsShips('${route.ships}')
                      : errorText(l10n, route.error!),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (widget.mission == Mission.raid)
                Text(l10n.carryValue(formatAmount(game.combat.carryCapacity(army), context.lang))),
            ],
            const SizedBox(height: 12),
            FilledButton(
              onPressed: army.isEmpty || !(route?.ok ?? false)
                  ? null
                  : () {
                      final result = controller.run(
                        (t) => SendTroopsCommand(t, town.id, widget.targetId, army, widget.mission),
                      );
                      if (reportResult(context, result)) {
                        Navigator.pop(context);
                      }
                    },
              child: Text(l10n.sendTroops),
            ),
          ],
        ),
      ),
    );
  }
}

/// An uncharted tile: who would chart it, and the button to send them (SEA-03).
class _FogSheet extends StatelessWidget {
  const _FogSheet({required this.x, required this.y});

  final int x;
  final int y;

  @override
  Widget build(BuildContext context) {
    final controller = GameScope.of(context);
    final game = controller.view;
    final l10n = context.l10n;
    final names = Names(l10n, context.lang, game);
    final town = controller.town;
    final plan = game.planExpedition(town, x, y);
    final theme = Theme.of(context);
    final String how;
    if (!plan.ok) {
      how = plan.error == CommandError.notEnoughUnits
          ? l10n.errNotEnoughUnits
          : errorText(l10n, plan.error!);
    } else if (plan.bySea) {
      how = l10n.expeditionByShip(names.place(plan.portId!), formatDuration(plan.duration));
    } else {
      how = l10n.expeditionByScout(formatDuration(plan.duration));
    }
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.unchartedTitle, style: theme.textTheme.headlineSmall),
            Text(l10n.distanceTiles(WorldMap.distance(town.x, town.y, x, y).toStringAsFixed(1))),
            const SizedBox(height: 8),
            Text(l10n.unchartedBody),
            const SizedBox(height: 8),
            Text(how, style: TextStyle(color: plan.ok ? null : theme.colorScheme.error)),
            const SizedBox(height: 12),
            FilledButton.icon(
              icon: const Icon(Icons.explore),
              onPressed: plan.ok
                  ? () {
                      if (reportResult(context, controller.run((t) => ExploreCommand(t, town.id, x, y)))) {
                        Navigator.pop(context);
                      }
                    }
                  : null,
              label: Text(l10n.sendExpedition),
            ),
          ],
        ),
      ),
    );
  }
}
