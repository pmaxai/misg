import 'dart:math' as math;
import 'dart:ui';

import 'package:flame/components.dart';
import 'package:flame/game.dart' hide Game;
import 'package:game_core/game_core.dart';

import '../game/art.dart';
import 'iso.dart';
import 'map_cache.dart';

/// Something the player tapped on the world map.
sealed class MapTarget {
  const MapTarget();
}

class TownTarget extends MapTarget {
  const TownTarget(this.townId);

  final String townId;
}

class CampTarget extends MapTarget {
  const CampTarget(this.campId);

  final String campId;
}

class SiteTarget extends MapTarget {
  const SiteTarget(this.site);

  final MapSite site;
}

class TownSiteTarget extends MapTarget {
  const TownSiteTarget(this.site);

  final TownSite site;
}

/// An uncharted tile, a goal for an expedition (SEA-03).
class FogTarget extends MapTarget {
  const FogTarget(this.x, this.y);

  final int x;
  final int y;
}

/// The zoomable world map (MAP-11), drawn with Flame. Gestures come from the
/// Flutter widget around it through [panBy], [zoomBy] and [tapAt].
class WorldMapGame extends FlameGame {
  WorldMapGame({required this.worldMap, required this.art, required this.onTarget, required this.view});

  static const double minZoom = 0.06;
  static const double maxZoom = 2.5;

  /// Below this zoom the overview image is drawn instead of tile chunks.
  static const double overviewZoom = 0.25;

  final WorldMap worldMap;
  final ArtCatalog art;
  final void Function(MapTarget target) onTarget;

  /// The world at the current moment; replaced every second.
  Game view;
  bool showFps = false;
  String? selectedId;

  late final MapRenderCache cache = MapRenderCache(worldMap, art);
  final LabelCache labels = LabelCache();
  double _fps = 60;

  @override
  Color backgroundColor() => cache.deepSea;

  @override
  Future<void> onLoad() async {
    cache.sync(view);
    cache.overview();
    world.add(_TerrainLayer(this)..priority = 0);
    world.add(_OverlayLayer(this)..priority = 1);
    camera.viewfinder.zoom = 0.55;
    final home = view.state.towns.values.first;
    centerOnTile(home.x, home.y);
  }

  @override
  void update(double dt) {
    super.update(dt);
    if (dt > 0) {
      _fps = _fps * 0.9 + (1 / dt) * 0.1;
    }
  }

  @override
  void render(Canvas canvas) {
    super.render(canvas);
    if (showFps) {
      labels.get('${_fps.round()} fps', size: 14, bold: true).paint(canvas, const Offset(10, 10));
    }
  }

  double get zoom => camera.viewfinder.zoom;

  Vector2 get center => camera.viewfinder.position;

  void centerOnTile(int x, int y) {
    final c = isoCenter(x, y);
    camera.viewfinder.position = Vector2(c.dx, c.dy);
  }

  void panBy(Offset delta) {
    camera.viewfinder.position = _clamp(center - Vector2(delta.dx, delta.dy) / zoom);
  }

  void zoomBy(double factor, Offset focal) {
    final before = toWorld(focal);
    camera.viewfinder.zoom = (zoom * factor).clamp(minZoom, maxZoom).toDouble();
    final after = toWorld(focal);
    camera.viewfinder.position = _clamp(center + Vector2(before.dx - after.dx, before.dy - after.dy));
  }

  Vector2 _clamp(Vector2 p) {
    final b = cache.worldBounds;
    return Vector2(p.x.clamp(b.left, b.right).toDouble(), p.y.clamp(b.top, b.bottom).toDouble());
  }

  /// The part of the world on screen.
  Rect visibleRect() {
    final hx = size.x / 2 / zoom;
    final hy = size.y / 2 / zoom;
    return Rect.fromLTRB(center.x - hx, center.y - hy, center.x + hx, center.y + hy);
  }

  Offset toWorld(Offset screen) =>
      Offset(center.x + (screen.dx - size.x / 2) / zoom, center.y + (screen.dy - size.y / 2) / zoom);

  /// Map position of a town or camp id.
  Offset? positionOf(String id) {
    final town = view.state.towns[id];
    if (town != null) {
      return isoCenter(town.x, town.y);
    }
    final camp = view.state.camps[id];
    if (camp != null) {
      return isoCenter(camp.x, camp.y);
    }
    final site = worldMap.findTownSite(id);
    if (site != null) {
      return isoCenter(site.x, site.y);
    }
    final tile = parseTileId(id);
    if (tile != null) {
      return isoCenter(tile.$1, tile.$2);
    }
    return null;
  }

