import 'package:game_core/game_core.dart';
import 'package:material_ui/material_ui.dart';

import '../game/format.dart';
import '../game/game_scope.dart';
import 'common.dart';
import 'names.dart';

/// Sends goods from the selected town to another of the player's towns,
/// overland by caravan or across the sea by cog, once or as a trade route
/// (SEA-06). At sea, troops can sail along as an escort (SEA-07).
class SendGoodsSheet extends StatefulWidget {
  const SendGoodsSheet({super.key, this.toTownId, this.asRoute = false});

  final String? toTownId;

  /// Set up a repeating trade route instead of a single shipment.
  final bool asRoute;

  @override
  State<SendGoodsSheet> createState() => _SendGoodsSheetState();
}

class _SendGoodsSheetState extends State<SendGoodsSheet> {
  static const List<int> _intervals = [60, 120, 240, 480, 720, 1440];

  final Map<String, int> _picked = {};
  final Map<String, int> _escort = {};
  String? _to;
  int _minutes = 240;

  @override
  Widget build(BuildContext context) {
    final controller = GameScope.of(context);
    final game = controller.view;
    final from = controller.town;
    final l10n = context.l10n;
    final lang = context.lang;
    final names = Names(l10n, lang, game);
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
    int limit(String r) {
      final stock = (from.resources[r] ?? 0).floor();
      // A route ships the same load every time; allow up to the storage cap.
      return widget.asRoute ? game.storageCap(from).floor() : stock;
    }

    final goods = {
      for (final r in game.content.townResources)
        if ((_picked[r] ?? 0) > 0) r: _picked[r]!.clamp(0, limit(r)).toInt(),
    }..removeWhere((_, v) => v <= 0);
    final total = goods.values.fold(0, (a, b) => a + b);
    final available = {
      for (final e in from.units.entries)
        if (e.value > 0 && !game.content.unit(e.key).isCivilian) e.key: e.value,
    };
    final overSea = game.map.landmassOfRegion(from.regionId) != game.map.landmassOfRegion(to.regionId);
    final escort = {
      if (overSea)
        for (final e in _escort.entries)
          if (e.value > 0 && (available[e.key] ?? 0) > 0) e.key: e.value.clamp(0, available[e.key]!).toInt(),
    };
    final plan = game.routeTo(from, to.id, units: escort, goods: total.toDouble());
    final risk = plan.bySea ? game.convoyRisk(from, to, escort: escort, goods: total.toDouble()) : 0.0;
    final check = widget.asRoute ? null : game.planGoods(from, to, goods, escort: escort);
    final String routeText;
    if (!plan.ok) {
      routeText = plan.error == CommandError.notEnoughShips
          ? l10n.routeNeedsShips('${plan.ships}')
          : errorText(l10n, plan.error!);
    } else if (plan.bySea) {
      routeText = '${l10n.routeBySea(names.place(plan.portId!), '${plan.ships}')} · '
          '${l10n.travelTime(formatDuration(plan.duration))}';
    } else {
      routeText = l10n.goodsByLand(formatDuration(plan.duration));
    }
    final ready = total > 0 && (widget.asRoute || (check != null && check.error == null));
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.asRoute ? l10n.newTradeRoute : l10n.sendGoodsTo(to.name), style: theme.textTheme.titleLarge),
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
              if (widget.asRoute)
                DropdownButton<int>(
                  isExpanded: true,
                  value: _minutes,
                  items: [
                    for (final m in _intervals)
                      DropdownMenuItem(value: m, child: Text(l10n.routeInterval(formatDuration(m * 60000)))),
                  ],
                  onChanged: (m) => setState(() => _minutes = m ?? _minutes),
                ),
              const SizedBox(height: 8),
              Text(l10n.chooseGoods, style: theme.textTheme.titleSmall),
              for (final r in game.content.townResources)
                if (limit(r) >= 1)
                  Row(
                    children: [
                      Icon(resourceIcon(r), size: 18),
                      const SizedBox(width: 6),
                      Expanded(child: Text('${names.resource(r)} (${formatAmount(from.resources[r] ?? 0, lang)})')),
                      CountPicker(
                        value: goods[r] ?? 0,
                        max: limit(r),
                        step: 100,
                        onChanged: (v) => setState(() => _picked[r] = v),
                      ),
                    ],
                  ),
              if (overSea && available.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(l10n.escort, style: theme.textTheme.titleSmall),
                Text(l10n.escortHint, style: theme.textTheme.bodySmall),
                for (final e in available.entries)
                  Row(
                    children: [
                      Expanded(child: Text('${names.unit(e.key)} (${e.value})')),
                      CountPicker(
                        value: escort[e.key] ?? 0,
                        max: e.value,
                        onChanged: (v) => setState(() => _escort[e.key] = v),
                      ),
                    ],
                  ),
              ],
              const SizedBox(height: 8),
              if (total > 0) ...[
                Text(routeText, style: TextStyle(color: plan.ok ? null : theme.colorScheme.error)),
                if (risk > 0)
                  Text(l10n.convoyRisk('${(risk * 100).round()}'), style: TextStyle(color: theme.colorScheme.error)),
                if (check != null && check.error != null && plan.ok)
                  Text(errorText(l10n, check.error!), style: TextStyle(color: theme.colorScheme.error)),
              ],
              const SizedBox(height: 12),
              FilledButton.icon(
                icon: Icon(widget.asRoute ? Icons.sync_alt : Icons.inventory_2),
                onPressed: !ready
                    ? null
                    : () {
                        final result = controller.run((t) => widget.asRoute
                            ? CreateTradeRouteCommand(t, from.id, to.id, goods, _minutes, escort)
                            : SendGoodsCommand(t, from.id, to.id, goods, escort));
                        if (reportResult(context, result)) {
                          Navigator.pop(context);
                        }
                      },
                label: Text(widget.asRoute ? l10n.createRoute : l10n.sendGoods),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
