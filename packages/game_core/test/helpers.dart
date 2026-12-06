import 'dart:convert';

import 'package:game_content/game_content.dart';
import 'package:game_core/game_core.dart';

/// 14 Nov 2023, a fixed start time for tests.
const int t0 = 1700000000000;

const int hour = msPerHour;
const int minute = 60000;

GameContent loadContent() => GameContent.parse(contentFiles, version: contentVersion);

/// The content files as editable JSON maps.
Map<String, Map<String, Object?>> contentJson() => {
      for (final e in contentFiles.entries) e.key: jsonDecode(e.value) as Map<String, Object?>,
    };

/// Content parsed from edited JSON maps.
GameContent parseEdited(Map<String, Map<String, Object?>> files) =>
    GameContent.parse({for (final e in files.entries) e.key: jsonEncode(e.value)});

Game newGame({int seed = 42, int speed = 1, String size = 'small', GameContent? content}) => Game.create(
      content: content ?? loadContent(),
      name: 'Test',
      seed: seed,
      speed: speed,
      now: t0,
      sizeId: size,
    );

Town firstTown(Game game) => game.state.towns.values.first;

SiteState siteOf(Game game, String defId) =>
    game.sitesOf(firstTown(game)).firstWhere((s) => s.defId == defId);

/// The mainland camp nearest to the first town.
CampState nearestCamp(Game game) {
  final town = firstTown(game);
  final camps = game.state.camps.values.where((c) => !game.map.region(c.regionId).island).toList()
    ..sort((a, b) => WorldMap.distance(a.x, a.y, town.x, town.y)
        .compareTo(WorldMap.distance(b.x, b.y, town.x, town.y)));
  return camps.first;
}

String stateJson(Game game) => jsonEncode(game.state.toJson());
