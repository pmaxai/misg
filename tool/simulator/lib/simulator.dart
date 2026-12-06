/// Balance simulator (TEC-08): plays the game core with a scripted player for
/// a number of game days and reports when the player reaches each goal.
library;

import 'dart:math' as math;

import 'package:game_core/game_core.dart';

/// Goals the scripted player works towards, in the order they usually happen.
enum Goal {
  academy,
  port,
  shipbuilding,
  shipyard,
  firstCog,
  palace,
  islandCharted,
  settlersReady,
  settlersSent,
  firstIsland,
  secondIsland,
}

/// The state of the capital and the realm at one moment.
class Sample {
  const Sample({
    required this.hours,
    required this.wood,
    required this.stone,
    required this.iron,
    required this.wine,
    required this.gold,
    required this.research,
    required this.citizens,
    required this.towns,
  });

  factory Sample.of(Game game, int start) {
    final capital = game.state.towns[game.state.capitalId]!;
    return Sample(
      hours: (game.now - start) / msPerHour,
      wood: capital.resources['wood'] ?? 0,
      stone: capital.resources['stone'] ?? 0,
      iron: capital.resources['iron'] ?? 0,
      wine: capital.resources['wine'] ?? 0,
      gold: game.state.gold,
      research: game.state.research,
      citizens: game.state.towns.values.fold(0.0, (a, t) => a + t.citizens),
      towns: game.state.towns.length,
    );
  }

  final double hours;
  final double wood;
  final double stone;
  final double iron;
  final double wine;
  final double gold;
  final double research;
  final double citizens;
  final int towns;

  Map<String, Object?> toJson() => {
        'hours': hours,
        'wood': wood.round(),
        'stone': stone.round(),
        'iron': iron.round(),
        'wine': wine.round(),
        'gold': gold.round(),
        'research': research.round(),
        'citizens': citizens.round(),
        'towns': towns,
      };
}

/// What one simulated world produced.
class SimResult {
  SimResult({required this.seed, required this.speed, required this.goals, required this.samples, required this.log});

  final int seed;
  final int speed;

  /// Game hours (at speed 1) from the start until each goal was reached.
  final Map<Goal, double> goals;
  final List<Sample> samples;

  /// What the scripted player did, for reading along.
  final List<String> log;

  /// Days at speed 1 until [goal], or null if it was never reached.
  double? days(Goal goal) {
    final h = goals[goal];
    return h == null ? null : h * speed / 24;
  }

  Map<String, Object?> toJson() => {
        'seed': seed,
        'speed': speed,
        'goalsInDays': {for (final g in Goal.values) g.name: days(g)},
        'samples': [for (final s in samples) s.toJson()],
      };
}

/// Settings for one run.
class SimSettings {
  const SimSettings({
    this.seed = 1,
    this.speed = 1,
    this.days = 8,
    this.size = 'medium',
    this.checkInMinutes = 60,
    this.wakeHour = 7,
    this.sleepHour = 23,
  });

  final int seed;
  final int speed;

  /// Game days to play, at speed 1.
  final double days;
  final String size;

  /// How often the player looks at the game while awake (real minutes).
  final int checkInMinutes;
  final int wakeHour;
  final int sleepHour;
}

/// Plays one world with [Bot] and returns what happened.
SimResult simulate(GameContent content, SimSettings settings) {
  final start = DateTime.utc(2026, 1, 5, 9).millisecondsSinceEpoch;
  final game = Game.create(
    content: content,
    name: 'Simulation',
    seed: settings.seed,
    speed: settings.speed,
    now: start,
    sizeId: settings.size,
  );
  final bot = Bot(game, start);
  final end = start + (settings.days * 24 * msPerHour / settings.speed).round();
  final step = settings.checkInMinutes * 60000;
  final samples = <Sample>[Sample.of(game, start)];
  var nextSample = start + 6 * msPerHour;
  for (var t = start; t <= end; t += step) {
    final hour = DateTime.fromMillisecondsSinceEpoch(t, isUtc: true).hour;
    final awake = hour >= settings.wakeHour && hour < settings.sleepHour;
    if (awake) {
      bot.act(t);
    } else {
      game.settleTo(t);
    }
    if (t >= nextSample) {
      game.commitTo(t);
      samples.add(Sample.of(game, start));
      nextSample += 6 * msPerHour;
    }
  }
  game.commitTo(end);
  bot.checkGoals(end);
  return SimResult(seed: settings.seed, speed: settings.speed, goals: bot.goals, samples: samples, log: bot.log);
}

