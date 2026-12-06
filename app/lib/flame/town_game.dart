import 'dart:math' as math;
import 'dart:ui';

import 'package:flame/components.dart';
import 'package:flame/game.dart' hide Game;
import 'package:game_core/game_core.dart';

import '../game/art.dart';
import 'iso.dart';

/// The isometric town view with fixed building slots (ART-04). Placeholder
/// art: each building is a coloured block that grows with its level (ART-02).
class TownViewGame extends FlameGame {
  TownViewGame({required this.art, required this.onTapBuilding, required this.view, required this.townId});

  /// Grid positions of the building slots, by slot number.
  static const List<(int, int)> slotTiles = [
    (3, 3),
    (1, 3),
    (3, 1),
    (5, 3),
    (3, 5),
    (1, 1),
    (5, 1),
    (1, 5),
    (5, 5),
    (0, 3),
    (3, 0),
    (6, 3),
    (3, 6),
    (6, 6),
  ];

  static const int gridSize = 7;

  final ArtCatalog art;
  final void Function(String buildingId) onTapBuilding;
  Game view;
  String townId;
  String? highlighted;
  final LabelCache labels = LabelCache();

  Town? get town => view.state.towns[townId];

  /// Short names drawn under each building, set by the UI in the player's language.
  Map<String, String> names = const {};

  @override
  Color backgroundColor() => const Color(0xFF5E8C3A);

  @override
  Future<void> onLoad() async {
    world.add(_TownLayer(this));
    _fit();
  }

  @override
  void onGameResize(Vector2 size) {
    super.onGameResize(size);
    if (isLoaded) {
      _fit();
    }
  }

  void _fit() {
    const width = gridSize * tileW + tileW;
    const height = gridSize * tileH + tileH * 3;
    final zoom = math.min(size.x / width, size.y / height);
    camera.viewfinder.zoom = zoom <= 0 ? 1 : zoom;
    final mid = isoCenter((gridSize - 1) / 2, (gridSize - 1) / 2);
    camera.viewfinder.position = Vector2(mid.dx, mid.dy - tileH);
  }

  Offset toWorld(Offset screen) {
    final z = camera.viewfinder.zoom;
    final c = camera.viewfinder.position;
    return Offset(c.x + (screen.dx - size.x / 2) / z, c.y + (screen.dy - size.y / 2) / z);
  }

  /// Opens the building under a tap.
  void tapAt(Offset screen) {
    final w = toWorld(screen);
    String? best;
    var bestDistance = double.infinity;
    final town = view.state.towns[townId];
    for (final def in view.content.buildingsBySlot) {
      if (def.slot >= slotTiles.length || (town != null && !view.placementAllowed(town, def))) {
        continue;
      }
      final (x, y) = slotTiles[def.slot];
      final c = isoCenter(x, y) - const Offset(0, tileH * 0.6);
      final d = (w - c).distance;
      if (d < tileW * 0.9 && d < bestDistance) {
        bestDistance = d;
        best = def.id;
      }
    }
    if (best != null) {
      highlighted = best;
      onTapBuilding(best);
    }
  }
}

class _TownLayer extends Component {
  _TownLayer(this.owner);

  final TownViewGame owner;
  final Paint _fill = Paint();
  final Paint _stroke = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.5;

