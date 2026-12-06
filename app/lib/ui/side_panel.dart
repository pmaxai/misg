import 'package:material_ui/material_ui.dart';

import '../game/format.dart';
import '../game/game_scope.dart';
import 'common.dart';
import 'empire_page.dart';
import 'names.dart';

/// The side panel of the wide layout on iPad (PLT-02): every town to switch
/// between, and every running timer.
class SidePanel extends StatelessWidget {
  const SidePanel({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = GameScope.of(context);
    final game = controller.view;
    final l10n = context.l10n;
    final names = Names(l10n, context.lang, game);
    final theme = Theme.of(context);
    final timers = runningTimers(game, names);
    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Text(l10n.empireTitle, style: theme.textTheme.titleMedium),
          ),
          for (final town in game.state.towns.values)
            ListTile(
              dense: true,
              selected: town.id == controller.town.id,
              leading: Icon(town.outpost ? Icons.anchor : (game.isCapital(town) ? Icons.castle : Icons.home)),
              title: Text(town.name),
              subtitle: Text(
                town.outpost
                    ? l10n.outpost
                    : l10n.citizensOf('${town.citizens.floor()}', '${game.citizenCap(town).floor()}'),
              ),
              trailing: town.buildQueue.isEmpty ? null : const Icon(Icons.construction, size: 16),
              onTap: () => controller.selectTown(town.id),
            ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Text(l10n.empireTimers, style: theme.textTheme.titleMedium),
          ),
          if (timers.isEmpty)
            Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text(l10n.noTimers)),
          for (final timer in timers.take(30))
            ListTile(
              dense: true,
              leading: Icon(timer.icon, size: 20),
              title: Text(timer.text, maxLines: 2, overflow: TextOverflow.ellipsis),
              trailing: Text(formatDuration(timer.time - game.now)),
            ),
        ],
      ),
    );
  }
}
