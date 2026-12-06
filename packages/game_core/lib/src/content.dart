import 'dart:convert';
import 'dart:math' as math;

import 'json.dart';

/// Text in several languages, keyed by language code. English is the fallback.
class LocalizedText {
  const LocalizedText(this.values);

  factory LocalizedText.fromJson(JsonReader reader) =>
      LocalizedText({for (final key in reader.map.keys) key: reader.string(key)});

  final Map<String, String> values;

  /// The text for [languageCode], falling back to English.
  String of(String languageCode) => values[languageCode] ?? values['en'] ?? '';

  String get en => of('en');
}

/// A value that depends on a level: linear (`base + perLevel * level`) or
/// geometric (`base * factor ^ level`) when [factor] is set.
class LevelFormula {
  const LevelFormula({required this.base, this.perLevel = 0, this.factor});

  factory LevelFormula.fromJson(JsonReader reader) => LevelFormula(
        base: reader.number('base'),
        perLevel: reader.optNumber('perLevel', 0),
        factor: reader.optNullableNumber('factor'),
      );

  final double base;
  final double perLevel;
  final double? factor;

  double at(int level) {
    final f = factor;
    return f == null ? base + perLevel * level : base * math.pow(f, level).toDouble();
  }
}

/// Requirements to build or unlock something.
class Requirements {
  const Requirements({this.buildings = const {}, this.research = const []});

  factory Requirements.fromJson(JsonReader? reader) {
    if (reader == null) {
      return const Requirements();
    }
    return Requirements(buildings: reader.intMap('buildings'), research: reader.strings('research'));
  }

  /// Building id to minimum level in the same town.
  final Map<String, int> buildings;

  /// Technology ids that must be researched.
  final List<String> research;

  bool get isEmpty => buildings.isEmpty && research.isEmpty;
}

/// A resource such as wood or gold.
class ResourceDef {
  const ResourceDef({required this.id, required this.name, required this.scope, required this.luxury});

  final String id;
  final LocalizedText name;

  /// `town` for resources stored in a town, `empire` for gold and research points.
  final String scope;
  final bool luxury;

  bool get isTownResource => scope == 'town';
}

/// Effect keys used by buildings.
abstract final class BuildingEffects {
  static const citizenCap = 'citizenCap';
  static const buildTime = 'buildTime';
  static const storage = 'storage';
  static const hiddenFraction = 'hiddenFraction';
  static const scholarCap = 'scholarCap';
  static const recruitTime = 'recruitTime';
  static const defense = 'defense';
  static const happiness = 'happiness';
  static const townSlots = 'townSlots';
  static const corruptionReduction = 'corruptionReduction';
  static const shipbuildTime = 'shipbuildTime';
  static const tavernHappiness = 'tavernHappiness';
  static const winePerHour = 'winePerHour';
}

/// Where a building may stand.
abstract final class Placements {
  static const any = 'any';
  static const capital = 'capital';
  static const colony = 'colony';
  static const coastal = 'coastal';

  static const all = {any, capital, colony, coastal};
}

/// Effect keys used by technologies.
abstract final class TechEffects {
  static const productionBonus = 'productionBonus';
  static const taxBonus = 'taxBonus';
  static const happiness = 'happiness';
  static const researchBonus = 'researchBonus';
  static const buildTimeBonus = 'buildTimeBonus';
  static const recruitTimeBonus = 'recruitTimeBonus';
  static const wallBonus = 'wallBonus';
  static const shipSpeedBonus = 'shipSpeedBonus';
  static const extraTowns = 'extraTowns';

  static const all = {
    shipSpeedBonus,
    extraTowns,
    productionBonus,
    taxBonus,
    happiness,
    researchBonus,
    buildTimeBonus,
    recruitTimeBonus,
    wallBonus,
  };
}

