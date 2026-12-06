import 'package:game_core/game_core.dart';
import 'package:test/test.dart';

void main() {
  group('Rng', () {
    test('same seed gives the same sequence', () {
      final a = Rng(1234);
      final b = Rng(1234);
      for (var i = 0; i < 100; i++) {
        expect(a.nextUint32(), b.nextUint32());
      }
    });

    test('different seeds give different sequences', () {
      final a = Rng(1);
      final b = Rng(2);
      final same = List.generate(20, (_) => a.nextUint32() == b.nextUint32()).where((x) => x).length;
      expect(same, lessThan(3));
    });

    test('values stay in range', () {
      final rng = Rng(99);
      for (var i = 0; i < 1000; i++) {
        final u = rng.nextUint32();
        expect(u, inInclusiveRange(1, 0xFFFFFFFF));
        final d = rng.nextDouble();
        expect(d, greaterThanOrEqualTo(0));
        expect(d, lessThan(1));
        expect(rng.nextInt(7), inInclusiveRange(0, 6));
        final r = rng.range(5, 10);
        expect(r, greaterThanOrEqualTo(5));
        expect(r, lessThan(10));
      }
    });

    test('chance follows its probability', () {
      final rng = Rng(5);
      final hits = List.generate(2000, (_) => rng.chance(0.25)).where((x) => x).length;
      expect(hits, inInclusiveRange(400, 600));
      expect(Rng(5).chance(0), isFalse);
      expect(Rng(5).chance(1), isTrue);
    });

    test('nextInt rejects non-positive bounds', () {
      expect(() => Rng(1).nextInt(0), throwsArgumentError);
    });

    test('state can be stored and restored', () {
      final a = Rng(77)
        ..nextUint32()
        ..nextUint32();
      final b = Rng.fromState(a.state);
      expect(b.nextUint32(), a.nextUint32());
      expect(Rng.fromState(0).state, isNot(0));
    });

    test('fold32 handles large and negative seeds', () {
      expect(Rng.fold32(5), 5);
      expect(Rng.fold32(-5), 5);
      expect(Rng.fold32(1700000000000), inInclusiveRange(0, 0xFFFFFFFF));
      expect(Rng(1700000000000).state, Rng(1700000000000).state);
    });

    test('imul matches 32-bit multiplication', () {
      final pairs = [
        [0, 0],
        [1, 0xFFFFFFFF],
        [0x12345678, 0x9ABCDEF0],
        [0xFFFFFFFF, 0xFFFFFFFF],
        [0x85EBCA6B, 0xC2B2AE35],
      ];
      for (final p in pairs) {
        final expected = (BigInt.from(p[0]) * BigInt.from(p[1])) & BigInt.from(0xFFFFFFFF);
        expect(Rng.imul(p[0], p[1]), expected.toInt());
      }
    });

    test('hash2 is stable and in [0, 1)', () {
      expect(Rng.hash2(3, 10, 20), Rng.hash2(3, 10, 20));
      expect(Rng.hash2(3, 10, 20), isNot(Rng.hash2(3, 20, 10)));
      for (var x = 0; x < 50; x++) {
        final h = Rng.hash2(9, x, x * 3);
        expect(h, greaterThanOrEqualTo(0));
        expect(h, lessThan(1));
      }
    });

    test('mix never returns zero', () {
      for (var i = 0; i < 100; i++) {
        expect(Rng.mix(i), isNot(0));
      }
    });
  });
}
