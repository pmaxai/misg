import 'dart:convert';

import 'package:game_core/game_core.dart';
import 'package:test/test.dart';

import 'helpers.dart';

/// Content where every convoy near a pirate base is attacked.
GameContent riskyContent() {
  final files = contentJson();
  final pirates = (files['barbarians']!['pirates']! as Map<String, Object?>)
    ..['routeRiskPerBase'] = 1.0
    ..['routeRiskMax'] = 1.0;
  files['barbarians']!['pirates'] = pirates;
  return parseEdited(files);
}

void main() {
  group('pirates', () {
    test('pirate bases sit on remote islands', () {
      final game = newGame();
      final config = game.content.pirates;
      final bases = game.state.camps.values.where((c) => c.pirate).toList();
      expect(bases.length, greaterThanOrEqualTo(config.minBases));
      for (final b in bases) {
        expect(game.map.region(b.regionId).island, isTrue);
        expect(game.map.landmassAt(b.x, b.y), game.map.landmassOfRegion(b.regionId));
        expect(b.level, inInclusiveRange(config.minLevel, config.maxLevel));
        expect(b.troops.values.every((v) => v > 0), isTrue);
      }
      expect(game.state.piratesPlaced, isTrue);
      expect(game.state.nextPirateRaidAt, greaterThan(game.state.protectionEndsAt));
      expect(game.activePirates.length, bases.length);
    });

    test('older saves get their pirates when loaded', () {
      final game = newGame();
      final json = game.state.toJson();
      json['camps'] = [
        for (final c in game.state.camps.values)
          if (!c.pirate) c.toJson(),
      ];
      json.remove('piratesPlaced');
      json['nextPirateRaidAt'] = 0;
      final loaded =
          Game.fromState(game.content, WorldState.fromJson(jsonDecode(jsonEncode(json)) as Map<String, Object?>));
      expect(loaded.state.camps.values.where((c) => c.pirate).length,
          game.state.camps.values.where((c) => c.pirate).length);
      expect(loaded.state.nextPirateRaidAt, greaterThan(0));
    });

    test('pirates raid coastal towns near their bases', () {
      final game = newGame();
      game.state.gold = 1e9;
      final base = game.state.camps.values.firstWhere((c) => c.pirate);
      final site = coastalSiteNear(game, base.x, base.y);
      final town = placeTown(game, site, 't9');
      game.execute(DebugRevealCommand(t0));
      final threat = game.pirateThreat();
      expect(threat[town.id], isNotNull);
      expect(threat[town.id]!.perDay, inExclusiveRange(0, 2.0001));
      game.settleTo(game.state.nextPirateRaidAt);
      final raid = game.state.movements
          .firstWhere((m) => m.kind == MovementKind.barbarianRaid && game.state.camps[m.fromId]!.pirate);
      expect(threat.keys, contains(raid.toId));
      expect(game.upcomingEvents().map((e) => e.kind), contains(UpcomingKind.attackIncoming));
      game.settleTo(raid.arriveAt);
      final report = game.state.reports.firstWhere((r) => r.attackerId == raid.fromId);
      expect(report.kind, ReportKind.defense);
      expect(report.defenderId, raid.toId);
    });

    test('pirates fall on convoys; an escort can drive them off', () {
      final game = newGame(content: riskyContent());
      final capital = harborTown(game, cogs: 6);
      game.execute(DebugRevealCommand(t0));
      final base = game.state.camps.values.firstWhere((c) => c.pirate);
      final dest = placeTown(game, coastalSiteNear(game, base.x, base.y), 't9');
      expect(game.basesNearRoute(capital, dest.x, dest.y), isNotEmpty);
      expect(game.convoyRisk(capital, dest, goods: 400), 1.0);
      capital.resources['wood'] = 900;

      expect(game.execute(SendGoodsCommand(t0, capital.id, dest.id, {'wood': 400})).ok, isTrue);
      final first = game.state.movements.firstWhere((m) => m.kind == MovementKind.transport);
      game.settleTo(first.arriveAt);
      final lost = game.state.reports.firstWhere((r) => r.kind == ReportKind.convoy);
      expect(lost.attackerWon, isTrue);
      expect(lost.attackerId, startsWith('p'));
      expect(lost.loot['wood'], 120);

      capital.units['swordsman'] = 300;
      capital.resources['wood'] = 900;
      final now = game.now;
      expect(game.execute(SendGoodsCommand(now, capital.id, dest.id, {'wood': 400}, {'dragon': 1})).error,
          CommandError.unknownUnit);
      expect(game.execute(SendGoodsCommand(now, capital.id, dest.id, {'wood': 400}, {'swordsman': 999})).error,
          CommandError.notEnoughUnits);
      final escort = game.execute(SendGoodsCommand(now, capital.id, dest.id, {'wood': 400}, {'swordsman': 200}));
      expect(escort.ok, isTrue, reason: '$escort');
      final second = game.state.movements.lastWhere((m) => m.kind == MovementKind.transport);
      expect(second.units, {'swordsman': 200});
      game.settleTo(second.arriveAt);
      final won = game.state.reports.firstWhere((r) => r.kind == ReportKind.convoy);
      expect(won.attackerWon, isFalse);
      expect(won.loot, isEmpty);
      final back = game.state.movements.firstWhere((m) => m.kind == MovementKind.returning && m.units.isNotEmpty);
      game.settleTo(back.arriveAt);
      expect(capital.units['swordsman'], greaterThan(100));

      final mainland = game.map.allTownSites.firstWhere((s) =>
          !s.outpostOnly && !game.map.region(s.regionId).island && s.id != capital.siteId);
      final inland = placeTown(game, mainland, 't8');
      expect(game.execute(SendGoodsCommand(game.now, capital.id, inland.id, {'wood': 10}, {'swordsman': 5})).error,
          CommandError.wrongMission);
    });
  });

  group('outposts', () {
    test('settlers found an outpost on a small island', () {
      final game = newGame();
      final capital = harborTown(game, cogs: 1);
      capital.units['settlers'] = 1;
      game.execute(DebugRevealCommand(t0));
      final site = game.map.allTownSites.where((s) => s.outpostOnly).reduce((a, b) =>
          WorldMap.distance(a.x, a.y, capital.x, capital.y) <= WorldMap.distance(b.x, b.y, capital.x, capital.y)
              ? a
              : b);
      final gold = game.state.gold;
      final result = game.execute(SendTroopsCommand(t0, capital.id, site.id, {'settlers': 1}, Mission.settle));
      expect(result.ok, isTrue, reason: '$result');
      expect(game.state.gold, gold - game.balance.outpostGold);
      expect(game.outpostsUnderway, 1);
      expect(game.settlersUnderway, 0);
      game.settleTo(game.state.movements.single.arriveAt);
      final outpost = game.state.towns.values.last;
      expect(outpost.outpost, isTrue);
      expect(outpost.citizens, 0);
      expect(outpost.level('port'), 1);
      expect(game.townCount, 1);
      expect(game.outpostCount, 1);
      expect(game.corruption(outpost), 0);
      final yields = outpost.productionPerHour.values.where((v) => v > 0);
      expect(yields, isNotEmpty);
      expect(yields.every((v) => v == game.balance.outpostProductionPerSitePerHour), isTrue);
      expect(game.checkBuild(outpost, 'barracks'), CommandError.notHere);
      expect(game.checkBuild(outpost, 'watchtower'), isNot(CommandError.notHere));
      expect(game.placementAllowed(outpost, game.content.building('palace')), isFalse);
    });

    test('the number of outposts is limited', () {
      final game = newGame();
      final capital = harborTown(game, cogs: 1);
      capital.units['settlers'] = 1;
      game.execute(DebugRevealCommand(t0));
      final sites = game.map.allTownSites.where((s) => s.outpostOnly).toList();
      for (var i = 0; i < game.balance.maxOutposts; i++) {
        placeTown(game, sites[i], 'o$i', outpost: true);
      }
      final free = sites[game.balance.maxOutposts];
      expect(game.execute(SendTroopsCommand(t0, capital.id, free.id, {'settlers': 1}, Mission.settle)).error,
          CommandError.townLimit);
    });
  });

  group('trade routes', () {
    test('a route ships goods again and again and waits when short', () {
      final game = newGame();
      final capital = firstTown(game);
      game.execute(DebugRevealCommand(t0));
      final site = game.map.allTownSites.firstWhere(
          (s) => !s.outpostOnly && !game.map.region(s.regionId).island && s.id != capital.siteId);
      final colony = placeTown(game, site, 't9');
      capital.resources['wood'] = 1000;
      CommandError? create(int time, [int minutes = 60]) =>
          game.execute(CreateTradeRouteCommand(time, capital.id, colony.id, {'wood': 300}, minutes)).error;
      expect(create(t0), CommandError.routeLimit);
      capital.buildings['market'] = 1;
      expect(game.routeSlots(capital), 1);
      expect(create(t0, 5), CommandError.invalidCount);
      expect(create(t0), isNull);
      expect(capital.resources['wood'], 700);
      final route = game.state.tradeRoutes.single;
      expect(route.paused, isFalse);
      expect(route.nextAt, t0 + hour);
      expect(game.state.movements.where((m) => m.kind == MovementKind.transport), hasLength(1));
      expect(create(t0), CommandError.routeLimit);
      expect(game.routesFrom(capital), [route]);

      game.settleTo(t0 + hour);
      expect(game.state.movements.where((m) => m.kind == MovementKind.transport).length, greaterThanOrEqualTo(1));
      expect(capital.resources['wood']!, lessThan(500));
      expect(route.nextAt, t0 + 2 * hour);

      capital.resources['wood'] = 0;
      game.settleTo(t0 + 2 * hour);
      expect(route.paused, isTrue);
      expect(route.lastError, CommandError.notEnoughResources.name);

      expect(game.execute(DeleteTradeRouteCommand(game.now, 'nope')).error, CommandError.unknownRoute);
      expect(game.execute(DeleteTradeRouteCommand(game.now, route.id)).ok, isTrue);
      expect(game.state.tradeRoutes, isEmpty);
      expect(game.execute(CreateTradeRouteCommand(game.now, capital.id, capital.id, {'wood': 1}, 60)).error,
          CommandError.sameTown);
    });
  });

  group('market', () {
    test('buying raises prices, selling lowers them, and both fade', () {
      final game = newGame();
      final town = firstTown(game);
      game.state.gold = 10000;
      expect(game.execute(MarketTradeCommand(t0, town.id, 'wine', 100)).error, CommandError.requirementsMissing);
      town.buildings['market'] = 1;
      expect(game.marketCapacity(town), 400);
      final buy = game.marketPrice('wine', 100)!;
      final sell = game.marketPrice('wine', -100)!;
      expect(buy, closeTo(6 * 1.25 * 1.01 * 100, 1e-9));
      expect(sell, lessThan(buy));
      expect(game.marketPrice('gold', 10), isNull);
      expect(game.marketPrice('wine', 0), isNull);

      expect(game.execute(MarketTradeCommand(t0, town.id, 'wine', 100)).ok, isTrue);
      expect(game.state.gold, closeTo(10000 - buy, 1e-9));
      expect(town.resources['wine'], 100);
      expect(game.marketPressure('wine'), closeTo(0.02, 1e-12));
      expect(game.marketPrice('wine', 100)!, greaterThan(buy));
      expect(game.viewAt(t0 + 24 * hour).marketPressure('wine'), closeTo(0.01, 1e-12));

      expect(game.execute(MarketTradeCommand(t0, town.id, 'wine', -50)).ok, isTrue);
      expect(town.resources['wine'], 50);
      expect(game.marketPressure('wine'), closeTo(0.01, 1e-12));

      CommandError? trade(String resource, int amount) =>
          game.execute(MarketTradeCommand(t0, town.id, resource, amount)).error;
      expect(trade('wine', 500), CommandError.tooMuch);
      expect(trade('gold', 5), CommandError.invalidCount);
      expect(trade('wine', -51), CommandError.notEnoughResources);
      town.resources['wood'] = game.storageCap(town) - 10;
      expect(trade('wood', 100), CommandError.storageFull);
      game.state.gold = 0;
      expect(trade('stone', 100), CommandError.notEnoughGold);
      expect(game.execute(MarketTradeCommand(t0, 'nope', 'wine', 1)).error, CommandError.unknownTown);
    });
  });

  group('watchtower', () {
    test('a watchtower spots raiders earlier and sees further', () {
      final game = newGame();
      final town = firstTown(game);
      expect(game.warningMs(town), hour);
      expect(game.sightRadius(town), game.balance.revealCapitalRadius);
      final x = town.x + 19 < game.map.width ? town.x + 19 : town.x - 19;
      expect(game.isRevealed(x, town.y), isFalse);
      expect(game.execute(BuildCommand(t0, town.id, 'watchtower')).ok, isTrue);
      game.settleTo(town.buildQueue.single.endAt);
      expect(town.level('watchtower'), 1);
      expect(game.warningMs(town), (1.5 * hour).round());
      expect(game.sightRadius(town), game.balance.revealCapitalRadius + 2);
      expect(game.isRevealed(x, town.y), isTrue);
    });
  });
}
