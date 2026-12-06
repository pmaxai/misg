import 'package:game_core/game_core.dart';
import 'package:material_ui/material_ui.dart';

import '../game/format.dart';
import '../game/game_scope.dart';
import 'common.dart';
import 'goods_sheet.dart';
import 'names.dart';
import 'report_page.dart';

/// Troops: incoming attacks, troops at home, training, movements and reports.
class ArmyTab extends StatelessWidget {
  const ArmyTab({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = GameScope.of(context);
    final game = controller.view;
    final town = controller.town;
    final l10n = context.l10n;
    final names = Names(l10n, context.lang, game);
    final theme = Theme.of(context);
    final incoming = game.incomingAttacks;
    final moving = game.state.movements.where((m) => m.isPlayers).toList()
      ..sort((a, b) => a.arriveAt.compareTo(b.arriveAt));

    return ListView(
      padding: const EdgeInsets.only(bottom: 16, top: 4),
      children: [
        if (incoming.isNotEmpty)
          Section(
            title: l10n.incomingAttacks,
            children: [
              for (final m in incoming)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.warning_amber, color: theme.colorScheme.error),
                  title: Text(names.movementTitle(m)),
                  subtitle: Text('${l10n.arrivesIn(formatDuration(m.arriveAt - game.now))}\n${names.army(m.units)}'),
                  isThreeLine: true,
                ),
            ],
          ),
        Section(
          title: l10n.unitsAtHome,
          children: [
            if (town.units.values.every((v) => v <= 0))
              Text(l10n.noUnits)
            else
              Text(names.army(town.units)),
          ],
        ),
        Section(
          title: l10n.trainTroops,
          children: [
            for (final unit in game.content.units.values) _RecruitRow(unitId: unit.id),
          ],
        ),
        if (town.recruitQueue.isNotEmpty)
          Section(
            title: l10n.inTraining,
            children: [
              for (final order in town.recruitQueue) ...[
                Text(l10n.trainingProgress(
                  '${order.delivered}',
                  '${order.count}',
                  names.unit(order.unitId),
                  formatDuration(order.startAt + (order.delivered + 1) * order.perUnitMs - game.now),
                )),
                TimeProgress(start: order.startAt, end: order.endAt, now: game.now),
              ],
            ],
          ),
        const _FleetSection(),
        Section(
          title: l10n.movements,
          children: [
            if (moving.isEmpty) Text(l10n.noMovements),
            for (final m in moving)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(switch (m.kind) {
                  MovementKind.returning => Icons.home,
                  MovementKind.settle => Icons.home_work,
                  MovementKind.expedition => Icons.explore,
                  MovementKind.transport => Icons.inventory_2,
                  _ when m.bySea => Icons.sailing,
                  _ => Icons.directions_walk,
                }),
                title: Text(names.movementTitle(m)),
                subtitle: Text([
                  l10n.arrivesIn(formatDuration(m.arriveAt - game.now)),
                  if (m.units.isNotEmpty) names.army(m.units),
                  if (m.kind == MovementKind.transport) names.goods(m.loot),
                  if (m.ships.isNotEmpty) names.ships(m.ships),
                ].join('\n')),
                isThreeLine: true,
                trailing: m.kind != MovementKind.returning &&
                        m.kind != MovementKind.transport &&
                        game.now - m.departAt <= (m.arriveAt - m.departAt) * game.balance.recallWindowFraction
                    ? TextButton(
                        onPressed: () => reportResult(context, controller.run((t) => RecallCommand(t, m.id))),
                        child: Text(l10n.recall),
                      )
                    : null,
              ),
          ],
        ),
        Section(
          title: l10n.reports,
          trailing: game.unreadReports > 0
              ? TextButton(
                  onPressed: () => controller.run(MarkReportsReadCommand.new),
                  child: Text(l10n.markAllRead),
                )
              : null,
          children: [
            if (game.state.reports.isEmpty) Text(l10n.noReports),
            for (final report in game.state.reports.take(50))
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  switch (report.kind) {
                    ReportKind.raid => Icons.flag,
                    ReportKind.scout => Icons.visibility,
                    ReportKind.defense => Icons.shield,
                    ReportKind.settle => Icons.home_work,
                    ReportKind.expedition => Icons.explore,
                    ReportKind.convoy => Icons.sailing,
                  },
                  color: (report.kind == ReportKind.defense || report.kind == ReportKind.convoy
                          ? !report.attackerWon
                          : report.attackerWon)
                      ? Colors.green.shade700
                      : theme.colorScheme.error,
                ),
                title: Text(
                  names.reportTitle(report),
                  style: TextStyle(fontWeight: report.read ? FontWeight.normal : FontWeight.w700),
                ),
                subtitle: Text(l10n.timeAgo(formatDuration(game.now - report.time))),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => ReportPage(reportId: report.id)),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _RecruitRow extends StatefulWidget {
  const _RecruitRow({required this.unitId});

  final String unitId;

  @override
  State<_RecruitRow> createState() => _RecruitRowState();
}

class _RecruitRowState extends State<_RecruitRow> {
  int _count = 0;

  @override
  Widget build(BuildContext context) {
    final controller = GameScope.of(context);
    final game = controller.view;
    final town = controller.town;
    final def = game.content.unit(widget.unitId);
    final l10n = context.l10n;
    final names = Names(l10n, context.lang, game);
    final theme = Theme.of(context);
    final unlocked = game.meetsRequirements(town, def.requires);
    final max = game.maxRecruitable(town, def.id);
    final count = _count.clamp(0, max).toInt();
    final requirements = [
      for (final e in def.requires.buildings.entries) '${names.building(e.key)} ${e.value}',
      for (final id in def.requires.research) names.tech(id),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(names.unit(def.id), style: theme.textTheme.titleSmall),
          Text(
            l10n.unitStats(
              def.attack.round().toString(),
              (def.defense[UnitClasses.infantry] ?? 0).round().toString(),
              def.speedMinutesPerTile.round().toString(),
              '${def.carry}',
            ),
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(child: CostChips(cost: def.cost, available: town.resources)),
              Text(formatDuration(game.recruitDuration(town, def.id)), style: theme.textTheme.bodySmall),
            ],
          ),
          if (!unlocked)
            Text(l10n.unitLocked(requirements.join(', ')), style: TextStyle(color: theme.colorScheme.error))
          else
            Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: CountPicker(value: count, max: max, onChanged: (v) => setState(() => _count = v)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: count > 0
                      ? () {
                          if (reportResult(
                              context, controller.run((t) => RecruitCommand(t, town.id, def.id, count)))) {
                            setState(() => _count = 0);
                          }
                        }
                      : null,
                  child: Text(l10n.trainCount('$count')),
                ),
              ],
            ),
          const Divider(),
        ],
      ),
    );
  }
}

