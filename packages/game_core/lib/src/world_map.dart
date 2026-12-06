import 'dart:math' as math;
import 'dart:typed_data';

import 'content.dart';
import 'rng.dart';

/// Terrain of one map tile.
enum Terrain {
  deepSea,
  sea,
  beach,
  grass,
  forest,
  hills,
  mountain;

  bool get isWater => this == deepSea || this == sea;
  bool get isLand => !isWater;
}

/// A resource site on the map (MAP-03, MAP-05).
class MapSite {
  const MapSite({required this.id, required this.defId, required this.regionId, required this.x, required this.y});

  final String id;
  final String defId;
  final String regionId;
  final int x;
  final int y;
}

/// A place where a town or an outpost can be founded.
class TownSite {
  const TownSite({
    required this.id,
    required this.regionId,
    required this.x,
    required this.y,
    this.outpostOnly = false,
  });

  final String id;
  final String regionId;
  final int x;
  final int y;

  /// Small islands only take an outpost (MAP-04).
  final bool outpostOnly;
}

/// Where a barbarian camp stands at world creation (MAP-07).
class CampSpot {
  const CampSpot({required this.id, required this.regionId, required this.x, required this.y, required this.level});

  final String id;
  final String regionId;
  final int x;
  final int y;
  final int level;
}

/// Island sizes (MAP-04).
enum IslandSize { small, medium, large }

/// A mainland region or an island. Its sites are shared by its towns.
class Region {
  Region({
    required this.index,
    required this.island,
    required this.x,
    required this.y,
    this.islandSize,
  }) : id = 'r$index';

  final int index;
  final String id;
  final bool island;
  final IslandSize? islandSize;
  final int x;
  final int y;
  final List<MapSite> sites = [];
  final List<TownSite> townSites = [];
  CampSpot? camp;
}

/// The generated world map. It is rebuilt from the seed when a save is loaded,
/// so it never has to be stored (MAP-01).
class WorldMap {
  WorldMap._({
    required this.seed,
    required this.width,
    required this.height,
    required Uint8List tiles,
    required this.regions,
    required this.startRegionId,
    required this.startTownSiteId,
  }) : _tiles = tiles;

  /// Bumped whenever generation changes. Worlds keep the version they were
  /// created with, so an old world is always generated the same way.
  /// Version 2 puts the capital on the coast (SEA-01).
  static const int generatorVersion = 2;

  /// Luxury sites found on islands.
  static const List<String> luxurySites = ['vineyard', 'marble_quarry', 'silver_mine'];

  final int seed;
  final int width;
  final int height;
  final Uint8List _tiles;
  final List<Region> regions;
  final String startRegionId;
  final String startTownSiteId;

  late final Map<String, Region> _regionsById = {for (final r in regions) r.id: r};
  late final Map<String, TownSite> _townSites = {
    for (final r in regions)
      for (final t in r.townSites) t.id: t,
  };
  late final Map<String, MapSite> _sites = {
    for (final r in regions)
      for (final s in r.sites) s.id: s,
  };

  Terrain terrainAt(int x, int y) {
    if (x < 0 || y < 0 || x >= width || y >= height) {
      return Terrain.deepSea;
    }
    return Terrain.values[_tiles[y * width + x]];
  }

  Region region(String id) => _regionsById[id] ?? (throw ArgumentError.value(id, 'region'));

  TownSite townSite(String id) => _townSites[id] ?? (throw ArgumentError.value(id, 'town site'));

  /// The town site with [id], or null.
  TownSite? findTownSite(String id) => _townSites[id];

  MapSite site(String id) => _sites[id] ?? (throw ArgumentError.value(id, 'site'));

  Iterable<MapSite> get allSites => _sites.values;

  Iterable<TownSite> get allTownSites => _townSites.values;

  Iterable<CampSpot> get camps sync* {
    for (final r in regions) {
      final camp = r.camp;
      if (camp != null) {
        yield camp;
      }
    }
  }

  int get landTiles => _tiles.where((t) => Terrain.values[t].isLand).length;

