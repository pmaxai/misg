import 'dart:convert';
import 'dart:typed_data';

import 'json.dart';

Map<String, int> _ints(JsonReader r, String key) => r.intMap(key);

Map<String, double> _doubles(JsonReader r, String key) => r.numberMap(key);

/// One building being raised to a new level.
class BuildOrder {
  BuildOrder({
    required this.buildingId,
    required this.targetLevel,
    required this.startAt,
    required this.endAt,
    required this.paid,
  });

  factory BuildOrder.fromJson(JsonReader r) => BuildOrder(
        buildingId: r.string('building'),
        targetLevel: r.integer('level'),
        startAt: r.integer('start'),
        endAt: r.integer('end'),
        paid: _ints(r, 'paid'),
      );

  final String buildingId;
  final int targetLevel;
  final int startAt;
  final int endAt;

  /// What was paid, refunded on cancel.
  final Map<String, int> paid;

  Map<String, Object?> toJson() => {
        'building': buildingId,
        'level': targetLevel,
        'start': startAt,
        'end': endAt,
        'paid': numbersToJson(paid),
      };
}

/// Units in training. Units are delivered one by one; the order starts when
/// the order before it in the queue has finished.
class RecruitOrder {
  RecruitOrder({
    required this.unitId,
    required this.count,
    required this.startAt,
    required this.perUnitMs,
    this.delivered = 0,
  });

  factory RecruitOrder.fromJson(JsonReader r) => RecruitOrder(
        unitId: r.string('unit'),
        count: r.integer('count'),
        startAt: r.integer('start'),
        perUnitMs: r.integer('perUnit'),
        delivered: r.optInt('delivered', 0),
      );

  final String unitId;
  final int count;
  int startAt;
  final int perUnitMs;
  int delivered;

  int get endAt => startAt + count * perUnitMs;

  Map<String, Object?> toJson() => {
        'unit': unitId,
        'count': count,
        'start': startAt,
        'perUnit': perUnitMs,
        'delivered': delivered,
      };
}

/// A player town (or, from M2, an outpost).
class Town {
  Town({
    required this.id,
    required this.name,
    required this.siteId,
    required this.regionId,
    required this.x,
    required this.y,
    required this.citizens,
    Map<String, int>? workers,
    this.scholars = 0,
    Map<String, double>? resources,
    Map<String, int>? buildings,
    List<BuildOrder>? buildQueue,
    List<RecruitOrder>? recruitQueue,
    Map<String, int>? units,
    Map<String, int>? ships,
    List<RecruitOrder>? shipQueue,
    this.growthPerHour = 0,
    Map<String, double>? productionPerHour,
    this.wineServed = false,
    this.outpost = false,
  })  : workers = workers ?? {},
        ships = ships ?? {},
        shipQueue = shipQueue ?? [],
        resources = resources ?? {},
        buildings = buildings ?? {},
        buildQueue = buildQueue ?? [],
        recruitQueue = recruitQueue ?? [],
        units = units ?? {},
        productionPerHour = productionPerHour ?? {};

  factory Town.fromJson(JsonReader r) => Town(
        id: r.string('id'),
        name: r.string('name'),
        siteId: r.string('site'),
        regionId: r.string('region'),
        x: r.integer('x'),
        y: r.integer('y'),
        citizens: r.number('citizens'),
        workers: _ints(r, 'workers'),
        scholars: r.optInt('scholars', 0),
        resources: _doubles(r, 'resources'),
        buildings: _ints(r, 'buildings'),
        buildQueue: [for (final o in r.objects('buildQueue')) BuildOrder.fromJson(o)],
        recruitQueue: [for (final o in r.objects('recruitQueue')) RecruitOrder.fromJson(o)],
        units: _ints(r, 'units'),
        ships: _ints(r, 'ships'),
        shipQueue: r.has('shipQueue') ? [for (final o in r.objects('shipQueue')) RecruitOrder.fromJson(o)] : null,
        growthPerHour: r.optNumber('growthPerHour', 0),
        productionPerHour: _doubles(r, 'productionPerHour'),
        wineServed: r.optBool('wineServed', false),
        outpost: r.optBool('outpost', false),
      );

