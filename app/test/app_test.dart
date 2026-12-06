import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_content/game_content.dart';
import 'package:game_core/game_core.dart';
import 'package:misg/game/art.dart';
import 'package:misg/game/game_controller.dart';
import 'package:misg/services/services.dart';
import 'package:misg/ui/app.dart';
import 'package:misg/ui/more_tab.dart';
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
}
