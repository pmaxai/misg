import 'dart:ui' as ui;

import 'package:game_core/game_core.dart';

import '../game/art.dart';
import 'iso.dart';

/// Pre-rendered terrain: an overview image for far zoom levels and one
/// recorded picture per 16 x 16 chunk for close ones (NFR-02). Uncharted
/// tiles are drawn as fog (MAP-06); [sync] redraws when more is charted.
class MapRenderCache {
  MapRenderCache(this.map, this.art)
      : chunksX = (map.width + chunk - 1) ~/ chunk,
        chunksY = (map.height + chunk - 1) ~/ chunk;

  static const int chunk = 16;
  static const double overviewScale = 1 / 8;
  static const int maxCachedChunks = 120;

  final WorldMap map;
  final ArtCatalog art;
  final int chunksX;
  final int chunksY;
  final Map<int, ui.Picture> _chunks = {};
  final List<int> _recent = [];
  ui.Image? _overview;
  bool Function(int x, int y) _charted = _all;
  int _fogVersion = -1;

  static bool _all(int x, int y) => true;

  /// Takes the fog from [view]; drops cached pictures when it changed.
  void sync(Game view) {
    if (view.state.revealCount == _fogVersion) {
      return;
    }
    _fogVersion = view.state.revealCount;
    _charted = view.isRevealed;
    _clear();
  }

  /// Whether tile (x, y) is drawn as charted.
  bool charted(int x, int y) => _charted(x, y);

  /// World rectangle covering every tile.
  late final ui.Rect worldBounds = ui.Rect.fromLTRB(
    -(map.height) * tileW / 2,
    -tileH / 2,
    map.width * tileW / 2,
    (map.width + map.height) * tileH / 2,
  );

  late final Map<Terrain, ui.Paint> _paints = {
    for (final t in Terrain.values) t: ui.Paint()..color = art.color('terrain.${t.name}'),
  };

  ui.Color get deepSea => art.color('terrain.deepSea');

  late final ui.Paint _fog = ui.Paint()..color = art.color('map.fog');

  /// Terrain types drawn on top of the deep-sea background.
  static const List<Terrain> _layers = [
    Terrain.sea,
    Terrain.beach,
    Terrain.grass,
    Terrain.forest,
    Terrain.hills,
    Terrain.mountain,
  ];

  void _drawTiles(ui.Canvas canvas, int x0, int y0, int x1, int y1) {
    final paths = {for (final t in _layers) t: ui.Path()};
    final fog = ui.Path();
    for (var y = y0; y <= y1; y++) {
      for (var x = x0; x <= x1; x++) {
        if (!_charted(x, y)) {
          addDiamond(fog, isoCenter(x, y), w: tileW + 1, h: tileH + 1);
          continue;
        }
        final terrain = map.terrainAt(x, y);
        final path = paths[terrain];
        if (path != null) {
          // Slightly oversized diamonds hide hairline gaps between tiles.
          addDiamond(path, isoCenter(x, y), w: tileW + 1, h: tileH + 1);
        }
      }
    }
    for (final t in _layers) {
      canvas.drawPath(paths[t]!, _paints[t]!);
    }
    canvas.drawPath(fog, _fog);
  }

  /// The whole map at 1/8 scale, built once.
  ui.Image overview() {
    final cached = _overview;
    if (cached != null) {
      return cached;
    }
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)
      ..scale(overviewScale)
      ..translate(-worldBounds.left, -worldBounds.top)
      ..drawRect(worldBounds, ui.Paint()..color = deepSea);
    _drawTiles(canvas, 0, 0, map.width - 1, map.height - 1);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(
      (worldBounds.width * overviewScale).ceil(),
      (worldBounds.height * overviewScale).ceil(),
    );
    picture.dispose();
    return _overview = image;
  }

  /// World rectangle of chunk (cx, cy).
  ui.Rect chunkBounds(int cx, int cy) {
    final x0 = cx * chunk;
    final y0 = cy * chunk;
    final x1 = x0 + chunk - 1;
    final y1 = y0 + chunk - 1;
    return ui.Rect.fromLTRB(
      (x0 - y1) * tileW / 2 - tileW / 2,
      (x0 + y0) * tileH / 2 - tileH / 2,
      (x1 - y0) * tileW / 2 + tileW / 2,
      (x1 + y1) * tileH / 2 + tileH / 2,
    );
  }

  /// Recorded terrain of one chunk, cached with a small LRU.
  ui.Picture chunkPicture(int cx, int cy) {
    final key = cy * chunksX + cx;
    final cached = _chunks[key];
    if (cached != null) {
      _recent
        ..remove(key)
        ..add(key);
      return cached;
    }
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final x0 = cx * chunk;
    final y0 = cy * chunk;
    _drawTiles(canvas, x0, y0, (x0 + chunk - 1).clamp(0, map.width - 1).toInt(), (y0 + chunk - 1).clamp(0, map.height - 1).toInt());
    final picture = recorder.endRecording();
    _chunks[key] = picture;
    _recent.add(key);
    if (_recent.length > maxCachedChunks) {
      final oldest = _recent.removeAt(0);
      _chunks.remove(oldest)?.dispose();
    }
    return picture;
  }

  void _clear() {
    for (final p in _chunks.values) {
      p.dispose();
    }
    _chunks.clear();
    _recent.clear();
    _overview?.dispose();
    _overview = null;
  }

  void dispose() => _clear();
}
