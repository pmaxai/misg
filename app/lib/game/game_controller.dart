import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:game_core/game_core.dart';

import '../services/services.dart';

/// What changed while the player was away (LOOP-01).
class AwaySummary {
  const AwaySummary({required this.buildings, required this.units, required this.newReports});

  /// Building id and its new level, per town.
  final List<({String townId, String buildingId, int level})> buildings;

  /// Units finished per unit id.
  final Map<String, int> units;
  final int newReports;

  bool get isEmpty => buildings.isEmpty && units.isEmpty && newReports == 0;
}

class _Snapshot {
  _Snapshot(Game game)
      : time = game.now,
        levels = {for (final t in game.state.towns.values) t.id: Map.of(t.buildings)},
        units = {
          for (final t in game.state.towns.values)
            for (final e in t.units.entries) e.key: e.value,
        },
        reportIds = {for (final r in game.state.reports) r.id};

  final int time;
  final Map<String, Map<String, int>> levels;
  final Map<String, int> units;
  final Set<String> reportIds;

  AwaySummary compare(Game game) {
    final buildings = <({String townId, String buildingId, int level})>[];
    for (final town in game.state.towns.values) {
      for (final e in town.buildings.entries) {
        if (e.value > (levels[town.id]?[e.key] ?? 0)) {
          buildings.add((townId: town.id, buildingId: e.key, level: e.value));
        }
      }
    }
    final now = <String, int>{};
    for (final town in game.state.towns.values) {
      for (final e in town.units.entries) {
        now[e.key] = (now[e.key] ?? 0) + e.value;
      }
    }
    final trained = <String, int>{
      for (final e in now.entries)
        if (e.value > (units[e.key] ?? 0)) e.key: e.value - (units[e.key] ?? 0),
    };
    final fresh = game.state.reports.where((r) => !reportIds.contains(r.id)).length;
    return AwaySummary(buildings: buildings, units: trained, newReports: fresh);
  }
}

/// Describes an upcoming event as notification title and body, or null to skip it.
typedef EventDescriber = ({String title, String body})? Function(UpcomingEvent event, Game view);

/// Owns the live world, advances its clock, runs commands, saves and schedules
/// notifications. The UI listens to it and reads [view], a copy of the world at
/// the current moment.
class GameController extends ChangeNotifier with WidgetsBindingObserver {
  GameController({required this.content, required this.services});

  /// Worlds a player can have at once (WLD-04).
  static const int maxWorlds = 3;

  /// Absences shorter than this get no summary.
  static const int awayThresholdMs = 10 * 60000;

  final GameContent content;
  final Services services;

  Settings settings = Settings();
  List<SaveSummary> worlds = const [];
  bool started = false;
  String? worldId;
  String? selectedTownId;
  String? lastError;

  /// Set by the UI so notifications use the player's language.
  EventDescriber? describeEvent;

  /// Shown once by the UI, then cleared.
  AwaySummary? pendingAway;

  Game? _live;
  Game? _view;
  Timer? _ticker;
  int _lastSaveAt = 0;
  bool _dirty = false;
  bool _saving = false;
  _Snapshot? _pausedSnapshot;

  bool get hasWorld => _live != null;

  /// The live world. Only the controller changes it.
  Game get live => _live!;

  /// The world as it is right now, for reading.
  Game get view => _view!;

  Town get town {
    final towns = view.state.towns;
    return towns[selectedTownId] ?? towns.values.first;
  }

  int now() => services.clock.now();

  /// Loads settings and the world list, then reopens the last world.
  Future<void> start() async {
    settings = await services.settingsStore.load();
    try {
      await services.notifications.init();
    } on Object {
      // Notifications are optional; the game works without them.
    }
    WidgetsBinding.instance.addObserver(this);
    await refreshWorlds();
    final last = settings.lastWorldId;
    if (last != null && worlds.any((w) => w.id == last)) {
      await openWorld(last);
    }
    started = true;
    notifyListeners();
  }

  Future<void> refreshWorlds() async {
    worlds = await services.saves.list();
    notifyListeners();
  }

  bool get canCreateWorld => worlds.length < maxWorlds;

  /// Founds a new world and opens it (WLD-01).
  Future<void> createWorld({
    required String name,
    required int speed,
    String sizeId = 'medium',
    int? seed,
    String townName = 'Capital',
  }) async {
    final t = now();
    final game = Game.create(
      content: content,
      name: name,
      seed: seed ?? math.Random().nextInt(1 << 31),
      speed: speed,
      now: t,
      sizeId: sizeId,
      townName: townName,
    );
    _attach('w$t', game);
    await save();
    await refreshWorlds();
    unawaited(services.notifications.requestPermission().catchError((Object _) => false));
  }

  Future<bool> openWorld(String id) async {
    final text = await services.saves.read(id);
    if (text == null) {
      lastError = 'missing';
      notifyListeners();
      return false;
    }
    try {
      final game = SaveFile.decode(content, text);
      final snapshot = _Snapshot(game);
      _attach(id, game);
      _summariseSince(snapshot);
      return true;
    } on Object catch (error) {
      lastError = error.toString();
      notifyListeners();
      return false;
    }
  }

