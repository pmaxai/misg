/// Spear & Sail game rules: content model, world generation, simulation,
/// commands and combat. Pure Dart so it can also run on a server later.
library;

export 'src/combat.dart';
export 'src/commands.dart';
export 'src/content.dart';
export 'src/game.dart';
export 'src/json.dart' show FormatError, JsonReader;
export 'src/rng.dart';
export 'src/save.dart';
export 'src/state.dart';
export 'src/world_map.dart';

/// Version of the game rules package.
const String coreVersion = '0.1.0';
