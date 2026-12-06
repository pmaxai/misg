import 'package:flutter_test/flutter_test.dart';
import 'package:misg/main.dart';

void main() {
  testWidgets('app starts and shows its title', (tester) async {
    await tester.pumpWidget(const SpearAndSailApp());
    await tester.pumpAndSettle();
    expect(find.text('Spear & Sail'), findsOneWidget);
  });
}
