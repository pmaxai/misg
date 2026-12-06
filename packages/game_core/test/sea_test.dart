import 'dart:convert';

import 'package:game_core/game_core.dart';
import 'package:test/test.dart';

import 'helpers.dart';

/// Island camps, nearest to the first town first.
List<CampState> islandCamps(Game game) {
  final town = firstTown(game);
  return game.state.camps.values.where((c) => game.map.region(c.regionId).island).toList()
    ..sort((a, b) => WorldMap.distance(a.x, a.y, town.x, town.y)
        .compareTo(WorldMap.distance(b.x, b.y, town.x, town.y)));
}

/// Puts a town straight onto [site], as if it had been founded.
Town placeTown(Game game, TownSite site, String id, {Map<String, int>? units}) {
  final town = Town(
    id: id,
    name: id,
    siteId: site.id,
    regionId: site.regionId,
    x: site.x,
    y: site.y,
    citizens: 20,
    buildings: {'town_hall': 1, 'warehouse': 1},
    units: units,
  );
  game.state.towns[id] = town;
  return town;
}

void main() {
  group('fog of war', () {
    test('only the land around the capital is charted at first', () {
      final game = newGame();
      final town = firstTown(game);
      expect(game.isRevealed(town.x, town.y), isTrue);
      expect(game.isRevealed(-1, 0), isFalse);
      expect(game.isRevealed(0, game.map.height), isFalse);
      expect(game.revealedShare, greaterThan(0));
      expect(game.revealedShare, lessThan(0.5));
      final farX = town.x < game.map.width / 2 ? game.map.width - 1 : 0;
      final farY = town.y < game.map.height / 2 ? game.map.height - 1 : 0;
      expect(game.isRevealed(farX, farY), isFalse);
      final before = game.state.revealCount;
      expect(game.execute(DebugRevealCommand(t0)).ok, isTrue);
      expect(game.revealedShare, 1);
      expect(game.isRevealed(farX, farY), isTrue);
      expect(game.state.revealCount, greaterThan(before));
    });

    test('the fog is saved, and older saves see what their towns see', () {
      final game = newGame();
      final json = game.state.toJson();
      final loaded = Game.fromState(game.content, WorldState.fromJson(jsonDecode(jsonEncode(json)) as Map<String, Object?>));
      expect(loaded.revealedShare, game.revealedShare);
      json.remove('revealed');
      final old = Game.fromState(game.content, WorldState.fromJson(jsonDecode(jsonEncode(json)) as Map<String, Object?>));
      expect(old.revealedShare, closeTo(game.revealedShare, 1e-9));
      final view = game.viewAt(t0 + hour);
      expect(view.revealedShare, game.revealedShare);
    });

    test('camps and town sites in the fog cannot be targeted', () {
      final game = newGame();
      final town = firstTown(game);
      town.units['spearman'] = 5;
      town.units['settlers'] = 1;
      town.buildings['palace'] = 1;
      game.state.gold = 5000;
      final camp = game.state.camps.values.firstWhere((c) => !game.isRevealed(c.x, c.y));
      expect(game.execute(SendTroopsCommand(t0, town.id, camp.id, {'spearman': 5}, Mission.raid)).error,
          CommandError.unexplored);
      final site = game.map.allTownSites.firstWhere((s) => !game.isRevealed(s.x, s.y));
      expect(game.execute(SendTroopsCommand(t0, town.id, site.id, {'settlers': 1}, Mission.settle)).error,
          CommandError.unexplored);
    });

    test('scouts chart the land', () {
      final game = newGame();
      final town = firstTown(game);
      (int, int)? target;
      var best = double.infinity;
      for (var y = 0; y < game.map.height; y++) {
        for (var x = 0; x < game.map.width; x++) {
          if (game.map.landmassAt(x, y) == 0 && !game.isRevealed(x, y)) {
            final d = WorldMap.distance(x, y, town.x, town.y);
            if (d < best) {
              best = d;
              target = (x, y);
            }
          }
        }
      }
      final (x, y) = target!;
      expect(game.execute(ExploreCommand(t0, town.id, x, y)).error, CommandError.notEnoughUnits);
      town.units['scout'] = 1;
      final plan = game.planExpedition(town, x, y);
      expect(plan.ok, isTrue);
      expect(plan.bySea, isFalse);
      expect(game.execute(ExploreCommand(t0, town.id, x, y)).ok, isTrue);
      expect(town.units['scout'], isNull);
      final out = game.state.movements.single;
      expect(out.kind, MovementKind.expedition);
      expect(out.isPlayers, isTrue);
      expect(out.arriveAt, t0 + plan.duration);
      expect(game.upcomingEvents().map((e) => e.kind), contains(UpcomingKind.expeditionArrive));
      game.settleTo(out.arriveAt);
      expect(game.isRevealed(x, y), isTrue);
      final report = game.state.reports.first;
      expect(report.kind, ReportKind.expedition);
      expect(report.revealed, greaterThan(0));
      expect(report.defenderId, tileId(x, y));
      final back = game.state.movements.single;
      expect(back.kind, MovementKind.returning);
      game.settleTo(back.arriveAt);
      expect(town.units['scout'], 1);
    });

    test('expeditions are checked', () {
      final game = newGame();
      final town = firstTown(game);
      final island = game.map.regions.firstWhere((r) => r.island);
      expect(game.planExpedition(town, island.x, island.y).error, CommandError.noPort);
      town.buildings['port'] = 1;
      expect(game.execute(ExploreCommand(t0, town.id, island.x, island.y)).error, CommandError.notEnoughShips);
      expect(game.execute(ExploreCommand(t0, town.id, -1, 0)).error, CommandError.unknownTarget);
      expect(game.execute(ExploreCommand(t0, 'nope', 1, 1)).error, CommandError.unknownTown);
    });
  });

  group('ships', () {
    test('the capital is on the coast and may have a port', () {
      final game = newGame();
      final town = firstTown(game);
      expect(game.map.isCoastal(town.x, town.y), isTrue);
      expect(game.map.landingOf(town.x, town.y), game.map.harborOf(town.x, town.y));
      town.buildings['town_hall'] = 2;
      game.execute(DebugGrantCommand(t0, town.id, {'wood': 1000, 'stone': 1000}, 0, 0));
      expect(game.checkBuild(town, 'port'), isNull);
    });

    test('the shipyard builds ships in a queue', () {
      final game = newGame();
      final town = firstTown(game);
      expect(game.checkBuildShips(town, 'cog', 1), CommandError.requirementsMissing);
      expect(game.maxShips(town, 'cog'), 0);
      town.buildings
        ..['port'] = 1
        ..['shipyard'] = 1;
      town.resources
        ..['wood'] = 5000
        ..['stone'] = 5000
        ..['iron'] = 5000;
      game.state.gold = 1000;
      expect(game.checkBuildShips(town, 'dragon', 1), CommandError.unknownShip);
      expect(game.checkBuildShips(town, 'cog', 0), CommandError.invalidCount);
      expect(game.maxShips(town, 'cog'), 8);
      expect(game.maxShips(town, 'dragon'), 0);
      final upkeep = game.state.goldPerHour;
      expect(game.execute(BuildShipsCommand(t0, town.id, 'cog', 2)).ok, isTrue);
      expect(game.state.gold, 760);
      expect(town.resources['wood'], 4100);
      expect(game.state.goldPerHour, closeTo(upkeep - 6, 1e-9));
      final each = game.shipBuildDuration(town, 'cog');
      expect(each, 1455000);
      expect(game.upcomingEvents().map((e) => e.kind), contains(UpcomingKind.shipsDone));
      game.commitTo(t0 + each);
      expect(town.ships['cog'], 1);
      game.settleTo(t0 + 2 * each);
      expect(town.ships['cog'], 2);
      expect(town.shipQueue, isEmpty);

      game.state.gold = 0;
      expect(game.execute(BuildShipsCommand(t0 + 2 * each, town.id, 'cog', 1)).error, CommandError.notEnoughGold);
      town.resources['wood'] = 0;
      expect(game.checkBuildShips(town, 'cog', 1), CommandError.notEnoughResources);
      expect(game.execute(BuildShipsCommand(t0 + 2 * each, 'nope', 'cog', 1)).error, CommandError.unknownTown);
    });

    test('only coastal towns may have a port', () {
      final game = newGame();
      final site = game.map.allTownSites.firstWhere(
          (s) => !s.outpostOnly && !game.map.region(s.regionId).island && !game.map.isCoastal(s.x, s.y));
      final inland = placeTown(game, site, 't9');
      expect(game.checkBuild(inland, 'port'), CommandError.notHere);
    });

    test('troops sail to an island camp and the cogs come home', () {
      final game = newGame();
      final town = harborTown(game);
      game.execute(DebugRevealCommand(t0));
      town.units['spearman'] = 100;
      final camp = islandCamps(game).first;
      final army = {'spearman': 50};
      final plan = game.routeTo(town, camp.id, units: army);
      expect(plan.ok, isTrue, reason: '${plan.error}');
      expect(plan.bySea, isTrue);
      expect(plan.portId, town.id);
      expect(plan.ships, 2);
      expect(plan.seaTiles, greaterThan(0));
      expect(game.execute(SendTroopsCommand(t0, town.id, camp.id, army, Mission.raid)).ok, isTrue);
      expect(town.ships['cog'], isNull);
      final out = game.state.movements.single;
      expect(out.ships, {'cog': 2});
      expect(out.viaId, isNull);
      expect(out.arriveAt, t0 + plan.duration);
      expect(game.routeTo(town, camp.id, units: {'spearman': 1}).error, CommandError.notEnoughShips);
      game.settleTo(out.arriveAt);
      expect(game.state.reports.first.kind, ReportKind.raid);
      final back = game.state.movements.single;
      expect(back.kind, MovementKind.returning);
      expect(back.ships, {'cog': 2});
      game.settleTo(back.arriveAt);
      expect(town.ships['cog'], 2);
    });

    test('settlers found a town on an island', () {
      final game = newGame();
      final town = harborTown(game, cogs: 1);
      town.buildings['palace'] = 1;
      town.units['settlers'] = 1;
      game.execute(DebugRevealCommand(t0));
      final site = nearestIslandSite(game);
      final plan = game.routeTo(town, site.id, units: {'settlers': 1});
      expect(plan.ships, 1);
      expect(game.execute(SendTroopsCommand(t0, town.id, site.id, {'settlers': 1}, Mission.settle)).ok, isTrue);
      game.settleTo(game.state.movements.single.arriveAt);
      expect(game.state.towns.length, 2);
      final colony = game.state.towns.values.last;
      expect(colony.siteId, site.id);
      expect(game.map.region(colony.regionId).island, isTrue);
      final back = game.state.movements.single;
      expect(back.units, isEmpty);
      expect(back.ships, {'cog': 1});
      expect(game.upcomingEvents().where((e) => e.kind == UpcomingKind.troopsHome), isEmpty);
      game.settleTo(back.arriveAt);
      expect(town.ships['cog'], 1);
    });

    test('troops from an inland town march to a port', () {
      final game = newGame();
      final capital = harborTown(game);
      game.execute(DebugRevealCommand(t0));
      final site = game.map.allTownSites.firstWhere(
          (s) => !s.outpostOnly && !game.map.region(s.regionId).island && !game.map.isCoastal(s.x, s.y));
      final inland = placeTown(game, site, 't9', units: {'scout': 4});
      final camp = islandCamps(game).first;
      final plan = game.routeTo(inland, camp.id, units: {'scout': 4});
      expect(plan.portId, capital.id);
      expect(plan.duration, greaterThan(game.routeTo(capital, camp.id, units: {'scout': 4}).duration));
      expect(game.execute(SendTroopsCommand(t0, inland.id, camp.id, {'scout': 4}, Mission.scout)).ok, isTrue);
      final out = game.state.movements.single;
      expect(out.viaId, capital.id);
      expect(capital.ships['cog'], 1);
      game.settleTo(out.arriveAt);
      final back = game.state.movements.single;
      expect(back.shipsHome, capital.id);
      game.settleTo(back.arriveAt);
      expect(capital.ships['cog'], 2);
      expect(inland.ships, isEmpty);
    });

    test('explorers chart the sea and discover islands', () {
      final game = newGame();
      final town = harborTown(game, cogs: 0);
      final hidden = game.map.regions.where((r) => r.island && !game.isRevealed(r.x, r.y)).toList()
        ..sort((a, b) => WorldMap.distance(a.x, a.y, town.x, town.y)
            .compareTo(WorldMap.distance(b.x, b.y, town.x, town.y)));
      final island = hidden.first;
      final plan = game.planExpedition(town, island.x, island.y);
      expect(plan.ok, isTrue, reason: '${plan.error}');
      expect(plan.portId, town.id);
      expect(game.execute(ExploreCommand(t0, town.id, island.x, island.y)).ok, isTrue);
      expect(town.ships['explorer'], isNull);
      expect(game.planExpedition(town, island.x, island.y).error, CommandError.notEnoughShips);
      final out = game.state.movements.single;
      expect(out.ships, {'explorer': 1});
      expect(out.toId, tileId(island.x, island.y));
      game.settleTo(out.arriveAt);
      expect(game.isRevealed(island.x, island.y), isTrue);
      final report = game.state.reports.first;
      expect(report.kind, ReportKind.expedition);
      expect(report.discovered, contains(island.id));
      expect(report.revealed, greaterThan(0));
      game.settleTo(game.state.movements.single.arriveAt);
      expect(town.ships['explorer'], 1);
    });

    test('an expedition can be called back', () {
      final game = newGame();
      final town = harborTown(game, cogs: 0);
      final island = game.map.regions.firstWhere((r) => r.island && !game.isRevealed(r.x, r.y));
      game.execute(ExploreCommand(t0, town.id, island.x, island.y));
      final out = game.state.movements.single;
      expect(game.execute(RecallCommand(t0 + 1000, out.id)).ok, isTrue);
      final back = game.state.movements.single;
      expect(back.ships, {'explorer': 1});
      game.settleTo(back.arriveAt);
      expect(town.ships['explorer'], 1);
      expect(game.state.reports, isEmpty);
    });
  });

  group('goods', () {
    test('caravans carry goods overland, cogs over the sea', () {
      final game = newGame();
      final capital = harborTown(game, cogs: 1);
      game.execute(DebugRevealCommand(t0));
      final site = game.map.allTownSites.firstWhere(
          (s) => !s.outpostOnly && !game.map.region(s.regionId).island && s.id != capital.siteId);
      final colony = placeTown(game, site, 't8');
      capital.resources['wood'] = 900;
      expect(game.execute(SendGoodsCommand(t0, capital.id, colony.id, {'wood': 300})).ok, isTrue);
      expect(capital.resources['wood'], 600);
      final caravan = game.state.movements.single;
      expect(caravan.kind, MovementKind.transport);
      expect(caravan.ships, isEmpty);
      expect(caravan.arriveAt - t0, game.routeTo(capital, colony.id, goods: 300).duration);
      expect(game.upcomingEvents().map((e) => e.kind), contains(UpcomingKind.goodsArrive));
      final before = colony.resources['wood'] ?? 0;
      game.settleTo(caravan.arriveAt);
      expect(colony.resources['wood'], greaterThanOrEqualTo(before + 300));
      expect(game.state.movements, isEmpty);

      final islandTown = placeTown(game, nearestIslandSite(game), 't7');
      final now = caravan.arriveAt;
      expect(game.execute(SendGoodsCommand(now, capital.id, islandTown.id, {'wood': 600})).error,
          CommandError.notEnoughShips);
      expect(game.execute(SendGoodsCommand(now, capital.id, islandTown.id, {'wood': 400})).ok, isTrue);
      final cog = game.state.movements.single;
      expect(cog.ships, {'cog': 1});
      expect(capital.ships['cog'], isNull);
      game.settleTo(cog.arriveAt);
      expect(islandTown.resources['wood'], greaterThanOrEqualTo(400));
      game.settleTo(game.state.movements.single.arriveAt);
      expect(capital.ships['cog'], 1);

      final later = game.now;
      CommandError? send(String from, String to, Map<String, int> goods) =>
          game.execute(SendGoodsCommand(later, from, to, goods)).error;
      expect(send(capital.id, capital.id, {'wood': 1}), CommandError.sameTown);
      expect(send(capital.id, 'nope', {'wood': 1}), CommandError.unknownTown);
      expect(send(capital.id, colony.id, {}), CommandError.invalidCount);
      expect(send(capital.id, colony.id, {'gold': 1}), CommandError.invalidCount);
      expect(send(capital.id, colony.id, {'wood': 1000000}), CommandError.notEnoughResources);
    });
  });

  group('wine and towns', () {
    test('wine in the tavern makes citizens happier while it lasts', () {
      final game = newGame();
      final town = firstTown(game);
      town.buildings['tavern'] = 2;
      town.resources['wine'] = 100;
      game.execute(DebugGrantCommand(t0, town.id, {}, 0, 0));
      expect(game.winePerHour(town), 4);
      expect(town.wineServed, isTrue);
      expect(game.happiness(town).tavern, 24);
      expect(town.productionPerHour['wine'], closeTo(-4, 1e-9));
      game.settleTo(t0 + 30 * hour);
      expect(town.wineServed, isFalse);
      expect(game.happiness(town).tavern, 0);
      expect(town.resources['wine']!, greaterThanOrEqualTo(0));
      expect(town.resources['wine']!, lessThan(1));
    });

    test('colonisation allows one more town and navigation speeds up ships', () {
      final game = newGame();
      final towns = game.maxTowns;
      final cog = game.content.ship('cog');
      final pace = game.shipMinutesPerTile(cog);
      game.state.technologies.addAll(['colonisation', 'navigation']);
      expect(game.maxTowns, towns + 1);
      expect(game.shipMinutesPerTile(cog), closeTo(pace * 0.8, 1e-9));
    });
  });
}
