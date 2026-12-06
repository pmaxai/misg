import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_content/game_content.dart';
import 'package:game_core/game_core.dart';
import 'package:material_ui/material_ui.dart' show Icons, NavigationRail;
import 'package:misg/game/art.dart';
import 'package:misg/game/game_controller.dart';
import 'package:misg/services/services.dart';
import 'package:misg/ui/app.dart';
import 'package:misg/ui/army_tab.dart';
import 'package:misg/ui/more_tab.dart';
import 'package:misg/ui/side_panel.dart';
import 'package:misg/ui/town_tab.dart';

void main() {
  final content = GameContent.parse(contentFiles, version: contentVersion);
  final art = ArtCatalog.fromJson(File('assets/art/manifest.json').readAsStringSync());

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  testWidgets('a player can found a world and look around every tab', (tester) async {
    await tester.binding.setSurfaceSize(const Size(375, 667));
    final clock = GameClock(source: () => 1700000000000);
    final controller = GameController(content: content, services: Services.inMemory(clock: clock));
    await tester.pumpWidget(SpearAndSailApp(controller: controller, art: art));
    await tester.runAsync(controller.start);
    await settle(tester);

    expect(find.text('Your worlds'), findsOneWidget);
    expect(find.text('Found your first village to begin.'), findsOneWidget);

    await tester.runAsync(() => controller.createWorld(name: 'Test realm', speed: 1, sizeId: 'small', seed: 7));
    await settle(tester);

    expect(find.text('Capital'), findsWidgets);
    expect(find.text('First steps'), findsOneWidget);
    expect(find.text('Send workers to the forest'), findsOneWidget);
    await tester.drag(
      find.descendant(of: find.byType(TownTab), matching: find.byType(Scrollable)).first,
      const Offset(0, -300),
    );
    await settle(tester);
    expect(find.text('Construction'), findsOneWidget);
    expect(find.text('Nothing is being built.'), findsOneWidget);

    await tester.tap(find.text('Map'));
    await settle(tester);
    expect(find.byTooltip('My town'), findsOneWidget);
    await tester.tap(find.byTooltip('My town'));
    await settle(tester);

    await tester.tap(find.text('Army'));
    await settle(tester);
    expect(find.text('Troops at home'), findsOneWidget);
    expect(find.text('Spearman'), findsOneWidget);

    await tester.tap(find.text('Research'));
    await settle(tester);
    expect(find.text('Economy'), findsOneWidget);
    expect(find.text('Tools'), findsOneWidget);

    await tester.tap(find.text('More'));
    await settle(tester);
    expect(find.text('Test realm'), findsOneWidget);
    expect(find.text('Notifications'), findsOneWidget);
    await tester.drag(
      find.descendant(of: find.byType(MoreTab), matching: find.byType(Scrollable)).first,
      const Offset(0, -500),
    );
    await settle(tester);
    expect(find.text('Developer tools'), findsOneWidget);

    controller.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('the fleet, the shipyard and the goods sheet', (tester) async {
    await tester.binding.setSurfaceSize(const Size(375, 667));
    final clock = GameClock(source: () => 1700000000000);
    final controller = GameController(content: content, services: Services.inMemory(clock: clock));
    await tester.pumpWidget(SpearAndSailApp(controller: controller, art: art));
    await tester.runAsync(controller.start);
    await tester.runAsync(() => controller.createWorld(name: 'Sea realm', speed: 1, sizeId: 'small', seed: 7));
    await settle(tester);

    final game = controller.live;
    final capital = game.state.towns.values.first;
    capital.buildings
      ..['town_hall'] = 6
      ..['port'] = 1
      ..['shipyard'] = 1;
    capital.ships['cog'] = 2;
    final site = game.map.allTownSites.firstWhere(
        (s) => !s.outpostOnly && s.id != capital.siteId && !game.map.region(s.regionId).island);
    game.state.towns['t9'] = Town(
      id: 't9',
      name: 'Harbourside',
      siteId: site.id,
      regionId: site.regionId,
      x: site.x,
      y: site.y,
      citizens: 20,
      buildings: {'town_hall': 1},
    );
    controller.run(DebugRevealCommand.new);
    controller.run((t) => DebugGrantCommand(t, capital.id, {'wood': 2000, 'stone': 2000, 'iron': 2000}, 2000, 0));
    await settle(tester);

    await tester.tap(find.text('Army'));
    await settle(tester);
    final list = find.descendant(of: find.byType(ArmyTab), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.text('Fleet'), 300, scrollable: list);
    await settle(tester);
    expect(find.text('Fleet'), findsOneWidget);
    expect(find.text('Cog'), findsWidgets);
    expect(find.text('Explorer'), findsWidgets);
    expect(find.text('In port: Cog × 2'), findsOneWidget);
    await tester.tap(find.text('Send goods'));
    await settle(tester);
    expect(find.text('Send goods to Harbourside'), findsOneWidget);

    controller.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('the market and trade routes', (tester) async {
    await tester.binding.setSurfaceSize(const Size(375, 667));
    final clock = GameClock(source: () => 1700000000000);
    final controller = GameController(content: content, services: Services.inMemory(clock: clock));
    await tester.pumpWidget(SpearAndSailApp(controller: controller, art: art));
    await tester.runAsync(controller.start);
    await tester.runAsync(() => controller.createWorld(name: 'Trade realm', speed: 1, sizeId: 'small', seed: 7));
    await settle(tester);

    final game = controller.live;
    final capital = game.state.towns.values.first;
    capital.buildings
      ..['town_hall'] = 6
      ..['market'] = 1;
    final site = game.map.allTownSites.firstWhere(
        (s) => !s.outpostOnly && s.id != capital.siteId && !game.map.region(s.regionId).island);
    game.state.towns['t9'] = Town(
      id: 't9',
      name: 'Riverside',
      siteId: site.id,
      regionId: site.regionId,
      x: site.x,
      y: site.y,
      citizens: 20,
      buildings: {'town_hall': 1},
    );
    controller.run((t) => DebugGrantCommand(t, capital.id, {}, 2000, 0));
    await settle(tester);

    final list = find.descendant(of: find.byType(TownTab), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.text('Sell'), 300, scrollable: list);
    await settle(tester);
    expect(find.text('Market'), findsWidgets);
    await tester.tap(find.text('Sell'));
    await settle(tester);
    expect(find.text('Traded 100 Wood.'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('New trade route'), 300, scrollable: list);
    await settle(tester);
    await tester.tap(find.text('New trade route'));
    await settle(tester);
    expect(find.text('Set up route'), findsOneWidget);

    controller.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('iPad gets a rail and a side panel with towns and timers', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1180, 820));
    final clock = GameClock(source: () => 1700000000000);
    final controller = GameController(content: content, services: Services.inMemory(clock: clock));
    await tester.pumpWidget(SpearAndSailApp(controller: controller, art: art));
    await tester.runAsync(controller.start);
    await tester.runAsync(() => controller.createWorld(name: 'Wide realm', speed: 1, sizeId: 'small', seed: 7));
    await settle(tester);
    controller.run((t) => BuildCommand(t, controller.town.id, 'town_hall'));
    await settle(tester);

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(SidePanel), findsOneWidget);
    expect(find.descendant(of: find.byType(SidePanel), matching: find.text('Capital')), findsOneWidget);
    expect(find.descendant(of: find.byType(SidePanel), matching: find.byIcon(Icons.construction)), findsWidgets);
    await tester.tap(find.text('Map'));
    await settle(tester);
    expect(find.byTooltip('My town'), findsOneWidget);

    await tester.binding.setSurfaceSize(const Size(820, 1180));
    await settle(tester);
    expect(find.byType(SidePanel), findsOneWidget);

    controller.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.binding.setSurfaceSize(null);
  });
}