  @override
  void render(Canvas canvas) {
    final town = owner.town;
    if (town == null) {
      return;
    }
    final view = owner.view;
    final art = owner.art;

    final ground = Path();
    final paving = Path();
    for (var y = 0; y < TownViewGame.gridSize; y++) {
      for (var x = 0; x < TownViewGame.gridSize; x++) {
        addDiamond((x + y).isEven ? ground : paving, isoCenter(x, y), w: tileW + 1, h: tileH + 1);
      }
    }
    canvas
      ..drawPath(ground, _fill..color = const Color(0xFF86B25A))
      ..drawPath(paving, _fill..color = const Color(0xFF7DA953));

    final building = town.buildQueue.isEmpty ? null : town.buildQueue.first;
    final defs = view.content.buildingsBySlot
        .where((d) => d.slot < TownViewGame.slotTiles.length && view.placementAllowed(town, d))
        .toList()
      ..sort((a, b) {
        final (ax, ay) = TownViewGame.slotTiles[a.slot];
        final (bx, by) = TownViewGame.slotTiles[b.slot];
        return (ax + ay).compareTo(bx + by);
      });
    for (final def in defs) {
      final (x, y) = TownViewGame.slotTiles[def.slot];
      final c = isoCenter(x, y);
      final level = town.level(def.id);
      final name = owner.names[def.id] ?? def.name.en;
      if (level == 0) {
        final outline = Path();
        addDiamond(outline, c, w: tileW * 0.86, h: tileH * 0.86);
        final ready = view.meetsRequirements(town, def.requires);
        canvas
          ..drawPath(outline, _fill..color = const Color(0x33FFFFFF))
          ..drawPath(outline, _stroke..color = ready ? const Color(0xEEFFFFFF) : const Color(0x66000000));
        owner.labels.paintCentered(canvas, ready ? '+' : '·', c - const Offset(0, 11), size: 18, bold: true);
        owner.labels.paintCentered(canvas, name, c + const Offset(0, 8), size: 9, color: const Color(0xDDFFFFFF));
      } else {
        _prism(canvas, c, art.color('building.${def.id}'), 16.0 + 5.0 * math.min(5, 1 + level ~/ 4));
        owner.labels.paintCentered(canvas, name, c + const Offset(0, 9), size: 9, bold: true);
        _badge(canvas, '$level', c + const Offset(tileW * 0.32, -tileH * 0.9));
      }
      if (building != null && building.buildingId == def.id) {
        final span = math.max(1, building.endAt - building.startAt);
        final progress = ((view.now - building.startAt) / span).clamp(0.0, 1.0).toDouble();
        final bar = Rect.fromLTWH(c.dx - 22, c.dy + 22, 44, 5);
        canvas
          ..drawRect(bar, _fill..color = const Color(0xAA000000))
          ..drawRect(Rect.fromLTWH(bar.left, bar.top, bar.width * progress, bar.height),
              _fill..color = const Color(0xFFFFB300));
      }
      if (owner.highlighted == def.id) {
        final ring = Path();
        addDiamond(ring, c, w: tileW * 1.05, h: tileH * 1.05);
        canvas.drawPath(ring, _stroke..color = const Color(0xFFFFEB3B));
      }
    }
  }

  void _prism(Canvas canvas, Offset c, Color color, double height) {
    const w = tileW * 0.78;
    const h = tileH * 0.78;
    final top = Offset(c.dx, c.dy - height);
    final left = Path()
      ..moveTo(c.dx - w / 2, c.dy)
      ..lineTo(c.dx, c.dy + h / 2)
      ..lineTo(c.dx, c.dy + h / 2 - height)
      ..lineTo(c.dx - w / 2, c.dy - height)
      ..close();
    final right = Path()
      ..moveTo(c.dx + w / 2, c.dy)
      ..lineTo(c.dx, c.dy + h / 2)
      ..lineTo(c.dx, c.dy + h / 2 - height)
      ..lineTo(c.dx + w / 2, c.dy - height)
      ..close();
    final roof = Path();
    addDiamond(roof, top, w: w, h: h);
    canvas
      ..drawPath(left, _fill..color = shade(color, 0.85))
      ..drawPath(right, _fill..color = shade(color, 0.68))
      ..drawPath(roof, _fill..color = shade(color, 1.12))
      ..drawPath(roof, _stroke..color = const Color(0x55000000));
  }

  void _badge(Canvas canvas, String text, Offset at) {
    canvas
      ..drawCircle(at, 8, _fill..color = const Color(0xFF263238))
      ..drawCircle(at, 8, _stroke..color = const Color(0xFFFFFFFF));
    final label = owner.labels.get(text, size: 9, bold: true);
    label.paint(canvas, at - Offset(label.width / 2, label.height / 2));
  }
}