  final String id;
  String name;
  final String siteId;
  final String regionId;
  final int x;
  final int y;

  /// Citizens including fractions from growth. Workers and scholars are part of them.
  double citizens;

  /// Workers per resource site id.
  final Map<String, int> workers;
  int scholars;
  final Map<String, double> resources;
  final Map<String, int> buildings;
  final List<BuildOrder> buildQueue;
  final List<RecruitOrder> recruitQueue;

  /// Units at home.
  final Map<String, int> units;

  /// Ships in port (SEA-02).
  final Map<String, int> ships;

  /// Ships being built; the order's unit id is the ship id.
  final List<RecruitOrder> shipQueue;

  /// Rates recomputed at every simulation boundary (already scaled by world speed).
  double growthPerHour;
  final Map<String, double> productionPerHour;

  /// Whether the tavern had wine to pour at the last boundary (ECO-03).
  bool wineServed;

  /// An outpost: no citizens, a few buildings, a yield from its island (SEA-05).
  final bool outpost;

  int level(String buildingId) => buildings[buildingId] ?? 0;

  int get totalWorkers => workers.values.fold(0, (a, b) => a + b);

  /// Citizens that neither work nor study; they pay taxes.
  int get idleCitizens => (citizens.floor() - totalWorkers - scholars).clamp(0, 1 << 30).toInt();

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'site': siteId,
        'region': regionId,
        'x': x,
        'y': y,
        'citizens': citizens,
        'workers': numbersToJson(workers),
        'scholars': scholars,
        'resources': {for (final e in resources.entries) e.key: e.value},
        'buildings': numbersToJson(buildings),
        'buildQueue': [for (final o in buildQueue) o.toJson()],
        'recruitQueue': [for (final o in recruitQueue) o.toJson()],
        'units': numbersToJson(units),
        if (ships.isNotEmpty) 'ships': numbersToJson(ships),
        if (shipQueue.isNotEmpty) 'shipQueue': [for (final o in shipQueue) o.toJson()],
        'growthPerHour': growthPerHour,
        if (wineServed) 'wineServed': true,
        if (outpost) 'outpost': true,
        'productionPerHour': {for (final e in productionPerHour.entries) e.key: e.value},
      };
}

/// State of a shared resource site.
class SiteState {
  SiteState({required this.id, required this.defId, required this.regionId, this.level = 1, this.donated = 0, this.upgradeEndsAt});

  factory SiteState.fromJson(JsonReader r) => SiteState(
        id: r.string('id'),
        defId: r.string('def'),
        regionId: r.string('region'),
        level: r.integer('level'),
        donated: r.optNumber('donated', 0),
        upgradeEndsAt: r.optNullableInt('upgradeEndsAt'),
      );

  final String id;
  final String defId;
  final String regionId;
  int level;

  /// Wood donated towards the next level.
  double donated;

  /// Set while the site is being upgraded to [level] + 1.
  int? upgradeEndsAt;

  Map<String, Object?> toJson() => {
        'id': id,
        'def': defId,
        'region': regionId,
        'level': level,
        'donated': donated,
        if (upgradeEndsAt != null) 'upgradeEndsAt': upgradeEndsAt,
      };
}

/// A barbarian camp. Troops and stock refill over time (MIL-08).
class CampState {
  CampState({
    required this.id,
    required this.regionId,
    required this.x,
    required this.y,
    required this.level,
    required this.troops,
    required this.stock,
    required this.lastUpdate,
    this.razed = false,
    this.pirate = false,
  });

  factory CampState.fromJson(JsonReader r) => CampState(
        id: r.string('id'),
        regionId: r.string('region'),
        x: r.integer('x'),
        y: r.integer('y'),
        level: r.integer('level'),
        troops: _doubles(r, 'troops'),
        stock: _doubles(r, 'stock'),
        lastUpdate: r.integer('lastUpdate'),
        razed: r.optBool('razed', false),
        pirate: r.optBool('pirate', false),
      );

