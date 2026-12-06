import 'package:game_core/game_core.dart';

import '../game/format.dart';
import '../l10n/app_localizations.dart';

/// Player-facing names for things in the world.
class Names {
  Names(this.l10n, this.lang, this.game);

  final AppLocalizations l10n;
  final String lang;
  final Game game;

  String building(String id) => tr(game.content.building(id).name, lang);

  String unit(String id) => tr(game.content.unit(id).name, lang);

  String resource(String id) => tr(game.content.resources[id]?.name ?? LocalizedText({'en': id}), lang);

  String site(String defId) => tr(game.content.site(defId).name, lang);

  String tech(String id) => tr(game.content.tech(id).name, lang);

  String ship(String id) => tr(game.content.ship(id).name, lang);

  String islandSize(IslandSize size) => switch (size) {
        IslandSize.small => l10n.islandSmall,
        IslandSize.medium => l10n.islandMedium,
        IslandSize.large => l10n.islandLarge,
      };

  /// `Medium island · Vineyard`, or null on the mainland.
  String? islandInfo(String regionId) {
    final region = game.map.region(regionId);
    final size = region.islandSize;
    if (!region.island || size == null) {
      return null;
    }
    final luxury = region.sites.where((s) => WorldMap.luxurySites.contains(s.defId)).firstOrNull;
    return l10n.islandInfo(islandSize(size), luxury == null ? '' : site(luxury.defId));
  }

  /// `Wood 300, Wine 50`
  String goods(Map<String, double> goods) => [
        for (final e in goods.entries)
          if (e.value >= 1) '${resource(e.key)} ${formatAmount(e.value, lang)}',
      ].join(', ');

  /// `Cog × 2, Explorer × 1`
  String ships(Map<String, int> ships) => [
        for (final e in ships.entries)
          if (e.value > 0) l10n.unitCount(ship(e.key), formatAmount(e.value, lang)),
      ].join(', ');

  /// A town's name or a camp's description.
  String place(String id) {
    final town = game.state.towns[id];
    if (town != null) {
      return town.name;
    }
    final camp = game.state.camps[id];
    if (camp != null) {
      return camp.pirate ? l10n.pirateBase('${camp.level}') : l10n.campLevel('${camp.level}');
    }
    final site = game.map.findTownSite(id);
    if (site != null) {
      for (final town in game.state.towns.values) {
        if (town.siteId == id) {
          return town.name;
        }
      }
      return site.outpostOnly ? l10n.outpostSite : l10n.freeTownSite;
    }
    final tile = parseTileId(id);
    if (tile != null) {
      return game.map.isWater(tile.$1, tile.$2) ? l10n.placeUncharted : l10n.placeTile('${tile.$1}', '${tile.$2}');
    }
    return id;
  }

  /// `Spearman × 12, Scout × 2`
  String army(Map<String, int> units) => [
        for (final e in units.entries)
          if (e.value > 0) l10n.unitCount(unit(e.key), formatAmount(e.value, lang)),
      ].join(', ');

  String reportTitle(Report report) {
    final pirate = game.state.camps[report.defenderId]?.pirate ?? false;
    final target = report.campLevel > 0
        ? (pirate ? l10n.pirateBase('${report.campLevel}') : l10n.campLevel('${report.campLevel}'))
        : place(report.defenderId);
    return switch (report.kind) {
      ReportKind.raid => report.attackerWon ? l10n.reportRaidWon(target) : l10n.reportRaidLost(target),
      ReportKind.scout => report.attackerWon ? l10n.reportScoutWon(target) : l10n.reportScoutLost(target),
      ReportKind.defense => report.attackerWon
          ? l10n.reportDefenseLost(place(report.defenderId))
          : l10n.reportDefenseWon(place(report.defenderId)),
      ReportKind.settle => report.attackerWon ? l10n.reportSettleWon(place(report.defenderId)) : l10n.reportSettleLost,
      ReportKind.expedition => l10n.reportExpedition(formatAmount(report.revealed, lang)),
      ReportKind.convoy => report.attackerWon
          ? l10n.reportConvoyLost(place(report.defenderId))
          : l10n.reportConvoyWon(place(report.defenderId)),
    };
  }

  String movementTitle(Movement m) => switch (m.kind) {
        MovementKind.raid => l10n.movementRaid(place(m.toId)),
        MovementKind.scout => l10n.movementScout(place(m.toId)),
        MovementKind.returning when m.units.isEmpty && m.loot.isEmpty =>
          l10n.movementShipsHome(place(m.shipsHome)),
        MovementKind.returning => l10n.movementReturn(place(m.fromId)),
        MovementKind.settle => l10n.movementSettle(place(m.toId)),
        MovementKind.barbarianRaid || MovementKind.barbarianReturn => (game.state.camps[m.fromId]?.pirate ?? false)
            ? l10n.attackFromPirates('${_campLevel(m.fromId)}')
            : l10n.attackFrom('${_campLevel(m.fromId)}'),
        MovementKind.expedition => l10n.movementExpedition(place(m.toId)),
        MovementKind.transport => l10n.movementTransport(place(m.toId)),
      };

  int _campLevel(String id) => game.state.camps[id]?.level ?? 0;

  /// Notification text for an upcoming event (PRG-07).
  ({String title, String body})? notification(UpcomingEvent event) {
    final town = game.state.towns[event.townId]?.name ?? '';
    final body = switch (event.kind) {
      UpcomingKind.buildingDone => l10n.notifBuildingDone(building(event.subject), '${event.level}', town),
      UpcomingKind.unitsDone => l10n.notifUnitsDone('${event.level}', unit(event.subject), town),
      UpcomingKind.troopsArrive => l10n.notifTroopsArrive(place(event.subject)),
      UpcomingKind.troopsHome => l10n.notifTroopsHome(town),
      UpcomingKind.attackIncoming => l10n.notifAttack(town),
      UpcomingKind.storageAlmostFull => l10n.notifStorage(resource(event.subject), town),
      UpcomingKind.shipsDone => l10n.notifShipsDone('${event.level}', ship(event.subject), town),
      UpcomingKind.expeditionArrive => l10n.notifExpedition(place(event.subject)),
      UpcomingKind.goodsArrive => l10n.notifGoods(town),
    };
    return (title: l10n.appTitle, body: body);
  }
}