/// A town building.
class BuildingDef {
  const BuildingDef({
    required this.id,
    required this.name,
    required this.description,
    required this.slot,
    this.placement = Placements.any,
    required this.maxLevel,
    required this.startLevel,
    required this.costBase,
    required this.costFactor,
    required this.timeSeconds,
    required this.timeFactor,
    required this.requires,
    required this.effects,
  });

  final String id;
  final LocalizedText name;
  final LocalizedText description;

  /// Fixed slot in the town view (ART-04).
  final int slot;

  /// One of [Placements]: any town, the capital only, other towns only, or coastal towns.
  final String placement;
  final int maxLevel;

  /// Level a new player's first town starts with.
  final int startLevel;
  final Map<String, int> costBase;
  final double costFactor;
  final double timeSeconds;
  final double timeFactor;

  /// Requirements for level 1.
  final Requirements requires;
  final Map<String, LevelFormula> effects;

  /// Resources needed to raise the building to [level].
  Map<String, int> costFor(int level) => {
        for (final entry in costBase.entries)
          entry.key: (entry.value * math.pow(costFactor, level - 1)).round(),
      };

  /// Build time in seconds for [level] at world speed 1, before bonuses.
  double secondsFor(int level) => timeSeconds * math.pow(timeFactor, level - 1);

  /// The effect [key] at [level], or [fallback] when the building has no such effect.
  double effect(String key, int level, {double fallback = 0}) => effects[key]?.at(level) ?? fallback;
}

/// A resource site shared by the towns of a region or island (ECO-04).
class SiteDef {
  const SiteDef({
    required this.id,
    required this.name,
    required this.resource,
    required this.maxLevel,
    required this.workers,
    required this.productionPerWorkerPerHour,
    required this.upgradeWoodBase,
    required this.upgradeFactor,
    required this.upgradeSeconds,
    required this.upgradeTimeFactor,
  });

  final String id;
  final LocalizedText name;
  final String resource;
  final int maxLevel;

  /// Maximum workers by site level.
  final LevelFormula workers;
  final double productionPerWorkerPerHour;
  final int upgradeWoodBase;
  final double upgradeFactor;
  final double upgradeSeconds;
  final double upgradeTimeFactor;

  int maxWorkers(int level) => workers.at(level).floor();

  /// Wood that must be donated to raise the site to [level].
  int woodFor(int level) => (upgradeWoodBase * math.pow(upgradeFactor, level - 2)).round();

  /// Upgrade time to [level] in seconds at world speed 1.
  double secondsFor(int level) => upgradeSeconds * math.pow(upgradeTimeFactor, level - 2);
}

/// Unit classes. Defence values are given against each attacking class.
abstract final class UnitClasses {
  static const infantry = 'infantry';
  static const cavalry = 'cavalry';
  static const ranged = 'ranged';
  static const scout = 'scout';

  /// Settlers and other units that never fight.
  static const civilian = 'civilian';

  static const fighting = [infantry, cavalry, ranged];
  static const all = {infantry, cavalry, ranged, scout, civilian};
}

/// A land unit.
class UnitDef {
  const UnitDef({
    required this.id,
    required this.name,
    required this.description,
    required this.unitClass,
    required this.attack,
    required this.defense,
    required this.speedMinutesPerTile,
    required this.carry,
    required this.cost,
    required this.citizens,
    required this.upkeepGoldPerHour,
    required this.trainSeconds,
    required this.requires,
  });

  final String id;
  final LocalizedText name;
  final LocalizedText description;
  final String unitClass;
  final double attack;

  /// Defence against each attacking unit class.
  final Map<String, double> defense;
  final double speedMinutesPerTile;
  final int carry;
  final Map<String, int> cost;
  final int citizens;
  final double upkeepGoldPerHour;
  final double trainSeconds;
  final Requirements requires;

  bool get isScout => unitClass == UnitClasses.scout;

  /// Civilians, such as settlers, found towns and never fight.
  bool get isCivilian => unitClass == UnitClasses.civilian;

