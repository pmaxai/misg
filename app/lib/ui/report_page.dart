import 'package:game_core/game_core.dart';
import 'package:material_ui/material_ui.dart';

import '../game/format.dart';
import '../game/game_scope.dart';
import 'common.dart';
import 'names.dart';

/// One battle or scouting report (MIL-03).
class ReportPage extends StatelessWidget {
  const ReportPage({super.key, required this.reportId});

  final String reportId;

  @override
  Widget build(BuildContext context) {
    final controller = GameScope.of(context);
    final game = controller.view;
    final l10n = context.l10n;
    final names = Names(l10n, context.lang, game);
    final report = game.state.reports.where((r) => r.id == reportId).firstOrNull;
    if (report == null) {
      return Scaffold(appBar: AppBar());
    }
    final theme = Theme.of(context);
    final battle =
        report.kind == ReportKind.raid || report.kind == ReportKind.defense || report.kind == ReportKind.convoy;

    Widget side(String title, String who, Map<String, int> units, Map<String, int> losses) => Section(
          title: '$title · $who',
          children: [
            if (units.isEmpty) Text(l10n.noUnits),
            for (final e in units.entries)
              Row(
                children: [
                  Expanded(child: Text(names.unit(e.key))),
                  SizedBox(width: 60, child: Text('${e.value}', textAlign: TextAlign.end)),
                  SizedBox(
                    width: 60,
                    child: Text(
                      (losses[e.key] ?? 0) > 0 ? '−${losses[e.key]}' : '',
                      textAlign: TextAlign.end,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ),
                ],
              ),
          ],
        );

    return Scaffold(
      appBar: AppBar(title: Text(names.reportTitle(report))),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text(
              [
                l10n.timeAgo(formatDuration(game.now - report.time)),
                if (battle) l10n.luckValue((report.luck * 100).toStringAsFixed(1)),
                if (report.kind == ReportKind.defense) l10n.wallValue('${report.wallLevel}'),
              ].join(' · '),
            ),
          ),
          side(l10n.attackerSide, names.place(report.attackerId), report.attackerUnits, report.attackerLosses),
          if (battle)
            side(l10n.defenderSide, names.place(report.defenderId), report.defenderUnits, report.defenderLosses),
          if (report.kind == ReportKind.expedition)
            Section(
              title: names.reportTitle(report),
              children: [
                Text(report.discovered.isEmpty
                    ? l10n.reportNoIslands
                    : l10n.reportIslands('${report.discovered.length}')),
                for (final id in report.discovered)
                  if (names.islandInfo(id) case final info?) Text('• $info'),
              ],
            ),
          if (battle)
            Section(
              title: l10n.lootTitle,
              children: [
                if (report.loot.isEmpty)
                  Text(l10n.noLoot)
                else
                  CostChips(cost: {for (final e in report.loot.entries) e.key: e.value.floor()}),
              ],
            ),
          if (report.scoutedTroops != null)
            Section(
              title: l10n.scoutedTroops,
              children: [Text(report.scoutedTroops!.isEmpty ? l10n.noUnits : names.army(report.scoutedTroops!))],
            ),
          if (report.scoutedStock != null)
            Section(
              title: l10n.scoutedStock,
              children: [
                CostChips(cost: {for (final e in report.scoutedStock!.entries) e.key: e.value.floor()}),
              ],
            ),
        ],
      ),
    );
  }
}
