import 'package:flutter_test/flutter_test.dart';
import 'package:chatbot_app/main.dart';

void main() {
  testWidgets('ChatbotApp smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const ChatbotApp());
    expect(find.byType(ChatbotApp), findsOneWidget);
  });
}
