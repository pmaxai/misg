import 'dart:convert';

import 'commands.dart';
import 'content.dart';
import 'game.dart';
import 'json.dart';
import 'state.dart';

/// Reading and writing save files (OFF-04, OFF-05).
///
/// A save holds the current state plus the log of every command, so a world
/// can be rebuilt from its seed and checked by replaying it (TEC-04).
abstract final class SaveFile {
  /// Version of the save format. Every change ships a migration in [migrate].
  static const int currentFormat = 1;

  static Map<String, Object?> toJson(Game game, {int? savedAt}) => {
        'format': currentFormat,
        'savedAt': savedAt ?? game.now,
        'contentVersion': game.content.version,
        'state': game.state.toJson(),
        'log': [for (final c in game.log) c.toJson()],
      };

  static String encode(Game game, {int? savedAt}) => jsonEncode(toJson(game, savedAt: savedAt));

  /// Loads a save written by any earlier version of the game.
  static Game decode(GameContent content, String text) {
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException catch (error) {
      throw FormatError('save is not valid JSON: ${error.message}');
    }
    final migrated = migrate(JsonReader.of(json, 'save').map);
    final reader = JsonReader(migrated, 'save');
    final state = WorldState.fromJson(reader.object('state').map);
    final log = [for (final c in reader.objects('log')) Command.fromJson(c.map)];
    return Game.fromState(content, state, log: log);
  }

  /// Brings an older save up to [currentFormat].
  static Map<String, Object?> migrate(Map<String, Object?> json) {
    final reader = JsonReader(json, 'save');
    final format = reader.integer('format');
    if (format > currentFormat) {
      throw FormatError('save format $format is newer than this game ($currentFormat)');
    }
    if (format < 1) {
      throw FormatError('unknown save format $format');
    }
    // Format 1 is the first one; later formats add their steps here, in order.
    return json;
  }

  /// Rebuilds a world from its seed and command log, up to the time of [game].
  static Game replay(GameContent content, Game game) {
    final s = game.state;
    final rebuilt = Game.create(
      content: content,
      name: s.name,
      seed: s.seed,
      speed: s.speed,
      now: s.createdAt,
      sizeId: s.sizeId,
      townName: s.startTownName,
    );
    for (final command in game.log) {
      rebuilt.execute(command);
    }
    rebuilt.settleTo(s.lastTime);
    return rebuilt;
  }
}
