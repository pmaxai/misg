import 'dart:math' as math;

import 'combat.dart';
import 'commands.dart';
import 'content.dart';
import 'rng.dart';
import 'state.dart';
import 'world_map.dart';

/// Milliseconds in one hour.
const int msPerHour = 3600000;

/// How happiness in a town is made up (ECO-03).
class HappinessBreakdown {
  const HappinessBreakdown({
    required this.base,
    required this.population,
    required this.buildings,
    required this.research,
    this.corruption = 0,
  });

  final double base;
  final double population;
  final double buildings;
  final double research;

  /// Negative: unhappiness caused by corruption.
  final double corruption;

  double get total => base + population + buildings + research + corruption;
}

/// Kinds of future event a notification can be scheduled for (PRG-07).
enum UpcomingKind { buildingDone, unitsDone, troopsArrive, troopsHome, attackIncoming, storageAlmostFull }

/// A future event, used to schedule local notifications (PRG-08).
class UpcomingEvent {
  const UpcomingEvent({required this.time, required this.kind, required this.townId, this.subject = '', this.level = 0});

  final int time;
  final UpcomingKind kind;
  final String townId;

  /// The building, unit or resource concerned, or the camp for troop movements.
  final String subject;
  final int level;
}

/// One world: its content, map and state, plus every rule that changes the state.
///
/// Time only moves forward. State changes happen at boundaries: every tick
/// (10 minutes at speed 1) and every event (a building finishing, troops
/// arriving). Between boundaries everything changes at constant rates. Rates
/// are recomputed only at boundaries and at commands, so simulating to a
/// time in one step or in many gives exactly the same state (TEC-03, TEC-05).
class Game {
  Game._(this.content, this.state, this.map, this.log, {this.isView = false}) : combat = Combat(content.units, lossExponent: content.balance.lossExponent);

  /// Creates a new world with one town (WLD-01).
  factory Game.create({
    required GameContent content,
    required String name,
    required int seed,
    required int speed,
    required int now,
    String sizeId = 'medium',
    String townName = 'Capital',
  }) {
    if (!content.balance.speeds.contains(speed)) {
      throw ArgumentError.value(speed, 'speed', 'not one of ${content.balance.speeds}');
    }
    final size = content.worldSizes[sizeId] ?? (throw ArgumentError.value(sizeId, 'sizeId'));
    final map = WorldMap.generate(seed: seed, size: size, barbarians: content.barbarians);
    final balance = content.balance;
    final state = WorldState(
      name: name,
      seed: seed,
      sizeId: sizeId,
      speed: speed,
      createdAt: now,
      lastTime: now,
      rngState: Rng(seed ^ 0x5EED).state,
      contentVersion: content.version,
      mapVersion: WorldMap.generatorVersion,
      startTownName: townName,
      gold: balance.startGold.toDouble(),
    );
    for (final site in map.allSites) {
      state.sites[site.id] = SiteState(id: site.id, defId: site.defId, regionId: site.regionId);
    }
    final camps = content.barbarians;
    for (final spot in map.camps) {
      state.camps[spot.id] = CampState(
        id: spot.id,
        regionId: spot.regionId,
        x: spot.x,
        y: spot.y,
        level: spot.level,
        troops: {for (final e in camps.troopsPerLevel.entries) e.key: (e.value * spot.level).toDouble()},
        stock: {for (final e in camps.stockPerLevel.entries) e.key: (e.value * spot.level).toDouble()},
        lastUpdate: now,
      );
    }
    final site = map.townSite(map.startTownSiteId);
    final town = Town(
      id: state.newId('t'),
      name: townName,
      siteId: site.id,
      regionId: site.regionId,
      x: site.x,
      y: site.y,
      citizens: balance.startCitizens.toDouble(),
      resources: {
        for (final r in content.townResources) r: (balance.startResources[r] ?? 0).toDouble(),
      },
      buildings: {
        for (final b in content.buildings.values)
          if (b.startLevel > 0) b.id: b.startLevel,
      },
    );
    state.towns[town.id] = town;
    state.capitalId = town.id;
    final game = Game._(content, state, map, []);
    state.protectionEndsAt = now + game.hours(balance.beginnerProtectionHours);
    state.nextBarbarianRaidAt = state.protectionEndsAt + game._raidInterval();
    game._recomputeRates();
    return game;
  }

  /// Restores a world from its state; the map is generated again from the seed.
  factory Game.fromState(GameContent content, WorldState state, {List<Command>? log}) {
    final size = content.worldSizes[state.sizeId] ?? (throw ArgumentError.value(state.sizeId, 'size'));
    final map = WorldMap.generate(seed: state.seed, size: size, barbarians: content.barbarians);
    return Game._(content, state, map, log ?? []);
  }

  final GameContent content;
  final WorldState state;
  final WorldMap map;
  final Combat combat;

  /// Every command given in this world, in order, with its effective time.
  final List<Command> log;

  /// Views are read-only copies used to show the world at a moment.
  final bool isView;

  Balance get balance => content.balance;

  int get now => state.lastTime;

  /// Converts [h] game hours at speed 1 into milliseconds at this world's speed.
  int hours(double h) => (h * msPerHour / state.speed).round();

  int get tickMs => (balance.tickMinutes * 60000 / state.speed).round();

  // ---------------------------------------------------------------- time

  /// Processes every boundary up to [time]. Safe to call as often as wanted.
  void settleTo(int time) {
    while (true) {
      final next = _nextBoundary();
      if (next > time) {
        break;
      }
      _advanceLinear(next);
      _handleBoundary(next);
    }
  }

  /// Simulates exactly up to [time], including the partial stretch after the
  /// last boundary. Used before commands and for views.
  void commitTo(int time) {
    settleTo(time);
    if (time > state.lastTime) {
      _advanceLinear(time);
    }
    _deliverRecruits(state.lastTime);
    for (final camp in state.camps.values) {
      _updateCamp(camp, state.lastTime);
    }
  }

  /// A read-only copy of the world as it is at [time].
  Game viewAt(int time) {
    final view = Game._(content, state.copy(), map, const [], isView: true);
    view.commitTo(math.max(time, state.lastTime));
    return view;
  }

  int _nextTick() {
    final since = state.lastTime - state.createdAt;
    return state.createdAt + (since ~/ tickMs + 1) * tickMs;
  }

