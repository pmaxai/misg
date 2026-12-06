import 'package:flutter/services.dart';
import 'package:game_core/game_core.dart';
import 'package:material_ui/material_ui.dart';

import '../game/game_scope.dart';
import 'common.dart';
import 'more_tab.dart';

/// The player's worlds and the form to found a new one (WLD-01).
class WorldListScreen extends StatelessWidget {
  const WorldListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = GameScope.of(context);
    final l10n = context.l10n;
    final worlds = controller.worlds;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.worldsTitle)),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (worlds.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(l10n.worldsEmpty, textAlign: TextAlign.center),
            ),
          for (final w in worlds)
            Card(
              child: ListTile(
                title: Text(w.name),
                subtitle: Text(l10n.worldSummary(
                  '${w.speed}',
                  switch (w.sizeId) {
                    'small' => l10n.sizeSmall,
                    'large' => l10n.sizeLarge,
                    _ => l10n.sizeMedium,
                  },
                  '${1 + (w.lastTime - w.createdAt) * w.speed ~/ msPerHour ~/ 24}',
                )),
                onTap: () => controller.openWorld(w.id),
                trailing: IconButton(
                  tooltip: l10n.delete,
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => confirmDeleteWorld(context, w.id, w.name),
                ),
              ),
            ),
          const SizedBox(height: 12),
          if (controller.canCreateWorld)
            FilledButton.icon(
              icon: const Icon(Icons.add),
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                showDragHandle: true,
                builder: (_) => const NewWorldSheet(),
              ),
              label: Text(l10n.newWorld),
            )
          else
            Text(l10n.worldLimit('${3}'), textAlign: TextAlign.center),
        ],
      ),
    );
  }
}

class NewWorldSheet extends StatefulWidget {
  const NewWorldSheet({super.key});

  @override
  State<NewWorldSheet> createState() => _NewWorldSheetState();
}

class _NewWorldSheetState extends State<NewWorldSheet> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _seed = TextEditingController();
  int _speed = 1;
  String _size = 'medium';
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _seed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = GameScope.of(context);
    final l10n = context.l10n;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.newWorld, style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              maxLength: 24,
              decoration: InputDecoration(labelText: l10n.worldName, hintText: l10n.worldNameDefault),
            ),
            Text(l10n.worldSpeed),
            const SizedBox(height: 6),
            SegmentedButton<int>(
              segments: [
                for (final s in controller.content.balance.speeds)
                  ButtonSegment(value: s, label: Text('$s×')),
              ],
              selected: {_speed},
              onSelectionChanged: (v) => setState(() => _speed = v.first),
            ),
            const SizedBox(height: 12),
            Text(l10n.worldSize),
            const SizedBox(height: 6),
            SegmentedButton<String>(
              segments: [
                ButtonSegment(value: 'small', label: Text(l10n.sizeSmall)),
                ButtonSegment(value: 'medium', label: Text(l10n.sizeMedium)),
                ButtonSegment(value: 'large', label: Text(l10n.sizeLarge)),
              ],
              selected: {_size},
              onSelectionChanged: (v) => setState(() => _size = v.first),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _seed,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(9)],
              decoration: InputDecoration(labelText: l10n.seedLabel),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy
                  ? null
                  : () async {
                      setState(() => _busy = true);
                      final name = _name.text.trim().isEmpty ? l10n.worldNameDefault : _name.text.trim();
                      await controller.createWorld(
                        name: name,
                        speed: _speed,
                        sizeId: _size,
                        seed: int.tryParse(_seed.text),
                        townName: l10n.defaultTownName,
                      );
                      if (context.mounted) {
                        Navigator.pop(context);
                      }
                    },
              child: Text(l10n.createWorld),
            ),
          ],
        ),
      ),
    );
  }
}
