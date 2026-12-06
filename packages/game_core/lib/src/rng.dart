/// Deterministic random numbers for world generation and combat luck.
///
/// Uses only 32-bit integer operations (xorshift32 plus a 32-bit multiply built
/// from 16-bit halves), so it produces the same sequence on the Dart VM, in
/// Flutter apps and on the web. The state is a single int that is stored in the
/// save, which makes every battle reproducible (MIL-02, TEC-05).
class Rng {
  /// Creates a generator from any seed. Seeds larger than 32 bits are folded.
  Rng(int seed) : _state = mix(fold32(seed));

  /// Restores a generator from a stored [state].
  Rng.fromState(int state) : _state = _nonZero(state & mask32);

  static const int mask32 = 0xFFFFFFFF;
  int _state;

  /// The current state, to be stored and later passed to [Rng.fromState].
  int get state => _state;

  /// Next unsigned 32-bit value.
  int nextUint32() {
    var x = _state;
    x ^= (x << 13) & mask32;
    x ^= x >>> 17;
    x ^= (x << 5) & mask32;
    _state = _nonZero(x & mask32);
    return _state;
  }

  /// A double in [0, 1).
  double nextDouble() => nextUint32() / 4294967296.0;

  /// An int in [0, max). [max] must be positive.
  int nextInt(int max) {
    if (max <= 0) {
      throw ArgumentError.value(max, 'max', 'must be positive');
    }
    return (nextDouble() * max).floor();
  }

  /// A double in [min, max).
  double range(double min, double max) => min + (max - min) * nextDouble();

  /// True with probability [chance].
  bool chance(double chance) => nextDouble() < chance;

  /// Folds an int of any size into 32 bits.
  static int fold32(int value) {
    final positive = value < 0 ? -value : value;
    final high = positive ~/ 4294967296;
    return (positive ^ high) & mask32;
  }

  /// Multiplies two 32-bit values modulo 2^32 without exceeding 2^53.
  static int imul(int a, int b) {
    final aHi = (a >>> 16) & 0xFFFF;
    final aLo = a & 0xFFFF;
    final bHi = (b >>> 16) & 0xFFFF;
    final bLo = b & 0xFFFF;
    final cross = ((aHi * bLo + aLo * bHi) & 0xFFFF) * 65536;
    return (aLo * bLo + cross) & mask32;
  }

  /// Scrambles a 32-bit value (a murmur3-style finaliser).
  static int mix(int value) {
    var h = (value & mask32) ^ 0x9E3779B9;
    h = imul(h ^ (h >>> 16), 0x85EBCA6B);
    h = imul(h ^ (h >>> 13), 0xC2B2AE35);
    h = (h ^ (h >>> 16)) & mask32;
    return _nonZero(h);
  }

  /// A stable hash of a seed and two non-negative coordinates, in [0, 1).
  static double hash2(int seed, int x, int y) {
    final h = mix(fold32(seed) ^ imul(x & mask32, 0x27D4EB2D) ^ imul(y & mask32, 0x165667B1));
    return h / 4294967296.0;
  }

  static int _nonZero(int value) => value == 0 ? 0x6D2B79F5 : value;
}