  int? _nextEventTime() {
    int? best;
    void consider(int? t) {
      if (t != null && (best == null || t < best!)) {
        best = t;
      }
    }

    for (final town in state.towns.values) {
      if (town.buildQueue.isNotEmpty) {
        consider(town.buildQueue.first.endAt);
      }
      if (town.recruitQueue.isNotEmpty) {
        consider(town.recruitQueue.first.endAt);
      }
    }
    for (final site in state.sites.values) {
      consider(site.upgradeEndsAt);
    }
    for (final m in state.movements) {
      consider(m.arriveAt);
    }
    if (state.nextBarbarianRaidAt > 0) {
      consider(state.nextBarbarianRaidAt);
    }
    return best;
  }

  int _nextBoundary() {
    final tick = _nextTick();
    final event = _nextEventTime();
    return event == null ? tick : math.min(tick, event);
  }

  void _advanceLinear(int time) {
    final dtHours = (time - state.lastTime) / msPerHour;
    if (dtHours <= 0) {
      return;
    }
    for (final town in state.towns.values) {
      final cap = storageCap(town);
      for (final r in content.townResources) {
        final rate = town.productionPerHour[r] ?? 0;
        final current = town.resources[r] ?? 0;
        if (rate > 0 && current < cap) {
          town.resources[r] = math.min(cap, current + rate * dtHours);
        } else if (rate < 0) {
          town.resources[r] = math.max(0, current + rate * dtHours);
        }
      }
      final citizenLimit = citizenCap(town);
      if (town.growthPerHour > 0 && town.citizens < citizenLimit) {
        town.citizens = math.min(citizenLimit, town.citizens + town.growthPerHour * dtHours);
      } else if (town.growthPerHour < 0) {
        town.citizens = math.max(0, town.citizens + town.growthPerHour * dtHours);
      }
    }
    state.gold += state.goldPerHour * dtHours;
    state.research += state.researchPerHour * dtHours;
    state.lastTime = time;
  }

  void _handleBoundary(int time) {
    state.lastTime = math.max(state.lastTime, time);
    _deliverRecruits(time);
    for (final town in state.towns.values) {
      while (town.buildQueue.isNotEmpty && town.buildQueue.first.endAt <= time) {
        final order = town.buildQueue.removeAt(0);
        town.buildings[order.buildingId] = order.targetLevel;
      }
    }
    for (final site in state.sites.values) {
      final ends = site.upgradeEndsAt;
      if (ends != null && ends <= time) {
        site.level += 1;
        site.upgradeEndsAt = null;
      }
    }
    final arrived = state.movements.where((m) => m.arriveAt <= time).toList()
      ..sort((a, b) => a.arriveAt != b.arriveAt ? a.arriveAt.compareTo(b.arriveAt) : a.id.compareTo(b.id));
    for (final m in arrived) {
      state.movements.remove(m);
      _arrive(m);
    }
    if (state.nextBarbarianRaidAt > 0 && state.nextBarbarianRaidAt <= time) {
      _spawnBarbarianRaid(time);
    }
    if ((time - state.createdAt) % tickMs == 0) {
      _onTick();
    }
    _recomputeRates();
  }

  void _onTick() {
    if (state.gold < 0) {
      // Bankrupt (ECO-06): scholars stop first, then troops desert.
      state.gold = 0;
      for (final town in state.towns.values) {
        town.scholars = 0;
      }
      _recomputeRates();
      if (state.goldPerHour < 0) {
        for (final town in state.towns.values) {
          for (final id in town.units.keys.toList()) {
            final count = town.units[id]!;
            final lost = math.max(1, (count * 0.1).ceil());
            town.units[id] = math.max(0, count - lost);
          }
          town.units.removeWhere((_, v) => v == 0);
        }
      }
    }
    for (final town in state.towns.values) {
      _fitAssignments(town);
    }
  }

  /// Workers and scholars can never outnumber the citizens.
  void _fitAssignments(Town town) {
    var excess = town.totalWorkers + town.scholars - town.citizens.floor();
    if (excess <= 0) {
      return;
    }
    final fromScholars = math.min(excess, town.scholars);
    town.scholars -= fromScholars;
    excess -= fromScholars;
    for (final id in town.workers.keys.toList()..sort()) {
      if (excess <= 0) {
        break;
      }
      final take = math.min(excess, town.workers[id]!);
      town.workers[id] = town.workers[id]! - take;
      excess -= take;
    }
    town.workers.removeWhere((_, v) => v == 0);
  }

  void _deliverRecruits(int time) {
    for (final town in state.towns.values) {
      while (town.recruitQueue.isNotEmpty) {
        final order = town.recruitQueue.first;
        final done = ((time - order.startAt) ~/ order.perUnitMs).clamp(0, order.count).toInt();
        if (done > order.delivered) {
          town.units[order.unitId] = (town.units[order.unitId] ?? 0) + done - order.delivered;
          order.delivered = done;
        }
        if (order.delivered < order.count) {
          break;
        }
        town.recruitQueue.removeAt(0);
      }
    }
  }

  void _recomputeRates() {
    final speed = state.speed.toDouble();
    final production = techEffect(TechEffects.productionBonus);
    var tax = 0.0;
    var upkeep = 0.0;
    var research = 0.0;
    for (final town in state.towns.values) {
      final rates = <String, double>{
        for (final r in content.townResources) r: balance.baseProductionPerHour[r] ?? 0,
      };
      for (final entry in town.workers.entries) {
        final site = state.sites[entry.key];
        if (site == null) {
          continue;
        }
        final def = content.site(site.defId);
        rates[def.resource] = (rates[def.resource] ?? 0) + entry.value * def.productionPerWorkerPerHour;
      }
      final honest = 1 - corruption(town);
      town.productionPerHour
        ..clear()
        ..addAll({for (final e in rates.entries) e.key: e.value * (1 + production) * honest * speed});
      town.growthPerHour = happiness(town).total * balance.growthPerHappinessPerHour * speed;
      tax += town.idleCitizens * balance.taxPerIdleCitizenPerHour;
      upkeep += town.scholars * balance.scholarUpkeepPerHour;
      research += town.scholars * balance.researchPerScholarPerHour;
      for (final entry in town.units.entries) {
        upkeep += entry.value * content.unit(entry.key).upkeepGoldPerHour;
      }
      for (final order in town.recruitQueue) {
        upkeep += (order.count - order.delivered) * content.unit(order.unitId).upkeepGoldPerHour;
      }
    }
    for (final m in state.movements) {
      if (!m.isPlayers) {
        continue;
      }
      for (final entry in m.units.entries) {
        upkeep += entry.value * content.unit(entry.key).upkeepGoldPerHour;
      }
    }
    state.goldPerHour = (tax * (1 + techEffect(TechEffects.taxBonus)) - upkeep) * speed;
    state.researchPerHour = research * (1 + techEffect(TechEffects.researchBonus)) * speed;
  }