  bool isWater(int x, int y) => terrainAt(x, y).isWater;

  final Map<int, (int, int)?> _harbors = {};
  final Map<int, double?> _seaDistances = {};

  /// The sea tile where ships dock for a place at (x, y): the nearest water
  /// tile within two tiles, or null when the place is inland.
  (int, int)? harborOf(int x, int y) => _harbors.putIfAbsent(y * width + x, () {
        (int, int)? best;
        var bestD = double.infinity;
        for (var dy = -2; dy <= 2; dy++) {
          for (var dx = -2; dx <= 2; dx++) {
            if (!isWater(x + dx, y + dy) || x + dx < 0 || y + dy < 0 || x + dx >= width || y + dy >= height) {
              continue;
            }
            final d = math.sqrt((dx * dx + dy * dy).toDouble());
            if (d < bestD) {
              bestD = d;
              best = (x + dx, y + dy);
            }
          }
        }
        return best;
      });

  bool isCoastal(int x, int y) => harborOf(x, y) != null;

  /// Where ships put in for a place at (x, y): its harbor, or else the nearest
  /// water tile within ten tiles. Null for places deep inland.
  (int, int)? landingOf(int x, int y) {
    if (isWater(x, y)) {
      return (x, y);
    }
    final harbor = harborOf(x, y);
    if (harbor != null) {
      return harbor;
    }
    (int, int)? best;
    var bestD = double.infinity;
    for (var dy = -10; dy <= 10; dy++) {
      for (var dx = -10; dx <= 10; dx++) {
        final nx = x + dx;
        final ny = y + dy;
        if (nx < 0 || ny < 0 || nx >= width || ny >= height || !isWater(nx, ny)) {
          continue;
        }
        final d = math.sqrt((dx * dx + dy * dy).toDouble());
        if (d < bestD) {
          bestD = d;
          best = (nx, ny);
        }
      }
    }
    return best;
  }

  /// Landmass of a region: 0 for the mainland, otherwise one per island.
  int landmassOfRegion(String regionId) {
    final r = region(regionId);
    return r.island ? r.index + 1 : 0;
  }

  /// Landmass of a tile, matching [landmassOfRegion]; -1 for water. Every
  /// stretch of land that holds a mainland region counts as the mainland, so
  /// troops can always march between mainland regions.
  int landmassAt(int x, int y) {
    if (isWater(x, y)) {
      return -1;
    }
    return _landmasses[y * width + x];
  }

  late final Int32List _landmasses = () {
    final n = width * height;
    final component = Int32List(n)..fillRange(0, n, -1);
    final ids = <int>[];
    for (var start = 0; start < n; start++) {
      if (component[start] != -1 || Terrain.values[_tiles[start]].isWater) {
        continue;
      }
      final number = ids.length;
      final stack = [start];
      component[start] = number;
      while (stack.isNotEmpty) {
        final i = stack.removeLast();
        final x = i % width;
        final y = i ~/ width;
        for (var dy = -1; dy <= 1; dy++) {
          for (var dx = -1; dx <= 1; dx++) {
            final nx = x + dx;
            final ny = y + dy;
            if (nx < 0 || ny < 0 || nx >= width || ny >= height) {
              continue;
            }
            final j = ny * width + nx;
            if (component[j] == -1 && Terrain.values[_tiles[j]].isLand) {
              component[j] = number;
              stack.add(j);
            }
          }
        }
      }
      ids.add(1000000 + number);
    }
    for (final r in regions) {
      if (r.x < 0 || r.y < 0 || r.x >= width || r.y >= height) {
        continue;
      }
      final c = component[r.y * width + r.x];
      if (c == -1) {
        continue;
      }
      if (!r.island) {
        ids[c] = 0;
      } else if (ids[c] != 0) {
        ids[c] = r.index + 1;
      }
    }
    return Int32List.fromList([for (var i = 0; i < n; i++) component[i] == -1 ? -1 : ids[component[i]]]);
  }();

