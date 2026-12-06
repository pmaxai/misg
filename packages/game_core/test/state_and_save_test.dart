import 'dart:convert';

import 'package:game_core/game_core.dart';
import 'package:test/test.dart';

import 'helpers.dart';

/// Plays a short game with many kinds of command.
Game playedGame() {
  final game = newGame(seed: 11);
  final town = firstTown(game);
  final forest = siteOf(game, 'forest');
  final camp = nearestCamp(game);
  game
    ..execute(SetWorkersCommand(t0, town.id, forest.id, 12))
    ..execute(BuildCommand(t0 + minute, town.id, 'town_hall'))
    ..execute(const DebugGrantCommand(t0 + minute, 't1', {'wood': 3000, 'stone': 3000, 'iron': 3000}, 0, 100))
    ..execute(ResearchCommand(t0 + 2 * minute, 'writing'))
    ..execute(DonateCommand(t0 + 3 * minute, town.id, forest.id, 250));
  game.settleTo(t0 + 2 * hour);
  game
    ..execute(BuildCommand(t0 + 2 * hour, town.id, 'barracks'))
    ..execute(BuildCommand(t0 + 2 * hour, town.id, 'academy'));
  game.settleTo(t0 + 4 * hour);
  game.execute(RecruitCommand(t0 + 4 * hour, town.id, 'spearman', 20));
  game.settleTo(t0 + 8 * hour);
  game
    ..execute(SendTroopsCommand(t0 + 8 * hour, town.id, camp.id, {'spearman': 20}, Mission.raid))
    ..execute(RenameTownCommand(t0 + 8 * hour, town.id, 'Harbourwatch'));
  game.settleTo(t0 + 4 * 24 * hour + 17 * minute);
  return game;
}

