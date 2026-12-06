/// The game's clock. Developer builds can move it forward to test timers (OFF-09).
class GameClock {
  GameClock({int Function()? source}) : _source = source ?? _system;

  static int _system() => DateTime.now().millisecondsSinceEpoch;

  final int Function() _source;

  /// Extra time added by the developer time warp.
  int offsetMs = 0;

  int now() => _source() + offsetMs;
}

/// A source of time the player cannot change, such as a server (OFF-03, M3).
abstract interface class TrustedTime {
  /// The trusted current time in milliseconds, or null when it cannot be reached.
  Future<int?> fetchNow();
}

/// Used until the content server exists: there is no trusted time yet.
class NoTrustedTime implements TrustedTime {
  const NoTrustedTime();

  @override
  Future<int?> fetchNow() async => null;
}