  bool get fights => UnitClasses.fighting.contains(unitClass);
}

/// A ship (SEA-02). Ships carry troops and goods over water.
class ShipDef {
  const ShipDef({
    required this.id,
    required this.name,
    required this.description,
    required this.speedMinutesPerTile,
    required this.troopSlots,
    required this.cargo,
    required this.cost,
    required this.goldCost,
    required this.upkeepGoldPerHour,
    required this.buildSeconds,
    required this.revealRadius,
    required this.requires,
  });

  final String id;
  final LocalizedText name;
  final LocalizedText description;
  final double speedMinutesPerTile;

  /// Troop places; a unit takes as many places as its citizens.
  final int troopSlots;
  final int cargo;
  final Map<String, int> cost;

  /// Gold paid from the treasury for each ship.
  final int goldCost;
  final double upkeepGoldPerHour;
  final double buildSeconds;

  /// Tiles around its route that a voyage reveals (MAP-06).
  final int revealRadius;
  final Requirements requires;
}

/// A research branch.
class BranchDef {
  const BranchDef({required this.id, required this.name});

  final String id;
  final LocalizedText name;
}

/// A technology. Researching it spends research points instantly.
class TechDef {
  const TechDef({
    required this.id,
    required this.branch,
    required this.name,
    required this.description,
    required this.cost,
    required this.requires,
    required this.effects,
  });

  final String id;
  final String branch;
  final LocalizedText name;
  final LocalizedText description;
  final int cost;
  final List<String> requires;
  final Map<String, double> effects;
}

/// Global balance values.
class Balance {
  const Balance({
    required this.startCitizens,
    required this.startResources,
    required this.startGold,
    required this.foundTownGold,
    required this.foundTownResources,
    required this.foundTownBuildings,
    required this.corruptionPerTown,
    required this.corruptionMax,
    required this.revealCapitalRadius,
    required this.revealTownRadius,
    required this.revealScoutRadius,
    required this.landTransportMinutesPerTile,
    required this.taxPerIdleCitizenPerHour,
    required this.scholarUpkeepPerHour,
    required this.researchPerScholarPerHour,
    required this.baseProductionPerHour,
    required this.baseStorage,
    required this.hiddenStockFraction,
    required this.happinessBase,
    required this.happinessPerCitizen,
    required this.growthPerHappinessPerHour,
    required this.tickMinutes,
    required this.beginnerProtectionHours,
    required this.barbarianRaidIntervalHours,
    required this.barbarianRaidJitter,
    required this.recallWindowFraction,
    required this.maxReports,
    required this.luck,
    required this.lossExponent,
    required this.townBaseDefense,
    required this.buildQueueSlots,
    required this.speeds,
  });

  final int startCitizens;
  final Map<String, int> startResources;
  final int startGold;

  /// Gold paid when settlers set out to found a town (ECO-09).
  final int foundTownGold;

  /// Supplies and buildings a newly founded town starts with.
  final Map<String, int> foundTownResources;
  final Map<String, int> foundTownBuildings;

  /// Corruption in towns other than the capital, per extra town (ECO-10).
  final double corruptionPerTown;
  final double corruptionMax;

  /// Tiles around the capital and around each new town revealed from the start (MAP-06).
  final int revealCapitalRadius;
  final int revealTownRadius;

  /// Tiles a scout charts around its path and its target.
  final int revealScoutRadius;

  /// Speed of goods carried over land between towns.
  final double landTransportMinutesPerTile;
  final double taxPerIdleCitizenPerHour;
  final double scholarUpkeepPerHour;
  final double researchPerScholarPerHour;
  final Map<String, double> baseProductionPerHour;
  final double baseStorage;
  final double hiddenStockFraction;
  final double happinessBase;
  final double happinessPerCitizen;
  final double growthPerHappinessPerHour;
  final int tickMinutes;
  final double beginnerProtectionHours;
  final double barbarianRaidIntervalHours;
  final double barbarianRaidJitter;
  final double recallWindowFraction;
  final int maxReports;
  final double luck;
  final double lossExponent;
  final double townBaseDefense;

