import 'package:game_core/game_core.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  final content = loadContent();

  WorldMap generate(int seed, String size) =>
      WorldMap.generate(seed: seed, size: content.worldSizes[size]!, barbarians: content.barbarians);

  String fingerprint(WorldMap map) {
    final buffer = StringBuffer();
    for (var y = 0; y < map.height; y += 3) {
      for (var x = 0; x < map.width; x += 3) {
        buffer.write(map.terrainAt(x, y).index);
      }
    }
    for (final r in map.regions) {
      buffer.write('|${r.id}:${r.x},${r.y}:${r.sites.length}:${r.townSites.length}:${r.camp?.level}');
    }
    return buffer.toString();
  }

  group('WorldMap', () {
    final map = generate(7, 'medium');

    test('the same seed gives the same map', () {
      expect(fingerprint(generate(7, 'medium')), fingerprint(map));
      expect(fingerprint(generate(8, 'medium')), isNot(fingerprint(map)));
    });

    test('has a mainland, seas and islands', () {
      expect(map.width, 160);
      expect(map.landTiles, greaterThan(map.width * map.height ~/ 6));
      final islands = map.regions.where((r) => r.island).toList();
      final mainland = map.regions.where((r) => !r.island).toList();
      expect(islands.length, greaterThan(20));
      expect(mainland.length, greaterThan(20));
      expect(islands.map((r) => r.islandSize).toSet(), containsAll(IslandSize.values));
      expect(map.terrainAt(-1, 5), Terrain.deepSea);
      expect(map.terrainAt(0, 0).isWater, isTrue);
      final seen = <Terrain>{};
      for (var y = 0; y < map.height; y++) {
        for (var x = 0; x < map.width; x++) {
          seen.add(map.terrainAt(x, y));
        }
      }
      expect(seen, containsAll(Terrain.values));
    });

    test('islands carry one luxury site each and mainland regions none', () {
      for (final region in map.regions) {
        final luxury = region.sites.where((s) => WorldMap.luxurySites.contains(s.defId));
        if (region.island) {
          expect(luxury.length, lessThanOrEqualTo(1));
        } else {
          expect(luxury, isEmpty);
          expect(region.sites.where((s) => s.defId == 'forest').length, lessThanOrEqualTo(1));
        }
      }
      final luxuryKinds = {
        for (final s in map.allSites)
          if (WorldMap.luxurySites.contains(s.defId)) s.defId,
      };
      expect(luxuryKinds, containsAll(WorldMap.luxurySites));
      expect(map.allTownSites.where((t) => t.outpostOnly), isNotEmpty);
    });

    test('the start region is a rich mainland region without a camp', () {
      final start = map.region(map.startRegionId);
      expect(start.island, isFalse);
      expect(start.camp, isNull);
      expect(start.sites.map((s) => s.defId), containsAll(['forest', 'quarry', 'mine']));
      final site = map.townSite(map.startTownSiteId);
      expect(site.regionId, start.id);
      expect(map.terrainAt(site.x, site.y).isLand, isTrue);
    });

    test('sites, town sites and camps stand on land', () {
      for (final s in map.allSites) {
        expect(map.terrainAt(s.x, s.y).isLand, isTrue, reason: s.id);
        expect(map.site(s.id), same(s));
      }
      for (final t in map.allTownSites) {
        expect(map.terrainAt(t.x, t.y).isLand, isTrue, reason: t.id);
      }
      for (final c in map.camps) {
        expect(map.terrainAt(c.x, c.y).isLand, isTrue, reason: c.id);
      }
    });

    test('camps get stronger further from the start', () {
      final home = map.townSite(map.startTownSiteId);
      final camps = map.camps.toList();
      expect(camps, isNotEmpty);
      for (final c in camps) {
        expect(c.level, inInclusiveRange(1, content.barbarians.maxLevel));
      }
      final near = camps.reduce((a, b) =>
          WorldMap.distance(a.x, a.y, home.x, home.y) < WorldMap.distance(b.x, b.y, home.x, home.y) ? a : b);
      final far = camps.reduce((a, b) =>
          WorldMap.distance(a.x, a.y, home.x, home.y) > WorldMap.distance(b.x, b.y, home.x, home.y) ? a : b);
      expect(far.level, greaterThan(near.level));
    });

    test('unknown ids throw', () {
      expect(() => map.region('r9999'), throwsArgumentError);
      expect(() => map.townSite('x'), throwsArgumentError);
      expect(() => map.site('x'), throwsArgumentError);
    });

    test('every size generates', () {
      for (final size in ['small', 'large']) {
        final m = generate(3, size);
        expect(m.width, content.worldSizes[size]!.width);
        expect(m.regions, isNotEmpty);
      }
    });

    test('distance is Euclidean', () {
      expect(WorldMap.distance(0, 0, 3, 4), 5);
      expect(Terrain.sea.isWater, isTrue);
      expect(Terrain.hills.isLand, isTrue);
    });
  });
}
