import 'dart:math' as math;
import 'dart:typed_data';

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
    this.tavern = 0,
  });

  final double base;
  final double population;
  final double buildings;
  final double research;

  /// Negative: unhappiness caused by corruption.
  final double corruption;

  /// Wine poured in the tavern.
  final double tavern;

  double get total => base + population + buildings + research + corruption + tavern;
}

/// How a trip from a town to a place goes (SEA-01): overland, or marching to
/// a port, sailing and landing.
class RoutePlan {
  const RoutePlan({required this.duration, this.portId, this.ships = 0, this.seaTiles = 0}) : error = null;

  const RoutePlan.fail(CommandError this.error, {this.ships = 0})
      : duration = 0,
        portId = null,
        seaTiles = 0;

  /// One way, in milliseconds.
  final int duration;

  /// The town whose ships sail; null over land.
  final String? portId;

  /// Ships needed.
  final int ships;

  /// Length of the sea leg in tiles.
  final double seaTiles;

  final CommandError? error;

  bool get ok => error == null;

  bool get bySea => portId != null;
}

/// Kinds of future event a notification can be scheduled for (PRG-07).
enum UpcomingKind {
  buildingDone,
  unitsDone,
  troopsArrive,
  troopsHome,
  attackIncoming,
  storageAlmostFull,
  shipsDone,
  expeditionArrive,
  goodsArrive,
}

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
    game._initFog();
    game._placePirates();
    game._recomputeRates();
    return game;
  }

  /// Restores a world from its state; the map is generated again from the seed.
  factory Game.fromState(GameContent content, WorldState state, {List<Command>? log}) {
    final size = content.worldSizes[state.sizeId] ?? (throw ArgumentError.value(state.sizeId, 'size'));
    final map =
        WorldMap.generate(seed: state.seed, size: size, barbarians: content.barbarians, version: state.mapVersion);
    final game = Game._(content, state, map, log ?? []);
    final fog = state.revealed;
    if (fog == null || fog.length != (map.width * map.height + 7) >> 3) {
      // Saves from before the fog of war: chart what the towns can see.
      game._initFog();
    }
    if (!state.piratesPlaced) {
      // Saves from before the pirates.
      game._placePirates();
    }
    return game;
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
      if (town.shipQueue.isNotEmpty) {
        consider(town.shipQueue.first.endAt);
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
    if (state.nextPirateRaidAt > 0) {
      consider(state.nextPirateRaidAt);
    }
    for (final route in state.tradeRoutes) {
      consider(route.nextAt);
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
        if (content.building(order.buildingId).effects.containsKey(BuildingEffects.revealBonus)) {
          _reveal(town.x, town.y, sightRadius(town));
        }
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
    if (state.nextPirateRaidAt > 0 && state.nextPirateRaidAt <= time) {
      _spawnPirateRaid(time);
    }
    for (final route in [...state.tradeRoutes]) {
      if (route.nextAt <= time) {
        _runRoute(route, time);
      }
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
      while (town.shipQueue.isNotEmpty) {
        final order = town.shipQueue.first;
        final done = ((time - order.startAt) ~/ order.perUnitMs).clamp(0, order.count).toInt();
        if (done > order.delivered) {
          town.ships[order.unitId] = (town.ships[order.unitId] ?? 0) + done - order.delivered;
          order.delivered = done;
        }
        if (order.delivered < order.count) {
          break;
        }
        town.shipQueue.removeAt(0);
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
      if (town.outpost) {
        // Outposts have no citizens; each resource site of their island yields a little.
        town.productionPerHour
          ..clear()
          ..addAll({for (final r in content.townResources) r: 0.0});
        for (final site in sitesOf(town)) {
          final resource = content.site(site.defId).resource;
          town.productionPerHour[resource] =
              (town.productionPerHour[resource] ?? 0) + balance.outpostProductionPerSitePerHour * speed;
        }
        town.growthPerHour = 0;
        town.wineServed = false;
        for (final entry in town.ships.entries) {
          upkeep += entry.value * content.ship(entry.key).upkeepGoldPerHour;
        }
        for (final entry in town.units.entries) {
          upkeep += entry.value * content.unit(entry.key).upkeepGoldPerHour;
        }
        continue;
      }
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
      final wine = winePerHour(town) * speed;
      if (wine > 0) {
        final made = town.productionPerHour['wine'] ?? 0;
        final stock = town.resources['wine'] ?? 0;
        town.wineServed = made >= wine || stock >= wine * tickMs / msPerHour;
        if (town.wineServed) {
          town.productionPerHour['wine'] = made - wine;
        }
      } else {
        town.wineServed = false;
      }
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
      for (final entry in town.ships.entries) {
        upkeep += entry.value * content.ship(entry.key).upkeepGoldPerHour;
      }
      for (final order in town.shipQueue) {
        upkeep += (order.count - order.delivered) * content.ship(order.unitId).upkeepGoldPerHour;
      }
    }
    for (final m in state.movements) {
      if (!m.isPlayers) {
        continue;
      }
      for (final entry in m.units.entries) {
        upkeep += entry.value * content.unit(entry.key).upkeepGoldPerHour;
      }
      for (final entry in m.ships.entries) {
        upkeep += entry.value * content.ship(entry.key).upkeepGoldPerHour;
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
        tavern: town.wineServed ? _buildingEffect(town, 'tavern', BuildingEffects.tavernHappiness) : 0,
      );

  /// Wine the tavern pours per hour at speed 1.
  double winePerHour(Town town) => _buildingEffect(town, 'tavern', BuildingEffects.winePerHour);

  bool isCapital(Town town) => town.id == state.capitalId;

  /// Most towns the player may have: one plus the capital's palace level (ECO-09).
  int get maxTowns {
    final capital = state.towns[state.capitalId];
    final slots = capital == null ? 0.0 : _buildingEffect(capital, 'palace', BuildingEffects.townSlots);
    return 1 + slots.floor() + techEffect(TechEffects.extraTowns).floor();
  }

  /// Towns, not counting outposts.
  int get townCount => state.towns.values.where((t) => !t.outpost).length;

  int get outpostCount => state.towns.values.where((t) => t.outpost).length;

  bool _toOutpostSite(Movement m) => map.findTownSite(m.toId)?.outpostOnly ?? false;

  /// Settlers on their way to found a town.
  int get settlersUnderway =>
      state.movements.where((m) => m.kind == MovementKind.settle && !_toOutpostSite(m)).length;

  /// Settlers on their way to found an outpost.
  int get outpostsUnderway =>
      state.movements.where((m) => m.kind == MovementKind.settle && _toOutpostSite(m)).length;

  /// Share of production lost to corruption in a town other than the capital (ECO-10).
  double corruption(Town town) {
    if (isCapital(town) || town.outpost) {
      return 0;
    }
    final raw = balance.corruptionPerTown * (townCount - 1) -
        _buildingEffect(town, 'governor', BuildingEffects.corruptionReduction);
    return raw.clamp(0.0, balance.corruptionMax).toDouble();
  }

  /// Whether a building may stand in this town (capital only, other towns only).
  bool placementAllowed(Town town, BuildingDef def) => switch (def.placement) {
        _ when town.outpost && !def.inOutposts => false,
        Placements.capital => isCapital(town),
        Placements.colony => !isCapital(town),
        Placements.coastal => map.isCoastal(town.x, town.y),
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

  /// Milliseconds for a trip of [minutes] game minutes at speed 1.
  int _tripMs(double minutes) => math.max(1000, (minutes * 60000 / state.speed).round());

  /// The slowest unit's minutes per tile, or null without units.
  double? _slowest(Map<String, int> units) {
    double? slowest;
    for (final e in units.entries) {
      if (e.value > 0) {
        slowest = math.max(slowest ?? 0, content.unit(e.key).speedMinutesPerTile);
      }
    }
    return slowest;
  }

  /// Minutes per tile of [ship] at sea, after research.
  double shipMinutesPerTile(ShipDef ship) =>
      ship.speedMinutesPerTile * (1 - techEffect(TechEffects.shipSpeedBonus)).clamp(0.2, 1.0).toDouble();

  /// Cogs needed for [units] and [goods].
  int shipsNeeded(Map<String, int> units, {double goods = 0}) {
    final cog = content.transportShip;
    if (cog == null) {
      return 0;
    }
    var places = 0;
    for (final e in units.entries) {
      places += content.unit(e.key).citizens * e.value;
    }
    var needed = 0;
    if (places > 0 && cog.troopSlots > 0) {
      needed = (places / cog.troopSlots).ceil();
    }
    if (goods > 0 && cog.cargo > 0) {
      needed = math.max(needed, (goods / cog.cargo).ceil());
    }
    return math.max(1, needed);
  }

  /// Plans a trip from [from] to tile (x, y) on [landmass] (SEA-01). Over land
  /// the slowest unit (or a caravan, for goods) sets the pace. Across water
  /// the troops march to the best port of their landmass, sail in its cogs
  /// and land; the plan says which port and how many cogs.
  RoutePlan planRoute(
    Town from, {
    required int x,
    required int y,
    required int landmass,
    Map<String, int> units = const {},
    double goods = 0,
  }) {
    final landPace = _slowest(units) ?? balance.landTransportMinutesPerTile;
    final home = map.landmassOfRegion(from.regionId);
    if (home == landmass) {
      return RoutePlan(duration: _tripMs(WorldMap.distance(from.x, from.y, x, y) * landPace));
    }
    final cog = content.transportShip;
    final landing = map.landingOf(x, y);
    if (cog == null || landing == null) {
      return const RoutePlan.fail(CommandError.unreachable);
    }
    final needed = shipsNeeded(units, goods: goods);
    final seaPace = shipMinutesPerTile(cog);
    RoutePlan? best;
    var anyPort = false;
    var anyShips = false;
    for (final port in state.towns.values) {
      if (map.landmassOfRegion(port.regionId) != home || port.level('port') < 1) {
        continue;
      }
      final harbor = map.harborOf(port.x, port.y);
      if (harbor == null) {
        continue;
      }
      anyPort = true;
      if ((port.ships[cog.id] ?? 0) < needed) {
        continue;
      }
      anyShips = true;
      final sea = map.seaDistance(harbor, landing);
      if (sea == null) {
        continue;
      }
      final march = WorldMap.distance(from.x, from.y, port.x, port.y) +
          WorldMap.distance(landing.$1, landing.$2, x, y);
      final plan = RoutePlan(
        duration: _tripMs(march * landPace + sea * seaPace),
        portId: port.id,
        ships: needed,
        seaTiles: sea,
      );
      if (best == null || plan.duration < best.duration) {
        best = plan;
      }
    }
    if (best != null) {
      return best;
    }
    final error = !anyPort
        ? CommandError.noPort
        : !anyShips
            ? CommandError.notEnoughShips
            : CommandError.unreachable;
    return RoutePlan.fail(error, ships: needed);
  }

  /// Plans a trip to a camp, a town site or one of the player's towns.
  RoutePlan routeTo(Town from, String targetId, {Map<String, int> units = const {}, double goods = 0}) {
    final camp = state.camps[targetId];
    if (camp != null) {
      return planRoute(from,
          x: camp.x, y: camp.y, landmass: map.landmassOfRegion(camp.regionId), units: units, goods: goods);
    }
    final site = map.findTownSite(targetId);
    if (site != null) {
      return planRoute(from,
          x: site.x, y: site.y, landmass: map.landmassOfRegion(site.regionId), units: units, goods: goods);
    }
    final town = state.towns[targetId];
    if (town != null) {
      return planRoute(from,
          x: town.x, y: town.y, landmass: map.landmassOfRegion(town.regionId), units: units, goods: goods);
    }
    return const RoutePlan.fail(CommandError.unknownTarget);
  }

  /// Travel time in milliseconds for [units] from a town to a camp.
  int travelTime(Town town, CampState camp, Map<String, int> units) => routeTo(town, camp.id, units: units).duration;

  /// Plans an expedition from [from] toward tile (x, y) (SEA-03): a scout
  /// over land on the same landmass, otherwise an explorer from the nearest
  /// port of that landmass.
  RoutePlan planExpedition(Town from, int x, int y) {
    if (x < 0 || y < 0 || x >= map.width || y >= map.height) {
      return const RoutePlan.fail(CommandError.unknownTarget);
    }
    final home = map.landmassOfRegion(from.regionId);
    if (map.landmassAt(x, y) == home) {
      final scout = scoutAt(from);
      if (scout == null) {
        return const RoutePlan.fail(CommandError.notEnoughUnits);
      }
      final pace = content.unit(scout).speedMinutesPerTile;
      return RoutePlan(duration: _tripMs(WorldMap.distance(from.x, from.y, x, y) * pace));
    }
    final explorer = content.explorerShip;
    final target = map.landingOf(x, y);
    if (explorer == null || target == null) {
      return const RoutePlan.fail(CommandError.unreachable);
    }
    RoutePlan? best;
    var anyPort = false;
    var anyShips = false;
    for (final port in state.towns.values) {
      if (map.landmassOfRegion(port.regionId) != home || port.level('port') < 1) {
        continue;
      }
      final harbor = map.harborOf(port.x, port.y);
      if (harbor == null) {
        continue;
      }
      anyPort = true;
      if ((port.ships[explorer.id] ?? 0) < 1) {
        continue;
      }
      anyShips = true;
      final sea = map.seaDistance(harbor, target);
      if (sea == null) {
        continue;
      }
      final plan = RoutePlan(
        duration: _tripMs(sea * shipMinutesPerTile(explorer)),
        portId: port.id,
        ships: 1,
        seaTiles: sea,
      );
      if (best == null || plan.duration < best.duration) {
        best = plan;
      }
    }
    if (best != null) {
      return best;
    }
    final error = !anyPort
        ? CommandError.noPort
        : !anyShips
            ? CommandError.notEnoughShips
            : CommandError.unreachable;
    return RoutePlan.fail(error, ships: 1);
  }

  /// A scout unit waiting in [town], or null.
  String? scoutAt(Town town) {
    for (final def in content.units.values) {
      if (def.isScout && (town.units[def.id] ?? 0) > 0) {
        return def.id;
      }
    }
    return null;
  }

  // ------------------------------------------------------------- fog

  /// Whether tile (x, y) has been charted (MAP-06).
  bool isRevealed(int x, int y) {
    if (x < 0 || y < 0 || x >= map.width || y >= map.height) {
      return false;
    }
    final bits = state.revealed;
    if (bits == null) {
      return true;
    }
    final i = y * map.width + x;
    return bits[i >> 3] & (1 << (i & 7)) != 0;
  }

  /// Share of the map charted so far, 0 to 1.
  double get revealedShare {
    final bits = state.revealed;
    if (bits == null) {
      return 1;
    }
    var count = 0;
    for (final b in bits) {
      var v = b;
      while (v != 0) {
        v &= v - 1;
        count++;
      }
    }
    return count / (map.width * map.height);
  }

  void _initFog() {
    state.revealed = Uint8List((map.width * map.height + 7) >> 3);
    state.revealCount++;
    for (final town in state.towns.values) {
      _reveal(town.x, town.y, isCapital(town) ? balance.revealCapitalRadius : balance.revealTownRadius);
    }
  }

  /// Charts every tile within [radius] of (cx, cy); returns how many were new.
  int _reveal(int cx, int cy, int radius) {
    final bits = state.revealed;
    if (bits == null) {
      return 0;
    }
    var count = 0;
    final limit = radius * radius + radius;
    for (var dy = -radius; dy <= radius; dy++) {
      final y = cy + dy;
      if (y < 0 || y >= map.height) {
        continue;
      }
      for (var dx = -radius; dx <= radius; dx++) {
        final x = cx + dx;
        if (x < 0 || x >= map.width || dx * dx + dy * dy > limit) {
          continue;
        }
        final i = y * map.width + x;
        final mask = 1 << (i & 7);
        if (bits[i >> 3] & mask == 0) {
          bits[i >> 3] |= mask;
          count++;
        }
      }
    }
    if (count > 0) {
      state.revealCount++;
    }
    return count;
  }

  // ------------------------------------------------------------- ships

  /// Why ships cannot be built now, or null when they can (SEA-02).
  CommandError? checkBuildShips(Town town, String shipId, int count) {
    final def = content.ships[shipId];
    if (def == null) {
      return CommandError.unknownShip;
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
    if (state.gold + 1e-9 < def.goldCost * count) {
      return CommandError.notEnoughGold;
    }
    return null;
  }

  /// The most ships of [shipId] the town could order right now.
  int maxShips(Town town, String shipId) {
    final def = content.ships[shipId];
    if (def == null || !meetsRequirements(town, def.requires)) {
      return 0;
    }
    var most = 1 << 20;
    for (final e in def.cost.entries) {
      if (e.value > 0) {
        most = math.min(most, ((town.resources[e.key] ?? 0) / e.value).floor());
      }
    }
    if (def.goldCost > 0) {
      most = math.min(most, (state.gold / def.goldCost).floor());
    }
    return math.max(0, most);
  }

  /// Building time of one ship in milliseconds.
  int shipBuildDuration(Town town, String shipId) {
    final def = content.ship(shipId);
    final factor = _buildingEffect(town, 'shipyard', BuildingEffects.shipbuildTime, fallback: 1);
    return math.max(1000, (def.buildSeconds * factor * 1000 / state.speed).round());
  }

  /// Raids heading for the player's towns that have been spotted.
  List<Movement> get incomingAttacks => [
        for (final m in state.movements)
          if (isSpotted(m)) m,
      ]..sort((a, b) => a.arriveAt.compareTo(b.arriveAt));

  /// How long before arrival a town spots raiders (watchtower).
  int warningMs(Town town) =>
      hours(balance.raidWarningHours + _buildingEffect(town, 'watchtower', BuildingEffects.warningHours));

  /// When raiders heading for a town are spotted.
  int spottedAt(Movement m) {
    final town = state.towns[m.toId];
    final warning = town == null ? 0 : warningMs(town);
    return math.max(m.departAt, m.arriveAt - warning);
  }

  /// Whether a raid on the player's towns has been spotted yet (MIL, watchtower).
  bool isSpotted(Movement m) => m.isIncomingAttack && spottedAt(m) <= state.lastTime;

  /// How far a town sees: its own radius plus its watchtower.
  int sightRadius(Town town) =>
      (isCapital(town) ? balance.revealCapitalRadius : balance.revealTownRadius) +
      _buildingEffect(town, 'watchtower', BuildingEffects.revealBonus).round();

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
      for (final order in town.shipQueue) {
        events.add(UpcomingEvent(
          time: order.endAt,
          kind: UpcomingKind.shipsDone,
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
      if (m.kind == MovementKind.returning && m.units.isEmpty) {
        // Empty ships sailing home are not worth a notification.
        continue;
      }
      final kind = switch (m.kind) {
        MovementKind.raid || MovementKind.scout || MovementKind.settle => UpcomingKind.troopsArrive,
        MovementKind.returning => UpcomingKind.troopsHome,
        MovementKind.barbarianRaid => UpcomingKind.attackIncoming,
        MovementKind.barbarianReturn => null,
        MovementKind.expedition => UpcomingKind.expeditionArrive,
        MovementKind.transport => UpcomingKind.goodsArrive,
      };
      if (kind == null) {
        continue;
      }
      final townId = switch (m.kind) {
        MovementKind.raid || MovementKind.scout || MovementKind.settle || MovementKind.expedition => m.fromId,
        _ => m.toId,
      };
      final time = kind == UpcomingKind.attackIncoming ? spottedAt(m) : m.arriveAt;
      final subject = switch (kind) {
        UpcomingKind.troopsHome || UpcomingKind.attackIncoming || UpcomingKind.goodsArrive => m.fromId,
        _ => m.toId,
      };
      events.add(UpcomingEvent(time: time, kind: kind, townId: townId, subject: subject));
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
      case BuildShipsCommand(:final townId, :final shipId, :final count):
        return _buildShips(townId, shipId, count);
      case ExploreCommand(:final townId, :final x, :final y):
        return _explore(townId, x, y);
      case SendGoodsCommand(:final townId, :final toTownId, :final goods, :final escort):
        return _sendGoods(townId, toTownId, goods, escort);
      case CreateTradeRouteCommand(:final townId, :final toTownId, :final goods, :final minutes, :final escort):
        return _createRoute(townId, toTownId, goods, minutes, escort);
      case DeleteTradeRouteCommand(:final routeId):
        return _deleteRoute(routeId);
      case MarketTradeCommand(:final townId, :final resource, :final amount):
        return _marketTrade(townId, resource, amount);
      case DebugRevealCommand():
        final bits = state.revealed;
        if (bits != null) {
          bits.fillRange(0, bits.length, 0xFF);
          state.revealCount++;
        }
        return const CommandResult.ok();
    }
  }

  CommandResult _buildShips(String townId, String shipId, int count) {
    final town = state.towns[townId];
    if (town == null) {
      return const CommandResult.fail(CommandError.unknownTown);
    }
    final error = checkBuildShips(town, shipId, count);
    if (error != null) {
      return CommandResult.fail(error, shipId);
    }
    final def = content.ship(shipId);
    _pay(town, {for (final e in def.cost.entries) e.key: e.value * count});
    state.gold -= def.goldCost * count;
    final start = town.shipQueue.isEmpty ? state.lastTime : math.max(state.lastTime, town.shipQueue.last.endAt);
    town.shipQueue.add(RecruitOrder(
      unitId: shipId,
      count: count,
      startAt: start,
      perUnitMs: shipBuildDuration(town, shipId),
    ));
    return const CommandResult.ok();
  }

  /// Takes [count] ships of [shipId] out of a port.
  void _takeShips(Town port, String shipId, int count) {
    final left = (port.ships[shipId] ?? 0) - count;
    if (left <= 0) {
      port.ships.remove(shipId);
    } else {
      port.ships[shipId] = left;
    }
  }

  CommandResult _explore(String townId, int x, int y) {
    final town = state.towns[townId];
    if (town == null) {
      return const CommandResult.fail(CommandError.unknownTown);
    }
    final plan = planExpedition(town, x, y);
    if (!plan.ok) {
      return CommandResult.fail(plan.error!, plan.error == CommandError.notEnoughShips ? content.explorerShip?.id ?? '' : '');
    }
    final portId = plan.portId;
    if (portId == null) {
      final scout = scoutAt(town)!;
      final party = {scout: 1};
      _takeUnits(town, party);
      state.movements.add(Movement(
        id: state.newId('m'),
        kind: MovementKind.expedition,
        fromId: town.id,
        toId: tileId(x, y),
        units: party,
        departAt: state.lastTime,
        arriveAt: state.lastTime + plan.duration,
      ));
    } else {
      final explorer = content.explorerShip!;
      _takeShips(state.towns[portId]!, explorer.id, 1);
      state.movements.add(Movement(
        id: state.newId('m'),
        kind: MovementKind.expedition,
        fromId: portId,
        toId: tileId(x, y),
        units: {},
        ships: {explorer.id: 1},
        departAt: state.lastTime,
        arriveAt: state.lastTime + plan.duration,
      ));
    }
    return const CommandResult.ok();
  }

  /// Plans a shipment of [goods] from [from] to [to] with an [escort], or
  /// says why it cannot leave now.
  ({CommandError? error, String detail, RoutePlan? plan}) planGoods(
    Town from,
    Town to,
    Map<String, int> goods, {
    Map<String, int> escort = const {},
  }) {
    if (from.id == to.id) {
      return (error: CommandError.sameTown, detail: '', plan: null);
    }
    final cargo = {
      for (final e in goods.entries)
        if (e.value > 0) e.key: e.value,
    };
    if (cargo.isEmpty) {
      return (error: CommandError.invalidCount, detail: '', plan: null);
    }
    for (final e in cargo.entries) {
      if (!content.townResources.contains(e.key)) {
        return (error: CommandError.invalidCount, detail: e.key, plan: null);
      }
      if ((from.resources[e.key] ?? 0) + 1e-9 < e.value) {
        return (error: CommandError.notEnoughResources, detail: e.key, plan: null);
      }
    }
    final guards = {
      for (final e in escort.entries)
        if (e.value > 0) e.key: e.value,
    };
    for (final e in guards.entries) {
      final def = content.units[e.key];
      if (def == null) {
        return (error: CommandError.unknownUnit, detail: e.key, plan: null);
      }
      if (def.isCivilian) {
        return (error: CommandError.wrongMission, detail: e.key, plan: null);
      }
      if ((from.units[e.key] ?? 0) < e.value) {
        return (error: CommandError.notEnoughUnits, detail: e.key, plan: null);
      }
    }
    final total = cargo.values.fold(0, (a, b) => a + b).toDouble();
    final plan = routeTo(from, to.id, units: guards, goods: total);
    if (!plan.ok) {
      return (error: plan.error, detail: '', plan: plan);
    }
    if (guards.isNotEmpty && !plan.bySea) {
      // Caravans need no escort; pirates only lurk at sea.
      return (error: CommandError.wrongMission, detail: '', plan: plan);
    }
    return (error: null, detail: '', plan: plan);
  }

  CommandResult _sendGoods(String fromId, String toId, Map<String, int> goods, Map<String, int> escort) {
    final from = state.towns[fromId];
    final to = state.towns[toId];
    if (from == null || to == null) {
      return const CommandResult.fail(CommandError.unknownTown);
    }
    return _dispatchGoods(from, to, goods, escort);
  }

  CommandResult _dispatchGoods(Town from, Town to, Map<String, int> goods, Map<String, int> escort) {
    final check = planGoods(from, to, goods, escort: escort);
    final error = check.error;
    if (error != null) {
      return CommandResult.fail(error, check.detail);
    }
    final plan = check.plan!;
    final cargo = {
      for (final e in goods.entries)
        if (e.value > 0) e.key: e.value,
    };
    final guards = {
      for (final e in escort.entries)
        if (e.value > 0) e.key: e.value,
    };
    _pay(from, cargo);
    _takeUnits(from, guards);
    final ships = _boardShips(plan);
    state.movements.add(Movement(
      id: state.newId('m'),
      kind: MovementKind.transport,
      fromId: from.id,
      toId: to.id,
      units: guards,
      departAt: state.lastTime,
      arriveAt: state.lastTime + plan.duration,
      loot: {for (final e in cargo.entries) e.key: e.value.toDouble()},
      ships: ships,
      viaId: plan.portId == from.id ? null : plan.portId,
    ));
    return const CommandResult.ok();
  }

  /// Takes the cogs a sea route needs out of its port.
  Map<String, int> _boardShips(RoutePlan plan) {
    final portId = plan.portId;
    final cog = content.transportShip;
    if (portId == null || cog == null || plan.ships <= 0) {
      return {};
    }
    _takeShips(state.towns[portId]!, cog.id, plan.ships);
    return {cog.id: plan.ships};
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
    if (!isRevealed(camp.x, camp.y)) {
      return const CommandResult.fail(CommandError.unexplored);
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
    final plan = routeTo(town, camp.id, units: army);
    if (!plan.ok) {
      return CommandResult.fail(plan.error!);
    }
    _takeUnits(town, army);
    state.movements.add(Movement(
      id: state.newId('m'),
      kind: mission == Mission.scout ? MovementKind.scout : MovementKind.raid,
      fromId: town.id,
      toId: camp.id,
      units: army,
      departAt: state.lastTime,
      arriveAt: state.lastTime + plan.duration,
      ships: _boardShips(plan),
      viaId: plan.portId == town.id ? null : plan.portId,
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
    if (!isRevealed(site.x, site.y)) {
      return const CommandResult.fail(CommandError.unexplored);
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
    final outpost = site.outpostOnly;
    if (outpost
        ? outpostCount + outpostsUnderway >= balance.maxOutposts
        : townCount + settlersUnderway >= maxTowns) {
      return const CommandResult.fail(CommandError.townLimit);
    }
    final price = outpost ? balance.outpostGold : balance.foundTownGold;
    if (state.gold + 1e-9 < price) {
      return const CommandResult.fail(CommandError.notEnoughGold);
    }
    final plan = routeTo(town, site.id, units: army);
    if (!plan.ok) {
      return CommandResult.fail(plan.error!);
    }
    state.gold -= price;
    _takeUnits(town, army);
    state.movements.add(Movement(
      id: state.newId('m'),
      kind: MovementKind.settle,
      fromId: town.id,
      toId: site.id,
      units: army,
      departAt: state.lastTime,
      arriveAt: state.lastTime + plan.duration,
      ships: _boardShips(plan),
      viaId: plan.portId == town.id ? null : plan.portId,
    ));
    return const CommandResult.ok();
  }

  CommandResult _recall(String movementId) {
    final index = state.movements.indexWhere((m) => m.id == movementId);
    if (index < 0) {
      return const CommandResult.fail(CommandError.unknownMovement);
    }
    final m = state.movements[index];
    if (m.kind != MovementKind.raid &&
        m.kind != MovementKind.scout &&
        m.kind != MovementKind.settle &&
        m.kind != MovementKind.expedition) {
      return const CommandResult.fail(CommandError.recallTooLate);
    }
    final elapsed = state.lastTime - m.departAt;
    if (elapsed > (m.arriveAt - m.departAt) * balance.recallWindowFraction) {
      return const CommandResult.fail(CommandError.recallTooLate);
    }
    if (m.kind == MovementKind.settle) {
      state.gold += _toOutpostSite(m) ? balance.outpostGold : balance.foundTownGold;
    }
    state.movements[index] = Movement(
      id: m.id,
      kind: MovementKind.returning,
      fromId: m.toId,
      toId: m.fromId,
      units: m.units,
      departAt: state.lastTime,
      arriveAt: state.lastTime + math.max(1, elapsed),
      ships: m.ships,
      viaId: m.viaId,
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
    final pirates = content.pirates;
    final barbarians = content.barbarians;
    final troopsPerLevel = camp.pirate ? pirates.troopsPerLevel : barbarians.troopsPerLevel;
    final regenHours = camp.pirate ? pirates.troopRegenHours : barbarians.troopRegenHours;
    final stockPerLevel = camp.pirate ? pirates.stockPerLevel : barbarians.stockPerLevel;
    final production = camp.pirate ? pirates.productionPerLevelPerHour : barbarians.productionPerLevelPerHour;
    final speed = state.speed;
    if (!camp.razed) {
      for (final e in troopsPerLevel.entries) {
        final target = (e.value * camp.level).toDouble();
        final current = camp.troops[e.key] ?? 0;
        if (current < target) {
          camp.troops[e.key] = math.min(target, current + target / regenHours * speed * dtHours);
        }
      }
      for (final e in stockPerLevel.entries) {
        final cap = (e.value * camp.level).toDouble();
        final current = camp.stock[e.key] ?? 0;
        final rate = (production[e.key] ?? 0) * camp.level * speed;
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
      case MovementKind.expedition:
        _resolveExpedition(m, time);
      case MovementKind.transport:
        _deliverGoods(m, time);
    }
  }

  void _resolveExpedition(Movement m, int time) {
    final target = parseTileId(m.toId);
    final from = state.towns[m.fromId];
    if (target == null || from == null) {
      _sendHome(m, time, m.units, {});
      return;
    }
    final hidden = [
      for (final r in map.regions)
        if (r.island && !isRevealed(r.x, r.y)) r,
    ];
    var revealed = 0;
    if (m.ships.isNotEmpty) {
      final explorer = content.ship(m.ships.keys.first);
      final harbor = map.harborOf(from.x, from.y);
      final landing = map.landingOf(target.$1, target.$2);
      final path = harbor == null || landing == null ? null : map.seaPath(harbor, landing);
      if (path != null) {
        for (var i = 0; i < path.tiles.length; i += 2) {
          revealed += _reveal(path.tiles[i].$1, path.tiles[i].$2, explorer.revealRadius);
        }
        revealed += _reveal(path.tiles.last.$1, path.tiles.last.$2, explorer.revealRadius);
      }
      revealed += _reveal(target.$1, target.$2, explorer.revealRadius);
    } else {
      final radius = balance.revealScoutRadius;
      final steps = WorldMap.distance(from.x, from.y, target.$1, target.$2).ceil();
      for (var i = 0; i <= steps; i += 2) {
        final f = steps == 0 ? 1.0 : i / steps;
        revealed += _reveal(
          (from.x + (target.$1 - from.x) * f).round(),
          (from.y + (target.$2 - from.y) * f).round(),
          radius,
        );
      }
      revealed += _reveal(target.$1, target.$2, radius);
    }
    _addReport(Report(
      id: state.newId('r'),
      kind: ReportKind.expedition,
      time: time,
      attackerId: m.fromId,
      defenderId: m.toId,
      attackerWon: true,
      attackerUnits: m.units,
      revealed: revealed,
      discovered: [
        for (final r in hidden)
          if (isRevealed(r.x, r.y)) r.id,
      ],
    ));
    _sendHome(m, time, m.units, {});
  }

  void _deliverGoods(Movement m, int time) {
    final town = state.towns[m.toId];
    var cargo = m.loot;
    var escort = m.units;
    if (m.bySea && town != null) {
      final port = state.towns[m.shipsHome];
      if (port != null) {
        final outcome = _pirateAmbush(m, port, town, time);
        cargo = outcome.cargo;
        escort = outcome.escort;
      }
    }
    if (town != null) {
      final cap = storageCap(town);
      for (final e in cargo.entries) {
        final current = town.resources[e.key] ?? 0;
        town.resources[e.key] = current >= cap ? current : math.min(cap, current + e.value);
      }
    }
    _sendHome(m, time, escort, {});
  }

  /// Pirates may fall on a convoy that sails through their waters (SEA-07).
  ({Map<String, double> cargo, Map<String, int> escort}) _pirateAmbush(
    Movement m,
    Town port,
    Town to,
    int time,
  ) {
    final bases = basesNearRoute(port, to.x, to.y);
    final risk = math.min(content.pirates.routeRiskMax, bases.length * content.pirates.routeRiskPerBase);
    if (risk <= 0) {
      return (cargo: m.loot, escort: m.units);
    }
    final rng = _rng();
    final roll = rng.nextDouble();
    final luck = _rollLuck(rng);
    state.rngState = rng.state;
    if (roll >= risk) {
      return (cargo: m.loot, escort: m.units);
    }
    final base = bases.first;
    _updateCamp(base, time);
    final squad = <String, int>{};
    for (final e in base.troops.entries) {
      final n = (e.value * content.pirates.squadShare).floor();
      if (n > 0) {
        squad[e.key] = n;
      }
    }
    if (squad.isEmpty) {
      return (cargo: m.loot, escort: m.units);
    }
    var piratesWon = true;
    var escortLosses = <String, int>{};
    var squadLosses = <String, int>{};
    if (m.units.isNotEmpty) {
      final result = combat.fight(attackers: squad, defenders: m.units, luck: luck);
      piratesWon = result.attackerWon;
      escortLosses = result.defenderLosses;
      squadLosses = result.attackerLosses;
      for (final e in squadLosses.entries) {
        base.troops[e.key] = math.max(0, (base.troops[e.key] ?? 0) - e.value);
      }
    }
    final taken = <String, double>{};
    final kept = Map<String, double>.of(m.loot);
    if (piratesWon) {
      for (final e in m.loot.entries) {
        final lost = (e.value * content.pirates.cargoLossFraction).floorToDouble();
        if (lost > 0) {
          taken[e.key] = lost;
          kept[e.key] = e.value - lost;
          base.stock[e.key] = (base.stock[e.key] ?? 0) + lost;
        }
      }
    }
    _addReport(Report(
      id: state.newId('r'),
      kind: ReportKind.convoy,
      time: time,
      attackerId: base.id,
      defenderId: to.id,
      attackerWon: piratesWon,
      luck: luck,
      attackerUnits: squad,
      attackerLosses: squadLosses,
      defenderUnits: m.units,
      defenderLosses: escortLosses,
      loot: taken,
      campLevel: base.level,
    ));
    return (cargo: kept, escort: _minus(m.units, escortLosses));
  }

  void _resolveSettle(Movement m, int time) {
    final site = map.findTownSite(m.toId);
    final settlerId = m.units.keys.where((id) => content.unit(id).isCivilian).firstOrNull;
    final outpost = site?.outpostOnly ?? false;
    if (site == null ||
        settlerId == null ||
        state.towns.values.any((t) => t.siteId == site.id) ||
        (outpost ? outpostCount >= balance.maxOutposts : townCount >= maxTowns)) {
      state.gold += outpost ? balance.outpostGold : balance.foundTownGold;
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
      name: outpost ? 'Outpost ${outpostCount + 1}' : 'Town ${townCount + 1}',
      siteId: site.id,
      regionId: site.regionId,
      x: site.x,
      y: site.y,
      citizens: outpost ? 0 : settler.citizens.toDouble(),
      resources: {
        for (final r in content.townResources)
          r: ((outpost ? balance.outpostResources : balance.foundTownResources)[r] ?? 0).toDouble(),
      },
      buildings: Map.of(outpost ? balance.outpostBuildings : balance.foundTownBuildings),
      outpost: outpost,
    );
    state.towns[town.id] = town;
    _reveal(town.x, town.y, sightRadius(town));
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
    final port = state.towns[m.shipsHome] ?? town;
    if (port != null) {
      for (final e in m.ships.entries) {
        port.ships[e.key] = (port.ships[e.key] ?? 0) + e.value;
      }
    }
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
    if (survivors.isEmpty && m.ships.isEmpty) {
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
      ships: m.ships,
      viaId: m.viaId,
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
    if (result.success) {
      _reveal(camp.x, camp.y, balance.revealScoutRadius);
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
      final home = map.landmassOfRegion(town.regionId);
      final camps = [
        for (final c in state.camps.values)
          if (!c.razed && !c.pirate && map.landmassOfRegion(c.regionId) == home) c,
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

  // ------------------------------------------------------------- pirates

  /// Puts pirate bases on the islands furthest from the capital (MAP-08).
  void _placePirates() {
    state.piratesPlaced = true;
    final config = content.pirates;
    final capital = state.towns[state.capitalId] ?? state.towns.values.firstOrNull;
    if (capital == null) {
      return;
    }
    final size = content.worldSizes[state.sizeId];
    final wanted = math.max(config.minBases, (size?.islands ?? 0) ~/ config.islandsPerBase);
    final taken = {
      for (final c in state.camps.values) c.regionId,
      for (final t in state.towns.values) t.regionId,
    };
    final islands = [
      for (final r in map.regions)
        if (r.island && !taken.contains(r.id)) r,
    ]..sort((a, b) {
        final da = WorldMap.distance(a.x, a.y, capital.x, capital.y);
        final db = WorldMap.distance(b.x, b.y, capital.x, capital.y);
        return da != db ? db.compareTo(da) : a.index.compareTo(b.index);
      });
    var placed = 0;
    for (final island in islands) {
      if (placed >= wanted) {
        break;
      }
      final spot = _landNear(island);
      if (spot == null || map.landingOf(spot.$1, spot.$2) == null) {
        continue;
      }
      final distance = WorldMap.distance(spot.$1, spot.$2, capital.x, capital.y);
      final level =
          (config.minLevel + distance / config.levelPerTiles).floor().clamp(config.minLevel, config.maxLevel).toInt();
      final id = 'p$placed';
      state.camps[id] = CampState(
        id: id,
        regionId: island.id,
        x: spot.$1,
        y: spot.$2,
        level: level,
        troops: {for (final e in config.troopsPerLevel.entries) e.key: (e.value * level).toDouble()},
        stock: {for (final e in config.stockPerLevel.entries) e.key: (e.value * level).toDouble()},
        lastUpdate: state.lastTime,
        pirate: true,
      );
      placed++;
    }
    state.nextPirateRaidAt = math.max(state.lastTime, state.protectionEndsAt) + hours(6);
  }

  /// A land tile of [island] near its centre, avoiding its sites.
  (int, int)? _landNear(Region island) {
    final landmass = island.index + 1;
    final used = {
      for (final s in island.sites) (s.x, s.y),
      for (final s in island.townSites) (s.x, s.y),
    };
    for (var r = 0; r <= 6; r++) {
      for (var dy = -r; dy <= r; dy++) {
        for (var dx = -r; dx <= r; dx++) {
          if (math.max(dx.abs(), dy.abs()) != r) {
            continue;
          }
          final x = island.x + dx;
          final y = island.y + dy;
          if (map.landmassAt(x, y) == landmass && !used.contains((x, y))) {
            return (x, y);
          }
        }
      }
    }
    return null;
  }

  /// Pirate bases that still have troops.
  Iterable<CampState> get activePirates =>
      state.camps.values.where((c) => c.pirate && !c.razed && c.troops.values.any((v) => v >= 1));

  /// How often pirates raid each coastal town, in raids per day at speed 1
  /// (MIL-09): the closer the nearest base by sea, the more often.
  Map<String, ({double perDay, CampState base, double sea})> pirateThreat() {
    final config = content.pirates;
    final threat = <String, ({double perDay, CampState base, double sea})>{};
    final bases = activePirates.toList();
    if (bases.isEmpty) {
      return threat;
    }
    for (final town in state.towns.values) {
      final harbor = map.harborOf(town.x, town.y);
      if (harbor == null) {
        continue;
      }
      for (final base in bases) {
        final landing = map.landingOf(base.x, base.y);
        final sea = landing == null ? null : map.seaDistance(harbor, landing);
        if (sea == null || sea > config.rangeTiles) {
          continue;
        }
        final perDay = config.maxRaidsPerTownPerDay * (1 - sea / config.rangeTiles);
        final best = threat[town.id];
        if (perDay > 0 && (best == null || perDay > best.perDay)) {
          threat[town.id] = (perDay: perDay, base: base, sea: sea);
        }
      }
    }
    return threat;
  }

  void _spawnPirateRaid(int time) {
    final threat = pirateThreat();
    final total = threat.values.fold(0.0, (a, b) => a + b.perDay);
    if (total <= 0) {
      state.nextPirateRaidAt = time + hours(6);
      return;
    }
    final rng = _rng();
    var pick = rng.nextDouble() * total;
    final jitter = (rng.nextDouble() * 2 - 1) * balance.barbarianRaidJitter;
    state.rngState = rng.state;
    final ids = threat.keys.toList()..sort();
    var targetId = ids.last;
    for (final id in ids) {
      pick -= threat[id]!.perDay;
      if (pick < 0) {
        targetId = id;
        break;
      }
    }
    final target = threat[targetId]!;
    final base = target.base;
    _updateCamp(base, time);
    final raiders = <String, int>{};
    for (final e in base.troops.entries) {
      final n = (e.value * content.pirates.raidShare).floor();
      if (n > 0) {
        raiders[e.key] = n;
      }
    }
    if (raiders.isNotEmpty) {
      for (final e in raiders.entries) {
        base.troops[e.key] = base.troops[e.key]! - e.value;
      }
      state.movements.add(Movement(
        id: state.newId('m'),
        kind: MovementKind.barbarianRaid,
        fromId: base.id,
        toId: targetId,
        units: raiders,
        departAt: time,
        arriveAt: time + _tripMs(target.sea * content.pirates.shipMinutesPerTile),
      ));
    }
    state.nextPirateRaidAt = time + math.max(60000, hours(24 / total * (1 + jitter)));
  }

  /// Active pirate bases within reach of the sea route from [port] to tile (x, y).
  List<CampState> basesNearRoute(Town port, int x, int y) {
    final harbor = map.harborOf(port.x, port.y);
    final landing = map.landingOf(x, y);
    if (harbor == null || landing == null) {
      return const [];
    }
    final route = map.seaRoute(harbor, landing);
    if (route == null) {
      return const [];
    }
    final reach = content.pirates.riskRangeTiles;
    return [
      for (final base in activePirates)
        if (route.tiles.any((tile) => WorldMap.distance(tile.$1, tile.$2, base.x, base.y) <= reach)) base,
    ]..sort((a, b) => a.id.compareTo(b.id));
  }

  /// Chance that pirates attack a shipment from [from] to [to] (SEA-07).
  double convoyRisk(Town from, Town to, {Map<String, int> escort = const {}, double goods = 1}) {
    final plan = routeTo(from, to.id, units: escort, goods: goods);
    final portId = plan.portId;
    if (!plan.ok || portId == null) {
      return 0;
    }
    final bases = basesNearRoute(state.towns[portId]!, to.x, to.y);
    return math.min(content.pirates.routeRiskMax, bases.length * content.pirates.routeRiskPerBase);
  }

  // ------------------------------------------------------------- trade

  /// Trade routes a town's market allows (SEA-06).
  int routeSlots(Town town) => _buildingEffect(town, 'market', BuildingEffects.tradeRoutes).floor();

  List<TradeRoute> routesFrom(Town town) => [
        for (final r in state.tradeRoutes)
          if (r.fromId == town.id) r,
      ];

  CommandResult _createRoute(
    String fromId,
    String toId,
    Map<String, int> goods,
    int minutes,
    Map<String, int> escort,
  ) {
    final from = state.towns[fromId];
    final to = state.towns[toId];
    if (from == null || to == null) {
      return const CommandResult.fail(CommandError.unknownTown);
    }
    if (from.id == to.id) {
      return const CommandResult.fail(CommandError.sameTown);
    }
    if (routesFrom(from).length >= routeSlots(from)) {
      return const CommandResult.fail(CommandError.routeLimit);
    }
    final cargo = {
      for (final e in goods.entries)
        if (e.value > 0) e.key: e.value,
    };
    if (cargo.isEmpty || minutes < balance.tradeRouteMinMinutes) {
      return const CommandResult.fail(CommandError.invalidCount);
    }
    for (final id in [...cargo.keys, ...escort.keys]) {
      if (!content.townResources.contains(id) && !content.units.containsKey(id)) {
        return CommandResult.fail(CommandError.invalidCount, id);
      }
    }
    final route = TradeRoute(
      id: state.newId('tr'),
      fromId: from.id,
      toId: to.id,
      goods: cargo,
      intervalMs: minutes * 60000,
      nextAt: state.lastTime,
      escort: {
        for (final e in escort.entries)
          if (e.value > 0) e.key: e.value,
      },
    );
    state.tradeRoutes.add(route);
    _runRoute(route, state.lastTime);
    return const CommandResult.ok();
  }

  /// Sends a route's shipment now if it can leave; otherwise the route
  /// waits for the next interval and says why (SEA-06).
  void _runRoute(TradeRoute route, int time) {
    route.nextAt = time + route.intervalMs;
    final from = state.towns[route.fromId];
    final to = state.towns[route.toId];
    if (from == null || to == null) {
      route.lastError = CommandError.unknownTown.name;
      return;
    }
    final result = _dispatchGoods(from, to, route.goods, route.escort);
    route.lastError = result.error?.name;
  }

  CommandResult _deleteRoute(String routeId) {
    final index = state.tradeRoutes.indexWhere((r) => r.id == routeId);
    if (index < 0) {
      return const CommandResult.fail(CommandError.unknownRoute);
    }
    state.tradeRoutes.removeAt(index);
    return const CommandResult.ok();
  }

  // ------------------------------------------------------------- market

  /// Most units one trade at this town's market can move.
  int marketCapacity(Town town) => _buildingEffect(town, 'market', BuildingEffects.tradeCapacity).floor();

  /// How far the price of [resource] is pushed, as of now.
  double marketPressure(String resource) {
    final p = state.marketPressure[resource] ?? 0;
    if (p == 0) {
      return 0;
    }
    final halfLife = balance.marketHalfLifeHours * msPerHour;
    return p * math.pow(0.5, (state.lastTime - state.marketPressureAt) / halfLife).toDouble();
  }

  /// Gold for trading [amount] of [resource]: what buying costs (amount
  /// above zero) or what selling pays (below zero). Null if not traded.
  double? marketPrice(String resource, int amount) {
    final base = balance.marketPrices[resource];
    if (base == null || amount == 0) {
      return null;
    }
    final before = marketPressure(resource);
    final after = (before + amount / balance.marketUnitsPerPressure)
        .clamp(balance.marketPressureMin, balance.marketPressureMax)
        .toDouble();
    final average = 1 + (before + after) / 2;
    final margin = amount > 0 ? 1 + balance.marketSpread : 1 - balance.marketSpread;
    return base * margin * average * amount.abs();
  }

  CommandResult _marketTrade(String townId, String resource, int amount) {
    final town = state.towns[townId];
    if (town == null) {
      return const CommandResult.fail(CommandError.unknownTown);
    }
    if (town.level('market') < 1) {
      return const CommandResult.fail(CommandError.requirementsMissing, 'market');
    }
    final price = marketPrice(resource, amount);
    if (price == null) {
      return CommandResult.fail(CommandError.invalidCount, resource);
    }
    if (amount.abs() > marketCapacity(town)) {
      return const CommandResult.fail(CommandError.tooMuch);
    }
    final stock = town.resources[resource] ?? 0;
    if (amount > 0) {
      if (state.gold + 1e-9 < price) {
        return const CommandResult.fail(CommandError.notEnoughGold);
      }
      if (stock + amount > storageCap(town) + 1e-9) {
        return const CommandResult.fail(CommandError.storageFull);
      }
      state.gold -= price;
      town.resources[resource] = stock + amount;
    } else {
      if (stock + 1e-9 < -amount) {
        return CommandResult.fail(CommandError.notEnoughResources, resource);
      }
      state.gold += price;
      town.resources[resource] = math.max(0, stock + amount);
    }
    final now = {for (final r in balance.marketPrices.keys) r: marketPressure(r)};
    now[resource] = (now[resource]! + amount / balance.marketUnitsPerPressure)
        .clamp(balance.marketPressureMin, balance.marketPressureMax)
        .toDouble();
    state.marketPressure
      ..clear()
      ..addAll({
        for (final e in now.entries)
          if (e.value != 0) e.key: e.value,
      });
    state.marketPressureAt = state.lastTime;
    return const CommandResult.ok();
  }
}