  final String id;
  final String regionId;
  final int x;
  final int y;
  int level;
  final Map<String, double> troops;
  final Map<String, double> stock;
  int lastUpdate;
  bool razed;

  /// A pirate base rather than a barbarian camp (MAP-08).
  final bool pirate;

  Map<String, Object?> toJson() => {
        'id': id,
        'region': regionId,
        'x': x,
        'y': y,
        'level': level,
        'troops': {for (final e in troops.entries) e.key: e.value},
        'stock': {for (final e in stock.entries) e.key: e.value},
        'lastUpdate': lastUpdate,
        if (razed) 'razed': true,
        if (pirate) 'pirate': true,
      };
}

/// Kinds of troop movement.
enum MovementKind {
  /// Player troops on the way to raid a target.
  raid,

  /// Player scouts on the way to a target.
  scout,

  /// Player troops coming home, with any loot.
  returning,

  /// Barbarians on the way to raid a player town.
  barbarianRaid,

  /// Barbarians going back to their camp.
  barbarianReturn,

  /// Settlers on the way to found a town on a free site.
  settle,

  /// An explorer charting the sea on the way to a tile (SEA-03).
  expedition,

  /// Goods on the way to another of the player's towns.
  transport,
}

/// Troops travelling between two places.
class Movement {
  Movement({
    required this.id,
    required this.kind,
    required this.fromId,
    required this.toId,
    required this.units,
    required this.departAt,
    required this.arriveAt,
    Map<String, double>? loot,
    Map<String, int>? ships,
    this.viaId,
  })  : loot = loot ?? {},
        ships = ships ?? {};

  factory Movement.fromJson(JsonReader r) => Movement(
        id: r.string('id'),
        kind: MovementKind.values.byName(r.string('kind')),
        fromId: r.string('from'),
        toId: r.string('to'),
        units: _ints(r, 'units'),
        departAt: r.integer('depart'),
        arriveAt: r.integer('arrive'),
        loot: _doubles(r, 'loot'),
        ships: _ints(r, 'ships'),
        viaId: r.optString('via'),
      );

  final String id;
  final MovementKind kind;
  final String fromId;
  final String toId;
  final Map<String, int> units;
  final int departAt;
  final int arriveAt;

  /// Loot coming home, or goods being transported.
  final Map<String, double> loot;

  /// Ships carrying the troops or goods.
  final Map<String, int> ships;

  /// The port town whose ships sail, when it is not the town the troops come from.
  final String? viaId;

  /// The town the ships go back to.
  String get shipsHome => viaId ?? toId;

  bool get bySea => ships.isNotEmpty;

  bool get isIncomingAttack => kind == MovementKind.barbarianRaid;

  bool get isPlayers =>
      kind == MovementKind.raid ||
      kind == MovementKind.scout ||
      kind == MovementKind.returning ||
      kind == MovementKind.settle ||
      kind == MovementKind.expedition ||
      kind == MovementKind.transport;

  Map<String, Object?> toJson() => {
        'id': id,
        'kind': kind.name,
        'from': fromId,
        'to': toId,
        'units': numbersToJson(units),
        'depart': departAt,
        'arrive': arriveAt,
        if (loot.isNotEmpty) 'loot': {for (final e in loot.entries) e.key: e.value},
        if (ships.isNotEmpty) 'ships': numbersToJson(ships),
        if (viaId != null) 'via': viaId,
      };
}

/// Places that are not a camp, site or town (expedition targets) are written as "@x,y".
String tileId(int x, int y) => '@$x,$y';

/// The tile of an id written by [tileId], or null.
(int, int)? parseTileId(String id) {
  if (!id.startsWith('@')) {
    return null;
  }
  final parts = id.substring(1).split(',');
  if (parts.length != 2) {
    return null;
  }
  final x = int.tryParse(parts[0]);
  final y = int.tryParse(parts[1]);
  return x == null || y == null ? null : (x, y);
}

/// Kinds of battle report.
enum ReportKind {
  /// The player raided a camp.
  raid,

  /// The player scouted a camp.
  scout,

  /// A player town was attacked.
  defense,