  /// Buildings that can be queued at once without premium (ECO-07).
  final int buildQueueSlots;

  /// World speeds a player may choose (WLD-02).
  final List<int> speeds;
}

/// Barbarian camp settings.
class BarbarianConfig {
  const BarbarianConfig({
    required this.maxLevel,
    required this.troopsPerLevel,
    required this.troopRegenHours,
    required this.stockPerLevel,
    required this.productionPerLevelPerHour,
    required this.raidShare,
    required this.levelPerTiles,
  });

  final int maxLevel;
  final Map<String, int> troopsPerLevel;
  final double troopRegenHours;
  final Map<String, int> stockPerLevel;
  final Map<String, double> productionPerLevelPerHour;

  /// Share of a camp's troops that set out on a raid.
  final double raidShare;

  /// Camp level rises by one for every this many tiles from the start.
  final double levelPerTiles;
}

/// A world size (MAP-10).
class WorldSize {
  const WorldSize({required this.id, required this.width, required this.height, required this.islands});

  final String id;
  final int width;
  final int height;
  final int islands;
}

/// All game content, parsed and cross-checked.
class GameContent {
  GameContent._({
    required this.version,
    required this.resources,
    required this.buildings,
    required this.sites,
    required this.units,
    required this.ships,
    required this.branches,
    required this.techs,
    required this.balance,
    required this.barbarians,
    required this.worldSizes,
  });