  // ------------------------------------------------------------- queries

  /// Sum of an effect over all researched technologies.
  double techEffect(String key) {
    var total = 0.0;
    for (final id in state.technologies) {
      total += content.techs[id]?.effects[key] ?? 0;
    }
    return total;
  }

  double _buildingEffect(Town town, String buildingId, String key, {double fallback = 0}) {
    final def = content.buildings[buildingId];
    if (def == null) {
      return fallback;
    }
    final level = town.level(buildingId);
    if (level == 0 && !def.effects.containsKey(key)) {
      return fallback;
    }
    return def.effect(key, level, fallback: fallback);
  }

  /// Most citizens the town can hold (town hall).
  double citizenCap(Town town) => _buildingEffect(town, 'town_hall', BuildingEffects.citizenCap);

  /// Storage per resource (warehouse, MAP-ECO-05).
  double storageCap(Town town) =>
      _buildingEffect(town, 'warehouse', BuildingEffects.storage, fallback: balance.baseStorage);

  /// Amount of each resource raiders cannot take.
  double hiddenStock(Town town) {
    final fraction =
        balance.hiddenStockFraction + _buildingEffect(town, 'warehouse', BuildingEffects.hiddenFraction);
    return storageCap(town) * fraction;
  }

  int scholarCap(Town town) => _buildingEffect(town, 'academy', BuildingEffects.scholarCap).floor();

  double wallBonus(Town town) =>
      _buildingEffect(town, 'wall', BuildingEffects.defense) * (1 + techEffect(TechEffects.wallBonus));

  double buildTimeFactor(Town town) =>
      _buildingEffect(town, 'town_hall', BuildingEffects.buildTime, fallback: 1) *
      (1 - techEffect(TechEffects.buildTimeBonus));

  double recruitTimeFactor(Town town) =>
      _buildingEffect(town, 'barracks', BuildingEffects.recruitTime, fallback: 1) *
      (1 - techEffect(TechEffects.recruitTimeBonus));

  HappinessBreakdown happiness(Town town) => HappinessBreakdown(
        base: balance.happinessBase,
        population: balance.happinessPerCitizen * town.citizens,
        buildings: _buildingEffect(town, 'chapel', BuildingEffects.happiness),
        research: techEffect(TechEffects.happiness),
        corruption: -corruption(town) * 100,
      );

  bool isCapital(Town town) => town.id == state.capitalId;

  /// Most towns the player may have: one plus the capital's palace level (ECO-09).
  int get maxTowns {
    final capital = state.towns[state.capitalId];
    final slots = capital == null ? 0.0 : _buildingEffect(capital, 'palace', BuildingEffects.townSlots);
    return 1 + slots.floor();
  }

  /// Settlers on their way to found a town.
  int get settlersUnderway => state.movements.where((m) => m.kind == MovementKind.settle).length;

  /// Share of production lost to corruption in a town other than the capital (ECO-10).
  double corruption(Town town) {
    if (isCapital(town)) {
      return 0;
    }
    final raw = balance.corruptionPerTown * (state.towns.length - 1) -
        _buildingEffect(town, 'governor', BuildingEffects.corruptionReduction);
    return raw.clamp(0.0, balance.corruptionMax).toDouble();
  }

  /// Whether a building may stand in this town (capital only, other towns only).
  bool placementAllowed(Town town, BuildingDef def) => switch (def.placement) {
        Placements.capital => isCapital(town),
        Placements.colony => !isCapital(town),
        _ => true,
      };

  /// Maximum workers at a site, and how many all towns have placed there.
  int maxWorkers(String siteId) {
    final site = state.sites[siteId];
    if (site == null) {
      return 0;
    }
    return content.site(site.defId).maxWorkers(site.level);
  }

  int workersAt(String siteId, {String? exceptTown}) {
    var total = 0;
    for (final town in state.towns.values) {
      if (town.id != exceptTown) {
        total += town.workers[siteId] ?? 0;
      }
    }
    return total;
  }

  /// Resource sites in a town's region.
  List<SiteState> sitesOf(Town town) => [
        for (final site in state.sites.values)
          if (site.regionId == town.regionId) site,
      ];

  /// Build time of the next level in milliseconds.
  int buildDuration(Town town, String buildingId) {
    final def = content.building(buildingId);
    final seconds = def.secondsFor(town.level(buildingId) + 1) * buildTimeFactor(town);
    return math.max(1000, (seconds * 1000 / state.speed).round());
  }

  /// Training time of one unit in milliseconds.
  int recruitDuration(Town town, String unitId) {
    final def = content.unit(unitId);
    return math.max(1000, (def.trainSeconds * recruitTimeFactor(town) * 1000 / state.speed).round());
  }

  /// Why a building cannot be raised now, or null when it can.
  CommandError? checkBuild(Town town, String buildingId) {
    final def = content.buildings[buildingId];
    if (def == null) {
      return CommandError.unknownBuilding;
    }
    if (!placementAllowed(town, def)) {
      return CommandError.notHere;
    }
    if (town.buildQueue.length >= balance.buildQueueSlots) {
      return CommandError.queueFull;
    }
    final target = town.level(buildingId) + 1;
    if (target > def.maxLevel) {
      return CommandError.maxLevel;
    }
    if (target == 1 && !meetsRequirements(town, def.requires)) {
      return CommandError.requirementsMissing;
    }
    if (!canAfford(town, def.costFor(target))) {
      return CommandError.notEnoughResources;
    }
    return null;
  }