  /// Settlers arrived at a town site (attackerWon: the town was founded).
  settle,

  /// An explorer came back from charting the sea.
  expedition,

  /// Pirates attacked a convoy (attackerWon: they took part of the cargo).
  convoy,
}

/// A battle or scouting report (MIL-03).
class Report {
  Report({
    required this.id,
    required this.kind,
    required this.time,
    required this.attackerId,
    required this.defenderId,
    required this.attackerWon,
    this.luck = 0,
    Map<String, int>? attackerUnits,
    Map<String, int>? attackerLosses,
    Map<String, int>? defenderUnits,
    Map<String, int>? defenderLosses,
    Map<String, double>? loot,
    this.wallLevel = 0,
    this.campLevel = 0,
    this.scoutedStock,
    this.scoutedTroops,
    this.read = false,
    this.revealed = 0,
    List<String>? discovered,
  })  : discovered = discovered ?? const [],
        attackerUnits = attackerUnits ?? {},
        attackerLosses = attackerLosses ?? {},
        defenderUnits = defenderUnits ?? {},
        defenderLosses = defenderLosses ?? {},
        loot = loot ?? {};

  factory Report.fromJson(JsonReader r) => Report(
        id: r.string('id'),
        kind: ReportKind.values.byName(r.string('kind')),
        time: r.integer('time'),
        attackerId: r.string('attacker'),
        defenderId: r.string('defender'),
        attackerWon: r.boolean('attackerWon'),
        luck: r.optNumber('luck', 0),
        attackerUnits: _ints(r, 'attackerUnits'),
        attackerLosses: _ints(r, 'attackerLosses'),
        defenderUnits: _ints(r, 'defenderUnits'),
        defenderLosses: _ints(r, 'defenderLosses'),
        loot: _doubles(r, 'loot'),
        wallLevel: r.optInt('wall', 0),
        campLevel: r.optInt('campLevel', 0),
        scoutedStock: r.has('scoutedStock') ? _doubles(r, 'scoutedStock') : null,
        scoutedTroops: r.has('scoutedTroops') ? _ints(r, 'scoutedTroops') : null,
        read: r.optBool('read', false),
        revealed: r.optInt('revealed', 0),
        discovered: r.has('discovered') ? [for (final v in r.list('discovered')) v as String] : null,
      );

  final String id;
  final ReportKind kind;
  final int time;

  /// Town or camp id of the attacking side.
  final String attackerId;

  /// Town or camp id of the defending side.
  final String defenderId;
  final bool attackerWon;
  final double luck;
  final Map<String, int> attackerUnits;
  final Map<String, int> attackerLosses;
  final Map<String, int> defenderUnits;
  final Map<String, int> defenderLosses;
  final Map<String, double> loot;
  final int wallLevel;
  final int campLevel;
  final Map<String, double>? scoutedStock;
  final Map<String, int>? scoutedTroops;
  bool read;

  /// Tiles an expedition charted for the first time.
  final int revealed;

  /// Islands (region ids) seen for the first time on this expedition.
  final List<String> discovered;

  Map<String, Object?> toJson() => {
        'id': id,
        'kind': kind.name,
        'time': time,
        'attacker': attackerId,
        'defender': defenderId,
        'attackerWon': attackerWon,
        'luck': luck,
        'attackerUnits': numbersToJson(attackerUnits),
        'attackerLosses': numbersToJson(attackerLosses),
        'defenderUnits': numbersToJson(defenderUnits),
        'defenderLosses': numbersToJson(defenderLosses),
        if (loot.isNotEmpty) 'loot': {for (final e in loot.entries) e.key: e.value},
        if (wallLevel != 0) 'wall': wallLevel,
        if (campLevel != 0) 'campLevel': campLevel,
        if (scoutedStock != null) 'scoutedStock': {for (final e in scoutedStock!.entries) e.key: e.value},
        if (scoutedTroops != null) 'scoutedTroops': numbersToJson(scoutedTroops!),
        if (read) 'read': true,
        if (revealed != 0) 'revealed': revealed,
        if (discovered.isNotEmpty) 'discovered': discovered,
      };
}