void main() {
  group('state', () {
    test('survives a JSON round trip', () {
      final game = playedGame();
      final json = jsonEncode(game.state.toJson());
      final copy = WorldState.fromJson(jsonDecode(json) as Map<String, Object?>);
      expect(jsonEncode(copy.toJson()), json);
      expect(jsonEncode(game.state.copy().toJson()), json);
      expect(game.state.reports, isNotEmpty);
    });

    test('ids are unique and towns count their idle citizens', () {
      final state = newGame().state;
      final a = state.newId('m');
      final b = state.newId('m');
      expect(a, isNot(b));
      final town = Town(id: 't9', name: 'x', siteId: 's', regionId: 'r', x: 0, y: 0, citizens: 10.7, workers: {'a': 3}, scholars: 2);
      expect(town.idleCitizens, 5);
      expect(town.totalWorkers, 3);
      town.workers['b'] = 9;
      expect(town.idleCitizens, 0);
    });

    test('movement and report kinds round trip', () {
      final m = Movement(
        id: 'm1',
        kind: MovementKind.barbarianReturn,
        fromId: 't1',
        toId: 'c2',
        units: {'axeman': 3},
        departAt: 1,
        arriveAt: 2,
        loot: {'wood': 5},
      );
      final back = Movement.fromJson(JsonReader(m.toJson()));
      expect(back.kind, MovementKind.barbarianReturn);
      expect(back.loot, {'wood': 5});
      expect(back.isPlayers, isFalse);
      expect(back.isIncomingAttack, isFalse);
      final r = Report(
        id: 'r1',
        kind: ReportKind.scout,
        time: 3,
        attackerId: 't1',
        defenderId: 'c2',
        attackerWon: true,
        scoutedStock: {'wood': 1},
        scoutedTroops: {'spearman': 2},
        wallLevel: 2,
        read: true,
      );
      final rb = Report.fromJson(JsonReader(r.toJson()));
      expect(rb.scoutedTroops, {'spearman': 2});
      expect(rb.wallLevel, 2);
      expect(rb.read, isTrue);

      final ship = Movement(
        id: 'm2',
        kind: MovementKind.transport,
        fromId: 't1',
        toId: 't2',
        units: {},
        departAt: 1,
        arriveAt: 2,
        loot: {'wine': 50},
        ships: {'cog': 1},
        viaId: 't3',
      );
      final sb = Movement.fromJson(JsonReader(ship.toJson()));
      expect(sb.ships, {'cog': 1});
      expect(sb.viaId, 't3');
      expect(sb.shipsHome, 't3');
      expect(sb.bySea, isTrue);
      expect(sb.isPlayers, isTrue);
      final e = Report(
        id: 'r2',
        kind: ReportKind.expedition,
        time: 4,
        attackerId: 't1',
        defenderId: tileId(3, 4),
        attackerWon: true,
        revealed: 40,
        discovered: ['r9'],
      );
      final eb = Report.fromJson(JsonReader(e.toJson()));
      expect(eb.revealed, 40);
      expect(eb.discovered, ['r9']);
      expect(parseTileId(eb.defenderId), (3, 4));
      expect(parseTileId('c1'), isNull);
      expect(parseTileId('@1'), isNull);
      expect(parseTileId('@a,2'), isNull);
    });
  });

  group('commands', () {
    test('every command survives a JSON round trip', () {
      final commands = <Command>[
        const BuildCommand(1, 't1', 'wall'),
        const CancelBuildCommand(2, 't1'),
        const SetWorkersCommand(3, 't1', 's', 4),
        const SetScholarsCommand(4, 't1', 5),
        const DonateCommand(5, 't1', 's', 6),
        const ResearchCommand(6, 'tools'),
        const RecruitCommand(7, 't1', 'scout', 8),
        const SendTroopsCommand(8, 't1', 'c1', {'scout': 2}, Mission.scout),
        const RecallCommand(9, 'm1'),
        const RenameTownCommand(10, 't1', 'New'),
        const MarkReportsReadCommand(11),
        const DebugGrantCommand(12, 't1', {'wood': 5}, 3, 4),
        const BuildShipsCommand(13, 't1', 'cog', 2),
        const ExploreCommand(14, 't1', 5, 6),
        const SendGoodsCommand(15, 't1', 't2', {'wine': 50}),
        const SendGoodsCommand(17, 't1', 't2', {'wine': 50}, {'spearman': 5}),
        const CreateTradeRouteCommand(18, 't1', 't2', {'wood': 100}, 60),
        const CreateTradeRouteCommand(19, 't1', 't2', {'wood': 100}, 60, {'axeman': 2}),
        const DeleteTradeRouteCommand(20, 'tr1'),
        const MarketTradeCommand(21, 't1', 'wine', -20),
        const DebugRevealCommand(16),
      ];
      for (final c in commands) {
        final json = jsonEncode(c.toJson());
        final back = Command.fromJson(jsonDecode(json) as Map<String, Object?>);
        expect(jsonEncode(back.toJson()), json);
        expect(back.type, c.type);
        expect(c.at(99).time, 99);
        expect(jsonEncode(c.at(99).payload), jsonEncode(c.payload));
      }
      expect(() => Command.fromJson({'type': 'fly', 'time': 1}), throwsA(isA<FormatError>()));
    });
  });

  group('saves', () {
    test('encode and decode give the same world', () {
      final game = playedGame();
      final text = SaveFile.encode(game);
      final loaded = SaveFile.decode(loadContent(), text);
      expect(stateJson(loaded), stateJson(game));
      expect(loaded.log, hasLength(game.log.length));
      expect(loaded.map.startTownSiteId, game.map.startTownSiteId);
      final json = SaveFile.toJson(game, savedAt: 5);
      expect(json['savedAt'], 5);
      expect(json['format'], SaveFile.currentFormat);
    });

    test('replaying the command log rebuilds the same world', () {
      final game = playedGame();
      final replayed = SaveFile.replay(loadContent(), game);
      expect(stateJson(replayed), stateJson(game));
    });

    test('a loaded world keeps running like the original', () {
      final game = playedGame();
      final loaded = SaveFile.decode(loadContent(), SaveFile.encode(game));
      final later = t0 + 9 * 24 * hour;
      game.settleTo(later);
      loaded.settleTo(later);
      expect(stateJson(loaded), stateJson(game));
    });

    test('bad saves are rejected', () {
      final content = loadContent();
      expect(() => SaveFile.decode(content, 'nope'), throwsA(isA<FormatError>()));
      expect(() => SaveFile.migrate({'format': 99}), throwsA(isA<FormatError>()));
      expect(() => SaveFile.migrate({'format': 0}), throwsA(isA<FormatError>()));
      expect(SaveFile.migrate({'format': 1}), {'format': 1});
    });

    test('a version 1 save from M1 still loads', () {
      final game = newGame(seed: 3);
      final fixture = jsonEncode({
        'format': 1,
        'savedAt': t0,
        'contentVersion': 'old',
        'state': game.state.toJson(),
        'log': <Object?>[],
      });
      final loaded = SaveFile.decode(loadContent(), fixture);
      expect(firstTown(loaded).name, 'Capital');
      expect(Game.fromState(loadContent(), loaded.state).log, isEmpty);
    });
  });
}
