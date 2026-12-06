import 'package:material_ui/material_ui.dart';

import '../game/format.dart';
import '../game/game_scope.dart';
import 'common.dart';

/// Resources of the selected town, plus gold, research and citizens (ART-07).
class ResourceBar extends StatelessWidget {
  const ResourceBar({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = GameScope.of(context);
    final game = controller.view;
    final town = controller.town;
    final theme = Theme.of(context);
    final cap = game.storageCap(town);
    final lang = context.lang;

    Widget item(String id, String value, {String? sub, bool warn = false}) {
      final color = warn ? theme.colorScheme.error : theme.colorScheme.onSurface;
      return Expanded(
        child: Semantics(
          label: '$id $value ${sub ?? ''}',
          excludeSemantics: true,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(resourceIcon(id), size: 16, color: color),
              const SizedBox(width: 3),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(value,
                        maxLines: 1,
                        overflow: TextOverflow.fade,
                        softWrap: false,
                        style: theme.textTheme.labelMedium?.copyWith(color: color, fontWeight: FontWeight.w700)),
                    if (sub != null)
                      Text(sub,
                          maxLines: 1,
                          overflow: TextOverflow.fade,
                          softWrap: false,
                          style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    final resources = ['wood', 'stone', 'iron'];
    return Material(
      color: theme.colorScheme.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                for (final r in resources)
                  item(
                    r,
                    formatAmount(town.resources[r] ?? 0, lang),
                    sub: formatRate(town.productionPerHour[r] ?? 0, lang),
                    warn: (town.resources[r] ?? 0) >= cap * 0.95,
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                item('gold', formatAmount(game.state.gold, lang), sub: formatRate(game.state.goldPerHour, lang),
                    warn: game.state.goldPerHour < 0),
                item('research', formatAmount(game.state.research, lang),
                    sub: formatRate(game.state.researchPerHour, lang)),
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.people, size: 16),
                      const SizedBox(width: 3),
                      Text(
                        '${town.citizens.floor()}/${game.citizenCap(town).floor()}',
                        style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