/// Goods shipped again and again between two of the player's towns (SEA-06).
class TradeRoute {
  TradeRoute({
    required this.id,
    required this.fromId,
    required this.toId,
    required this.goods,
    required this.intervalMs,
    required this.nextAt,
    Map<String, int>? escort,
    this.lastError,
  }) : escort = escort ?? {};

  factory TradeRoute.fromJson(JsonReader r) => TradeRoute(
        id: r.string('id'),
        fromId: r.string('from'),
        toId: r.string('to'),
        goods: _ints(r, 'goods'),
        intervalMs: r.integer('interval'),
        nextAt: r.integer('next'),
        escort: _ints(r, 'escort'),
        lastError: r.optString('lastError'),
      );

  final String id;
  final String fromId;
  final String toId;
  final Map<String, int> goods;
  final int intervalMs;
  int nextAt;

  /// Troops that sail with every shipment to fight off pirates.
  final Map<String, int> escort;

  /// Why the last shipment could not leave (a CommandError name), or null.
  String? lastError;

  bool get paused => lastError != null;

  Map<String, Object?> toJson() => {
        'id': id,
        'from': fromId,
        'to': toId,
        'goods': numbersToJson(goods),
        'interval': intervalMs,
        'next': nextAt,
        if (escort.isNotEmpty) 'escort': numbersToJson(escort),
        if (lastError != null) 'lastError': lastError,
      };
}

/// The complete, savable state of one world.
class WorldState {
  WorldState({
    required this.name,
    required this.seed,
    required this.sizeId,
    required this.speed,
    required this.createdAt,
    required this.lastTime,
    required this.rngState,
    required this.contentVersion,
    this.startTownName = 'Capital',
    this.mapVersion = 1,
    this.nextId = 1,
    this.gold = 0,
    this.research = 0,
    this.goldPerHour = 0,
    this.researchPerHour = 0,
    Set<String>? technologies,
    Map<String, Town>? towns,
    Map<String, SiteState>? sites,
    Map<String, CampState>? camps,
    List<Movement>? movements,
    List<Report>? reports,
    this.protectionEndsAt = 0,
    this.nextBarbarianRaidAt = 0,
    this.capitalId = '',
    this.revealed,
    this.revealCount = 0,
    List<TradeRoute>? tradeRoutes,
    Map<String, double>? marketPressure,
    this.marketPressureAt = 0,
    this.nextPirateRaidAt = 0,
    this.piratesPlaced = false,
  })  : tradeRoutes = tradeRoutes ?? [],
        marketPressure = marketPressure ?? {},
        technologies = technologies ?? {},
        towns = towns ?? {},
        sites = sites ?? {},
        camps = camps ?? {},
        movements = movements ?? [],
        reports = reports ?? [];

  factory WorldState.fromJson(Map<String, Object?> json) {
    final r = JsonReader(json, 'state');
    return WorldState(
      name: r.string('name'),
      seed: r.integer('seed'),
      sizeId: r.string('size'),
      speed: r.integer('speed'),
      createdAt: r.integer('createdAt'),
      lastTime: r.integer('lastTime'),
      rngState: r.integer('rng'),
      contentVersion: r.string('contentVersion'),
      startTownName: r.optString('startTownName') ?? 'Capital',
      mapVersion: r.optInt('mapVersion', 1),
      nextId: r.integer('nextId'),
      gold: r.number('gold'),
      research: r.number('research'),
      goldPerHour: r.optNumber('goldPerHour', 0),
      researchPerHour: r.optNumber('researchPerHour', 0),
      technologies: r.strings('technologies').toSet(),
      towns: {for (final t in r.objects('towns')) t.string('id'): Town.fromJson(t)},
      sites: {for (final s in r.objects('sites')) s.string('id'): SiteState.fromJson(s)},
      camps: {for (final c in r.objects('camps')) c.string('id'): CampState.fromJson(c)},
      movements: [for (final m in r.objects('movements')) Movement.fromJson(m)],
      reports: [for (final m in r.objects('reports')) Report.fromJson(m)],
      protectionEndsAt: r.integer('protectionEndsAt'),
      nextBarbarianRaidAt: r.integer('nextBarbarianRaidAt'),
      capitalId: r.optString('capital') ?? (r.objects('towns').isEmpty ? '' : r.objects('towns').first.string('id')),
      revealed: r.has('revealed') ? base64Decode(r.string('revealed')) : null,
      revealCount: r.optInt('revealCount', 0),
      tradeRoutes: r.has('tradeRoutes') ? [for (final o in r.objects('tradeRoutes')) TradeRoute.fromJson(o)] : null,
      marketPressure: _doubles(r, 'marketPressure'),
      marketPressureAt: r.optInt('marketPressureAt', 0),
      nextPirateRaidAt: r.optInt('nextPirateRaidAt', 0),
      piratesPlaced: r.optBool('piratesPlaced', false),
    );
  }

