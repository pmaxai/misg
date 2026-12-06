import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:material_ui/material_ui.dart';

import '../game/art.dart';
import '../game/game_controller.dart';
import '../game/game_scope.dart';
import '../l10n/app_localizations.dart';
import 'shell.dart';
import 'world_list.dart';

/// Root widget of Spear & Sail.
class SpearAndSailApp extends StatelessWidget {
  const SpearAndSailApp({super.key, required this.controller, required this.art});

  final GameController controller;
  final ArtCatalog art;

  static ThemeData theme(Brightness brightness) => ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF8B5A2B), brightness: brightness),
      );

  @override
  Widget build(BuildContext context) {
    return GameScope(
      controller: controller,
      art: art,
      child: MaterialApp(
        onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
        debugShowCheckedModeBanner: false,
        theme: theme(Brightness.light),
        darkTheme: theme(Brightness.dark),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: const RootScreen(),
      ),
    );
  }
}

/// Shows the open world, or the world list when none is open.
class RootScreen extends StatelessWidget {
  const RootScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = GameScope.of(context);
    if (!controller.started) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (controller.hasWorld) {
      return GameShell(key: ValueKey(controller.worldId));
    }
    return const WorldListScreen();
  }
}