  /// Shortest distance over water between two water tiles, in tiles, or null
  /// when no sea route connects them. Diagonal steps count as 1.414 tiles.
  double? seaDistance((int, int) from, (int, int) to) {
    final a = from.$2 * width + from.$1;
    final b = to.$2 * width + to.$1;
    final key = a < b ? a * width * height + b : b * width * height + a;
    return _seaDistances.putIfAbsent(key, () => seaRoute(from, to)?.distance);
  }

  final Map<int, ({double distance, List<(int, int)> tiles})?> _seaRoutes = {};

  /// Like [seaPath], but remembers the last routes asked for.
  ({double distance, List<(int, int)> tiles})? seaRoute((int, int) from, (int, int) to) {
    final key = (from.$2 * width + from.$1) * width * height + to.$2 * width + to.$1;
    if (_seaRoutes.containsKey(key)) {
      return _seaRoutes[key];
    }
    if (_seaRoutes.length > 256) {
      _seaRoutes.clear();
    }
    return _seaRoutes[key] = seaPath(from, to);
  }

  /// The tiles of the shortest sea route (A*), or null when there is none.
  ({double distance, List<(int, int)> tiles})? seaPath((int, int) from, (int, int) to) {
    if (!isWater(from.$1, from.$2) || !isWater(to.$1, to.$2)) {
      return null;
    }
    final n = width * height;
    final start = from.$2 * width + from.$1;
    final goal = to.$2 * width + to.$1;
    final cost = Float64List(n)..fillRange(0, n, double.infinity);
    final parent = Int32List(n)..fillRange(0, n, -1);
    final closed = Uint8List(n);
    final heap = _Heap();
    double h(int i) {
      final dx = ((i % width) - to.$1).abs().toDouble();
      final dy = ((i ~/ width) - to.$2).abs().toDouble();
      return math.max(dx, dy) + (math.sqrt2 - 1) * math.min(dx, dy);
    }

    cost[start] = 0;
    heap.push(h(start), start);
    while (heap.isNotEmpty) {
      final i = heap.pop();
      if (closed[i] == 1) {
        continue;
      }
      if (i == goal) {
        break;
      }
      closed[i] = 1;
      final x = i % width;
      final y = i ~/ width;
      for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
          if (dx == 0 && dy == 0) {
            continue;
          }
          final nx = x + dx;
          final ny = y + dy;
          if (nx < 0 || ny < 0 || nx >= width || ny >= height || !isWater(nx, ny)) {
            continue;
          }
          final j = ny * width + nx;
          final step = dx != 0 && dy != 0 ? math.sqrt2 : 1.0;
          final next = cost[i] + step;
          if (next < cost[j]) {
            cost[j] = next;
            parent[j] = i;
            heap.push(next + h(j), j);
          }
        }
      }
    }
    if (cost[goal] == double.infinity) {
      return null;
    }
    final tiles = <(int, int)>[];
    for (var i = goal; i != -1; i = parent[i]) {
      tiles.add((i % width, i ~/ width));
    }
    return (distance: cost[goal], tiles: tiles.reversed.toList());
  }

  /// Straight-line distance between two tiles.
  static double distance(int x1, int y1, int x2, int y2) {
    final dx = (x1 - x2).toDouble();
    final dy = (y1 - y2).toDouble();
    return math.sqrt(dx * dx + dy * dy);
  }

  /// Generates a world. The same arguments always give the same map.
  static WorldMap generate({
    required int seed,
    required WorldSize size,
    required BarbarianConfig barbarians,
    int version = generatorVersion,
  }) {
    if (version < 1 || version > generatorVersion) {
      throw ArgumentError.value(version, 'version', 'unknown map generator version');
    }
    return _Generator(seed, size, barbarians, version).run();
  }
}

class _Generator {
  _Generator(this.seed, this.size, this.barbarians, this.version)
      : width = size.width,
        height = size.height,
        rng = Rng(seed ^ 0x51ED),
        tiles = Uint8List(size.width * size.height),
        islandOf = Int16List(size.width * size.height);

  final int seed;
  final WorldSize size;
  final BarbarianConfig barbarians;
  final int version;
  final int width;
  final int height;
  final Rng rng;
  final Uint8List tiles;

