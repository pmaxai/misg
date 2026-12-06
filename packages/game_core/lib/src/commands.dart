import 'json.dart';

/// Why a command was refused.
enum CommandError {
  unknownTown,
  unknownBuilding,
  maxLevel,
  requirementsMissing,
  notEnoughResources,
  queueFull,
  nothingToCancel,
  unknownSite,
  siteNotInRegion,
  tooManyWorkers,
  notEnoughCitizens,
  tooManyScholars,
  siteBusy,
  unknownTech,
  alreadyResearched,
  notEnoughResearch,
  unknownUnit,
  invalidCount,
  unknownTarget,
  unreachable,
  noUnits,
  notEnoughUnits,
  scoutsOnly,
  unknownMovement,
  recallTooLate,
  invalidName,
  townLimit,
  notEnoughGold,
  notHere,
  wrongMission,
  siteTaken,
  unexplored,
  noPort,
  notEnoughShips,
  unknownShip,
  sameTown,
  storageFull,
  routeLimit,
  unknownRoute,
  tooMuch,
}

/// The result of running a command.
class CommandResult {
  const CommandResult.ok()
      : error = null,
        detail = '';

  const CommandResult.fail(CommandError this.error, [this.detail = '']);

  final CommandError? error;
  final String detail;

  bool get ok => error == null;

  @override
  String toString() => ok ? 'ok' : '${error!.name}${detail.isEmpty ? '' : ': $detail'}';
}

/// A player action. Every action is a serializable command so that it can be
/// logged, replayed and later sent to a server (TEC-04).
sealed class Command {
  const Command(this.time);

  /// Parses a command written by [toJson].
  factory Command.fromJson(Map<String, Object?> json) {
    final r = JsonReader(json, 'command');
    final time = r.integer('time');
    return switch (r.string('type')) {
      'build' => BuildCommand(time, r.string('town'), r.string('building')),
      'cancelBuild' => CancelBuildCommand(time, r.string('town')),
      'workers' => SetWorkersCommand(time, r.string('town'), r.string('site'), r.integer('workers')),
      'scholars' => SetScholarsCommand(time, r.string('town'), r.integer('scholars')),
      'donate' => DonateCommand(time, r.string('town'), r.string('site'), r.integer('wood')),
      'research' => ResearchCommand(time, r.string('tech')),
      'recruit' => RecruitCommand(time, r.string('town'), r.string('unit'), r.integer('count')),
      'send' => SendTroopsCommand(
          time,
          r.string('town'),
          r.string('target'),
          r.intMap('units'),
          Mission.values.byName(r.string('mission')),
        ),
      'recall' => RecallCommand(time, r.string('movement')),
      'rename' => RenameTownCommand(time, r.string('town'), r.string('name')),
      'readReports' => MarkReportsReadCommand(time),
      'buildShips' => BuildShipsCommand(time, r.string('town'), r.string('ship'), r.integer('count')),
      'explore' => ExploreCommand(time, r.string('town'), r.integer('x'), r.integer('y')),
      'sendGoods' => SendGoodsCommand(time, r.string('town'), r.string('to'), r.intMap('goods'), r.intMap('escort')),
      'createRoute' => CreateTradeRouteCommand(time, r.string('town'), r.string('to'), r.intMap('goods'),
          r.integer('minutes'), r.intMap('escort')),
      'deleteRoute' => DeleteTradeRouteCommand(time, r.string('route')),
      'market' => MarketTradeCommand(time, r.string('town'), r.string('resource'), r.integer('amount')),
      'reveal' => DebugRevealCommand(time),
      'grant' => DebugGrantCommand(time, r.string('town'), r.numberMap('resources'), r.optNumber('gold', 0),
          r.optNumber('research', 0)),
      final other => throw FormatError('unknown command type "$other"'),
    };
  }

  /// When the command was given, in milliseconds since the epoch.
  final int time;

  String get type;

  Map<String, Object?> get payload;

  /// The same command at another time.
  Command at(int time);

  Map<String, Object?> toJson() => {'type': type, 'time': time, ...payload};
}

/// Raise a building by one level (ECO-07).
final class BuildCommand extends Command {
  const BuildCommand(super.time, this.townId, this.buildingId);

  final String townId;
  final String buildingId;

  @override
  String get type => 'build';

