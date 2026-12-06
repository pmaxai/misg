import 'package:game_core/game_core.dart';
import 'package:material_ui/material_ui.dart';

import '../game/format.dart';
import '../game/game_scope.dart';
import 'common.dart';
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
                  _ => Icons.directions_walk,
                }),
                title: Text(names.movementTitle(m)),
                subtitle: Text('${l10n.arrivesIn(formatDuration(m.arriveAt - game.now))}\n${names.army(m.units)}'),
                isThreeLine: true,
                trailing: m.kind != MovementKind.returning &&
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
                  },
                  color: (report.kind == ReportKind.defense ? !report.attackerWon : report.attackerWon)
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
                CountPicker(value: count, max: max, onChanged: (v) => setState(() => _count = v)),
                const Spacer(),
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
