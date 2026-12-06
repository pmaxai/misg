import 'package:flutter_test/flutter_test.dart';
import 'package:game_content/game_content.dart';
import 'package:game_core/game_core.dart';
import 'package:misg/game/game_controller.dart';
import 'package:misg/services/services.dart';

class RecordingNotifications implements NotificationService {
  List<PlannedNotification> last = const [];

  @override
  Future<void> init() async {}

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<void> replaceAll(List<PlannedNotification> planned) async => last = planned;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final content = GameContent.parse(contentFiles, version: contentVersion);
  const t0 = 1700000000000;

  late GameClock clock;
  late Services services;
  late RecordingNotifications notifications;
  late GameController controller;

  setUp(() {
    clock = GameClock(source: () => t0);
    notifications = RecordingNotifications();
    services = Services(
      saves: MemorySaveStore(),
      settingsStore: MemorySettingsStore(),
      notifications: notifications,
      clock: clock,
      devTools: true,
    );
    controller = GameController(content: content, services: services);
  });

  tearDown(() => controller.dispose());

  test('founding a world saves it and opens it', () async {
    await controller.start();
    expect(controller.hasWorld, isFalse);
    await controller.createWorld(name: 'One', speed: 2, sizeId: 'small', seed: 1);
    expect(controller.hasWorld, isTrue);
    expect(controller.worlds, hasLength(1));
    expect(controller.worlds.single.speed, 2);
    expect(controller.town.name, 'Capital');
    expect(controller.settings.lastWorldId, controller.worldId);
  });

  test('commands change the world and errors come back', () async {
    await controller.start();
    await controller.createWorld(name: 'Two', speed: 1, sizeId: 'small', seed: 2);
    final ok = controller.run((t) => BuildCommand(t, controller.town.id, 'town_hall'));
    expect(ok.ok, isTrue);
    expect(controller.town.buildQueue, hasLength(1));
    final refused = controller.run((t) => BuildCommand(t, controller.town.id, 'warehouse'));
    expect(refused.error, CommandError.queueFull);
  });

  test('the time warp moves the world forward', () async {
    await controller.start();
    await controller.createWorld(name: 'Three', speed: 1, sizeId: 'small', seed: 3);
    controller.run((t) => BuildCommand(t, controller.town.id, 'town_hall'));
    controller.warp(const Duration(hours: 1));
    expect(controller.view.now, t0 + 3600000);
    expect(controller.town.level('town_hall'), 2);
  });

  test('a saved world reopens with a summary of what happened', () async {
    await controller.start();
    await controller.createWorld(name: 'Four', speed: 1, sizeId: 'small', seed: 4);
    final id = controller.worldId!;
    controller.run((t) => BuildCommand(t, controller.town.id, 'town_hall'));
    await controller.save();
    await controller.closeWorld();
    expect(controller.hasWorld, isFalse);

    clock.offsetMs = 2 * 3600000;
    expect(await controller.openWorld(id), isTrue);
    expect(controller.town.level('town_hall'), 2);
    final away = controller.takeAwaySummary();
    expect(away, isNotNull);
    expect(away!.buildings.single.buildingId, 'town_hall');
    expect(controller.takeAwaySummary(), isNull);
  });

  test('notifications follow upcoming events and settings', () async {
    await controller.start();
    await controller.createWorld(name: 'Five', speed: 1, sizeId: 'small', seed: 5);
    controller.describeEvent = (event, view) => (title: 'T', body: event.kind.name);
    controller.run((t) => BuildCommand(t, controller.town.id, 'town_hall'));
    await controller.scheduleNotifications();
    expect(notifications.last.map((n) => n.body), contains('buildingDone'));
    await controller.updateSettings((s) => s.disabled.add(NotifyCategory.buildings));
    expect(notifications.last.map((n) => n.body), isNot(contains('buildingDone')));
    expect(GameController.categoryOf(UpcomingKind.attackIncoming), NotifyCategory.attacks);
  });

  test('worlds can be deleted and are limited to three', () async {
    await controller.start();
    for (var i = 0; i < 3; i++) {
      await controller.createWorld(name: 'W$i', speed: 1, sizeId: 'small', seed: i);
      clock.offsetMs += 1000;
    }
    expect(controller.worlds, hasLength(3));
    expect(controller.canCreateWorld, isFalse);
    await controller.deleteWorld(controller.worldId!);
    expect(controller.hasWorld, isFalse);
    expect(controller.worlds, hasLength(2));
    expect(await controller.openWorld('missing'), isFalse);
  });
}