/// A scripted player who builds up the capital, goes to sea and settles the
/// nearest island, much as a careful human would.
class Bot {
  Bot(this.game, this.start);

  final Game game;
  final int start;
  final Map<Goal, double> goals = {};
  final List<String> log = [];

  /// Buildings in the order the capital raises them.
  static const List<(String, int)> capitalPlan = [
    ('town_hall', 2),
    ('academy', 1),
    ('warehouse', 2),
    ('town_hall', 3),
    ('port', 1),
    ('town_hall', 4),
    ('shipyard', 1),
    ('palace', 1),
    ('warehouse', 3),
    ('chapel', 1),
    ('town_hall', 5),
    ('barracks', 1),
    ('academy', 2),
    ('warehouse', 4),
    ('town_hall', 6),
    ('tavern', 1),
    ('market', 1),
    ('palace', 2),
    ('town_hall', 7),
    ('warehouse', 5),
    ('town_hall', 8),
  ];

  /// Buildings in the order other towns raise them.
  static const List<(String, int)> colonyPlan = [
    ('town_hall', 2),
    ('warehouse', 2),
    ('governor', 1),
    ('town_hall', 3),
    ('chapel', 1),
    ('port', 1),
    ('town_hall', 4),
    ('warehouse', 3),
  ];

  static const List<String> researchPlan = [
    'shipbuilding',
    'tools',
    'writing',
    'taxation',
    'navigation',
    'architecture',
    'colonisation',
    'festivals',
  ];

  int get _hourMs => msPerHour ~/ game.state.speed;

  void _note(int t, String text) => log.add('${((t - start) / _hourMs).toStringAsFixed(1)}h $text');

  void _reach(Goal goal, int t) {
    if (!goals.containsKey(goal)) {
      goals[goal] = (t - start) / msPerHour;
      _note(t, 'goal ${goal.name}');
    }
  }

  CommandResult _run(Command command, int t, String what) {
    final result = game.execute(command);
    if (result.ok) {
      _note(t, what);
    }
    return result;
  }

  Town get capital => game.state.towns[game.state.capitalId]!;

  /// One look at the game: research, build, assign citizens, go to sea.
  void act(int t) {
    game.commitTo(t);
    checkGoals(t);
    _research(t);
    for (final town in game.state.towns.values.where((x) => !x.outpost).toList()) {
      _build(town, t);
      _people(town);
      _donate(town, t);
    }
    _navy(t);
    _settle(t);
    checkGoals(t);
  }

  void checkGoals(int t) {
    final c = capital;
    if (c.level('academy') > 0) {
      _reach(Goal.academy, t);
    }
    if (c.level('port') > 0) {
      _reach(Goal.port, t);
    }
    if (game.state.technologies.contains('shipbuilding')) {
      _reach(Goal.shipbuilding, t);
    }
    if (c.level('shipyard') > 0) {
      _reach(Goal.shipyard, t);
    }
    if ((c.ships['cog'] ?? 0) > 0 || game.state.movements.any((m) => (m.ships['cog'] ?? 0) > 0)) {
      _reach(Goal.firstCog, t);
    }
    if (c.level('palace') > 0) {
      _reach(Goal.palace, t);
    }
    if (_islandSites().isNotEmpty) {
      _reach(Goal.islandCharted, t);
    }
    if ((c.units['settlers'] ?? 0) > 0) {
      _reach(Goal.settlersReady, t);
    }
    if (game.state.movements.any((m) => m.kind == MovementKind.settle)) {
      _reach(Goal.settlersSent, t);
    }
    final islands = game.state.towns.values.where((x) => game.map.region(x.regionId).island).length;
    if (islands >= 1) {
      _reach(Goal.firstIsland, t);
    }
    if (islands >= 2) {
      _reach(Goal.secondIsland, t);
    }
  }

