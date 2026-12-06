import 'package:balance_simulator/simulator.dart';
import 'package:game_content/game_content.dart';
import 'package:game_core/game_core.dart';
import 'package:test/test.dart';

void main() {
  final content = GameContent.parse(contentFiles, version: contentVersion);

  test('the scripted player builds up and records goals', () {
    final result = simulate(content, const SimSettings(seed: 3, days: 2, size: 'small'));
    expect(result.goals[Goal.academy], isNotNull);
    expect(result.goals[Goal.port], isNotNull);
    expect(result.samples.length, greaterThanOrEqualTo(8));
    expect(result.log, isNotEmpty);
    expect(result.toJson()['goalsInDays'], isA<Map<String, Object?>>());
    final summary = summarize([result]);
    expect(summary, contains('port'));
  });

  test('a faster world reaches the same goals in fewer real hours', () {
    final slow = simulate(content, const SimSettings(seed: 3, days: 2, size: 'small'));
    final fast = simulate(content, const SimSettings(seed: 3, speed: 4, days: 2, size: 'small'));
    expect(fast.goals[Goal.port], isNotNull);
    expect(fast.goals[Goal.port]!, lessThan(slow.goals[Goal.port]!));
    expect(fast.days(Goal.port), isNotNull);
  });

  test('summaries handle goals nobody reached', () {
    final empty = SimResult(seed: 1, speed: 1, goals: {}, samples: const [], log: const []);
    expect(summarize([empty]), contains('reached 0/1'));
    expect(empty.days(Goal.firstIsland), isNull);
    expect(msPerHour, greaterThan(0));
  });
}