  /// Finds what is under a tap and reports it through [onTarget].
  void tapAt(Offset screen) {
    final w = toWorld(screen);
    final tile = isoToTile(w.dx, w.dy);
    final tolerance = math.max(1.0, 0.6 / zoom);
    MapTarget? best;
    var bestScore = double.infinity;
    void consider(MapTarget target, int x, int y, double priority) {
      final d = math.sqrt(math.pow(tile.x - x, 2) + math.pow(tile.y - y, 2));
      if (d > tolerance) {
        return;
      }
      final score = d + priority;
      if (score < bestScore) {
        bestScore = score;
        best = target;
      }
    }

    for (final town in view.state.towns.values) {
      consider(TownTarget(town.id), town.x, town.y, 0);
    }
    for (final camp in view.state.camps.values) {
      if (!camp.razed && view.isRevealed(camp.x, camp.y)) {
        consider(CampTarget(camp.id), camp.x, camp.y, 0.2);
      }
    }
    if (zoom >= 0.3) {
      final occupied = {for (final t in view.state.towns.values) t.siteId};
      for (final site in worldMap.allSites) {
        if (view.isRevealed(site.x, site.y)) {
          consider(SiteTarget(site), site.x, site.y, 0.5);
        }
      }
      for (final site in worldMap.allTownSites) {
        if (!occupied.contains(site.id) && view.isRevealed(site.x, site.y)) {
          consider(TownSiteTarget(site), site.x, site.y, 0.6);
        }
      }
    }
    final tx = tile.x.round();
    final ty = tile.y.round();
    if (best == null &&
        tx >= 0 &&
        ty >= 0 &&
        tx < worldMap.width &&
        ty < worldMap.height &&
        !view.isRevealed(tx, ty)) {
      best = FogTarget(tx, ty);
    }
    final target = best;
    if (target != null) {
      selectedId = switch (target) {
        TownTarget(:final townId) => townId,
        CampTarget(:final campId) => campId,
        SiteTarget(:final site) => site.id,
        TownSiteTarget(:final site) => site.id,
        FogTarget(:final x, :final y) => tileId(x, y),
      };
      onTarget(target);
    } else {
      selectedId = null;
    }
  }

  @override
  void onRemove() {
    cache.dispose();
    super.onRemove();
  }
}

class _TerrainLayer extends Component {
  _TerrainLayer(this.owner);

  final WorldMapGame owner;
  final Paint _imagePaint = Paint()..filterQuality = FilterQuality.low;

  @override
  void render(Canvas canvas) {
    final cache = owner.cache..sync(owner.view);
    final visible = owner.visibleRect();
    if (owner.zoom < WorldMapGame.overviewZoom) {
      final image = cache.overview();
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        cache.worldBounds,
        _imagePaint,
      );
      return;
    }
    canvas.drawRect(visible, Paint()..color = cache.deepSea);
    for (var cy = 0; cy < cache.chunksY; cy++) {
      for (var cx = 0; cx < cache.chunksX; cx++) {
        if (cache.chunkBounds(cx, cy).overlaps(visible)) {
          canvas.drawPicture(cache.chunkPicture(cx, cy));
        }
      }
    }
  }
}

class _OverlayLayer extends Component {
  _OverlayLayer(this.owner);

  final WorldMapGame owner;
  final Paint _fill = Paint();
  final Paint _stroke = Paint()..style = PaintingStyle.stroke;