  void _research(int t) {
    for (final id in researchPlan) {
      if (game.state.technologies.contains(id)) {
        continue;
      }
      if (!game.techAvailable(id)) {
        continue;
      }
      if (game.state.research + 1e-9 >= game.content.tech(id).cost) {
        _run(ResearchCommand(t, id), t, 'research $id');
      }
      return;
    }
  }

  List<(String, int)> _plan(Town town) => game.isCapital(town) ? capitalPlan : colonyPlan;

  /// The next building the town is saving for, or null.
  (String, int)? _next(Town town) {
    for (final (id, level) in _plan(town)) {
      if (town.level(id) >= level) {
        continue;
      }
      final def = game.content.buildings[id];
      if (def == null || !game.placementAllowed(town, def)) {
        continue;
      }
      if (town.buildQueue.any((o) => o.buildingId == id)) {
        continue;
      }
      if (!game.meetsRequirements(town, def.requires) && town.level(id) == 0) {
        continue;
      }
      return (id, level);
    }
    return null;
  }

  /// Whatever else the town is saving for besides its next building.
  Map<String, int> _savings(Town town) {
    final want = <String, int>{};
    void add(Map<String, int> cost) {
      for (final e in cost.entries) {
        want[e.key] = (want[e.key] ?? 0) + e.value;
      }
    }

    final next = _next(town);
    if (next != null) {
      add(game.content.building(next.$1).costFor(town.level(next.$1) + 1));
    }
    if (game.isCapital(town)) {
      if (town.level('palace') > 0 && (town.units['settlers'] ?? 0) == 0 && _wantsSettlers()) {
        add(game.content.unit('settlers').cost);
      }
      if (town.level('shipyard') > 0 && _cogs() == 0) {
        add(game.content.ship('cog').cost);
      }
    }
    return want;
  }

  /// What the capital keeps back for the voyage once it can found towns:
  /// a cog and settlers come before more buildings.
  Map<String, int> _voyageReserve(Town town) {
    if (!game.isCapital(town) || town.level('palace') < 1 || town.level('shipyard') < 1 || !_wantsSettlers()) {
      return const {};
    }
    final reserve = <String, int>{};
    void add(Map<String, int> cost) {
      for (final e in cost.entries) {
        reserve[e.key] = (reserve[e.key] ?? 0) + e.value;
      }
    }

    if (_cogs() == 0) {
      add(game.content.ship('cog').cost);
    }
    if ((town.units['settlers'] ?? 0) == 0 && !town.recruitQueue.any((o) => o.unitId == 'settlers')) {
      add(game.content.unit('settlers').cost);
    }
    return reserve;
  }

  void _build(Town town, int t) {
    if (town.buildQueue.isNotEmpty) {
      return;
    }
    final next = _next(town);
    if (next == null) {
      return;
    }
    if (game.checkBuild(town, next.$1) != null) {
      return;
    }
    final cost = game.content.building(next.$1).costFor(town.level(next.$1) + 1);
    final reserve = _voyageReserve(town);
    final keeps = reserve.entries.every((e) => (town.resources[e.key] ?? 0) - (cost[e.key] ?? 0) >= e.value);
    if (reserve.isEmpty || keeps) {
      _run(BuildCommand(t, town.id, next.$1), t, 'build ${next.$1} ${town.level(next.$1) + 1} in ${town.name}');
    }
  }

  bool _researchLeft() => researchPlan.any((id) => !game.state.technologies.contains(id));

