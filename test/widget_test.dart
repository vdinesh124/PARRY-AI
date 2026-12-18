
import 'package:flutter_test/flutter_test.dart';
import 'package:pblproto/main.dart';

void main() {
  testWidgets('PARRY AI app loads', (WidgetTester tester) async {
    await tester.pumpWidget(const ParryAI());

    expect(find.text('PARRY AI'), findsOneWidget);
  });
}
