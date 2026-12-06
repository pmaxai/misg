import 'dart:convert';
import 'dart:io';

import 'package:balance_simulator/simulator.dart';
import 'package:game_content/game_content.dart';
import 'package:game_core/game_core.dart';

/// Runs the balance simulator (TEC-08).
///
///     dart run bin/simulate.dart --seeds 1,2,3 --days 8 --speed 1 --size medium
///
/// Options: --check-in MINUTES (how often the scripted player looks, default 60),
/// --json FILE (write every run with its resource curve), --log (print what the
/// player did), --github (also report the summary as a CI annotation).
void main(List<String> args) {
  String? option(String name) {
    final i = args.indexOf('--$name');
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  final seeds = (option('seeds') ?? '1,2,3,4,5').split(',').map(int.parse).toList();
  final days = double.parse(option('days') ?? '8');
  final speed = int.parse(option('speed') ?? '1');
  final size = option('size') ?? 'medium';
  final checkIn = int.parse(option('check-in') ?? '60');
  final content = GameContent.parse(contentFiles, version: contentVersion);

  final watch = Stopwatch()..start();
  final results = [
    for (final seed in seeds)
      simulate(
        content,
        SimSettings(seed: seed, speed: speed, days: days, size: size, checkInMinutes: checkIn),
      ),
  ];
  watch.stop();

  final summary = '${summarize(results)}\nSimulated in ${watch.elapsedMilliseconds} ms.';
  stdout.writeln(summary);
  if (args.contains('--log')) {
    for (final r in results) {
      stdout.writeln('\n--- seed ${r.seed}');
      r.log.forEach(stdout.writeln);
    }
  }
  final json = option('json');
  if (json != null) {
    File(json).writeAsStringSync(const JsonEncoder.withIndent('  ').convert([for (final r in results) r.toJson()]));
  }
  if (args.contains('--github')) {
    final first = results.isEmpty ? null : results.first;
    final curve = first == null
        ? ''
        : [
            'Seed ${first.seed}, capital every 6 hours (h: wood/stone/iron, gold, research, citizens, towns):',
            for (final s in first.samples)
              '${s.hours.toStringAsFixed(0)}: ${s.wood.round()}/${s.stone.round()}/${s.iron.round()}, '
                  '${s.gold.round()}, ${s.research.round()}, ${s.citizens.round()}, ${s.towns}',
          ].join('\n');
    _annotate('Balance simulator', summary);
    if (curve.isNotEmpty) {
      _annotate('Balance simulator curve', curve);
    }
    if (first != null) {
      _annotate('Balance simulator log (seed ${first.seed})', first.log.take(400).join('\n'));
    }
  }
  // Goals are not enforced here; the tuning target lives in the requirements.
  exitCode = results.isEmpty ? 1 : 0;
}

void _annotate(String title, String message) {
  String escape(String s) => s.replaceAll('%', '%25').replaceAll('\r', '%0D').replaceAll('\n', '%0A');
  stdout.writeln('::notice title=${escape(title).replaceAll(':', '%3A').replaceAll(',', '%2C')}::${escape(message)}');
}
