import 'dart:convert';
import 'dart:ui';

/// Maps asset ids such as `building.town_hall` to how they are drawn (ART-01).
///
/// Code only ever uses ids. Today every entry is a placeholder colour; final art
/// adds a `file` to an entry, so it can replace a placeholder without code changes.
class ArtCatalog {
  ArtCatalog(this._entries);

  factory ArtCatalog.fromJson(String text) {
    final json = jsonDecode(text) as Map<String, Object?>;
    return ArtCatalog({
      for (final e in json.entries)
        if (e.value is Map<String, Object?>) e.key: ArtEntry.fromJson(e.value! as Map<String, Object?>),
    });
  }

  final Map<String, ArtEntry> _entries;

  static const Color _fallback = Color(0xFF9E9E9E);

  ArtEntry? entry(String id) => _entries[id];

  Color color(String id) => _entries[id]?.color ?? _fallback;

  Iterable<String> get ids => _entries.keys;
}

class ArtEntry {
  const ArtEntry({required this.color, this.file});

  factory ArtEntry.fromJson(Map<String, Object?> json) => ArtEntry(
        color: _parseColor(json['color'] as String? ?? '#9E9E9E'),
        file: json['file'] as String?,
      );

  final Color color;

  /// Final art file, once it exists.
  final String? file;

  static Color _parseColor(String hex) {
    final value = int.parse(hex.replaceFirst('#', ''), radix: 16);
    return Color(hex.length <= 7 ? 0xFF000000 | value : value);
  }
}