/// Ships of the selected town, the shipyard and ships at sea (SEA-02, SEA-09).
class _FleetSection extends StatelessWidget {
  const _FleetSection();

  @override
  Widget build(BuildContext context) {
    final controller = GameScope.of(context);
    final game = controller.view;
    final town = controller.town;
    final l10n = context.l10n;
    final names = Names(l10n, context.lang, game);
    final atSea = <String, int>{};
    for (final m in game.state.movements) {
      if (m.isPlayers) {
        for (final e in m.ships.entries) {
          atSea[e.key] = (atSea[e.key] ?? 0) + e.value;
        }
      }
    }
    final hasYard = town.level('shipyard') > 0;
    return Section(
      title: l10n.fleet,
      trailing: game.state.towns.length > 1
          ? TextButton.icon(
              icon: const Icon(Icons.inventory_2, size: 18),
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                showDragHandle: true,
                isScrollControlled: true,
                builder: (_) => const SendGoodsSheet(),
              ),
              label: Text(l10n.sendGoods),
            )
          : null,
      children: [
        Text(town.ships.values.any((v) => v > 0) ? l10n.shipsInPort(names.ships(town.ships)) : l10n.noShips),
        if (atSea.isNotEmpty) Text(l10n.shipsAtSea(names.ships(atSea))),
        for (final order in town.shipQueue) ...[
          Text(l10n.shipsBuilding(
            '${order.delivered}',
            '${order.count}',
            names.ship(order.unitId),
            formatDuration(order.startAt + (order.delivered + 1) * order.perUnitMs - game.now),
          )),
          TimeProgress(start: order.startAt, end: order.endAt, now: game.now),
        ],
        const SizedBox(height: 4),
        if (!hasYard)
          Text(l10n.shipyardNeeded, style: Theme.of(context).textTheme.bodySmall)
        else
          for (final ship in game.content.ships.values) _ShipRow(shipId: ship.id),
      ],
    );
  }
}

class _ShipRow extends StatefulWidget {
  const _ShipRow({required this.shipId});

  final String shipId;

  @override
  State<_ShipRow> createState() => _ShipRowState();
}

class _ShipRowState extends State<_ShipRow> {
  int _count = 0;

  @override
  Widget build(BuildContext context) {
    final controller = GameScope.of(context);
    final game = controller.view;
    final town = controller.town;
    final def = game.content.ship(widget.shipId);
    final l10n = context.l10n;
    final names = Names(l10n, context.lang, game);
    final theme = Theme.of(context);
    final max = game.maxShips(town, def.id);
    final count = _count.clamp(0, max).toInt();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(names.ship(def.id), style: theme.textTheme.titleSmall),
          Text(tr(def.description, context.lang), style: theme.textTheme.bodySmall),
          Text(
            l10n.shipStats(
              game.shipMinutesPerTile(def).toStringAsFixed(1),
              '${def.troopSlots}',
              '${def.cargo}',
            ),
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(child: CostChips(cost: def.cost, available: town.resources)),
              Text(l10n.goldCost(formatAmount(def.goldCost, context.lang)), style: theme.textTheme.bodySmall),
              const SizedBox(width: 8),
              Text(formatDuration(game.shipBuildDuration(town, def.id)), style: theme.textTheme.bodySmall),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: CountPicker(value: count, max: max, onChanged: (v) => setState(() => _count = v)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: count > 0
                    ? () {
                        if (reportResult(
                            context, controller.run((t) => BuildShipsCommand(t, town.id, def.id, count)))) {
                          setState(() => _count = 0);
                        }
                      }
                    : null,
                child: Text(l10n.buildShipsCount('$count')),
              ),
            ],
          ),
          const Divider(),
        ],
      ),
    );
  }
}
