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

/// The mainland camp nearest to the first town. Lifts the fog when the camp
/// is not charted yet, so it can be raided.
CampState nearestCamp(Game game) {
  final town = firstTown(game);
  final camps = game.state.camps.values.where((c) => !game.map.region(c.regionId).island).toList()
    ..sort((a, b) => WorldMap.distance(a.x, a.y, town.x, town.y)
        .compareTo(WorldMap.distance(b.x, b.y, town.x, town.y)));
  final camp = camps.first;
  if (!game.isRevealed(camp.x, camp.y)) {
    game.execute(DebugRevealCommand(game.now));
  }
  return camp;
}

/// Gives the first town a port, a shipyard and [cogs] cogs and [explorers]
/// explorers, and lifts the fog. The first town must be on the coast.
Town harborTown(Game game, {int cogs = 2, int explorers = 1}) {
  final town = firstTown(game);
  town.buildings
    ..['town_hall'] = 6
    ..['port'] = 1
    ..['shipyard'] = 1;
  if (cogs > 0) {
    town.ships['cog'] = cogs;
  }
  if (explorers > 0) {
    town.ships['explorer'] = explorers;
  }
  game.state.gold = 1e6;
  return town;
}

/// An island town site that takes a town, nearest to the first town.
TownSite nearestIslandSite(Game game) {
  final town = firstTown(game);
  final sites = game.map.allTownSites
      .where((s) => !s.outpostOnly && game.map.region(s.regionId).island)
      .toList()
    ..sort((a, b) => WorldMap.distance(a.x, a.y, town.x, town.y)
        .compareTo(WorldMap.distance(b.x, b.y, town.x, town.y)));
  return sites.first;
}

String stateJson(Game game) => jsonEncode(game.state.toJson());

/// The barbarian (not pirate) raid on its way.
Movement barbarianRaid(Game game) => game.state.movements
    .singleWhere((m) => m.kind == MovementKind.barbarianRaid && !game.state.camps[m.fromId]!.pirate);

/// Puts a town (or an outpost) straight onto [site], as if it had been founded.
Town placeTown(Game game, TownSite site, String id, {Map<String, int>? units, bool outpost = false}) {
  final town = Town(
    id: id,
    name: id,
    siteId: site.id,
    regionId: site.regionId,
    x: site.x,
    y: site.y,
    citizens: outpost ? 0 : 20,
    buildings: outpost ? {'port': 1, 'warehouse': 1} : {'town_hall': 1, 'warehouse': 1},
    units: units,
    outpost: outpost,
  );
  game.state.towns[id] = town;
  return town;
}

/// The coastal town site nearest to tile (x, y), other than those in [except].
TownSite coastalSiteNear(Game game, int x, int y, {Set<String> except = const {}}) {
  final sites = game.map.allTownSites
      .where((s) => game.map.isCoastal(s.x, s.y) && !except.contains(s.id))
      .toList()
    ..sort((a, b) => WorldMap.distance(a.x, a.y, x, y).compareTo(WorldMap.distance(b.x, b.y, x, y)));
  return sites.first;
}