  @override
  Map<String, Object?> get payload => {'town': townId, 'building': buildingId};

  @override
  Command at(int time) => BuildCommand(time, townId, buildingId);
}

/// Cancel the building in progress and get its cost back.
final class CancelBuildCommand extends Command {
  const CancelBuildCommand(super.time, this.townId);

  final String townId;

  @override
  String get type => 'cancelBuild';

  @override
  Map<String, Object?> get payload => {'town': townId};

  @override
  Command at(int time) => CancelBuildCommand(time, townId);
}

/// Set the number of workers a town sends to a resource site (ECO-02).
final class SetWorkersCommand extends Command {
  const SetWorkersCommand(super.time, this.townId, this.siteId, this.workers);

  final String townId;
  final String siteId;
  final int workers;

  @override
  String get type => 'workers';

  @override
  Map<String, Object?> get payload => {'town': townId, 'site': siteId, 'workers': workers};

  @override
  Command at(int time) => SetWorkersCommand(time, townId, siteId, workers);
}

/// Set the number of scholars in a town's academy (ECO-02).
final class SetScholarsCommand extends Command {
  const SetScholarsCommand(super.time, this.townId, this.scholars);

  final String townId;
  final int scholars;

  @override
  String get type => 'scholars';

  @override
  Map<String, Object?> get payload => {'town': townId, 'scholars': scholars};

  @override
  Command at(int time) => SetScholarsCommand(time, townId, scholars);
}

/// Donate wood to upgrade a shared resource site (ECO-04).
final class DonateCommand extends Command {
  const DonateCommand(super.time, this.townId, this.siteId, this.wood);

  final String townId;
  final String siteId;
  final int wood;

  @override
  String get type => 'donate';

  @override
  Map<String, Object?> get payload => {'town': townId, 'site': siteId, 'wood': wood};

  @override
  Command at(int time) => DonateCommand(time, townId, siteId, wood);
}

/// Research a technology with research points (ECO-08).
final class ResearchCommand extends Command {
  const ResearchCommand(super.time, this.techId);

  final String techId;

  @override
  String get type => 'research';

  @override
  Map<String, Object?> get payload => {'tech': techId};

  @override
  Command at(int time) => ResearchCommand(time, techId);
}

/// Train units in the barracks (MIL-01).
final class RecruitCommand extends Command {
  const RecruitCommand(super.time, this.townId, this.unitId, this.count);

  final String townId;
  final String unitId;
  final int count;

  @override
  String get type => 'recruit';

  @override
  Map<String, Object?> get payload => {'town': townId, 'unit': unitId, 'count': count};

  @override
  Command at(int time) => RecruitCommand(time, townId, unitId, count);
}

/// What troops sent out should do (MIL-04, ECO-09).
enum Mission { raid, scout, settle }

/// Send troops from a town to a target.
final class SendTroopsCommand extends Command {
  const SendTroopsCommand(super.time, this.townId, this.targetId, this.units, this.mission);

  final String townId;
  final String targetId;
  final Map<String, int> units;
  final Mission mission;

  @override
  String get type => 'send';

  @override
  Map<String, Object?> get payload => {
        'town': townId,
        'target': targetId,
        'units': numbersToJson(units),
        'mission': mission.name,
      };

  @override
  Command at(int time) => SendTroopsCommand(time, townId, targetId, units, mission);
}

/// Build ships at the town's shipyard (SEA-02).
final class BuildShipsCommand extends Command {
  const BuildShipsCommand(super.time, this.townId, this.shipId, this.count);

  final String townId;
  final String shipId;
  final int count;

  @override
  String get type => 'buildShips';

  @override
  Map<String, Object?> get payload => {'town': townId, 'ship': shipId, 'count': count};

  @override
  Command at(int time) => BuildShipsCommand(time, townId, shipId, count);
}

/// Chart the fog toward tile (x, y): a scout over land, or an explorer by sea (SEA-03, MAP-06).
final class ExploreCommand extends Command {
  const ExploreCommand(super.time, this.townId, this.x, this.y);

  final String townId;
  final int x;
  final int y;

  @override
  String get type => 'explore';

  @override
  Map<String, Object?> get payload => {'town': townId, 'x': x, 'y': y};

  @override
  Command at(int time) => ExploreCommand(time, townId, x, y);
}