  /// Parses the content files (file name without extension to JSON text).
  ///
  /// Throws [FormatError] when a file is missing, malformed, or refers to an
  /// id that does not exist.
  factory GameContent.parse(Map<String, String> files, {String version = 'dev'}) {
    JsonReader file(String name) {
      final text = files[name];
      if (text == null) {
        throw FormatError('content file "$name.json" is missing');
      }
      final Object? decoded;
      try {
        decoded = jsonDecode(text);
      } on FormatException catch (error) {
        throw FormatError('$name.json is not valid JSON: ${error.message}');
      }
      return JsonReader.of(decoded, name);
    }

    final resources = <String, ResourceDef>{
      for (final r in file('resources').objects('resources'))
        r.string('id'): ResourceDef(
          id: r.string('id'),
          name: LocalizedText.fromJson(r.object('name')),
          scope: r.string('scope'),
          luxury: r.optBool('luxury', false),
        ),
    };

    final buildings = <String, BuildingDef>{
      for (final b in file('buildings').objects('buildings'))
        b.string('id'): BuildingDef(
          id: b.string('id'),
          name: LocalizedText.fromJson(b.object('name')),
          description: LocalizedText.fromJson(b.object('description')),
          slot: b.integer('slot'),
          placement: b.optString('placement') ?? Placements.any,
          maxLevel: b.integer('maxLevel'),
          startLevel: b.optInt('startLevel', 0),
          costBase: b.object('cost').intMap('base'),
          costFactor: b.object('cost').number('factor'),
          timeSeconds: b.object('time').number('baseSeconds'),
          timeFactor: b.object('time').number('factor'),
          requires: Requirements.fromJson(b.optObject('requires')),
          effects: {
            for (final key in b.object('effects').map.keys)
              key: LevelFormula.fromJson(b.object('effects').object(key)),
          },
        ),
    };

    final sites = <String, SiteDef>{
      for (final s in file('sites').objects('sites'))
        s.string('id'): SiteDef(
          id: s.string('id'),
          name: LocalizedText.fromJson(s.object('name')),
          resource: s.string('resource'),
          maxLevel: s.integer('maxLevel'),
          workers: LevelFormula.fromJson(s.object('workers')),
          productionPerWorkerPerHour: s.number('productionPerWorkerPerHour'),
          upgradeWoodBase: s.object('upgrade').integer('woodBase'),
          upgradeFactor: s.object('upgrade').number('factor'),
          upgradeSeconds: s.object('upgrade').number('baseSeconds'),
          upgradeTimeFactor: s.object('upgrade').number('timeFactor'),
        ),
    };

    final units = <String, UnitDef>{
      for (final u in file('units').objects('units'))
        u.string('id'): UnitDef(
          id: u.string('id'),
          name: LocalizedText.fromJson(u.object('name')),
          description: LocalizedText.fromJson(u.object('description')),
          unitClass: u.string('class'),
          attack: u.number('attack'),
          defense: u.numberMap('defense'),
          speedMinutesPerTile: u.number('speedMinutesPerTile'),
          carry: u.integer('carry'),
          cost: u.intMap('cost'),
          citizens: u.integer('citizens'),
          upkeepGoldPerHour: u.number('upkeepGoldPerHour'),
          trainSeconds: u.number('trainSeconds'),
          requires: Requirements.fromJson(u.optObject('requires')),
        ),
    };

    final ships = <String, ShipDef>{
      for (final s in file('ships').objects('ships'))
        s.string('id'): ShipDef(
          id: s.string('id'),
          name: LocalizedText.fromJson(s.object('name')),
          description: LocalizedText.fromJson(s.object('description')),
          speedMinutesPerTile: s.number('speedMinutesPerTile'),
          troopSlots: s.integer('troopSlots'),
          cargo: s.integer('cargo'),
          cost: s.intMap('cost'),
          goldCost: s.integer('goldCost'),
          upkeepGoldPerHour: s.number('upkeepGoldPerHour'),
          buildSeconds: s.number('buildSeconds'),
          revealRadius: s.integer('revealRadius'),
          requires: Requirements.fromJson(s.optObject('requires')),
        ),
    };

    final research = file('research');
    final branches = <String, BranchDef>{
      for (final b in research.objects('branches'))
        b.string('id'): BranchDef(id: b.string('id'), name: LocalizedText.fromJson(b.object('name'))),
    };
    final techs = <String, TechDef>{
      for (final t in research.objects('technologies'))
        t.string('id'): TechDef(
          id: t.string('id'),
          branch: t.string('branch'),
          name: LocalizedText.fromJson(t.object('name')),
          description: LocalizedText.fromJson(t.object('description')),
          cost: t.integer('cost'),
          requires: t.strings('requires'),
          effects: t.numberMap('effects'),
        ),
    };

    final b = file('balance');
    final happiness = b.object('happiness');
    final balance = Balance(
      startCitizens: b.object('startingTown').integer('citizens'),
      startResources: b.object('startingTown').intMap('resources'),
      startGold: b.integer('startingGold'),
      foundTownGold: b.object('foundTown').integer('gold'),
      foundTownResources: b.object('foundTown').intMap('resources'),
      foundTownBuildings: b.object('foundTown').intMap('buildings'),
      corruptionPerTown: b.object('corruption').number('perTown'),
      corruptionMax: b.object('corruption').number('max'),
      revealCapitalRadius: b.object('exploration').integer('capitalRadius'),
      revealTownRadius: b.object('exploration').integer('townRadius'),
      revealScoutRadius: b.object('exploration').integer('scoutRadius'),
      landTransportMinutesPerTile: b.number('landTransportMinutesPerTile'),
      taxPerIdleCitizenPerHour: b.number('taxPerIdleCitizenPerHour'),
      scholarUpkeepPerHour: b.number('scholarUpkeepPerHour'),
      researchPerScholarPerHour: b.number('researchPerScholarPerHour'),
      baseProductionPerHour: b.numberMap('baseProductionPerHour'),
      baseStorage: b.number('baseStorage'),
      hiddenStockFraction: b.number('hiddenStockFraction'),
      happinessBase: happiness.number('base'),
      happinessPerCitizen: happiness.number('perCitizen'),
      growthPerHappinessPerHour: happiness.number('growthPerHappinessPerHour'),
      tickMinutes: b.integer('tickMinutes'),
      beginnerProtectionHours: b.number('beginnerProtectionHours'),
      barbarianRaidIntervalHours: b.number('barbarianRaidIntervalHours'),
      barbarianRaidJitter: b.number('barbarianRaidJitter'),
      recallWindowFraction: b.number('recallWindowFraction'),
      maxReports: b.integer('maxReports'),
      luck: b.number('luck'),
      lossExponent: b.number('lossExponent'),
      townBaseDefense: b.number('townBaseDefense'),
      buildQueueSlots: b.integer('buildQueueSlots'),
      speeds: [for (final s in b.list('speeds')) (s! as num).toInt()],
    );

    final camp = file('barbarians').object('camp');
    final barbarians = BarbarianConfig(
      maxLevel: camp.integer('maxLevel'),
      troopsPerLevel: camp.intMap('troopsPerLevel'),
      troopRegenHours: camp.number('troopRegenHours'),
      stockPerLevel: camp.intMap('stockPerLevel'),
      productionPerLevelPerHour: camp.numberMap('productionPerLevelPerHour'),
      raidShare: camp.number('raidShare'),
      levelPerTiles: camp.number('levelPerTiles'),
    );

    final worldSizes = <String, WorldSize>{
      for (final s in file('world').objects('sizes'))
        s.string('id'): WorldSize(
          id: s.string('id'),
          width: s.integer('width'),
          height: s.integer('height'),
          islands: s.integer('islands'),
        ),
    };

    final content = GameContent._(
      version: version,
      resources: resources,
      buildings: buildings,
      sites: sites,
      units: units,
      ships: ships,
      branches: branches,
      techs: techs,
      balance: balance,
      barbarians: barbarians,
      worldSizes: worldSizes,
    );
    content._crossCheck();
    return content;
  }