  void _attach(String id, Game game) {
    worldId = id;
    _live = game;
    selectedTownId = game.state.towns.keys.first;
    settings.lastWorldId = id;
    unawaited(services.settingsStore.save(settings));
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => tick());
    tick();
  }

  /// Saves and leaves the current world.
  Future<void> closeWorld() async {
    await save();
    _ticker?.cancel();
    _ticker = null;
    _live = null;
    _view = null;
    worldId = null;
    settings.lastWorldId = null;
    notifyListeners();
    await services.settingsStore.save(settings);
    await refreshWorlds();
  }

  Future<void> deleteWorld(String id) async {
    if (id == worldId) {
      _ticker?.cancel();
      _ticker = null;
      _live = null;
      _view = null;
      worldId = null;
      settings.lastWorldId = null;
      notifyListeners();
      await services.settingsStore.save(settings);
    }
    await services.saves.delete(id);
    await refreshWorlds();
  }

  /// Moves the world to now and refreshes the view.
  void tick() {
    final game = _live;
    if (game == null) {
      return;
    }
    final t = now();
    game.settleTo(t);
    _view = game.viewAt(t);
    notifyListeners();
    if (_dirty || t - _lastSaveAt >= 60000) {
      unawaited(save());
    }
  }

  /// Runs a command at the current time.
  CommandResult run(Command Function(int now) make) {
    final game = _live;
    if (game == null) {
      return const CommandResult.fail(CommandError.unknownTown);
    }
    final result = game.execute(make(now()));
    _dirty = true;
    tick();
    if (result.ok) {
      unawaited(scheduleNotifications());
    }
    return result;
  }

  void selectTown(String id) {
    selectedTownId = id;
    notifyListeners();
  }

  /// Writes the world to storage (OFF-04).
  Future<void> save() async {
    final game = _live;
    final id = worldId;
    if (game == null || id == null || _saving) {
      return;
    }
    _saving = true;
    _dirty = false;
    _lastSaveAt = now();
    try {
      await services.saves.write(id, SaveFile.encode(game, savedAt: _lastSaveAt));
    } on Object catch (error) {
      lastError = error.toString();
      _dirty = true;
    } finally {
      _saving = false;
    }
  }

  Future<void> updateSettings(void Function(Settings settings) change) async {
    change(settings);
    notifyListeners();
    await services.settingsStore.save(settings);
    await scheduleNotifications();
  }

  /// Developer time warp (OFF-09).
  void warp(Duration by) {
    if (!services.devTools) {
      return;
    }
    services.clock.offsetMs += by.inMilliseconds;
    _dirty = true;
    tick();
  }

  static NotifyCategory categoryOf(UpcomingKind kind) => switch (kind) {
        UpcomingKind.buildingDone => NotifyCategory.buildings,
        UpcomingKind.unitsDone || UpcomingKind.shipsDone => NotifyCategory.units,
        UpcomingKind.troopsArrive ||
        UpcomingKind.troopsHome ||
        UpcomingKind.expeditionArrive ||
        UpcomingKind.goodsArrive =>
          NotifyCategory.troops,
        UpcomingKind.attackIncoming => NotifyCategory.attacks,
        UpcomingKind.storageAlmostFull => NotifyCategory.storage,
      };

  /// Replaces scheduled notifications with the world's upcoming events (PRG-08).
  Future<void> scheduleNotifications() async {
    final describe = describeEvent;
    if (_view == null || describe == null) {
      return;
    }
    final offset = services.clock.offsetMs;
    final planned = <PlannedNotification>[];
    for (final event in view.upcomingEvents()) {
      if (!settings.enabled(categoryOf(event.kind))) {
        continue;
      }
      final text = describe(event, view);
      if (text == null) {
        continue;
      }
      planned.add(PlannedNotification(
        id: Object.hash(event.kind, event.time, event.townId, event.subject) & 0x7FFFFFFF,
        at: DateTime.fromMillisecondsSinceEpoch(event.time - offset),
        title: text.title,
        body: text.body,
      ));
    }
    try {
      await services.notifications.replaceAll(planned);
    } on Object {
      // Scheduling can fail when permission is missing; the game carries on.
    }
  }

  void _summariseSince(_Snapshot snapshot) {
    if (now() - snapshot.time < awayThresholdMs) {
      return;
    }
    final summary = snapshot.compare(view);
    if (!summary.isEmpty) {
      pendingAway = summary;
    }
  }

  AwaySummary? takeAwaySummary() {
    final summary = pendingAway;
    pendingAway = null;
    return summary;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!hasWorld) {
      return;
    }
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        _pausedSnapshot ??= _Snapshot(view);
        unawaited(save());
        unawaited(scheduleNotifications());
      case AppLifecycleState.resumed:
        tick();
        final snapshot = _pausedSnapshot;
        _pausedSnapshot = null;
        if (snapshot != null) {
          _summariseSince(snapshot);
          notifyListeners();
        }
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
