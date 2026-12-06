import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:game_content/game_content.dart';
import 'package:game_core/game_core.dart';

import 'game/art.dart';
import 'game/game_controller.dart';
import 'services/services.dart';
import 'ui/app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final content = GameContent.parse(contentFiles, version: contentVersion);
  final art = ArtCatalog.fromJson(await rootBundle.loadString('assets/art/manifest.json'));
  final services = Services(
    saves: await FileSaveStore.open(),
    settingsStore: await FileSettingsStore.open(),
    notifications: LocalNotificationService(),
  );
  final controller = GameController(content: content, services: services);
  runApp(SpearAndSailApp(controller: controller, art: art));
  await controller.start();
}
