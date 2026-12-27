import 'package:flutter_test/flutter_test.dart';
import 'package:rupaynidhi_app/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Rupaynidhi app loads', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(const RupaynidhiApp());

    expect(find.text('Welcome Back!'), findsOneWidget);
    expect(find.text('Sign In'), findsOneWidget);
  });
}