  /// Why units cannot be trained now, or null when they can.
  CommandError? checkRecruit(Town town, String unitId, int count) {
    final def = content.units[unitId];
    if (def == null) {
      return CommandError.unknownUnit;
    }
    if (count <= 0) {
      return CommandError.invalidCount;
    }
    if (!meetsRequirements(town, def.requires)) {
      return CommandError.requirementsMissing;
    }
    if (!canAfford(town, {for (final e in def.cost.entries) e.key: e.value * count})) {
      return CommandError.notEnoughResources;
    }
    if (def.citizens * count > town.idleCitizens) {
      return CommandError.notEnoughCitizens;
    }
    return null;
  }

  /// The most units of [unitId] the town could train right now.
  int maxRecruitable(Town town, String unitId) {
    final def = content.units[unitId];
    if (def == null || !meetsRequirements(town, def.requires)) {
      return 0;
    }
    var most = def.citizens > 0 ? town.idleCitizens ~/ def.citizens : 1 << 20;
    for (final e in def.cost.entries) {
      if (e.value > 0) {
        most = math.min(most, ((town.resources[e.key] ?? 0) / e.value).floor());
      }
    }
    return math.max(0, most);
  }

  bool meetsRequirements(Town town, Requirements req) {
    for (final e in req.buildings.entries) {
      if (town.level(e.key) < e.value) {
        return false;
      }
    }
    return req.research.every(state.technologies.contains);
  }

  bool canAfford(Town town, Map<String, int> cost) =>
      cost.entries.every((e) => (town.resources[e.key] ?? 0) + 1e-9 >= e.value);

  /// Technologies that can be researched now (not yet known, prerequisites met).
  bool techAvailable(String techId) {
    final def = content.techs[techId];
    return def != null && !state.technologies.contains(techId) && def.requires.every(state.technologies.contains);
  }

  /// Travel time in milliseconds for [units] from a town to a camp.
  int travelTime(Town town, CampState camp, Map<String, int> units) => travelTimeTo(town, camp.x, camp.y, units);

  /// Travel time in milliseconds for [units] from a town to tile (x, y).
  int travelTimeTo(Town town, int x, int y, Map<String, int> units) {
    var slowest = 0.0;
    for (final e in units.entries) {
      if (e.value > 0) {
        slowest = math.max(slowest, content.unit(e.key).speedMinutesPerTile);
      }
    }
    final distance = WorldMap.distance(town.x, town.y, x, y);
    return math.max(1000, (distance * slowest * 60000 / state.speed).round());
  }

  /// Raids heading for the player's towns.
  List<Movement> get incomingAttacks => [
        for (final m in state.movements)
          if (m.isIncomingAttack) m,
      ]..sort((a, b) => a.arriveAt.compareTo(b.arriveAt));

  int get unreadReports => state.reports.where((r) => !r.read).length;

  /// Future events for notifications, soonest first (PRG-08).
  List<UpcomingEvent> upcomingEvents() {
    final events = <UpcomingEvent>[];
    for (final town in state.towns.values) {
      for (final order in town.buildQueue) {
        events.add(UpcomingEvent(
          time: order.endAt,
          kind: UpcomingKind.buildingDone,
          townId: town.id,
          subject: order.buildingId,
          level: order.targetLevel,
        ));
      }
      for (final order in town.recruitQueue) {
        events.add(UpcomingEvent(
          time: order.endAt,
          kind: UpcomingKind.unitsDone,
          townId: town.id,
          subject: order.unitId,
          level: order.count,
        ));
      }
      final cap = storageCap(town);
      int? fullAt;
      String fullResource = '';
      for (final r in content.townResources) {
        final rate = town.productionPerHour[r] ?? 0;
        final current = town.resources[r] ?? 0;
        if (rate > 0 && current < cap * 0.9) {
          final at = state.lastTime + ((cap * 0.9 - current) / rate * msPerHour).round();
          if (fullAt == null || at < fullAt) {
            fullAt = at;
            fullResource = r;
          }
        }
      }
      if (fullAt != null) {
        events.add(UpcomingEvent(
          time: fullAt,
          kind: UpcomingKind.storageAlmostFull,
          townId: town.id,
          subject: fullResource,
        ));
      }
    }
    for (final m in state.movements) {
      final kind = switch (m.kind) {
        MovementKind.raid || MovementKind.scout || MovementKind.settle => UpcomingKind.troopsArrive,
        MovementKind.returning => UpcomingKind.troopsHome,
        MovementKind.barbarianRaid => UpcomingKind.attackIncoming,
        MovementKind.barbarianReturn => null,
      };
      if (kind == null) {
        continue;
      }
      final townId = switch (m.kind) {
        MovementKind.raid || MovementKind.scout || MovementKind.settle => m.fromId,
        _ => m.toId,
      };
      final subject = kind == UpcomingKind.troopsHome ? m.fromId : (kind == UpcomingKind.attackIncoming ? m.fromId : m.toId);
      events.add(UpcomingEvent(time: m.arriveAt, kind: kind, townId: townId, subject: subject));
    }
    events.sort((a, b) => a.time.compareTo(b.time));
    return events;
  }

  // ------------------------------------------------------------ commands

  /// Runs [command] at its time (or now, if its time has passed). Every
  /// command is logged, even refused ones, so a replay is exact.
  CommandResult execute(Command command) {
    if (isView) {
      throw StateError('views are read-only');
    }
    final time = math.max(command.time, state.lastTime);
    final effective = time == command.time ? command : command.at(time);
    commitTo(time);
    final result = _apply(effective);
    if (result.ok) {
      _recomputeRates();
    }
    log.add(effective);
    return result;
  }

  CommandResult _apply(Command command) {
    switch (command) {
      case BuildCommand(:final townId, :final buildingId):
        return _build(townId, buildingId);
      case CancelBuildCommand(:final townId):
        return _cancelBuild(townId);
      case SetWorkersCommand(:final townId, :final siteId, :final workers):
        return _setWorkers(townId, siteId, workers);
      case SetScholarsCommand(:final townId, :final scholars):
        return _setScholars(townId, scholars);
      case DonateCommand(:final townId, :final siteId, :final wood):
        return _donate(townId, siteId, wood);
      case ResearchCommand(:final techId):
        return _research(techId);
      case RecruitCommand(:final townId, :final unitId, :final count):
        return _recruit(townId, unitId, count);
      case SendTroopsCommand(:final townId, :final targetId, :final units, :final mission):
        return _send(townId, targetId, units, mission);
      case RecallCommand(:final movementId):
        return _recall(movementId);
      case RenameTownCommand(:final townId, :final name):
        return _rename(townId, name);
      case MarkReportsReadCommand():
        for (final r in state.reports) {
          r.read = true;
        }
        return const CommandResult.ok();
      case DebugGrantCommand(:final townId, :final resources, :final gold, :final research):
        return _grant(townId, resources, gold, research);
    }
  }

