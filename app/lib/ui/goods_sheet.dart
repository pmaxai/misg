import 'package:game_core/game_core.dart';
import 'package:material_ui/material_ui.dart';

import '../game/format.dart';
import '../game/game_scope.dart';
import 'common.dart';
import 'names.dart';

/// Sends goods from the selected town to another of the player's towns,
/// overland by caravan or across the sea by cog.
class SendGoodsSheet extends StatefulWidget {
  const SendGoodsSheet({super.key, this.toTownId});

  final String? toTownId;

  @override
  State<SendGoodsSheet> createState() => _SendGoodsSheetState();
}

class _SendGoodsSheetState extends State<SendGoodsSheet> {
  final Map<String, int> _picked = {};
  String? _to;

  @override
  Widget build(BuildContext context) {
    final controller = GameScope.of(context);
    final game = controller.view;
    final from = controller.town;
    final l10n = context.l10n;
    final names = Names(l10n, context.lang, game);
    final theme = Theme.of(context);
    final others = [
      for (final t in game.state.towns.values)
        if (t.id != from.id) t,
    ];
    if (others.isEmpty) {
      return SafeArea(
        child: Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), child: Text(l10n.noOtherTowns)),
      );
    }
    final toId = others.any((t) => t.id == _to)
        ? _to!
        : (others.any((t) => t.id == widget.toTownId) ? widget.toTownId! : others.first.id);
    final to = game.state.towns[toId]!;
    final goods = {
      for (final r in game.content.townResources)
        if ((_picked[r] ?? 0) > 0) r: _picked[r]!.clamp(0, (from.resources[r] ?? 0).floor()).toInt(),
    }..removeWhere((_, v) => v <= 0);
    final total = goods.values.fold(0, (a, b) => a + b);
    final plan = game.routeTo(from, to.id, goods: total.toDouble());
    final String routeText;
    if (!plan.ok) {
      routeText = plan.error == CommandError.notEnoughShips
          ? l10n.routeNeedsShips('${plan.ships}')
          : errorText(l10n, plan.error!);
    } else if (plan.bySea) {
      routeText =
          '${l10n.routeBySea(names.place(plan.portId!), '${plan.ships}')} · ${l10n.travelTime(formatDuration(plan.duration))}';
    } else {
      routeText = l10n.goodsByLand(formatDuration(plan.duration));
    }
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l10n.sendGoodsTo(to.name), style: theme.textTheme.titleLarge),
              const SizedBox(height: 8),
              DropdownButton<String>(
                isExpanded: true,
                value: to.id,
                hint: Text(l10n.chooseTown),
                items: [
                  for (final t in others) DropdownMenuItem(value: t.id, child: Text(t.name)),
                ],
                onChanged: (id) => setState(() => _to = id),
              ),
              const SizedBox(height: 8),
              Text(l10n.chooseGoods, style: theme.textTheme.titleSmall),
              for (final r in game.content.townResources)
                if ((from.resources[r] ?? 0) >= 1)
                  Row(
                    children: [
                      Icon(resourceIcon(r), size: 18),
                      const SizedBox(width: 6),
                      Expanded(child: Text('${names.resource(r)} (${formatAmount(from.resources[r] ?? 0, context.lang)})')),
                      CountPicker(
                        value: goods[r] ?? 0,
                        max: (from.resources[r] ?? 0).floor(),
                        step: 100,
                        onChanged: (v) => setState(() => _picked[r] = v),
                      ),
                    ],
                  ),
              const SizedBox(height: 8),
              if (total > 0)
                Text(routeText, style: TextStyle(color: plan.ok ? null : theme.colorScheme.error)),
              const SizedBox(height: 12),
              FilledButton.icon(
                icon: const Icon(Icons.inventory_2),
                onPressed: total == 0 || !plan.ok
                    ? null
                    : () {
                        final result = controller.run((t) => SendGoodsCommand(t, from.id, to.id, goods));
                        if (reportResult(context, result)) {
                          Navigator.pop(context);
                        }
                      },
                label: Text(l10n.sendGoods),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
