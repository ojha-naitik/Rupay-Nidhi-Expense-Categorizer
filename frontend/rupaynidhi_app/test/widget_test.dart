import 'package:flutter_test/flutter_test.dart';
import 'package:rupaynidhi_app/main.dart';

void main() {
  testWidgets('Rupaynidhi app loads', (WidgetTester tester) async {
    await tester.pumpWidget(const RupaynidhiApp());

    expect(find.text('Rupaynidhi'), findsWidgets);
    expect(find.text('Recent Transactions'), findsOneWidget);
  });
}