  /// Content version, recorded in saves.
  final String version;
  final Map<String, ResourceDef> resources;
  final Map<String, BuildingDef> buildings;
  final Map<String, SiteDef> sites;
  final Map<String, UnitDef> units;
  final Map<String, ShipDef> ships;
  final Map<String, BranchDef> branches;
  final Map<String, TechDef> techs;
  final Balance balance;
  final BarbarianConfig barbarians;
  final Map<String, WorldSize> worldSizes;

  /// Resources stored in towns (wood, stone, iron and the luxuries).
  late final List<String> townResources = [
    for (final r in resources.values)
      if (r.isTownResource) r.id,
  ];

  /// Buildings sorted by their town slot.
  late final List<BuildingDef> buildingsBySlot = buildings.values.toList()
    ..sort((a, b) => a.slot.compareTo(b.slot));

  BuildingDef building(String id) => buildings[id] ?? (throw ArgumentError.value(id, 'building'));

  UnitDef unit(String id) => units[id] ?? (throw ArgumentError.value(id, 'unit'));

  SiteDef site(String id) => sites[id] ?? (throw ArgumentError.value(id, 'site'));

  TechDef tech(String id) => techs[id] ?? (throw ArgumentError.value(id, 'tech'));

  ShipDef ship(String id) => ships[id] ?? (throw ArgumentError.value(id, 'ship'));

  /// The ship that carries troops and goods, the one with the most troop places.
  late final ShipDef? transportShip = ships.values.isEmpty
      ? null
      : ships.values.reduce((a, b) => b.troopSlots > a.troopSlots ? b : a);

  /// The ship sent on expeditions, the fastest one without troop places.
  late final ShipDef? explorerShip = () {
    final candidates = ships.values.where((s) => s.troopSlots == 0).toList()
      ..sort((a, b) => a.speedMinutesPerTile.compareTo(b.speedMinutesPerTile));
    return candidates.isEmpty ? null : candidates.first;
  }();