  final String name;
  final int seed;
  final String sizeId;

  /// World speed factor (WLD-02).
  final int speed;
  final int createdAt;

  /// Time up to which the state has been simulated.
  int lastTime;
  int rngState;
  final String contentVersion;

  /// Name the first town was given at creation; needed to replay the world.
  final String startTownName;
  final int mapVersion;
  int nextId;
  double gold;
  double research;

  /// Rates recomputed at every simulation boundary (already scaled by world speed).
  double goldPerHour;
  double researchPerHour;
  final Set<String> technologies;
  final Map<String, Town> towns;
  final Map<String, SiteState> sites;
  final Map<String, CampState> camps;
  final List<Movement> movements;

  /// Newest first.
  final List<Report> reports;
  int protectionEndsAt;
  int nextBarbarianRaidAt;

  /// The first town; only it may build the palace.
  String capitalId;

  /// One bit per map tile: charted or still in the fog (MAP-06).
  Uint8List? revealed;

  /// Grows whenever more of the map is charted, so maps know to redraw.
  int revealCount;

  final List<TradeRoute> tradeRoutes;

  /// How far each market price is pushed up (positive) or down by the
  /// player's trading, as of [marketPressureAt]; it fades with time.
  final Map<String, double> marketPressure;
  int marketPressureAt;

  int nextPirateRaidAt;

  /// Whether pirate bases have been placed in this world.
  bool piratesPlaced;

  /// Returns a fresh id with [prefix], such as `t3` or `m12`.
  String newId(String prefix) => '$prefix${nextId++}';

  Map<String, Object?> toJson() => {
        'name': name,
        'seed': seed,
        'size': sizeId,
        'speed': speed,
        'createdAt': createdAt,
        'lastTime': lastTime,
        'rng': rngState,
        'contentVersion': contentVersion,
        'startTownName': startTownName,
        'mapVersion': mapVersion,
        'nextId': nextId,
        'gold': gold,
        'research': research,
        'goldPerHour': goldPerHour,
        'researchPerHour': researchPerHour,
        'technologies': technologies.toList()..sort(),
        'towns': [for (final t in towns.values) t.toJson()],
        'sites': [for (final s in sites.values) s.toJson()],
        'camps': [for (final c in camps.values) c.toJson()],
        'movements': [for (final m in movements) m.toJson()],
        'reports': [for (final r in reports) r.toJson()],
        'protectionEndsAt': protectionEndsAt,
        'nextBarbarianRaidAt': nextBarbarianRaidAt,
        'capital': capitalId,
        if (revealed != null) 'revealed': base64Encode(revealed!),
        'revealCount': revealCount,
        if (tradeRoutes.isNotEmpty) 'tradeRoutes': [for (final r in tradeRoutes) r.toJson()],
        if (marketPressure.isNotEmpty) 'marketPressure': {for (final e in marketPressure.entries) e.key: e.value},
        if (marketPressureAt != 0) 'marketPressureAt': marketPressureAt,
        'nextPirateRaidAt': nextPirateRaidAt,
        if (piratesPlaced) 'piratesPlaced': true,
      };

  /// A deep copy.
  WorldState copy() => WorldState.fromJson(toJson());
}