  /// 0 for water and mainland, island number + 1 for island tiles.
  final Int16List islandOf;
  final Set<int> occupied = {};
  final List<Region> regions = [];

  int idx(int x, int y) => y * width + x;

  bool inside(int x, int y) => x >= 0 && y >= 0 && x < width && y < height;

  Terrain terrain(int x, int y) => inside(x, y) ? Terrain.values[tiles[idx(x, y)]] : Terrain.deepSea;

  void setTerrain(int x, int y, Terrain t) => tiles[idx(x, y)] = t.index;

  double valueNoise(int salt, double x, double y, double cell) {
    final gx = x / cell;
    final gy = y / cell;
    final x0 = gx.floor();
    final y0 = gy.floor();
    final fx = _smooth(gx - x0);
    final fy = _smooth(gy - y0);
    final s = seed + salt * 7919;
    final a = Rng.hash2(s, x0, y0);
    final b = Rng.hash2(s, x0 + 1, y0);
    final c = Rng.hash2(s, x0, y0 + 1);
    final d = Rng.hash2(s, x0 + 1, y0 + 1);
    final top = a + (b - a) * fx;
    final bottom = c + (d - c) * fx;
    return top + (bottom - top) * fy;
  }

  static double _smooth(double t) => t * t * (3 - 2 * t);

  double fbm(int salt, int x, int y) =>
      0.5 * valueNoise(salt, x.toDouble(), y.toDouble(), 16) +
      0.3 * valueNoise(salt + 1, x.toDouble(), y.toDouble(), 8) +
      0.2 * valueNoise(salt + 2, x.toDouble(), y.toDouble(), 4);

  WorldMap run() {
    _shapeMainland();
    final islands = _placeIslands();
    _assignLandTerrain();
    _assignWater();
    _mainlandRegions();
    for (var i = 0; i < islands.length; i++) {
      _islandRegion(islands[i]);
    }
    final start = _chooseStart();
    _placeCamps(start);
    // From version 2 the capital sits on the coast, so the way to the
    // islands is open from the start (SEA-01).
    final startSite = version >= 2
        ? start.townSites.firstWhere((s) => _nearWater(s.x, s.y, 2), orElse: () => start.townSites.first)
        : start.townSites.first;
    return WorldMap._(
      seed: seed,
      width: width,
      height: height,
      tiles: tiles,
      regions: regions,
      startRegionId: start.id,
      startTownSiteId: startSite.id,
    );
  }

  // Mainland centre and radii as fractions of the map.
  late final double cx = width * 0.36;
  late final double cy = height * 0.5;
  late final double rx = width * 0.30;
  late final double ry = height * 0.40;