/// Move goods to another of the player's towns, overland or by cog, with
/// troops on board to fight off pirates (SEA-07).
final class SendGoodsCommand extends Command {
  const SendGoodsCommand(super.time, this.townId, this.toTownId, this.goods, [this.escort = const {}]);

  final String townId;
  final String toTownId;
  final Map<String, int> goods;
  final Map<String, int> escort;

  @override
  String get type => 'sendGoods';

  @override
  Map<String, Object?> get payload => {
        'town': townId,
        'to': toTownId,
        'goods': numbersToJson(goods),
        if (escort.isNotEmpty) 'escort': numbersToJson(escort),
      };

  @override
  Command at(int time) => SendGoodsCommand(time, townId, toTownId, goods, escort);
}

/// Set up a trade route that ships goods every [minutes] (SEA-06).
final class CreateTradeRouteCommand extends Command {
  const CreateTradeRouteCommand(super.time, this.townId, this.toTownId, this.goods, this.minutes,
      [this.escort = const {}]);

  final String townId;
  final String toTownId;
  final Map<String, int> goods;
  final int minutes;
  final Map<String, int> escort;

  @override
  String get type => 'createRoute';

  @override
  Map<String, Object?> get payload => {
        'town': townId,
        'to': toTownId,
        'goods': numbersToJson(goods),
        'minutes': minutes,
        if (escort.isNotEmpty) 'escort': numbersToJson(escort),
      };

  @override
  Command at(int time) => CreateTradeRouteCommand(time, townId, toTownId, goods, minutes, escort);
}

/// Stop a trade route.
final class DeleteTradeRouteCommand extends Command {
  const DeleteTradeRouteCommand(super.time, this.routeId);

  final String routeId;

  @override
  String get type => 'deleteRoute';

  @override
  Map<String, Object?> get payload => {'route': routeId};

  @override
  Command at(int time) => DeleteTradeRouteCommand(time, routeId);
}

/// Buy ([amount] above zero) or sell (below zero) at the town's market (SEA-08).
final class MarketTradeCommand extends Command {
  const MarketTradeCommand(super.time, this.townId, this.resource, this.amount);

  final String townId;
  final String resource;
  final int amount;

  @override
  String get type => 'market';

  @override
  Map<String, Object?> get payload => {'town': townId, 'resource': resource, 'amount': amount};

  @override
  Command at(int time) => MarketTradeCommand(time, townId, resource, amount);
}

/// Developer tool: lift the fog everywhere.
final class DebugRevealCommand extends Command {
  const DebugRevealCommand(super.time);

  @override
  String get type => 'reveal';

  @override
  Map<String, Object?> get payload => const {};

  @override
  Command at(int time) => DebugRevealCommand(time);
}

/// Call troops back during the first part of their trip (MIL-05).
final class RecallCommand extends Command {
  const RecallCommand(super.time, this.movementId);

  final String movementId;

  @override
  String get type => 'recall';

  @override
  Map<String, Object?> get payload => {'movement': movementId};

  @override
  Command at(int time) => RecallCommand(time, movementId);
}

/// Rename a town.
final class RenameTownCommand extends Command {
  const RenameTownCommand(super.time, this.townId, this.name);

  final String townId;
  final String name;

  @override
  String get type => 'rename';

  @override
  Map<String, Object?> get payload => {'town': townId, 'name': name};

  @override
  Command at(int time) => RenameTownCommand(time, townId, name);
}

/// Mark every report as read.
final class MarkReportsReadCommand extends Command {
  const MarkReportsReadCommand(super.time);

  @override
  String get type => 'readReports';

  @override
  Map<String, Object?> get payload => const {};

  @override
  Command at(int time) => MarkReportsReadCommand(time);
}

/// Development tool: add resources, gold or research points (OFF-09).
final class DebugGrantCommand extends Command {
  const DebugGrantCommand(super.time, this.townId, this.resources, [this.gold = 0, this.research = 0]);

  final String townId;
  final Map<String, double> resources;
  final double gold;
  final double research;

  @override
  String get type => 'grant';

  @override
  Map<String, Object?> get payload => {
        'town': townId,
        'resources': numbersToJson(resources),
        if (gold != 0) 'gold': gold,
        if (research != 0) 'research': research,
      };

  @override
  Command at(int time) => DebugGrantCommand(time, townId, resources, gold, research);
}
