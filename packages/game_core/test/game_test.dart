import 'dart:math' as math;

import 'package:game_core/game_core.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('new world', () {
    test('starts with one town, its sites and camps', () {
      final game = newGame();
      final town = firstTown(game);
      expect(game.state.towns, hasLength(1));
      expect(town.id, 't1');
      expect(town.name, 'Capital');
      expect(town.citizens, 40);
      expect(town.resources['wood'], 400);
      expect(town.resources['marble'], 0);
      expect(town.level('town_hall'), 1);
      expect(town.level('warehouse'), 1);
      expect(town.level('barracks'), 0);
      expect(game.state.gold, 600);
      expect(game.sitesOf(town).map((s) => s.defId), containsAll(['forest', 'quarry', 'mine']));
      expect(game.state.camps, isNotEmpty);
      expect(game.state.protectionEndsAt, t0 + 72 * hour);
      expect(game.state.nextBarbarianRaidAt, greaterThan(game.state.protectionEndsAt));
      expect(game.now, t0);
      expect(game.citizenCap(town), 70);
      expect(game.storageCap(town), 1250);
      expect(game.hiddenStock(town), closeTo(1250 * 0.11, 1e-9));
      expect(game.scholarCap(town), 0);
    });

    test('rejects unknown speeds and sizes', () {
      final content = loadContent();
      expect(
        () => Game.create(content: content, name: 'x', seed: 1, speed: 3, now: t0),
        throwsArgumentError,
      );
      expect(
        () => Game.create(content: content, name: 'x', seed: 1, speed: 1, now: t0, sizeId: 'huge'),
        throwsArgumentError,
      );
    });

    test('world speed scales durations', () {
      final fast = newGame(speed: 4);
      expect(fast.hours(1), hour ~/ 4);
      expect(fast.tickMs, 150000);
      expect(fast.state.protectionEndsAt, t0 + 18 * hour);
    });
  });

  group('economy', () {
    test('workers produce at their site, capped by storage', () {
      final game = newGame();
      final forest = siteOf(game, 'forest');
      expect(game.execute(SetWorkersCommand(t0, 't1', forest.id, 10)).ok, isTrue);
      expect(firstTown(game).productionPerHour['wood'], 12 + 10 * 2);
      final later = game.viewAt(t0 + hour);
      expect(firstTown(later).resources['wood'], closeTo(432, 1e-6));
      final full = game.viewAt(t0 + 100 * hour);
      expect(firstTown(full).resources['wood'], game.storageCap(firstTown(full)));
      expect(game.now, t0, reason: 'views do not change the live world');
    });

    test('resources above the cap are kept but do not grow', () {
      final game = newGame();
      game.execute(const DebugGrantCommand(t0, 't1', {'wood': 2000}, 5, 7));
      expect(game.state.gold, 605);
      expect(game.state.research, 7);
      final later = game.viewAt(t0 + 5 * hour);
      expect(firstTown(later).resources['wood'], 2400);
    });

    test('citizens grow with happiness up to the town hall cap', () {
      final game = newGame();
      final town = firstTown(game);
      expect(game.happiness(town).total, 80);
      expect(game.happiness(town).population, -20);
      expect(town.growthPerHour, 4);
      final later = game.viewAt(t0 + 48 * hour);
      expect(firstTown(later).citizens, 70);
    });

    test('idle citizens pay taxes and scholars cost gold', () {
      final game = newGame();
      final tax = game.balance.taxPerIdleCitizenPerHour;
      expect(game.state.goldPerHour, 40 * tax);
      final later = game.viewAt(t0 + hour);
      expect(later.state.gold, greaterThan(600 + 39 * tax));
      firstTown(game).buildings['academy'] = 1;
      expect(game.scholarCap(firstTown(game)), 8);
      expect(game.execute(SetScholarsCommand(t0, 't1', 8)).ok, isTrue);
      expect(game.state.goldPerHour, 32 * tax - 8 * game.balance.scholarUpkeepPerHour);
      expect(game.state.researchPerHour, 8);
      expect(game.execute(SetScholarsCommand(t0, 't1', 9)).error, CommandError.tooManyScholars);
      expect(game.execute(SetScholarsCommand(t0, 't1', -1)).error, CommandError.invalidCount);
      expect(game.execute(SetScholarsCommand(t0, 'nope', 1)).error, CommandError.unknownTown);
    });

    test('worker assignments are checked', () {
      final game = newGame();
      final forest = siteOf(game, 'forest');
      final foreign = game.state.sites.values.firstWhere((s) => s.regionId != firstTown(game).regionId);
      expect(game.execute(SetWorkersCommand(t0, 't1', forest.id, 17)).error, CommandError.tooManyWorkers);
      expect(game.execute(SetWorkersCommand(t0, 't1', foreign.id, 1)).error, CommandError.siteNotInRegion);
      expect(game.execute(SetWorkersCommand(t0, 't1', 'nope', 1)).error, CommandError.unknownSite);
      expect(game.execute(SetWorkersCommand(t0, 't1', forest.id, -1)).error, CommandError.invalidCount);
      expect(game.execute(SetWorkersCommand(t0, 'x', forest.id, 1)).error, CommandError.unknownTown);
      final quarry = siteOf(game, 'quarry');
      final mine = siteOf(game, 'mine');
      expect(game.execute(SetWorkersCommand(t0, 't1', forest.id, 16)).ok, isTrue);
      expect(game.execute(SetWorkersCommand(t0, 't1', quarry.id, 16)).ok, isTrue);
      expect(game.execute(SetWorkersCommand(t0, 't1', mine.id, 9)).error, CommandError.notEnoughCitizens);
      expect(game.execute(SetWorkersCommand(t0, 't1', mine.id, 8)).ok, isTrue);
      expect(firstTown(game).idleCitizens, 0);
      expect(game.workersAt(forest.id), 16);
      expect(game.maxWorkers(forest.id), 16);
      expect(game.maxWorkers('nope'), 0);
      expect(game.execute(SetWorkersCommand(t0, 't1', forest.id, 0)).ok, isTrue);
      expect(firstTown(game).workers.containsKey(forest.id), isFalse);
    });

    test('donated wood upgrades a site', () {
      final game = newGame();
      final forest = siteOf(game, 'forest');
      expect(game.execute(DonateCommand(t0, 't1', forest.id, 100)).ok, isTrue);
      expect(forest.donated, 100);
      expect(firstTown(game).resources['wood'], 300);
      expect(game.execute(DonateCommand(t0, 't1', forest.id, 1000)).ok, isTrue);
      expect(firstTown(game).resources['wood'], 150, reason: 'only the missing 150 is taken');
      expect(forest.upgradeEndsAt, t0 + 1800 * 1000);
      expect(game.execute(DonateCommand(t0, 't1', forest.id, 10)).error, CommandError.siteBusy);
      game.settleTo(t0 + 1800 * 1000);
      expect(forest.level, 2);
      expect(game.maxWorkers(forest.id), 22);
      expect(game.execute(DonateCommand(t0 + 1800 * 1000, 't1', forest.id, 0)).error, CommandError.invalidCount);
      firstTown(game).resources['wood'] = 0;
      expect(game.execute(DonateCommand(t0 + 1800 * 1000, 't1', forest.id, 10)).error,
          CommandError.notEnoughResources);
      forest.level = 20;
      expect(game.execute(DonateCommand(t0 + 1800 * 1000, 't1', forest.id, 10)).error, CommandError.maxLevel);
      final foreign = game.state.sites.values.firstWhere((s) => s.regionId != firstTown(game).regionId);
      expect(game.execute(DonateCommand(t0 + 1800 * 1000, 't1', foreign.id, 10)).error,
          CommandError.siteNotInRegion);
      expect(game.execute(DonateCommand(t0 + 1800 * 1000, 't1', 'nope', 10)).error, CommandError.unknownSite);
      expect(game.execute(DonateCommand(t0 + 1800 * 1000, 'nope', forest.id, 10)).error, CommandError.unknownTown);
    });

    test('bankruptcy dismisses scholars, then troops desert', () {
      final game = newGame();
      final town = firstTown(game);
      town.buildings['academy'] = 1;
      game.execute(SetScholarsCommand(t0, 't1', 8));
      town.units['spearman'] = 500;
      game.state.gold = 10;
      final later = game.viewAt(t0 + 2 * hour);
      final laterTown = firstTown(later);
      expect(laterTown.scholars, 0);
      expect(laterTown.units['spearman'], lessThan(500));
      expect(later.state.gold, greaterThanOrEqualTo(0));
    });

    test('shrinking towns release workers and scholars', () {
      final game = newGame();
      final town = firstTown(game);
      town.buildings['academy'] = 1;
      game.execute(SetScholarsCommand(t0, 't1', 8));
      game.execute(SetWorkersCommand(t0, 't1', siteOf(game, 'forest').id, 16));
      game.execute(SetWorkersCommand(t0, 't1', siteOf(game, 'quarry').id, 16));
      town.citizens = 20;
      final later = game.viewAt(t0 + 20 * minute);
      final t = firstTown(later);
      expect(t.totalWorkers + t.scholars, lessThanOrEqualTo(t.citizens.floor()));
      expect(t.scholars, 0);
    });
  });

  group('buildings', () {
    test('a building is paid, takes time and finishes', () {
      final game = newGame();
      expect(game.checkBuild(firstTown(game), 'town_hall'), isNull);
      final duration = game.buildDuration(firstTown(game), 'town_hall');
      expect(duration, 367500);
      expect(game.execute(BuildCommand(t0, 't1', 'town_hall')).ok, isTrue);
      final town = firstTown(game);
      expect(town.resources['wood'], 400 - 208);
      expect(town.resources['stone'], 300 - 78);
      expect(game.execute(BuildCommand(t0, 't1', 'warehouse')).error, CommandError.queueFull);
      game.settleTo(t0 + duration - 1);
      expect(town.level('town_hall'), 1);
      game.settleTo(t0 + duration);
      expect(town.level('town_hall'), 2);
      expect(town.buildQueue, isEmpty);
      expect(game.citizenCap(town), 100);
    });

    test('a cancelled building is refunded', () {
      final game = newGame();
      game.execute(BuildCommand(t0, 't1', 'warehouse'));
      expect(game.execute(CancelBuildCommand(t0 + minute, 't1')).ok, isTrue);
      final town = firstTown(game);
      expect(town.resources['wood'], closeTo(400 + 12 / 60, 1e-6));
      expect(town.buildQueue, isEmpty);
      expect(game.execute(CancelBuildCommand(t0 + minute, 't1')).error, CommandError.nothingToCancel);
      expect(game.execute(CancelBuildCommand(t0 + minute, 'x')).error, CommandError.unknownTown);
    });

    test('requirements, levels and costs are checked', () {
      final game = newGame();
      final town = firstTown(game);
      expect(game.execute(BuildCommand(t0, 't1', 'academy')).error, CommandError.requirementsMissing);
      expect(game.execute(BuildCommand(t0, 't1', 'castle')).error, CommandError.unknownBuilding);
      expect(game.execute(BuildCommand(t0, 'x', 'wall')).error, CommandError.unknownTown);
      town.buildings['chapel'] = 20;
      expect(game.checkBuild(town, 'chapel'), CommandError.maxLevel);
      town.resources['wood'] = 0;
      expect(game.execute(BuildCommand(t0, 't1', 'warehouse')).error, CommandError.notEnoughResources);
      expect(game.execute(BuildCommand(t0, 't1', 'warehouse')).toString(), contains('notEnoughResources'));
      expect(const CommandResult.ok().toString(), 'ok');
    });

    test('town hall levels and architecture speed up construction', () {
      final game = newGame();
      final town = firstTown(game);
      final before = game.buildDuration(town, 'warehouse');
      town.buildings['town_hall'] = 10;
      final faster = game.buildDuration(town, 'warehouse');
      expect(faster, lessThan(before));
      game.state.technologies.add('architecture');
      expect(game.buildDuration(town, 'warehouse'), lessThan(faster));
      expect(game.buildTimeFactor(town), closeTo(0.8 * 0.9, 1e-9));
    });
  });

  group('research', () {
    test('technologies cost research points and need their prerequisites', () {
      final game = newGame();
      expect(game.techAvailable('tools'), isTrue);
      expect(game.techAvailable('taxation'), isFalse);
      expect(game.execute(ResearchCommand(t0, 'tools')).error, CommandError.notEnoughResearch);
      game.execute(const DebugGrantCommand(t0, 't1', {}, 0, 200));
      expect(game.execute(ResearchCommand(t0, 'taxation')).error, CommandError.requirementsMissing);
      expect(game.execute(ResearchCommand(t0, 'tools')).ok, isTrue);
      expect(game.state.research, 160);
      expect(game.execute(ResearchCommand(t0, 'tools')).error, CommandError.alreadyResearched);
      expect(game.execute(ResearchCommand(t0, 'alchemy')).error, CommandError.unknownTech);
      expect(game.techEffect(TechEffects.productionBonus), 0.1);
      expect(firstTown(game).productionPerHour['wood'], closeTo(12 * 1.1, 1e-9));
      expect(game.techAvailable('tools'), isFalse);
    });

    test('research bonuses apply', () {
      final game = newGame();
      game.state.technologies.addAll(['writing', 'taxation', 'festivals', 'fortification', 'engineering']);
      final town = firstTown(game)
        ..buildings['wall'] = 4
        ..buildings['barracks'] = 1;
      expect(game.happiness(town).research, 20);
      expect(game.wallBonus(town), closeTo(0.2 * 1.25, 1e-9));
      expect(game.recruitTimeFactor(town), closeTo(0.97 * 0.9, 1e-9));
    });
  });

  group('units', () {
    Game armed() {
      final game = newGame();
      firstTown(game).buildings
        ..['town_hall'] = 3
        ..['barracks'] = 1;
      return game;
    }

    test('units are trained one by one', () {
      final game = armed();
      expect(game.recruitDuration(firstTown(game), 'spearman'), 291000);
      expect(game.maxRecruitable(firstTown(game), 'spearman'), 8);
      expect(game.execute(RecruitCommand(t0, 't1', 'spearman', 5)).ok, isTrue);
      final town = firstTown(game);
      expect(town.citizens, 35);
      expect(town.resources['iron'], 100);
      expect(game.viewAt(t0 + 2 * 291000).state.towns['t1']!.units['spearman'], 2);
      game.execute(RecruitCommand(t0 + 1000, 't1', 'scout', 1));
      expect(town.recruitQueue.last.startAt, t0 + 5 * 291000);
      game.settleTo(t0 + 5 * 291000 + 240000);
      expect(town.units['spearman'], 5);
      expect(town.units['scout'], 1);
      expect(town.recruitQueue, isEmpty);
    });

    test('training is checked', () {
      final game = armed();
      final town = firstTown(game);
      expect(game.execute(RecruitCommand(t0, 't1', 'axeman', 1)).error, CommandError.requirementsMissing);
      expect(game.execute(RecruitCommand(t0, 't1', 'dragon', 1)).error, CommandError.unknownUnit);
      expect(game.execute(RecruitCommand(t0, 't1', 'spearman', 0)).error, CommandError.invalidCount);
      expect(game.execute(RecruitCommand(t0, 't1', 'spearman', 9)).error, CommandError.notEnoughResources);
      expect(game.execute(RecruitCommand(t0, 'x', 'spearman', 1)).error, CommandError.unknownTown);
      game.execute(const DebugGrantCommand(t0, 't1', {'wood': 9000, 'stone': 9000, 'iron': 9000}));
      expect(game.execute(RecruitCommand(t0, 't1', 'spearman', 41)).error, CommandError.notEnoughCitizens);
      expect(game.maxRecruitable(town, 'axeman'), 0);
      expect(game.maxRecruitable(town, 'dragon'), 0);
    });
  });

  group('raids', () {
    test('a strong raid wins, loots and comes home', () {
      final game = newGame();
      final camp = nearestCamp(game);
      final town = firstTown(game);
      town.units['spearman'] = 300;
      game.state.gold = 1e9;
      final before = Map.of(town.resources);
      final army = {'spearman': 200};
      final travel = game.travelTime(town, camp, army);
      expect(game.execute(SendTroopsCommand(t0, 't1', camp.id, army, Mission.raid)).ok, isTrue);
      expect(town.units['spearman'], 100);
      expect(game.state.movements.single.arriveAt, t0 + travel);
      game.settleTo(t0 + travel);
      final report = game.state.reports.first;
      expect(report.kind, ReportKind.raid);
      expect(report.attackerWon, isTrue);
      expect(report.attackerUnits, army);
      expect(report.loot.values.fold(0.0, (a, b) => a + b), greaterThan(0));
      expect(game.unreadReports, 1);
      final back = game.state.movements.single;
      expect(back.kind, MovementKind.returning);
      game.settleTo(back.arriveAt);
      expect(town.units['spearman'], 300 - (report.attackerLosses['spearman'] ?? 0));
      expect(town.resources['iron']!, greaterThan(before['iron']!));
      game.execute(MarkReportsReadCommand(back.arriveAt));
      expect(game.unreadReports, 0);
    });

    test('a weak raid is wiped out', () {
      final game = newGame();
      final camp = nearestCamp(game);
      firstTown(game).units['spearman'] = 1;
      game.execute(SendTroopsCommand(t0, 't1', camp.id, {'spearman': 1}, Mission.raid));
      game.settleTo(game.state.movements.single.arriveAt);
      expect(game.state.reports.first.attackerWon, isFalse);
      expect(game.state.movements.where((m) => m.isPlayers), isEmpty);
    });

    test('scouts report a camp', () {
      final game = newGame();
      final camp = nearestCamp(game);
      firstTown(game).units['scout'] = 3;
      firstTown(game).units['spearman'] = 3;
      expect(game.execute(SendTroopsCommand(t0, 't1', camp.id, {'scout': 2, 'spearman': 1}, Mission.scout)).error,
          CommandError.scoutsOnly);
      expect(game.execute(SendTroopsCommand(t0, 't1', camp.id, {'scout': 3}, Mission.scout)).ok, isTrue);
      game.settleTo(game.state.movements.single.arriveAt);
      final report = game.state.reports.first;
      expect(report.kind, ReportKind.scout);
      expect(report.attackerWon, isTrue);
      expect(report.scoutedTroops, isNotEmpty);
      expect(report.scoutedStock, isNotNull);
      expect(report.campLevel, camp.level);
    });

    test('sending troops is checked', () {
      final game = newGame();
      final camp = nearestCamp(game);
      final island = game.state.camps.values.where((c) => game.map.region(c.regionId).island);
      firstTown(game).units['spearman'] = 2;
      if (island.isNotEmpty) {
        expect(game.execute(SendTroopsCommand(t0, 't1', island.first.id, {'spearman': 1}, Mission.raid)).error,
            game.isRevealed(island.first.x, island.first.y) ? CommandError.noPort : CommandError.unexplored);
      }
      game.execute(DebugRevealCommand(t0));
      expect(game.execute(SendTroopsCommand(t0, 't1', 'c0x', {'spearman': 1}, Mission.raid)).error,
          CommandError.unknownTarget);
      if (island.isNotEmpty) {
        expect(game.execute(SendTroopsCommand(t0, 't1', island.first.id, {'spearman': 1}, Mission.raid)).error,
            CommandError.noPort);
      }
      expect(game.execute(SendTroopsCommand(t0, 't1', camp.id, {'spearman': 0}, Mission.raid)).error,
          CommandError.noUnits);
      expect(game.execute(SendTroopsCommand(t0, 't1', camp.id, {'spearman': 3}, Mission.raid)).error,
          CommandError.notEnoughUnits);
      expect(game.execute(SendTroopsCommand(t0, 't1', camp.id, {'dragon': 1}, Mission.raid)).error,
          CommandError.unknownUnit);
      expect(game.execute(SendTroopsCommand(t0, 'x', camp.id, {'spearman': 1}, Mission.raid)).error,
          CommandError.unknownTown);
    });

    test('troops can be recalled early on', () {
      final game = newGame();
      final camp = nearestCamp(game);
      firstTown(game).units['spearman'] = 10;
      game.execute(SendTroopsCommand(t0, 't1', camp.id, {'spearman': 10}, Mission.raid));
      final id = game.state.movements.single.id;
      expect(game.execute(RecallCommand(t0 + 60000, id)).ok, isTrue);
      final back = game.state.movements.single;
      expect(back.kind, MovementKind.returning);
      expect(back.arriveAt, t0 + 120000);
      expect(game.execute(RecallCommand(t0 + 60000, id)).error, CommandError.recallTooLate);
      expect(game.execute(RecallCommand(t0 + 60000, 'm999')).error, CommandError.unknownMovement);
      game.settleTo(back.arriveAt);
      expect(firstTown(game).units['spearman'], 10);

      game.execute(SendTroopsCommand(back.arriveAt, 't1', camp.id, {'spearman': 10}, Mission.raid));
      final out = game.state.movements.single;
      final late = out.departAt + ((out.arriveAt - out.departAt) * 0.5).round();
      expect(game.execute(RecallCommand(late, out.id)).error, CommandError.recallTooLate);
    });

    test('barbarians raid the player after the protection ends', () {
      final game = newGame();
      final spawn = game.state.nextBarbarianRaidAt;
      final during = game.viewAt(spawn);
      final attack = barbarianRaid(during);
      expect(attack.toId, 't1');
      final warning = during.warningMs(firstTown(during));
      expect(during.spottedAt(attack), math.max(attack.departAt, attack.arriveAt - warning));
      if (attack.arriveAt - spawn > warning) {
        expect(during.isSpotted(attack), isFalse);
      }
      final spotted = game.viewAt(during.spottedAt(attack));
      expect(spotted.incomingAttacks.map((m) => m.id), contains(attack.id));
      final after = game.viewAt(attack.arriveAt);
      final report = after.state.reports.first;
      expect(report.kind, ReportKind.defense);
      expect(report.defenderId, 't1');
      final home = game.viewAt(attack.arriveAt + (attack.arriveAt - attack.departAt) + 1);
      expect(home.state.movements.where((m) => m.kind == MovementKind.barbarianRaid && m.id == attack.id), isEmpty);
    });

    test('a defended town beats the barbarians', () {
      final game = newGame();
      firstTown(game).units['swordsman'] = 200;
      game.state.gold = 1e9;
      final spawn = game.state.nextBarbarianRaidAt;
      final attack = barbarianRaid(game.viewAt(spawn));
      final after = game.viewAt(attack.arriveAt);
      expect(after.state.reports.first.attackerWon, isFalse);
      expect(after.state.reports.first.loot, isEmpty);
    });
  });

  group('upcoming events', () {
    test('lists builds, training, movements and storage', () {
      final game = newGame();
      final town = firstTown(game);
      town.buildings
        ..['town_hall'] = 3
        ..['barracks'] = 1;
      town.units['spearman'] = 100;
      game.state.gold = 1e9;
      game.execute(SetWorkersCommand(t0, 't1', siteOf(game, 'forest').id, 10));
      game.execute(BuildCommand(t0, 't1', 'warehouse'));
      game.execute(RecruitCommand(t0, 't1', 'scout', 1));
      game.execute(SendTroopsCommand(t0, 't1', nearestCamp(game).id, {'spearman': 100}, Mission.raid));
      final kinds = game.upcomingEvents().map((e) => e.kind).toSet();
      expect(kinds, containsAll([
        UpcomingKind.buildingDone,
        UpcomingKind.unitsDone,
        UpcomingKind.troopsArrive,
        UpcomingKind.storageAlmostFull,
      ]));
      final arrive = game.upcomingEvents().firstWhere((e) => e.kind == UpcomingKind.troopsArrive);
      game.settleTo(arrive.time);
      final more = game.upcomingEvents().map((e) => e.kind).toSet();
      expect(more, contains(UpcomingKind.troopsHome));
      final raid = game.viewAt(game.state.nextBarbarianRaidAt).upcomingEvents();
      expect(raid.map((e) => e.kind), contains(UpcomingKind.attackIncoming));
      final times = [for (final e in game.upcomingEvents()) e.time];
      expect(times, [...times]..sort());
    });
  });

  group('time', () {
    test('simulating in many steps equals one step', () {
      final a = newGame(seed: 5);
      final b = newGame(seed: 5);
      for (final g in [a, b]) {
        g.execute(SetWorkersCommand(t0, 't1', siteOf(g, 'forest').id, 12));
        g.execute(BuildCommand(t0 + 5 * minute, 't1', 'town_hall'));
      }
      for (var t = t0 + 5 * minute; t <= t0 + 5 * 24 * hour; t += 7 * minute + 13) {
        a.settleTo(t);
      }
      b.settleTo(t0 + 5 * 24 * hour);
      a.settleTo(t0 + 5 * 24 * hour);
      expect(stateJson(a), stateJson(b));
      final va = a.viewAt(t0 + 5 * 24 * hour + 3 * minute);
      final vb = b.viewAt(t0 + 5 * 24 * hour + 3 * minute);
      expect(stateJson(va), stateJson(vb));
    });

    test('commands in the past run at the current time', () {
      final game = newGame();
      game.settleTo(t0 + hour);
      final result = game.execute(BuildCommand(t0, 't1', 'warehouse'));
      expect(result.ok, isTrue);
      expect(game.log.single.time, t0 + hour);
      expect(firstTown(game).buildQueue.single.startAt, t0 + hour);
    });

    test('views are read-only', () {
      final view = newGame().viewAt(t0);
      expect(view.isView, isTrue);
      expect(() => view.execute(MarkReportsReadCommand(t0)), throwsStateError);
    });

    test('towns can be renamed', () {
      final game = newGame();
      expect(game.execute(RenameTownCommand(t0, 't1', '  Stormhold ')).ok, isTrue);
      expect(firstTown(game).name, 'Stormhold');
      expect(game.execute(RenameTownCommand(t0, 't1', '   ')).error, CommandError.invalidName);
      expect(game.execute(RenameTownCommand(t0, 't1', 'x' * 25)).error, CommandError.invalidName);
      expect(game.execute(RenameTownCommand(t0, 'x', 'Y')).error, CommandError.unknownTown);
      expect(game.execute(const DebugGrantCommand(t0, 'x', {})).error, CommandError.unknownTown);
    });
  });
}