  void _crossCheck() {
    final problems = <String>[];
    void townResource(String where, String id) {
      final def = resources[id];
      if (def == null || !def.isTownResource) {
        problems.add('$where: "$id" is not a town resource');
      }
    }

    void requirements(String where, Requirements req) {
      for (final id in req.buildings.keys) {
        if (!buildings.containsKey(id)) {
          problems.add('$where requires unknown building "$id"');
        }
      }
      for (final id in req.research) {
        if (!techs.containsKey(id)) {
          problems.add('$where requires unknown technology "$id"');
        }
      }
    }

    for (final r in resources.values) {
      if (r.scope != 'town' && r.scope != 'empire') {
        problems.add('resource ${r.id}: scope must be town or empire');
      }
    }
    final slots = <int>{};
    for (final b in buildings.values) {
      for (final id in b.costBase.keys) {
        townResource('building ${b.id} cost', id);
      }
      requirements('building ${b.id}', b.requires);
      if (!slots.add(b.slot)) {
        problems.add('building ${b.id}: slot ${b.slot} is used twice');
      }
      if (b.startLevel > b.maxLevel) {
        problems.add('building ${b.id}: startLevel above maxLevel');
      }
      if (!Placements.all.contains(b.placement)) {
        problems.add('building ${b.id}: unknown placement "${b.placement}"');
      }
    }
    for (final s in sites.values) {
      townResource('site ${s.id}', s.resource);
    }
    for (final u in units.values) {
      for (final id in u.cost.keys) {
        townResource('unit ${u.id} cost', id);
      }
      requirements('unit ${u.id}', u.requires);
      if (!UnitClasses.all.contains(u.unitClass)) {
        problems.add('unit ${u.id}: unknown class "${u.unitClass}"');
      }
      for (final c in u.defense.keys) {
        if (!UnitClasses.fighting.contains(c)) {
          problems.add('unit ${u.id}: defence against unknown class "$c"');
        }
      }
    }
    for (final s in ships.values) {
      for (final id in s.cost.keys) {
        townResource('ship ${s.id} cost', id);
      }
      requirements('ship ${s.id}', s.requires);
    }
    for (final t in techs.values) {
      if (!branches.containsKey(t.branch)) {
        problems.add('technology ${t.id}: unknown branch "${t.branch}"');
      }
      for (final id in t.requires) {
        if (!techs.containsKey(id)) {
          problems.add('technology ${t.id} requires unknown technology "$id"');
        }
      }
      for (final key in t.effects.keys) {
        if (!TechEffects.all.contains(key)) {
          problems.add('technology ${t.id}: unknown effect "$key"');
        }
      }
    }
    for (final id in balance.startResources.keys) {
      townResource('starting town', id);
    }
    for (final id in balance.baseProductionPerHour.keys) {
      townResource('base production', id);
    }
    for (final id in balance.foundTownResources.keys) {
      townResource('new town', id);
    }
    for (final id in balance.foundTownBuildings.keys) {
      if (!buildings.containsKey(id)) {
        problems.add('new town: unknown building "$id"');
      }
    }
    for (final id in barbarians.stockPerLevel.keys) {
      townResource('barbarian stock', id);
    }
    for (final id in barbarians.troopsPerLevel.keys) {
      if (!units.containsKey(id)) {
        problems.add('barbarian troops: unknown unit "$id"');
      }
    }
    for (final id in ['town_hall', 'warehouse']) {
      if (!buildings.containsKey(id)) {
        problems.add('the building "$id" is required by the rules');
      }
    }
    if (!worldSizes.containsKey('medium')) {
      problems.add('world size "medium" is required');
    }
    if (balance.speeds.isEmpty || !balance.speeds.contains(1)) {
      problems.add('speeds must include 1');
    }
    if (problems.isNotEmpty) {
      throw FormatError('content is inconsistent:\n${problems.join('\n')}');
    }
  }
}