  CommandResult _grant(String townId, Map<String, double> resources, double gold, double research) {
    final town = state.towns[townId];
    if (town == null) {
      return const CommandResult.fail(CommandError.unknownTown);
    }
    for (final e in resources.entries) {
      town.resources[e.key] = (town.resources[e.key] ?? 0) + e.value;
    }
    state.gold += gold;
    state.research += research;
    return const CommandResult.ok();
  }

  void _pay(Town town, Map<String, int> cost) {
    for (final e in cost.entries) {
      town.resources[e.key] = math.max(0, (town.resources[e.key] ?? 0) - e.value);
    }
  }

  CommandResult _build(String townId, String buildingId) {
    final town = state.towns[townId];
    if (town == null) {
      return const CommandResult.fail(CommandError.unknownTown);
    }
    final error = checkBuild(town, buildingId);
    if (error != null) {
      return CommandResult.fail(error, buildingId);
    }
    final def = content.building(buildingId);
    final target = town.level(buildingId) + 1;
    final cost = def.costFor(target);
    final duration = buildDuration(town, buildingId);
    _pay(town, cost);
    town.buildQueue.add(BuildOrder(
      buildingId: buildingId,
      targetLevel: target,
      startAt: state.lastTime,
      endAt: state.lastTime + duration,
      paid: cost,
    ));
    return const CommandResult.ok();
  }

  CommandResult _cancelBuild(String townId) {
    final town = state.towns[townId];
    if (town == null) {
      return const CommandResult.fail(CommandError.unknownTown);
    }
    if (town.buildQueue.isEmpty) {
      return const CommandResult.fail(CommandError.nothingToCancel);
    }
    final order = town.buildQueue.removeAt(0);
    for (final e in order.paid.entries) {
      town.resources[e.key] = (town.resources[e.key] ?? 0) + e.value;
    }
    return const CommandResult.ok();
  }

  CommandResult _setWorkers(String townId, String siteId, int workers) {
    final town = state.towns[townId];
    if (town == null) {
      return const CommandResult.fail(CommandError.unknownTown);
    }
    final site = state.sites[siteId];
    if (site == null) {
      return const CommandResult.fail(CommandError.unknownSite);
    }
    if (site.regionId != town.regionId) {
      return const CommandResult.fail(CommandError.siteNotInRegion);
    }
    if (workers < 0) {
      return const CommandResult.fail(CommandError.invalidCount);
    }
    if (workers + workersAt(siteId, exceptTown: townId) > maxWorkers(siteId)) {
      return const CommandResult.fail(CommandError.tooManyWorkers);
    }
    final others = town.totalWorkers - (town.workers[siteId] ?? 0);
    if (others + workers + town.scholars > town.citizens.floor()) {
      return const CommandResult.fail(CommandError.notEnoughCitizens);
    }
    if (workers == 0) {
      town.workers.remove(siteId);
    } else {
      town.workers[siteId] = workers;
    }
    return const CommandResult.ok();
  }

  CommandResult _setScholars(String townId, int scholars) {
    final town = state.towns[townId];
    if (town == null) {
      return const CommandResult.fail(CommandError.unknownTown);
    }
    if (scholars < 0) {
      return const CommandResult.fail(CommandError.invalidCount);
    }
    if (scholars > scholarCap(town)) {
      return const CommandResult.fail(CommandError.tooManyScholars);
    }
    if (town.totalWorkers + scholars > town.citizens.floor()) {
      return const CommandResult.fail(CommandError.notEnoughCitizens);
    }
    town.scholars = scholars;
    return const CommandResult.ok();
  }

  CommandResult _donate(String townId, String siteId, int wood) {
    final town = state.towns[townId];
    if (town == null) {
      return const CommandResult.fail(CommandError.unknownTown);
    }
    final site = state.sites[siteId];
    if (site == null) {
      return const CommandResult.fail(CommandError.unknownSite);
    }
    if (site.regionId != town.regionId) {
      return const CommandResult.fail(CommandError.siteNotInRegion);
    }
    final def = content.site(site.defId);
    if (site.upgradeEndsAt != null) {
      return const CommandResult.fail(CommandError.siteBusy);
    }
    if (site.level >= def.maxLevel) {
      return const CommandResult.fail(CommandError.maxLevel);
    }
    if (wood <= 0) {
      return const CommandResult.fail(CommandError.invalidCount);
    }
    final needed = def.woodFor(site.level + 1) - site.donated;
    final given = math.min(wood.toDouble(), needed);
    if ((town.resources['wood'] ?? 0) + 1e-9 < given) {
      return const CommandResult.fail(CommandError.notEnoughResources);
    }
    town.resources['wood'] = math.max(0, (town.resources['wood'] ?? 0) - given);
    site.donated += given;
    if (site.donated + 1e-9 >= def.woodFor(site.level + 1)) {
      site.donated = 0;
      site.upgradeEndsAt =
          state.lastTime + math.max(1000, (def.secondsFor(site.level + 1) * 1000 / state.speed).round());
    }
    return const CommandResult.ok();
  }

  CommandResult _research(String techId) {
    final def = content.techs[techId];
    if (def == null) {
      return const CommandResult.fail(CommandError.unknownTech);
    }
    if (state.technologies.contains(techId)) {
      return const CommandResult.fail(CommandError.alreadyResearched);
    }
    if (!def.requires.every(state.technologies.contains)) {
      return const CommandResult.fail(CommandError.requirementsMissing);
    }
    if (state.research + 1e-9 < def.cost) {
      return const CommandResult.fail(CommandError.notEnoughResearch);
    }
    state.research = math.max(0, state.research - def.cost);
    state.technologies.add(techId);
    return const CommandResult.ok();
  }

