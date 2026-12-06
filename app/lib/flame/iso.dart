import 'dart:ui';

import 'package:flutter/painting.dart';

/// Isometric projection: a tile is a diamond [tileW] wide and [tileH] high (ART-03).
const double tileW = 64;
const double tileH = 32;

/// World position of the centre of tile (x, y).
Offset isoCenter(num x, num y) => Offset((x - y) * tileW / 2, (x + y) * tileH / 2);

/// Tile coordinates (fractional) of a world position.
({double x, double y}) isoToTile(double wx, double wy) {
  final a = wx / (tileW / 2);
  final b = wy / (tileH / 2);
  return (x: (a + b) / 2, y: (b - a) / 2);
}

/// Adds a diamond centred on [c] to [path].
void addDiamond(Path path, Offset c, {double w = tileW, double h = tileH}) {
  path
    ..moveTo(c.dx, c.dy - h / 2)
    ..lineTo(c.dx + w / 2, c.dy)
    ..lineTo(c.dx, c.dy + h / 2)
    ..lineTo(c.dx - w / 2, c.dy)
    ..close();
}

/// Darker or lighter shade of a colour (factor below 1 darkens).
Color shade(Color color, double factor) {
  int channel(double v) => (v * 255 * factor).round().clamp(0, 255).toInt();
  return Color.fromARGB(255, channel(color.r), channel(color.g), channel(color.b));
}

/// Caches laid-out text so map and town labels are not laid out every frame.
class LabelCache {
  final Map<String, TextPainter> _cache = {};

  TextPainter get(String text, {double size = 12, Color color = const Color(0xFFFFFFFF), bool bold = false}) {
    final key = '$text|$size|${color.toARGB32()}|$bold';
    final cached = _cache[key];
    if (cached != null) {
      return cached;
    }
    if (_cache.length > 600) {
      _cache.clear();
    }
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: size,
          color: color,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
          shadows: const [Shadow(color: Color(0xCC000000), blurRadius: 3)],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    _cache[key] = painter;
    return painter;
  }

  /// Paints [text] centred horizontally on [at].
  void paintCentered(Canvas canvas, String text, Offset at,
      {double size = 12, Color color = const Color(0xFFFFFFFF), bool bold = false}) {
    final p = get(text, size: size, color: color, bold: bold);
    p.paint(canvas, at - Offset(p.width / 2, 0));
  }
}
