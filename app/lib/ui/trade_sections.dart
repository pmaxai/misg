import 'package:game_core/game_core.dart';
import 'package:material_ui/material_ui.dart';

import '../game/format.dart';
import '../game/game_scope.dart';
import 'common.dart';
import 'goods_sheet.dart';
import 'names.dart';

/// Trading with travelling merchants at the town's market (SEA-08).
class MarketSection extends StatefulWidget {
  const MarketSection({super.key});

  @override
  State<MarketSection> createState() => _MarketSectionState();
}

class _MarketSectionState extends State<MarketSection> {
  String? _resource;
  int _amount = 100;

  @override
  Widget build(BuildContext context) {
    final controller = GameScope.of(context);
    final game = controller.view;
    final town = controller.town;
    final l10n = context.l10n;
    final lang = context.lang;
    final names = Names(l10n, lang, game);
    final theme = Theme.of(context);
    final tradable = game.balance.marketPrices.keys.toList();
    final resource = tradable.contains(_resource) ? _resource! : tradable.first;
    final capacity = game.marketCapacity(town);
    final amount = _amount.clamp(1, capacity < 1 ? 1 : capacity).toInt();
    final buy = game.marketPrice(resource, amount) ?? 0;
    final sell = game.marketPrice(resource, -amount) ?? 0;

    void trade(int signed) {
      final result = controller.run((t) => MarketTradeCommand(t, town.id, resource, signed));
      if (reportResult(context, result)) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(l10n.marketDone(formatAmount(amount, lang), names.resource(resource)))));
      }
    }

    return Section(
      title: l10n.market,
      children: [
        Text(l10n.marketHint(formatAmount(capacity, lang)), style: theme.textTheme.bodySmall),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: DropdownButton<String>(
                isExpanded: true,
                value: resource,
                items: [
                  for (final r in tradable)
                    DropdownMenuItem(
                      value: r,
                      child: Row(
                        children: [
                          Icon(resourceIcon(r), size: 18),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              '${names.resource(r)} (${formatAmount(town.resources[r] ?? 0, lang)})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                onChanged: (r) => setState(() => _resource = r),
              ),
            ),
            FittedBox(
              child: CountPicker(
                value: amount,
                min: 1,
                max: capacity < 1 ? 1 : capacity,
                step: 50,
                onChanged: (v) => setState(() => _amount = v),
              ),
            ),
          ],
        ),
        Text(
          l10n.marketPrices(formatAmount(buy.ceil(), lang), formatAmount(sell.floor(), lang), formatAmount(amount, lang)),
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(onPressed: () => trade(-amount), child: Text(l10n.marketSell)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(onPressed: () => trade(amount), child: Text(l10n.marketBuy)),
            ),
          ],
        ),
      ],
    );
  }
}

/// The town's trade routes and the button to set up a new one (SEA-06).
class TradeRoutesSection extends StatelessWidget {
  const TradeRoutesSection({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = GameScope.of(context);
    final game = controller.view;
    final town = controller.town;
    final l10n = context.l10n;
    final lang = context.lang;
    final names = Names(l10n, lang, game);
    final theme = Theme.of(context);
    final routes = game.routesFrom(town);
    final slots = game.routeSlots(town);
    return Section(
      title: l10n.tradeRoutes,
      trailing: routes.length < slots && game.state.towns.length > 1
          ? TextButton.icon(
              icon: const Icon(Icons.add, size: 18),
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                showDragHandle: true,
                isScrollControlled: true,
                builder: (_) => const SendGoodsSheet(asRoute: true),
              ),
              label: Text(l10n.newTradeRoute),
            )
          : null,
      children: [
        Text(l10n.tradeRoutesUsed('${routes.length}', '$slots'), style: theme.textTheme.bodySmall),
        if (routes.isEmpty) Text(l10n.noTradeRoutes),
        for (final route in routes)
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: Icon(route.paused ? Icons.pause_circle : Icons.sync_alt,
                color: route.paused ? theme.colorScheme.error : null),
            title: Text(l10n.routeSummary(
              names.goods({for (final e in route.goods.entries) e.key: e.value.toDouble()}),
              game.state.towns[route.toId]?.name ?? '',
              formatDuration(route.intervalMs),
            )),
            subtitle: Text([
              if (route.escort.isNotEmpty) '${l10n.escort}: ${names.army(route.escort)}',
              if (route.paused)
                l10n.routeWaiting(
                    errorText(l10n, CommandError.values.byName(route.lastError ?? CommandError.unreachable.name))),
              l10n.routeNext(formatDuration(route.nextAt - game.now)),
            ].join('\n')),
            trailing: TextButton(
              onPressed: () => reportResult(context, controller.run((t) => DeleteTradeRouteCommand(t, route.id))),
              child: Text(l10n.stopRoute),
            ),
          ),
      ],
    );
  }
}