  CommandResult _recruit(String townId, String unitId, int count) {
    final town = state.towns[townId];
    if (town == null) {
      return const CommandResult.fail(CommandError.unknownTown);
    }
    final error = checkRecruit(town, unitId, count);
    if (error != null) {
      return CommandResult.fail(error, unitId);
    }
    final def = content.unit(unitId);
    _pay(town, {for (final e in def.cost.entries) e.key: e.value * count});
    town.citizens -= def.citizens * count;
    final start = town.recruitQueue.isEmpty ? state.lastTime : math.max(state.lastTime, town.recruitQueue.last.endAt);
    town.recruitQueue.add(RecruitOrder(
      unitId: unitId,
      count: count,
      startAt: start,
      perUnitMs: recruitDuration(town, unitId),
    ));
    return const CommandResult.ok();
  }

  CommandResult _send(String townId, String targetId, Map<String, int> units, Mission mission) {
    final town = state.towns[townId];
    if (town == null) {
      return const CommandResult.fail(CommandError.unknownTown);
    }
    if (mission == Mission.settle) {
      return _sendSettlers(town, targetId, units);
    }
    final camp = state.camps[targetId];
    if (camp == null || camp.razed) {
      return const CommandResult.fail(CommandError.unknownTarget);
    }
    if (map.region(camp.regionId).island) {
      return const CommandResult.fail(CommandError.unreachable);
    }
    final army = {
      for (final e in units.entries)
        if (e.value > 0) e.key: e.value,
    };
    if (army.isEmpty) {
      return const CommandResult.fail(CommandError.noUnits);
    }
    for (final e in army.entries) {
      if (!content.units.containsKey(e.key)) {
        return const CommandResult.fail(CommandError.unknownUnit);
      }
      if ((town.units[e.key] ?? 0) < e.value) {
        return CommandResult.fail(CommandError.notEnoughUnits, e.key);
      }
    }
    if (army.keys.any((id) => content.unit(id).isCivilian)) {
      return const CommandResult.fail(CommandError.wrongMission);
    }
    if (mission == Mission.scout && army.keys.any((id) => !content.unit(id).isScout)) {
      return const CommandResult.fail(CommandError.scoutsOnly);
    }
    _takeUnits(town, army);
    state.movements.add(Movement(
      id: state.newId('m'),
      kind: mission == Mission.scout ? MovementKind.scout : MovementKind.raid,
      fromId: town.id,
      toId: camp.id,
      units: army,
      departAt: state.lastTime,
      arriveAt: state.lastTime + travelTime(town, camp, army),
    ));
    return const CommandResult.ok();
  }

  void _takeUnits(Town town, Map<String, int> army) {
    for (final e in army.entries) {
      final left = town.units[e.key]! - e.value;
      if (left == 0) {
        town.units.remove(e.key);
      } else {
        town.units[e.key] = left;
      }
    }
  }

  /// Sends settlers, with any escort, to found a town on a free site (ECO-09).
  CommandResult _sendSettlers(Town town, String siteId, Map<String, int> units) {
    final site = map.findTownSite(siteId);
    if (site == null) {
      return const CommandResult.fail(CommandError.unknownTarget);
    }
    if (map.region(site.regionId).island) {
      return const CommandResult.fail(CommandError.unreachable);
    }
    if (site.outpostOnly) {
      return const CommandResult.fail(CommandError.notHere);
    }
    if (state.towns.values.any((t) => t.siteId == site.id) ||
        state.movements.any((m) => m.kind == MovementKind.settle && m.toId == site.id)) {
      return const CommandResult.fail(CommandError.siteTaken);
    }
    final army = {
      for (final e in units.entries)
        if (e.value > 0) e.key: e.value,
    };
    if (army.isEmpty) {
      return const CommandResult.fail(CommandError.noUnits);
    }
    for (final e in army.entries) {
      if (!content.units.containsKey(e.key)) {
        return const CommandResult.fail(CommandError.unknownUnit);
      }
      if ((town.units[e.key] ?? 0) < e.value) {
        return CommandResult.fail(CommandError.notEnoughUnits, e.key);
      }
    }
    final settlers = army.entries.where((e) => content.unit(e.key).isCivilian).fold(0, (a, e) => a + e.value);
    if (settlers == 0) {
      return const CommandResult.fail(CommandError.wrongMission);
    }
    if (settlers > 1) {
      return const CommandResult.fail(CommandError.invalidCount);
    }
    if (state.towns.length + settlersUnderway >= maxTowns) {
      return const CommandResult.fail(CommandError.townLimit);
    }
    if (state.gold + 1e-9 < balance.foundTownGold) {
      return const CommandResult.fail(CommandError.notEnoughGold);
    }
    state.gold -= balance.foundTownGold;
    _takeUnits(town, army);
    state.movements.add(Movement(
      id: state.newId('m'),
      kind: MovementKind.settle,
      fromId: town.id,
      toId: site.id,
      units: army,
      departAt: state.lastTime,
      arriveAt: state.lastTime + travelTimeTo(town, site.x, site.y, army),
    ));
    return const CommandResult.ok();
  }

  CommandResult _recall(String movementId) {
    final index = state.movements.indexWhere((m) => m.id == movementId);
    if (index < 0) {
      return const CommandResult.fail(CommandError.unknownMovement);
    }
    final m = state.movements[index];
    if (m.kind != MovementKind.raid && m.kind != MovementKind.scout && m.kind != MovementKind.settle) {
      return const CommandResult.fail(CommandError.recallTooLate);
    }
    final elapsed = state.lastTime - m.departAt;
    if (elapsed > (m.arriveAt - m.departAt) * balance.recallWindowFraction) {
      return const CommandResult.fail(CommandError.recallTooLate);
    }
    if (m.kind == MovementKind.settle) {
      state.gold += balance.foundTownGold;
    }
    state.movements[index] = Movement(
      id: m.id,
      kind: MovementKind.returning,
      fromId: m.toId,
      toId: m.fromId,
      units: m.units,
      departAt: state.lastTime,
      arriveAt: state.lastTime + math.max(1, elapsed),
    );
    return const CommandResult.ok();
  }

