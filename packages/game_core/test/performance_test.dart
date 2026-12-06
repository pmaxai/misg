import 'package:game_core/game_core.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  test('a week offline with 15 towns catches up in under a second (NFR-03)', () {
    final game = newGame(size: 'large');
    game.state.gold = 1e9;
    final home = firstTown(game);
    var n = 0;
    for (final site in game.map.allTownSites.where((s) => !s.outpostOnly && s.id != home.siteId).take(14)) {
      placeTown(game, site, 'x${n++}');
    }
    expect(game.state.towns, hasLength(15));
    for (final town in game.state.towns.values) {
      for (final site in game.sitesOf(town).take(2)) {
        game.execute(SetWorkersCommand(t0, town.id, site.id, 5));
      }
    }
    final watch = Stopwatch()..start();
    game.settleTo(t0 + 7 * 24 * hour);
    watch.stop();
    // ignore: avoid_print
    print('7 days at 1x with 15 towns: ${watch.elapsedMilliseconds} ms');
    expect(game.now, t0 + 7 * 24 * hour);
    expect(watch.elapsedMilliseconds, lessThan(1000));
  });
}
