import 'package:game_core/game_core.dart';
import 'package:material_ui/material_ui.dart';

import '../game/format.dart';
import '../l10n/app_localizations.dart';

extension ContextL10n on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);

  String get lang => Localizations.localeOf(this).languageCode;
}

/// The player-facing message for a refused command.
String errorText(AppLocalizations l, CommandError error) => switch (error) {
      CommandError.unknownTown => l.errUnknownTown,
      CommandError.unknownBuilding => l.errUnknownBuilding,
      CommandError.maxLevel => l.errMaxLevel,
      CommandError.requirementsMissing => l.errRequirementsMissing,
      CommandError.notEnoughResources => l.errNotEnoughResources,
      CommandError.queueFull => l.errQueueFull,
      CommandError.nothingToCancel => l.errNothingToCancel,
      CommandError.unknownSite => l.errUnknownSite,
      CommandError.siteNotInRegion => l.errSiteNotInRegion,
      CommandError.tooManyWorkers => l.errTooManyWorkers,
      CommandError.notEnoughCitizens => l.errNotEnoughCitizens,
      CommandError.tooManyScholars => l.errTooManyScholars,
      CommandError.siteBusy => l.errSiteBusy,
      CommandError.unknownTech => l.errUnknownTech,
      CommandError.alreadyResearched => l.errAlreadyResearched,
      CommandError.notEnoughResearch => l.errNotEnoughResearch,
      CommandError.unknownUnit => l.errUnknownUnit,
      CommandError.invalidCount => l.errInvalidCount,
      CommandError.unknownTarget => l.errUnknownTarget,
      CommandError.unreachable => l.errUnreachable,
      CommandError.noUnits => l.errNoUnits,
      CommandError.notEnoughUnits => l.errNotEnoughUnits,
      CommandError.scoutsOnly => l.errScoutsOnly,
      CommandError.unknownMovement => l.errUnknownMovement,
      CommandError.recallTooLate => l.errRecallTooLate,
      CommandError.invalidName => l.errInvalidName,
      CommandError.townLimit => l.errTownLimit,
      CommandError.notEnoughGold => l.errNotEnoughGold,
      CommandError.notHere => l.errNotHere,
      CommandError.wrongMission => l.errWrongMission,
      CommandError.siteTaken => l.errSiteTaken,
      CommandError.unexplored => l.errUnexplored,
      CommandError.noPort => l.errNoPort,
      CommandError.notEnoughShips => l.errNotEnoughShips,
      CommandError.unknownShip => l.errUnknownShip,
      CommandError.sameTown => l.errSameTown,
      CommandError.storageFull => l.errStorageFull,
      CommandError.routeLimit => l.errRouteLimit,
      CommandError.unknownRoute => l.errUnknownRoute,
      CommandError.tooMuch => l.errTooMuch,
    };

/// Shows a refused command as a short message. Returns whether it worked.
bool reportResult(BuildContext context, CommandResult result) {
  final error = result.error;
  if (error != null) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(errorText(context.l10n, error))));
  }
  return result.ok;
}

IconData resourceIcon(String id) => switch (id) {
      'wood' => Icons.park,
      'stone' => Icons.landscape,
      'iron' => Icons.hardware,
      'wine' => Icons.wine_bar,
      'marble' => Icons.account_balance,
      'silver' => Icons.diamond,
      'gold' => Icons.monetization_on,
      'research' => Icons.science,
      _ => Icons.inventory_2,
    };

/// A titled block in a scrolling tab.
class Section extends StatelessWidget {
  const Section({super.key, required this.title, required this.children, this.trailing});

  final String title;
  final List<Widget> children;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(title, style: theme.textTheme.titleMedium),
                  ),
                ),
                if (trailing != null) trailing!,
              ],
            ),
            const SizedBox(height: 6),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// Resource amounts as small chips; amounts the town cannot pay are shown in red.
class CostChips extends StatelessWidget {
  const CostChips({super.key, required this.cost, this.available});

  final Map<String, int> cost;
  final Map<String, double>? available;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Wrap(
      spacing: 10,
      runSpacing: 4,
      children: [
        for (final e in cost.entries)
          if (e.value > 0)
            Builder(builder: (context) {
              final short = available != null && (available![e.key] ?? 0) + 1e-9 < e.value;
              final color = short ? theme.colorScheme.error : theme.colorScheme.onSurfaceVariant;
              return Semantics(
                label: '${e.key} ${e.value}',
                excludeSemantics: true,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(resourceIcon(e.key), size: 16, color: color),
                    const SizedBox(width: 3),
                    Text(formatAmount(e.value, context.lang),
                        style: theme.textTheme.bodySmall?.copyWith(color: color, fontWeight: short ? FontWeight.w700 : null)),
                  ],
                ),
              );
            }),
      ],
    );
  }
}

/// A number with minus, plus and max buttons.
class CountPicker extends StatelessWidget {
  const CountPicker({
    super.key,
    required this.value,
    required this.max,
    required this.onChanged,
    this.min = 0,
    this.step = 1,
    this.label,
  });

  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  /// How much one tap on minus or plus changes the value.
  final int step;
  final String? label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          visualDensity: VisualDensity.compact,
          tooltip: '−',
          onPressed: value > min ? () => onChanged((value - step).clamp(min, max).toInt()) : null,
          icon: const Icon(Icons.remove_circle_outline),
        ),
        SizedBox(
          width: step > 1 ? 52 : 40,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('$value', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
          ),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          tooltip: '+',
          onPressed: value < max ? () => onChanged((value + step).clamp(min, max).toInt()) : null,
          icon: const Icon(Icons.add_circle_outline),
        ),
        TextButton(
          onPressed: value < max ? () => onChanged(max) : null,
          child: Text(context.l10n.maxShort),
        ),
      ],
    );
  }
}

/// A linear progress bar between two times.
class TimeProgress extends StatelessWidget {
  const TimeProgress({super.key, required this.start, required this.end, required this.now});

  final int start;
  final int end;
  final int now;

  @override
  Widget build(BuildContext context) {
    final span = (end - start).clamp(1, 1 << 40).toInt();
    final value = ((now - start) / span).clamp(0.0, 1.0).toDouble();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: LinearProgressIndicator(value: value, minHeight: 5, borderRadius: BorderRadius.circular(3)),
    );
  }
}