  void _shapeMainland() {
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final dx = (x - cx) / rx;
        final dy = (y - cy) / ry;
        final d = math.sqrt(dx * dx + dy * dy);
        final v = (1 - d) + (fbm(1, x, y) - 0.5) * 0.7;
        final edge = x < 3 || y < 3 || x >= width - 3 || y >= height - 3;
        setTerrain(x, y, v > 0 && !edge ? Terrain.grass : Terrain.deepSea);
      }
    }
  }

  List<_Island> _placeIslands() {
    final result = <_Island>[];
    var attempts = 0;
    while (result.length < size.islands && attempts < size.islands * 60) {
      attempts++;
      final roll = rng.nextDouble();
      final kind = roll < 0.4
          ? IslandSize.small
          : roll < 0.8
              ? IslandSize.medium
              : IslandSize.large;
      final radius = switch (kind) {
        IslandSize.small => rng.range(2.0, 3.0),
        IslandSize.medium => rng.range(3.5, 4.6),
        IslandSize.large => rng.range(5.5, 7.0),
      };
      final margin = radius.ceil() + 5;
      if (width - 2 * margin <= 0 || height - 2 * margin <= 0) {
        continue;
      }
      final x = margin + rng.nextInt(width - 2 * margin);
      final y = margin + rng.nextInt(height - 2 * margin);
      final clear = radius + 4;
      var ok = true;
      for (var dy = -clear.ceil(); dy <= clear.ceil() && ok; dy++) {
        for (var dx = -clear.ceil(); dx <= clear.ceil(); dx++) {
          if (dx * dx + dy * dy > clear * clear) {
            continue;
          }
          if (terrain(x + dx, y + dy).isLand) {
            ok = false;
            break;
          }
        }
      }
      if (!ok) {
        continue;
      }
      final island = _Island(result.length, x, y, radius, kind);
      for (var dy = -radius.ceil() - 1; dy <= radius.ceil() + 1; dy++) {
        for (var dx = -radius.ceil() - 1; dx <= radius.ceil() + 1; dx++) {
          final px = x + dx;
          final py = y + dy;
          final wobble = 0.75 + 0.5 * fbm(9, px, py);
          if (dx * dx + dy * dy <= radius * radius * wobble * wobble && inside(px, py)) {
            setTerrain(px, py, Terrain.grass);
            islandOf[idx(px, py)] = island.number + 1;
          }
        }
      }
      setTerrain(x, y, Terrain.grass);
      islandOf[idx(x, y)] = island.number + 1;
      result.add(island);
    }
    return result;
  }

  void _assignLandTerrain() {
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        if (terrain(x, y).isWater) {
          continue;
        }
        final e = fbm(3, x, y);
        final m = fbm(5, x, y);
        final onIsland = islandOf[idx(x, y)] != 0;
        Terrain t;
        if (!onIsland && e > 0.78) {
          t = Terrain.mountain;
        } else if (e > 0.64) {
          t = Terrain.hills;
        } else if (m > 0.55) {
          t = Terrain.forest;
        } else {
          t = Terrain.grass;
        }
        setTerrain(x, y, t);
      }
    }
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final t = terrain(x, y);
        if ((t == Terrain.grass || t == Terrain.forest) && _touchesWater(x, y)) {
          setTerrain(x, y, Terrain.beach);
        }
      }
    }
  }

  bool _touchesWater(int x, int y) =>
      terrain(x + 1, y).isWater ||
      terrain(x - 1, y).isWater ||
      terrain(x, y + 1).isWater ||
      terrain(x, y - 1).isWater;

  /// Water within three tiles of land is shallow sea, the rest deep sea.
  void _assignWater() {
    final dist = Int16List(width * height)..fillRange(0, width * height, 999);
    final queue = <int>[];
    for (var i = 0; i < tiles.length; i++) {
      if (Terrain.values[tiles[i]].isLand) {
        dist[i] = 0;
        queue.add(i);
      }
    }
    var head = 0;
    while (head < queue.length) {
      final i = queue[head++];
      final x = i % width;
      final y = i ~/ width;
      final next = dist[i] + 1;
      if (next > 3) {
        continue;
      }
      for (final (nx, ny) in [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)]) {
        if (!inside(nx, ny)) {
          continue;
        }
        final j = idx(nx, ny);
        if (dist[j] > next) {
          dist[j] = next;
          queue.add(j);
        }
      }
    }
    for (var i = 0; i < tiles.length; i++) {
      if (Terrain.values[tiles[i]].isWater) {
        tiles[i] = (dist[i] <= 3 ? Terrain.sea : Terrain.deepSea).index;
      }
    }
  }

  /// Free land tiles within [radius] of a point, nearest first, ties broken by a hash.
  List<(int, int)> _candidates(int x0, int y0, double radius, {int? island, bool Function(Terrain)? accept}) {
    final r = radius.ceil();
    final found = <(int, int, double)>[];
    for (var dy = -r; dy <= r; dy++) {
      for (var dx = -r; dx <= r; dx++) {
        final x = x0 + dx;
        final y = y0 + dy;
        if (!inside(x, y) || dx * dx + dy * dy > radius * radius) {
          continue;
        }
        final t = terrain(x, y);
        if (t.isWater || t == Terrain.mountain || occupied.contains(idx(x, y))) {
          continue;
        }
        if (island != null && islandOf[idx(x, y)] != island) {
          continue;
        }
        if (accept != null && !accept(t)) {
          continue;
        }
        final order = dx * dx + dy * dy + Rng.hash2(seed + 77, x, y) * 0.9;
        found.add((x, y, order));
      }
    }
    found.sort((a, b) => a.$3.compareTo(b.$3));
    return [for (final f in found) (f.$1, f.$2)];
  }

  (int, int)? _take(int x, int y, double radius, {int? island, List<bool Function(Terrain)> prefer = const []}) {
    for (final accept in [...prefer, null]) {
      final list = _candidates(x, y, radius, island: island, accept: accept);
      if (list.isNotEmpty) {
        final pick = list.first;
        _occupy(pick.$1, pick.$2);
        return pick;
      }
    }
    return null;
  }

  void _occupy(int x, int y) {
    for (var dy = -1; dy <= 1; dy++) {
      for (var dx = -1; dx <= 1; dx++) {
        if (inside(x + dx, y + dy)) {
          occupied.add(idx(x + dx, y + dy));
        }
      }
    }
  }

  void _mainlandRegions() {
    const spacing = 14;
    for (var gy = 0; gy < height; gy += spacing) {
      for (var gx = 0; gx < width; gx += spacing) {
        final x = gx + spacing ~/ 2 + rng.nextInt(5) - 2;
        final y = gy + spacing ~/ 2 + rng.nextInt(5) - 2;
        if (!inside(x, y)) {
          continue;
        }
        final t = terrain(x, y);
        if (t.isWater || t == Terrain.mountain || islandOf[idx(x, y)] != 0) {
          continue;
        }
        if (_landAround(x, y, 4) < 30) {
          continue;
        }
        final region = Region(index: regions.length, island: false, x: x, y: y);
        regions.add(region);
        _occupy(x, y);
        _addSite(region, 'forest', [(t) => t == Terrain.forest]);
        final second = rng.chance(0.5) ? 'quarry' : 'mine';
        _addSite(region, second, [(t) => t == Terrain.hills]);
        final towns = 2 + rng.nextInt(3);
        for (var i = 0; i < towns; i++) {
          _addTownSite(region, false);
        }
      }
    }
  }

  bool _nearWater(int x, int y, int r) {
    for (var dy = -r; dy <= r; dy++) {
      for (var dx = -r; dx <= r; dx++) {
        if (inside(x + dx, y + dy) && terrain(x + dx, y + dy).isWater) {
          return true;
        }
      }
    }
    return false;
  }

  int _landAround(int x, int y, int r) {
    var count = 0;
    for (var dy = -r; dy <= r; dy++) {
      for (var dx = -r; dx <= r; dx++) {
        if (terrain(x + dx, y + dy).isLand) {
          count++;
        }
      }
    }
    return count;
  }

  void _addSite(Region region, String defId, List<bool Function(Terrain)> prefer, {int? island}) {
    final spot = _take(region.x, region.y, region.island ? 6 : 7, island: island, prefer: prefer);
    if (spot == null) {
      return;
    }
    region.sites.add(
      MapSite(id: '${region.id}.$defId', defId: defId, regionId: region.id, x: spot.$1, y: spot.$2),
    );
  }

  void _addTownSite(Region region, bool outpostOnly, {int? island}) {
    final spot = _take(
      region.x,
      region.y,
      region.island ? 7 : 8,
      island: island,
      prefer: [(t) => t == Terrain.grass, (t) => t == Terrain.beach],
    );
    if (spot == null) {
      return;
    }
    region.townSites.add(
      TownSite(
        id: '${region.id}.t${region.townSites.length}',
        regionId: region.id,
        x: spot.$1,
        y: spot.$2,
        outpostOnly: outpostOnly,
      ),
    );
  }

  void _islandRegion(_Island island) {
    final region = Region(
      index: regions.length,
      island: true,
      x: island.x,
      y: island.y,
      islandSize: island.size,
    );
    regions.add(region);
    final number = island.number + 1;
    _addSite(region, 'forest', [(t) => t == Terrain.forest], island: number);
    final luxury = WorldMap.luxurySites[rng.nextInt(WorldMap.luxurySites.length)];
    _addSite(region, luxury, [(t) => t == Terrain.hills], island: number);
    final towns = switch (island.size) {
      IslandSize.small => 0,
      IslandSize.medium => 1 + rng.nextInt(2),
      IslandSize.large => 3 + rng.nextInt(2),
    };
    if (towns == 0) {
      _addTownSite(region, true, island: number);
    }
    for (var i = 0; i < towns; i++) {
      _addTownSite(region, false, island: number);
    }
  }

  Region _chooseStart() {
    final targetX = cx + rx * 0.55;
    final targetY = cy;
    Region? best;
    var bestDistance = double.infinity;
    final coastal = version >= 2 &&
        regions.any((r) => !r.island && r.townSites.any((s) => _nearWater(s.x, s.y, 2)));
    for (final r in regions) {
      if (r.island || r.townSites.isEmpty) {
        continue;
      }
      if (coastal && !r.townSites.any((s) => _nearWater(s.x, s.y, 2))) {
        continue;
      }
      final d = WorldMap.distance(r.x, r.y, targetX.round(), targetY.round());
      if (d < bestDistance) {
        bestDistance = d;
        best = r;
      }
    }
    final start = best ?? (throw StateError('the world has no mainland region with a town site'));
    // The capital region is richer: it always has a forest, a quarry and a mine.
    for (final defId in ['forest', 'quarry', 'mine']) {
      if (!start.sites.any((s) => s.defId == defId)) {
        _addSite(start, defId, [(t) => t == Terrain.hills]);
      }
    }
    return start;
  }

  void _placeCamps(Region start) {
    final home = start.townSites.first;
    for (final region in regions) {
      if (region == start) {
        continue;
      }
      final chance = region.island ? (region.islandSize == IslandSize.small ? 0.0 : 0.35) : 0.65;
      if (!rng.chance(chance)) {
        continue;
      }
      final island = region.island ? islandOf[idx(region.x, region.y)] : null;
      final spot = _take(region.x, region.y, 7, island: island == 0 ? null : island);
      if (spot == null) {
        continue;
      }
      final distance = WorldMap.distance(spot.$1, spot.$2, home.x, home.y);
      final level = (1 + (distance / barbarians.levelPerTiles).floor()).clamp(1, barbarians.maxLevel).toInt();
      region.camp = CampSpot(id: 'c${region.index}', regionId: region.id, x: spot.$1, y: spot.$2, level: level);
    }
  }
}