  @override
  void render(Canvas canvas) {
    final game = owner;
    final view = game.view;
    final art = game.art;
    final zoom = game.zoom;
    final k = 1 / zoom.clamp(0.35, 1.6);
    final visible = game.visibleRect().inflate(80 * k);
    final labels = game.labels;

    if (zoom >= 0.3) {
      final occupied = {for (final t in view.state.towns.values) t.siteId};
      for (final site in game.worldMap.allSites) {
        final c = isoCenter(site.x, site.y);
        if (!visible.contains(c) || !view.isRevealed(site.x, site.y)) {
          continue;
        }
        final resource = view.content.site(site.defId).resource;
        _fill.color = art.color('resource.$resource');
        canvas.drawCircle(c, 5 * k, _fill);
        _stroke
          ..color = const Color(0xCC000000)
          ..strokeWidth = 1.2 * k;
        canvas.drawCircle(c, 5 * k, _stroke);
      }
      for (final site in game.worldMap.allTownSites) {
        final c = isoCenter(site.x, site.y);
        if (occupied.contains(site.id) || !visible.contains(c) || !view.isRevealed(site.x, site.y)) {
          continue;
        }
        _stroke
          ..color = art.color('marker.freeSite')
          ..strokeWidth = 1.5 * k;
        canvas.drawCircle(c, (site.outpostOnly ? 4 : 6) * k, _stroke);
      }
    }

    if (zoom >= 0.12) {
      for (final camp in view.state.camps.values) {
        final c = isoCenter(camp.x, camp.y);
        if (camp.razed || !visible.contains(c) || !view.isRevealed(camp.x, camp.y)) {
          continue;
        }
        final s = 8 * k;
        final path = Path()
          ..moveTo(c.dx, c.dy - s * 1.4)
          ..lineTo(c.dx + s, c.dy + s * 0.6)
          ..lineTo(c.dx - s, c.dy + s * 0.6)
          ..close();
        _fill.color = art.color(camp.pirate ? 'marker.pirate' : 'marker.camp');
        canvas.drawPath(path, _fill);
        _stroke
          ..color = const Color(0xFF000000)
          ..strokeWidth = 1 * k;
        canvas.drawPath(path, _stroke);
        if (zoom >= 0.3) {
          labels.paintCentered(canvas, '${camp.level}', c + Offset(0, s * 0.7), size: 10 * k, bold: true);
        }
      }
    }

    final now = view.now;
    for (final m in view.state.movements) {
      if (m.isIncomingAttack && !view.isSpotted(m)) {
        continue;
      }
      final a = game.positionOf(m.fromId);
      final b = game.positionOf(m.toId);
      if (a == null || b == null) {
        continue;
      }
      final span = math.max(1, m.arriveAt - m.departAt);
      final t = ((now - m.departAt) / span).clamp(0.0, 1.0).toDouble();
      final colorId = switch (m.kind) {
        MovementKind.raid || MovementKind.scout => 'marker.raid',
        MovementKind.returning => 'marker.return',
        MovementKind.settle => 'marker.settlers',
        MovementKind.barbarianRaid || MovementKind.barbarianReturn => 'marker.barbarians',
        MovementKind.expedition => 'marker.expedition',
        MovementKind.transport => 'marker.transport',
      };
      _stroke
        ..color = art.color(colorId).withValues(alpha: 0.8)
        ..strokeWidth = 2 * k;
      canvas.drawLine(a, b, _stroke);
      _fill.color = art.color(colorId);
      final at = Offset.lerp(a, b, t)!;
      if (m.bySea) {
        // A small hull for movements at sea.
        final hull = Path()
          ..moveTo(at.dx - 7 * k, at.dy - 2 * k)
          ..lineTo(at.dx + 7 * k, at.dy - 2 * k)
          ..lineTo(at.dx + 4 * k, at.dy + 3 * k)
          ..lineTo(at.dx - 4 * k, at.dy + 3 * k)
          ..close();
        canvas.drawPath(hull, _fill);
        canvas.drawLine(at, at - Offset(0, 9 * k), _stroke);
      } else {
        canvas.drawCircle(at, 5 * k, _fill);
      }
    }

    for (final town in view.state.towns.values) {
      final c = isoCenter(town.x, town.y);
      if (!visible.contains(c)) {
        continue;
      }
      final w = (town.outpost ? 11 : 16) * k;
      final h = (town.outpost ? 8 : 11) * k;
      _fill.color = art.color(town.outpost ? 'marker.outpost' : 'marker.town');
      canvas.drawRect(Rect.fromLTWH(c.dx - w / 2, c.dy - h, w, h), _fill);
      final roof = Path()
        ..moveTo(c.dx - w / 2 - 2 * k, c.dy - h)
        ..lineTo(c.dx, c.dy - h - 8 * k)
        ..lineTo(c.dx + w / 2 + 2 * k, c.dy - h)
        ..close();
      canvas.drawPath(roof, _fill);
      _stroke
        ..color = const Color(0xFFFFFFFF)
        ..strokeWidth = 1.5 * k;
      canvas.drawRect(Rect.fromLTWH(c.dx - w / 2, c.dy - h, w, h), _stroke);
      labels.paintCentered(canvas, town.name, c + Offset(0, 3 * k), size: 12 * k, bold: true);
    }

    final selected = game.selectedId;
    if (selected != null) {
      final pos = game.positionOf(selected) ??
          _sitePosition(selected) ??
          const Offset(double.nan, double.nan);
      if (pos.isFinite) {
        _stroke
          ..color = const Color(0xFFFFEB3B)
          ..strokeWidth = 2.5 * k;
        canvas.drawOval(Rect.fromCenter(center: pos, width: 36 * k, height: 20 * k), _stroke);
      }
    }
  }

  Offset? _sitePosition(String id) {
    for (final s in owner.worldMap.allSites) {
      if (s.id == id) {
        return isoCenter(s.x, s.y);
      }
    }
    for (final s in owner.worldMap.allTownSites) {
      if (s.id == id) {
        return isoCenter(s.x, s.y);
      }
    }
    return null;
  }
}
