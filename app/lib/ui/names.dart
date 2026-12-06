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

  /// A town's name or a camp's description.
  String place(String id) {
    final town = game.state.towns[id];
    if (town != null) {
      return town.name;
    }
    final camp = game.state.camps[id];
    if (camp != null) {
      return l10n.campLevel('${camp.level}');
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
    return id;
  }

  /// `Spearman × 12, Scout × 2`
  String army(Map<String, int> units) => [
        for (final e in units.entries)
          if (e.value > 0) l10n.unitCount(unit(e.key), formatAmount(e.value, lang)),
      ].join(', ');

  String reportTitle(Report report) {
    final target = report.campLevel > 0 ? l10n.campLevel('${report.campLevel}') : place(report.defenderId);
    return switch (report.kind) {
      ReportKind.raid => report.attackerWon ? l10n.reportRaidWon(target) : l10n.reportRaidLost(target),
      ReportKind.scout => report.attackerWon ? l10n.reportScoutWon(target) : l10n.reportScoutLost(target),
      ReportKind.defense => report.attackerWon
          ? l10n.reportDefenseLost(place(report.defenderId))
          : l10n.reportDefenseWon(place(report.defenderId)),
      ReportKind.settle => report.attackerWon ? l10n.reportSettleWon(place(report.defenderId)) : l10n.reportSettleLost,
    };
  }

  String movementTitle(Movement m) => switch (m.kind) {
        MovementKind.raid => l10n.movementRaid(place(m.toId)),
        MovementKind.scout => l10n.movementScout(place(m.toId)),
        MovementKind.returning => l10n.movementReturn(place(m.fromId)),
        MovementKind.settle => l10n.movementSettle(place(m.toId)),
        MovementKind.barbarianRaid || MovementKind.barbarianReturn => l10n.attackFrom('${_campLevel(m.fromId)}'),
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
    };
    return (title: l10n.appTitle, body: body);
  }
}
