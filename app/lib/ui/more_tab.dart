import 'package:game_core/game_core.dart';
import 'package:material_ui/material_ui.dart';

import '../game/game_scope.dart';
import '../services/services.dart';
import 'common.dart';

/// World settings, notification choices and developer tools.
class MoreTab extends StatelessWidget {
  const MoreTab({super.key});

  static const String version = '0.1.0';

  @override
  Widget build(BuildContext context) {
    final controller = GameScope.of(context);
    final game = controller.view;
    final l10n = context.l10n;
    final state = game.state;
    final day = 1 + (game.now - state.createdAt) * state.speed ~/ msPerHour ~/ 24;
    final sizeName = switch (state.sizeId) {
      'small' => l10n.sizeSmall,
      'large' => l10n.sizeLarge,
      _ => l10n.sizeMedium,
    };

    Widget toggle(NotifyCategory category, String label) => SwitchListTile(
          title: Text(label),
          value: controller.settings.enabled(category),
          onChanged: (on) => controller.updateSettings(
            (s) => on ? s.disabled.remove(category) : s.disabled.add(category),
          ),
        );

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Section(
          title: l10n.worldSection,
          children: [
            Text(state.name, style: Theme.of(context).textTheme.titleMedium),
            Text(l10n.worldSummary('${state.speed}', sizeName, '$day')),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.swap_horiz),
                  onPressed: controller.closeWorld,
                  label: Text(l10n.switchWorld),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => confirmDeleteWorld(context, controller.worldId!, state.name),
                  label: Text(l10n.deleteWorld),
                ),
              ],
            ),
          ],
        ),
        Section(
          title: l10n.notificationsSection,
          children: [
            toggle(NotifyCategory.buildings, l10n.notifyBuildings),
            toggle(NotifyCategory.units, l10n.notifyUnits),
            toggle(NotifyCategory.troops, l10n.notifyTroops),
            toggle(NotifyCategory.attacks, l10n.notifyAttacks),
            toggle(NotifyCategory.storage, l10n.notifyStorage),
          ],
        ),
        if (controller.services.devTools)
          Section(
            title: l10n.devTools,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  OutlinedButton(onPressed: () => controller.warp(const Duration(hours: 1)), child: Text(l10n.warpHour)),
                  OutlinedButton(onPressed: () => controller.warp(const Duration(days: 1)), child: Text(l10n.warpDay)),
                  OutlinedButton(
                    onPressed: () => controller.run(
                      (t) => DebugGrantCommand(
                        t,
                        controller.town.id,
                        {'wood': 5000, 'stone': 5000, 'iron': 5000},
                        5000,
                        500,
                      ),
                    ),
                    child: Text(l10n.grantResources),
                  ),
                  OutlinedButton(
                    onPressed: () => controller.run(DebugRevealCommand.new),
                    child: Text(l10n.devReveal),
                  ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.showFps),
                value: controller.settings.showFps,
                onChanged: (on) => controller.updateSettings((s) => s.showFps = on),
              ),
              OutlinedButton(
                onPressed: controller.worlds.length < 3
                    ? () => controller.createWorld(name: 'Map test', speed: 1, sizeId: 'large')
                    : null,
                child: Text(l10n.mapTest),
              ),
              if (controller.services.clock.offsetMs > 0)
                Text(l10n.timeWarpActive(Duration(milliseconds: controller.services.clock.offsetMs).toString())),
            ],
          ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(l10n.aboutVersion(version), textAlign: TextAlign.center),
        ),
      ],
    );
  }
}

Future<void> confirmDeleteWorld(BuildContext context, String id, String name) async {
  final controller = GameScope.read(context);
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(context.l10n.deleteWorldTitle(name)),
      content: Text(context.l10n.deleteWorldBody),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(context.l10n.cancel)),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(context.l10n.delete)),
      ],
    ),
  );
  if (ok ?? false) {
    await controller.deleteWorld(id);
  }
}
