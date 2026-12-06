import 'package:game_core/game_core.dart';
import 'package:material_ui/material_ui.dart';

import '../game/format.dart';
import '../game/game_scope.dart';
import 'common.dart';
import 'names.dart';

/// Research: points, branches and technologies (ECO-08).
class ResearchTab extends StatelessWidget {
  const ResearchTab({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = GameScope.of(context);
    final game = controller.view;
    final l10n = context.l10n;
    final names = Names(l10n, context.lang, game);
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.researchPoints(formatAmount(game.state.research, context.lang)),
                  style: theme.textTheme.titleLarge),
              Text(l10n.perHour(formatRate(game.state.researchPerHour, context.lang))),
            ],
          ),
        ),
        for (final branch in game.content.branches.values)
          Section(
            title: tr(branch.name, context.lang),
            children: [
              if (!game.content.techs.values.any((t) => t.branch == branch.id)) Text(l10n.seafaringSoon),
              for (final tech in game.content.techs.values.where((t) => t.branch == branch.id))
                Builder(builder: (context) {
                  final done = game.state.technologies.contains(tech.id);
                  final available = game.techAvailable(tech.id);
                  final missing = [
                    for (final id in tech.requires)
                      if (!game.state.technologies.contains(id)) names.tech(id),
                  ];
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(names.tech(tech.id), style: theme.textTheme.titleSmall),
                              Text(tr(tech.description, context.lang), style: theme.textTheme.bodySmall),
                              if (!done && missing.isNotEmpty)
                                Text(l10n.needsTech(missing.join(', ')),
                                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error)),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (done)
                          Chip(avatar: const Icon(Icons.check, size: 18), label: Text(l10n.researched))
                        else
                          FilledButton.tonal(
                            onPressed: available && game.state.research + 1e-9 >= tech.cost
                                ? () => reportResult(context, controller.run((t) => ResearchCommand(t, tech.id)))
                                : null,
                            child: Text(l10n.researchAction(formatAmount(tech.cost, context.lang))),
                          ),
                      ],
                    ),
                  );
                }),
            ],
          ),
      ],
    );
  }
}