  CommandResult _rename(String townId, String name) {
    final town = state.towns[townId];
    if (town == null) {
      return const CommandResult.fail(CommandError.unknownTown);
    }
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.length > 24) {
      return const CommandResult.fail(CommandError.invalidName);
    }
    town.name = trimmed;
    return const CommandResult.ok();
  }

  // ------------------------------------------------------------- battles

  Rng _rng() => Rng.fromState(state.rngState);

  double _rollLuck(Rng rng) => (rng.nextDouble() * 2 - 1) * balance.luck;

  void _addReport(Report report) {
    state.reports.insert(0, report);
    if (state.reports.length > balance.maxReports) {
      state.reports.removeRange(balance.maxReports, state.reports.length);
    }
  }

  static Map<String, int> _floorTroops(Map<String, double> troops) => {
        for (final e in troops.entries)
          if (e.value.floor() > 0) e.key: e.value.floor(),
      };

  static Map<String, int> _minus(Map<String, int> a, Map<String, int> b) => {
        for (final e in a.entries)
          if (e.value - (b[e.key] ?? 0) > 0) e.key: e.value - (b[e.key] ?? 0),
      };

  void _updateCamp(CampState camp, int time) {
    final dtHours = (time - camp.lastUpdate) / msPerHour;
    if (dtHours <= 0) {
      return;
    }
    final config = content.barbarians;
    final speed = state.speed;
    if (!camp.razed) {
      for (final e in config.troopsPerLevel.entries) {
        final target = (e.value * camp.level).toDouble();
        final current = camp.troops[e.key] ?? 0;
        if (current < target) {
          camp.troops[e.key] = math.min(target, current + target / config.troopRegenHours * speed * dtHours);
        }
      }
      for (final e in config.stockPerLevel.entries) {
        final cap = (e.value * camp.level).toDouble();
        final current = camp.stock[e.key] ?? 0;
        final rate = (config.productionPerLevelPerHour[e.key] ?? 0) * camp.level * speed;
        if (current < cap) {
          camp.stock[e.key] = math.min(cap, current + rate * dtHours);
        }
      }
    }
    camp.lastUpdate = time;
  }

  void _arrive(Movement m) {
    final time = m.arriveAt;
    switch (m.kind) {
      case MovementKind.raid:
        _resolveRaid(m, time);
      case MovementKind.scout:
        _resolveScout(m, time);
      case MovementKind.returning:
        _troopsHome(m);
      case MovementKind.barbarianRaid:
        _resolveBarbarianRaid(m, time);
      case MovementKind.barbarianReturn:
        _barbariansHome(m, time);
      case MovementKind.settle:
        _resolveSettle(m, time);
    }
  }

  void _resolveSettle(Movement m, int time) {
    final site = map.findTownSite(m.toId);
    final settlerId = m.units.keys.where((id) => content.unit(id).isCivilian).firstOrNull;
    if (site == null ||
        settlerId == null ||
        state.towns.values.any((t) => t.siteId == site.id) ||
        state.towns.length >= maxTowns) {
      state.gold += balance.foundTownGold;
      _addReport(Report(
        id: state.newId('r'),
        kind: ReportKind.settle,
        time: time,
        attackerId: m.fromId,
        defenderId: m.toId,
        attackerWon: false,
        attackerUnits: m.units,
      ));
      _sendHome(m, time, m.units, {});
      return;
    }
    final settler = content.unit(settlerId);
    final town = Town(
      id: state.newId('t'),
      name: 'Town ${state.towns.length + 1}',
      siteId: site.id,
      regionId: site.regionId,
      x: site.x,
      y: site.y,
      citizens: settler.citizens.toDouble(),
      resources: {
        for (final r in content.townResources) r: (balance.foundTownResources[r] ?? 0).toDouble(),
      },
      buildings: Map.of(balance.foundTownBuildings),
    );
    state.towns[town.id] = town;
    _addReport(Report(
      id: state.newId('r'),
      kind: ReportKind.settle,
      time: time,
      attackerId: m.fromId,
      defenderId: town.id,
      attackerWon: true,
      attackerUnits: m.units,
    ));
    final escort = Map.of(m.units);
    escort[settlerId] = escort[settlerId]! - 1;
    escort.removeWhere((_, v) => v <= 0);
    _sendHome(m, time, escort, {});
  }

  void _troopsHome(Movement m) {
    final town = state.towns[m.toId];
    if (town == null) {
      return;
    }
    for (final e in m.units.entries) {
      town.units[e.key] = (town.units[e.key] ?? 0) + e.value;
    }
    final cap = storageCap(town);
    for (final e in m.loot.entries) {
      final current = town.resources[e.key] ?? 0;
      town.resources[e.key] = current >= cap ? current : math.min(cap, current + e.value);
    }
  }

  void _barbariansHome(Movement m, int time) {
    final camp = state.camps[m.toId];
    if (camp == null) {
      return;
    }
    _updateCamp(camp, time);
    for (final e in m.units.entries) {
      camp.troops[e.key] = (camp.troops[e.key] ?? 0) + e.value;
    }
  }

  void _sendHome(Movement m, int time, Map<String, int> survivors, Map<String, double> loot) {
    if (survivors.isEmpty) {
      return;
    }
    state.movements.add(Movement(
      id: state.newId('m'),
      kind: MovementKind.returning,
      fromId: m.toId,
      toId: m.fromId,
      units: survivors,
      departAt: time,
      arriveAt: time + math.max(1, m.arriveAt - m.departAt),
      loot: loot,
    ));
  }

  void _resolveRaid(Movement m, int time) {
    final camp = state.camps[m.toId];
    if (camp == null || camp.razed) {
      _sendHome(m, time, m.units, {});
      return;
    }
    _updateCamp(camp, time);
    final rng = _rng();
    final luck = _rollLuck(rng);
    state.rngState = rng.state;
    final defenders = _floorTroops(camp.troops);
    final result = combat.fight(attackers: m.units, defenders: defenders, luck: luck);
    for (final e in result.defenderLosses.entries) {
      camp.troops[e.key] = math.max(0, (camp.troops[e.key] ?? 0) - e.value);
    }
    final survivors = _minus(m.units, result.attackerLosses);
    var loot = <String, double>{};
    if (result.attackerWon) {
      loot = Combat.loot(camp.stock, combat.carryCapacity(survivors));
      for (final e in loot.entries) {
        camp.stock[e.key] = math.max(0, (camp.stock[e.key] ?? 0) - e.value);
      }
    }
    _addReport(Report(
      id: state.newId('r'),
      kind: ReportKind.raid,
      time: time,
      attackerId: m.fromId,
      defenderId: camp.id,
      attackerWon: result.attackerWon,
      luck: luck,
      attackerUnits: m.units,
      attackerLosses: result.attackerLosses,
      defenderUnits: defenders,
      defenderLosses: result.defenderLosses,
      loot: loot,
      campLevel: camp.level,
    ));
    _sendHome(m, time, survivors, loot);
  }

  void _resolveScout(Movement m, int time) {
    final camp = state.camps[m.toId];
    if (camp == null || camp.razed) {
      _sendHome(m, time, m.units, {});
      return;
    }
    _updateCamp(camp, time);
    final scouts = m.units.entries.where((e) => content.unit(e.key).isScout).fold(0, (a, e) => a + e.value);
    final defendingScouts = _floorTroops(camp.troops)
        .entries
        .where((e) => content.unit(e.key).isScout)
        .fold(0, (a, e) => a + e.value);
    final result = combat.scout(attackingScouts: scouts, defendingScouts: defendingScouts);
    final losses = <String, int>{};
    var remaining = result.scoutLosses;
    for (final e in m.units.entries) {
      if (remaining <= 0) {
        break;
      }
      final take = math.min(remaining, e.value);
      losses[e.key] = take;
      remaining -= take;
    }
    _addReport(Report(
      id: state.newId('r'),
      kind: ReportKind.scout,
      time: time,
      attackerId: m.fromId,
      defenderId: camp.id,
      attackerWon: result.success,
      attackerUnits: m.units,
      attackerLosses: losses,
      campLevel: camp.level,
      scoutedStock: result.success ? {for (final e in camp.stock.entries) e.key: e.value.floorToDouble()} : null,
      scoutedTroops: result.success ? _floorTroops(camp.troops) : null,
    ));
    _sendHome(m, time, _minus(m.units, losses), {});
  }

  void _resolveBarbarianRaid(Movement m, int time) {
    final town = state.towns[m.toId];
    if (town == null) {
      _barbariansReturn(m, time, m.units);
      return;
    }
    final rng = _rng();
    final luck = _rollLuck(rng);
    state.rngState = rng.state;
    final defenders = Map<String, int>.of(town.units);
    final result = combat.fight(
      attackers: m.units,
      defenders: defenders,
      luck: luck,
      defenseBonus: wallBonus(town),
      baseDefense: balance.townBaseDefense,
    );
    for (final e in result.defenderLosses.entries) {
      final left = (town.units[e.key] ?? 0) - e.value;
      if (left <= 0) {
        town.units.remove(e.key);
      } else {
        town.units[e.key] = left;
      }
    }
    final survivors = _minus(m.units, result.attackerLosses);
    var loot = <String, double>{};
    if (result.attackerWon) {
      final hidden = hiddenStock(town);
      final available = {
        for (final r in content.townResources) r: math.max(0.0, (town.resources[r] ?? 0) - hidden),
      };
      loot = Combat.loot(available, combat.carryCapacity(survivors));
      for (final e in loot.entries) {
        town.resources[e.key] = math.max(0, (town.resources[e.key] ?? 0) - e.value);
      }
    }
    _addReport(Report(
      id: state.newId('r'),
      kind: ReportKind.defense,
      time: time,
      attackerId: m.fromId,
      defenderId: town.id,
      attackerWon: result.attackerWon,
      luck: luck,
      attackerUnits: m.units,
      attackerLosses: result.attackerLosses,
      defenderUnits: defenders,
      defenderLosses: result.defenderLosses,
      loot: loot,
      wallLevel: town.level('wall'),
    ));
    _barbariansReturn(m, time, survivors);
  }

  void _barbariansReturn(Movement m, int time, Map<String, int> survivors) {
    if (survivors.isEmpty) {
      return;
    }
    state.movements.add(Movement(
      id: state.newId('m'),
      kind: MovementKind.barbarianReturn,
      fromId: m.toId,
      toId: m.fromId,
      units: survivors,
      departAt: time,
      arriveAt: time + math.max(1, m.arriveAt - m.departAt),
    ));
  }

  int _raidInterval() {
    final rng = _rng();
    final jitter = (rng.nextDouble() * 2 - 1) * balance.barbarianRaidJitter;
    state.rngState = rng.state;
    return math.max(60000, hours(balance.barbarianRaidIntervalHours * (1 + jitter)));
  }

  void _spawnBarbarianRaid(int time) {
    final towns = state.towns.values.toList();
    if (towns.isNotEmpty) {
      final rng = _rng();
      final town = towns[rng.nextInt(towns.length)];
      state.rngState = rng.state;
      final camps = [
        for (final c in state.camps.values)
          if (!c.razed && !map.region(c.regionId).island) c,
      ]..sort((a, b) {
          final da = WorldMap.distance(a.x, a.y, town.x, town.y);
          final db = WorldMap.distance(b.x, b.y, town.x, town.y);
          return da != db ? da.compareTo(db) : a.id.compareTo(b.id);
        });
      for (final camp in camps.take(3)) {
        _updateCamp(camp, time);
        final raiders = <String, int>{};
        for (final e in camp.troops.entries) {
          final n = (e.value * content.barbarians.raidShare).floor();
          if (n > 0) {
            raiders[e.key] = n;
          }
        }
        if (raiders.isEmpty) {
          continue;
        }
        for (final e in raiders.entries) {
          camp.troops[e.key] = camp.troops[e.key]! - e.value;
        }
        var slowest = 0.0;
        for (final id in raiders.keys) {
          slowest = math.max(slowest, content.unit(id).speedMinutesPerTile);
        }
        final distance = WorldMap.distance(camp.x, camp.y, town.x, town.y);
        state.movements.add(Movement(
          id: state.newId('m'),
          kind: MovementKind.barbarianRaid,
          fromId: camp.id,
          toId: town.id,
          units: raiders,
          departAt: time,
          arriveAt: time + math.max(1000, (distance * slowest * 60000 / state.speed).round()),
        ));
        break;
      }
    }
    state.nextBarbarianRaidAt = time + _raidInterval();
  }
}