  /// Splits citizens between scholars, idle taxpayers and the resource sites,
  /// favouring what the town is saving for.
  void _people(Town town) {
    final citizens = town.citizens.floor();
    final scholars = _researchLeft() ? math.min(game.scholarCap(town), (citizens * 0.15).floor()) : 0;
    final idle = math.max(4, (citizens * 0.2).round());
    final workers = math.max(0, citizens - scholars - idle);
    final sites = game.sitesOf(town);
    final want = _savings(town);
    double need(String resource) {
      final have = town.resources[resource] ?? 0;
      final short = math.max(0.0, (want[resource] ?? 0) - have);
      final base = switch (resource) {
        'wood' => 3.0,
        'stone' => 2.0,
        'iron' => 1.0,
        _ => 0.5,
      };
      return base + short / 100;
    }

    final plan = <String, int>{};
    final order = [...sites]..sort((a, b) {
        final ra = game.content.site(a.defId).resource;
        final rb = game.content.site(b.defId).resource;
        return need(rb).compareTo(need(ra));
      });
    final total = order.fold(0.0, (a, s) => a + need(game.content.site(s.defId).resource));
    for (final site in order) {
      final room = game.maxWorkers(site.id) - game.workersAt(site.id, exceptTown: town.id);
      final share = total == 0 ? 0 : (workers * need(game.content.site(site.defId).resource) / total).ceil();
      final n = math.max(0, math.min(room, math.min(share, workers)));
      plan[site.id] = n;
    }
    var left = workers - plan.values.fold<int>(0, (a, b) => a + b);
    for (final site in order) {
      if (left <= 0) {
        break;
      }
      final room = game.maxWorkers(site.id) - game.workersAt(site.id, exceptTown: town.id) - plan[site.id]!;
      final extra = math.min(room, left);
      if (extra > 0) {
        plan[site.id] = plan[site.id]! + extra;
        left -= extra;
      }
    }
    // Lower first, then raise, so no command runs out of citizens.
    final t = game.now;
    if (scholars < town.scholars) {
      game.execute(SetScholarsCommand(t, town.id, scholars));
    }
    for (final e in plan.entries) {
      if (e.value < (town.workers[e.key] ?? 0)) {
        game.execute(SetWorkersCommand(t, town.id, e.key, e.value));
      }
    }
    for (final e in plan.entries) {
      if (e.value > (town.workers[e.key] ?? 0)) {
        game.execute(SetWorkersCommand(t, town.id, e.key, e.value));
      }
    }
    if (scholars > town.scholars) {
      game.execute(SetScholarsCommand(t, town.id, scholars));
    }
  }

  /// Puts wood into full sites so they take more workers (ECO-04). Sites
  /// grow along with the town hall; beyond that only spare wood goes in.
  void _donate(Town town, int t) {
    final wood = town.resources['wood'] ?? 0;
    final saving = (_savings(town)['wood'] ?? 0) + (_voyageReserve(town)['wood'] ?? 0);
    for (final site in game.sitesOf(town)) {
      if (site.upgradeEndsAt != null) {
        continue;
      }
      final full = game.workersAt(site.id) >= game.maxWorkers(site.id);
      if (!full) {
        continue;
      }
      final def = game.content.site(site.defId);
      if (site.level >= def.maxLevel) {
        continue;
      }
      final behind = site.level < math.max(2, town.level('town_hall'));
      final spare = behind ? wood - 0.5 * saving - 50 : wood - saving - 100;
      if (spare < 50) {
        continue;
      }
      final needed = def.woodFor(site.level + 1) - site.donated;
      final give = math.min(spare, needed).floor();
      if (give > 0) {
        _run(DonateCommand(t, town.id, site.id, give), t, 'donate $give wood to ${site.defId}');
      }
      return;
    }
  }

  int _cogs() {
    var n = 0;
    for (final town in game.state.towns.values) {
      n += town.ships['cog'] ?? 0;
    }
    for (final m in game.state.movements) {
      n += m.ships['cog'] ?? 0;
    }
    for (final town in game.state.towns.values) {
      for (final o in town.shipQueue) {
        if (o.unitId == 'cog') {
          n += o.count - o.delivered;
        }
      }
    }
    return n;
  }