class _Island {
  _Island(this.number, this.x, this.y, this.radius, this.size);

  final int number;
  final int x;
  final int y;
  final double radius;
  final IslandSize size;
}

/// A small binary min-heap of (priority, value) pairs for path finding.
class _Heap {
  final List<double> _keys = [];
  final List<int> _values = [];

  bool get isNotEmpty => _keys.isNotEmpty;

  void push(double key, int value) {
    _keys.add(key);
    _values.add(value);
    var i = _keys.length - 1;
    while (i > 0) {
      final up = (i - 1) >> 1;
      if (_keys[up] <= _keys[i]) {
        break;
      }
      _swap(i, up);
      i = up;
    }
  }

  int pop() {
    final top = _values[0];
    final lastKey = _keys.removeLast();
    final lastValue = _values.removeLast();
    if (_keys.isNotEmpty) {
      _keys[0] = lastKey;
      _values[0] = lastValue;
      var i = 0;
      while (true) {
        final l = 2 * i + 1;
        final r = l + 1;
        var smallest = i;
        if (l < _keys.length && _keys[l] < _keys[smallest]) {
          smallest = l;
        }
        if (r < _keys.length && _keys[r] < _keys[smallest]) {
          smallest = r;
        }
        if (smallest == i) {
          break;
        }
        _swap(i, smallest);
        i = smallest;
      }
    }
    return top;
  }

  void _swap(int a, int b) {
    final k = _keys[a];
    _keys[a] = _keys[b];
    _keys[b] = k;
    final v = _values[a];
    _values[a] = _values[b];
    _values[b] = v;
  }
}
