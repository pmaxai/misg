import 'package:game_core/game_core.dart';
import 'package:test/test.dart';

import 'helpers.dart';

/// Free mainland town sites, nearest to the capital first.
List<TownSite> freeSites(Game game) {
  final town = firstTown(game);
  return game.map.allTownSites
      .where((s) => !s.outpostOnly && !game.map.region(s.regionId).island && s.id != town.siteId)
      .toList()
    ..sort((a, b) => WorldMap.distance(a.x, a.y, town.x, town.y).compareTo(WorldMap.distance(b.x, b.y, town.x, town.y)));
}

Game readyToSettle({int palace = 1}) {
  final game = newGame();
  final town = firstTown(game);
  town.buildings
    ..['town_hall'] = 4
    ..['palace'] = palace;
  town.units['settlers'] = 1;
  game.state.gold = 5000;
  game.execute(DebugRevealCommand(t0));
  return game;
}

void main() {
  group('founding towns', () {
    test('settlers found a town on a free site', () {
      final game = readyToSettle();
      final site = freeSites(game).first;
      expect(game.maxTowns, 2);
      final result = game.execute(SendTroopsCommand(t0, 't1', site.id, {'settlers': 1}, Mission.settle));
      expect(result.ok, isTrue, reason: '$result');
      expect(game.state.gold, 4000);
      expect(game.settlersUnderway, 1);
      final move = game.state.movements.single;
      expect(move.kind, MovementKind.settle);
      expect(move.isPlayers, isTrue);
      expect(game.upcomingEvents().map((e) => e.kind), contains(UpcomingKind.troopsArrive));

      game.settleTo(move.arriveAt);
      expect(game.state.towns, hasLength(2));
      final colony = game.state.towns.values.last;
      expect(colony.siteId, site.id);
      expect(colony.citizens, 20);
      expect(colony.resources['wood'], 300);
      expect(colony.level('town_hall'), 1);
      expect(colony.level('warehouse'), 1);
      expect(game.state.movements, isEmpty);
      final report = game.state.reports.first;
      expect(report.kind, ReportKind.settle);
      expect(report.attackerWon, isTrue);
      expect(report.defenderId, colony.id);
      expect(game.state.capitalId, 't1');
      expect(game.isCapital(firstTown(game)), isTrue);
      expect(game.isCapital(colony), isFalse);
    });

    test('other towns suffer corruption until a governor arrives', () {
      final game = readyToSettle();
      final site = freeSites(game).first;
      game.execute(SendTroopsCommand(t0, 't1', site.id, {'settlers': 1}, Mission.settle));
      game.settleTo(game.state.movements.single.arriveAt);
      final capital = firstTown(game);
      final colony = game.state.towns.values.last;
      expect(game.corruption(capital), 0);
      expect(game.corruption(colony), closeTo(0.08, 1e-9));
      expect(colony.productionPerHour['wood'], closeTo(12 * 0.92, 1e-9));
      expect(game.happiness(colony).corruption, closeTo(-8, 1e-9));
      expect(game.checkBuild(colony, 'palace'), CommandError.notHere);
      expect(game.checkBuild(capital, 'governor'), CommandError.notHere);
      expect(game.checkBuild(colony, 'governor'), CommandError.requirementsMissing);
      colony.buildings['town_hall'] = 2;
      colony.resources.addAll({'wood': 1000, 'stone': 1000, 'iron': 1000});
      expect(game.checkBuild(colony, 'governor'), isNull);
      colony.buildings['governor'] = 1;
      expect(game.corruption(colony), 0);
    });

    test('settling is checked', () {
      final game = readyToSettle(palace: 0);
      final sites = freeSites(game);
      final camp = nearestCamp(game);
      final island = nearestIslandSite(game);
      final outpost = game.map.allTownSites.firstWhere((s) => s.outpostOnly);
      firstTown(game).units['spearman'] = 5;
      CommandError? send(String target, Map<String, int> units, [Mission mission = Mission.settle]) =>
          game.execute(SendTroopsCommand(t0, 't1', target, units, mission)).error;

      expect(send(sites[0].id, {'settlers': 1}), CommandError.townLimit);
      firstTown(game).buildings['palace'] = 1;
      expect(send('nope', {'settlers': 1}), CommandError.unknownTarget);
      expect(send(island.id, {'settlers': 1}), CommandError.noPort);
      expect(send(outpost.id, {'settlers': 1}), CommandError.notHere);
      expect(send(firstTown(game).siteId, {'settlers': 1}), CommandError.siteTaken);
      expect(send(sites[0].id, {}), CommandError.noUnits);
      expect(send(sites[0].id, {'dragon': 1}), CommandError.unknownUnit);
      expect(send(sites[0].id, {'settlers': 2}), CommandError.notEnoughUnits);
      expect(send(sites[0].id, {'spearman': 2}), CommandError.wrongMission);
      expect(send(camp.id, {'settlers': 1}, Mission.raid), CommandError.wrongMission);
      firstTown(game).units['settlers'] = 2;
      expect(send(sites[0].id, {'settlers': 2}), CommandError.invalidCount);
      game.state.gold = 10;
      expect(send(sites[0].id, {'settlers': 1}), CommandError.notEnoughGold);
      game.state.gold = 5000;
      expect(send(sites[0].id, {'settlers': 1, 'spearman': 2}), isNull);
      expect(send(sites[0].id, {'settlers': 1}), CommandError.siteTaken);
      expect(send(sites[1].id, {'settlers': 1}), CommandError.townLimit);
      expect(game.execute(SendTroopsCommand(t0, 'x', sites[1].id, {'settlers': 1}, Mission.settle)).error,
          CommandError.unknownTown);
    });

    test('recalled settlers bring the gold back', () {
      final game = readyToSettle();
      final site = freeSites(game).first;
      game.execute(SendTroopsCommand(t0, 't1', site.id, {'settlers': 1}, Mission.settle));
      final id = game.state.movements.single.id;
      expect(game.execute(RecallCommand(t0 + 1000, id)).ok, isTrue);
      expect(game.state.gold, closeTo(5000, 1));
      game.settleTo(game.state.movements.single.arriveAt);
      expect(firstTown(game).units['settlers'], 1);
    });

    test('settlers whose site was taken on the way turn back', () {
      final game = readyToSettle(palace: 2);
      final site = freeSites(game).first;
      firstTown(game).units['spearman'] = 3;
      game.execute(SendTroopsCommand(t0, 't1', site.id, {'settlers': 1, 'spearman': 3}, Mission.settle));
      final move = game.state.movements.single;
      game.state.towns['t99'] = Town(
        id: 't99',
        name: 'Squatter',
        siteId: site.id,
        regionId: site.regionId,
        x: site.x,
        y: site.y,
        citizens: 5,
      );
      game.settleTo(move.arriveAt);
      expect(game.state.reports.first.kind, ReportKind.settle);
      expect(game.state.reports.first.attackerWon, isFalse);
      expect(game.state.gold, greaterThanOrEqualTo(4999));
      final back = game.state.movements.single;
      expect(back.kind, MovementKind.returning);
      expect(back.units, {'settlers': 1, 'spearman': 3});
    });

    test('an escort comes home after the town is founded', () {
      final game = readyToSettle();
      final site = freeSites(game).first;
      firstTown(game).units['spearman'] = 4;
      game.execute(SendTroopsCommand(t0, 't1', site.id, {'settlers': 1, 'spearman': 4}, Mission.settle));
      game.settleTo(game.state.movements.single.arriveAt);
      final back = game.state.movements.single;
      expect(back.units, {'spearman': 4});
      game.settleTo(back.arriveAt);
      expect(firstTown(game).units['spearman'], 4);
    });

    test('a world with two towns replays exactly', () {
      final game = newGame(seed: 21);
      game.execute(const DebugGrantCommand(t0, 't1', {'wood': 20000, 'stone': 20000, 'iron': 20000}, 9000));
      void build(String id) {
        expect(game.execute(BuildCommand(game.now, 't1', id)).ok, isTrue, reason: id);
        game.settleTo(firstTown(game).buildQueue.single.endAt);
      }

      build('town_hall');
      build('town_hall');
      build('town_hall');
      build('palace');
      expect(game.maxTowns, 2);
      expect(game.execute(RecruitCommand(game.now, 't1', 'settlers', 1)).ok, isTrue);
      game.settleTo(firstTown(game).recruitQueue.single.endAt);
      final site = freeSites(game).first;
      expect(game.execute(SendTroopsCommand(game.now, 't1', site.id, {'settlers': 1}, Mission.settle)).ok, isTrue);
      game.settleTo(game.state.movements.single.arriveAt + hour);
      expect(game.state.towns, hasLength(2));
      expect(stateJson(SaveFile.replay(loadContent(), game)), stateJson(game));
    });

    test('civilians never fight', () {
      final combat = Combat(loadContent().units);
      final attack = combat.fight(attackers: {'settlers': 5}, defenders: {});
      expect(attack.attackStrength, 0);
      expect(attack.attackerWon, isFalse);
      expect(combat.defenseAgainst({'settlers': 3}, {'infantry': 1, 'cavalry': 0, 'ranged': 0}), 6);
    });
  });
}
