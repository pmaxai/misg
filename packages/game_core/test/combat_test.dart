import 'package:game_core/game_core.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  final content = loadContent();
  final combat = Combat(content.units, lossExponent: 1.5);

  group('Combat', () {
    test('attack is summed by class and ignores scouts', () {
      final attack = combat.attackByClass({'spearman': 10, 'axeman': 2, 'scout': 5, 'unknown': 3, 'swordsman': 0});
      expect(attack[UnitClasses.infantry], 10 * 10 + 2 * 40);
      expect(attack[UnitClasses.cavalry], 0);
    });

    test('defence is weighted by the attacking classes', () {
      final infantryAttack = {UnitClasses.infantry: 100.0, UnitClasses.cavalry: 0.0, UnitClasses.ranged: 0.0};
      expect(combat.defenseAgainst({'spearman': 2}, infantryAttack), 30);
      final mixed = {UnitClasses.infantry: 50.0, UnitClasses.cavalry: 50.0, UnitClasses.ranged: 0.0};
      expect(combat.defenseAgainst({'spearman': 2}, mixed), 2 * (0.5 * 15 + 0.5 * 45));
      final none = {UnitClasses.infantry: 0.0, UnitClasses.cavalry: 0.0, UnitClasses.ranged: 0.0};
      expect(combat.defenseAgainst({'spearman': 2, 'ghost': 4}, none), 30);
    });

    test('a stronger attacker wins and loses a share of its troops', () {
      final result = combat.fight(attackers: {'axeman': 10}, defenders: {'spearman': 10});
      expect(result.attackerWon, isTrue);
      expect(result.attackStrength, 400);
      expect(result.defenseStrength, 150);
      expect(result.defenderLosses, {'spearman': 10});
      // (150 / 400) ^ 1.5 = 0.2296 -> 2 of 10 axemen
      expect(result.attackerLosses, {'axeman': 2});
    });

    test('a weaker attacker loses everything, scouts included', () {
      final result = combat.fight(attackers: {'spearman': 5, 'scout': 2}, defenders: {'swordsman': 10});
      expect(result.attackerWon, isFalse);
      expect(result.attackerLosses, {'spearman': 5, 'scout': 2});
      // (50 / 500) ^ 1.5 = 0.0316 -> 0 of 10 swordsmen
      expect(result.defenderLosses, isEmpty);
    });

    test('scouts survive a won battle', () {
      final result = combat.fight(attackers: {'axeman': 10, 'scout': 3}, defenders: {});
      expect(result.attackerWon, isTrue);
      expect(result.attackerLosses, isEmpty);
    });

    test('luck, walls and base defence change the outcome', () {
      final even = combat.fight(attackers: {'axeman': 3}, defenders: {'spearman': 8});
      expect(even.attackerWon, isFalse);
      final lucky = combat.fight(attackers: {'axeman': 3}, defenders: {'spearman': 8}, luck: 0.1);
      expect(lucky.attackerWon, isTrue);
      final walled = combat.fight(attackers: {'axeman': 10}, defenders: {'spearman': 10}, defenseBonus: 2);
      expect(walled.defenseStrength, 450);
      final based = combat.fight(attackers: {'spearman': 1}, defenders: {}, baseDefense: 50);
      expect(based.attackerWon, isFalse);
      final nothing = combat.fight(attackers: {'scout': 1}, defenders: {});
      expect(nothing.attackerWon, isFalse);
    });

    test('scouting needs a two-to-one edge', () {
      expect(combat.scout(attackingScouts: 0, defendingScouts: 0).success, isFalse);
      final free = combat.scout(attackingScouts: 3, defendingScouts: 0);
      expect(free.success, isTrue);
      expect(free.scoutLosses, 0);
      final edge = combat.scout(attackingScouts: 10, defendingScouts: 4);
      expect(edge.success, isTrue);
      expect(edge.scoutLosses, (10 * 0.2529822128134704).round());
      final fail = combat.scout(attackingScouts: 4, defendingScouts: 4);
      expect(fail.success, isFalse);
      expect(fail.scoutLosses, 4);
    });

    test('loot is shared out by what is there', () {
      expect(combat.carryCapacity({'spearman': 4, 'axeman': 1, 'nobody': 2}), 110);
      expect(Combat.loot({'wood': 300, 'stone': 100}, 200), {'wood': 150, 'stone': 50});
      expect(Combat.loot({'wood': 30, 'stone': 0}, 200), {'wood': 30});
      expect(Combat.loot({'wood': 30}, 0), isEmpty);
      expect(Combat.loot({}, 10), isEmpty);
    });
  });
}