  int _explorers() {
    var n = 0;
    for (final town in game.state.towns.values) {
      n += town.ships['explorer'] ?? 0;
      for (final o in town.shipQueue) {
        if (o.unitId == 'explorer') {
          n += o.count - o.delivered;
        }
      }
    }
    for (final m in game.state.movements) {
      n += m.ships['explorer'] ?? 0;
    }
    return n;
  }

  /// Charted, free island town sites, nearest to the capital first.
  List<TownSite> _islandSites() {
    final c = capital;
    final taken = {
      for (final town in game.state.towns.values) town.siteId,
      for (final m in game.state.movements)
        if (m.kind == MovementKind.settle) m.toId,
    };
    return game.map.allTownSites
        .where((s) =>
            !s.outpostOnly &&
            !taken.contains(s.id) &&
            game.map.region(s.regionId).island &&
            game.isRevealed(s.x, s.y))
        .toList()
      ..sort((a, b) => WorldMap.distance(a.x, a.y, c.x, c.y).compareTo(WorldMap.distance(b.x, b.y, c.x, c.y)));
  }

  bool _wantsSettlers() =>
      game.townCount + game.settlersUnderway < game.maxTowns &&
      !game.state.movements.any((m) => m.kind == MovementKind.settle);

  void _navy(int t) {
    final c = capital;
    if (c.level('shipyard') < 1) {
      return;
    }
    if (_cogs() == 0 && game.checkBuildShips(c, 'cog', 1) == null) {
      _run(BuildShipsCommand(t, c.id, 'cog', 1), t, 'build a cog');
    }
    if (_islandSites().isEmpty) {
      if (_explorers() == 0 && game.checkBuildShips(c, 'explorer', 1) == null) {
        _run(BuildShipsCommand(t, c.id, 'explorer', 1), t, 'build an explorer');
      }
      if ((c.ships['explorer'] ?? 0) > 0) {
        final hidden = game.map.regions.where((r) => r.island && !game.isRevealed(r.x, r.y)).toList()
          ..sort((a, b) => WorldMap.distance(a.x, a.y, c.x, c.y).compareTo(WorldMap.distance(b.x, b.y, c.x, c.y)));
        for (final island in hidden.take(5)) {
          if (_run(ExploreCommand(t, c.id, island.x, island.y), t, 'explore ${island.id}').ok) {
            break;
          }
        }
      }
    }
    if (c.level('palace') > 0 && (c.units['settlers'] ?? 0) == 0 && _wantsSettlers()) {
      final busy = c.recruitQueue.any((o) => o.unitId == 'settlers');
      if (!busy && game.checkRecruit(c, 'settlers', 1) == null) {
        _run(RecruitCommand(t, c.id, 'settlers', 1), t, 'train settlers');
      }
    }
  }

  void _settle(int t) {
    final c = capital;
    if ((c.units['settlers'] ?? 0) == 0 || game.state.gold < game.balance.foundTownGold) {
      return;
    }
    for (final site in _islandSites().take(5)) {
      final result = _run(
        SendTroopsCommand(t, c.id, site.id, const {'settlers': 1}, Mission.settle),
        t,
        'send settlers to ${site.id}',
      );
      if (result.ok || result.error == CommandError.notEnoughShips || result.error == CommandError.noPort) {
        return;
      }
    }
  }
}

/// A short report of several runs: the median day of every goal.
String summarize(List<SimResult> results) {
  final lines = <String>[];
  final speed = results.isEmpty ? 1 : results.first.speed;
  lines.add('${results.length} worlds at speed $speed, seeds ${results.map((r) => r.seed).join(', ')}');
  for (final goal in Goal.values) {
    final days = [
      for (final r in results)
        if (r.days(goal) != null) r.days(goal)!,
    ]..sort();
    final reached = '${days.length}/${results.length}';
    final median = days.isEmpty ? '-' : days[days.length ~/ 2].toStringAsFixed(2);
    final range = days.isEmpty ? '' : ' (${days.first.toStringAsFixed(2)}–${days.last.toStringAsFixed(2)})';
    lines.add('${goal.name.padRight(14)} day $median$range, reached $reached');
  }
  return lines.join('\n');
}
