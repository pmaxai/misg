import 'dart:math' as math;

import 'content.dart';

/// Outcome of one battle.
class CombatResult {
  const CombatResult({
    required this.attackerWon,
    required this.attackStrength,
    required this.defenseStrength,
    required this.attackerLosses,
    required this.defenderLosses,
  });

  final bool attackerWon;
  final double attackStrength;
  final double defenseStrength;
  final Map<String, int> attackerLosses;
  final Map<String, int> defenderLosses;
}

/// Outcome of a scouting mission.
class ScoutResult {
  const ScoutResult({required this.success, required this.scoutLosses});

  final bool success;
  final int scoutLosses;
}

/// Pure battle calculations (MIL-02). The same inputs always give the same result.
class Combat {
  const Combat(this.units, {this.lossExponent = 1.5});

  final Map<String, UnitDef> units;
  final double lossExponent;

  /// Total attack of [army] by unit class, scouts excluded.
  Map<String, double> attackByClass(Map<String, int> army) {
    final result = {for (final c in UnitClasses.fighting) c: 0.0};
    for (final entry in army.entries) {
      final def = units[entry.key];
      if (def == null || def.isScout || entry.value <= 0) {
        continue;
      }
      result[def.unitClass] = result[def.unitClass]! + def.attack * entry.value;
    }
    return result;
  }

  /// Defence of [army] against an attack split by class as in [attack].
  ///
  /// Each defender's value is its defence against each class, weighted by
  /// that class's share of the attack. With no attack the infantry value is used.
  double defenseAgainst(Map<String, int> army, Map<String, double> attack) {
    final total = attack.values.fold(0.0, (a, b) => a + b);
    var defense = 0.0;
    for (final entry in army.entries) {
      final def = units[entry.key];
      if (def == null || entry.value <= 0) {
        continue;
      }
      double value;
      if (total <= 0) {
        value = def.defense[UnitClasses.infantry] ?? 0;
      } else {
        value = 0;
        for (final c in UnitClasses.fighting) {
          value += (attack[c]! / total) * (def.defense[c] ?? 0);
        }
      }
      defense += value * entry.value;
    }
    return defense;
  }

  /// Resolves a battle.
  ///
  /// [luck] multiplies the attack by `1 + luck` (for example -0.07 for 7% bad
  /// luck). [defenseBonus] is the wall bonus (0.25 for +25%), [baseDefense] a
  /// flat defence the place has even without troops.
  CombatResult fight({
    required Map<String, int> attackers,
    required Map<String, int> defenders,
    double luck = 0,
    double defenseBonus = 0,
    double baseDefense = 0,
  }) {
    final byClass = attackByClass(attackers);
    final attack = byClass.values.fold(0.0, (a, b) => a + b) * (1 + luck);
    final defense = (defenseAgainst(defenders, byClass) + baseDefense) * (1 + defenseBonus);

    final attackerWon = attack > defense;
    final Map<String, int> attackerLosses;
    final Map<String, int> defenderLosses;
    if (attackerWon) {
      final ratio = defense <= 0 ? 0.0 : math.pow(defense / attack, lossExponent).toDouble();
      attackerLosses = _scale(attackers, ratio, scoutsToo: false);
      defenderLosses = {for (final e in defenders.entries) if (e.value > 0) e.key: e.value};
    } else {
      final ratio = defense <= 0 ? 1.0 : math.pow(attack / defense, lossExponent).toDouble();
      attackerLosses = {for (final e in attackers.entries) if (e.value > 0) e.key: e.value};
      defenderLosses = _scale(defenders, ratio, scoutsToo: true);
    }
    return CombatResult(
      attackerWon: attackerWon,
      attackStrength: attack,
      defenseStrength: defense,
      attackerLosses: attackerLosses,
      defenderLosses: defenderLosses,
    );
  }

  /// Scouting: succeeds when the attacking scouts outnumber the defending scouts
  /// two to one. On success some scouts may die; on failure all of them do.
  ScoutResult scout({required int attackingScouts, required int defendingScouts}) {
    if (attackingScouts <= 0) {
      return const ScoutResult(success: false, scoutLosses: 0);
    }
    if (defendingScouts <= 0) {
      return const ScoutResult(success: true, scoutLosses: 0);
    }
    final ratio = defendingScouts / attackingScouts;
    if (ratio < 0.5) {
      final losses = (attackingScouts * math.pow(ratio, lossExponent)).round();
      return ScoutResult(success: true, scoutLosses: losses.clamp(0, attackingScouts).toInt());
    }
    return ScoutResult(success: false, scoutLosses: attackingScouts);
  }

  /// Total carry capacity of [army].
  int carryCapacity(Map<String, int> army) {
    var total = 0;
    for (final entry in army.entries) {
      total += (units[entry.key]?.carry ?? 0) * entry.value;
    }
    return total;
  }

  /// Splits [capacity] over the [available] resources in proportion to what is there.
  static Map<String, double> loot(Map<String, double> available, int capacity) {
    final positive = {for (final e in available.entries) if (e.value > 0) e.key: e.value};
    final total = positive.values.fold(0.0, (a, b) => a + b);
    if (total <= 0 || capacity <= 0) {
      return {};
    }
    final share = math.min(1.0, capacity / total);
    return {for (final e in positive.entries) e.key: (e.value * share).floorToDouble()};
  }

  Map<String, int> _scale(Map<String, int> army, double ratio, {required bool scoutsToo}) {
    final result = <String, int>{};
    for (final entry in army.entries) {
      if (entry.value <= 0) {
        continue;
      }
      final isScout = units[entry.key]?.isScout ?? false;
      final lost = isScout && !scoutsToo ? 0 : (entry.value * ratio).round().clamp(0, entry.value).toInt();
      if (lost > 0) {
        result[entry.key] = lost;
      }
    }
    return result;
  }
}
