import 'package:game_core/game_core.dart';
import 'package:test/test.dart';

void main() {
  test('core reports its version', () {
    expect(coreVersion, isNotEmpty);
  });
}
