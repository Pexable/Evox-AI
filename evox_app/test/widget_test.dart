import 'package:flutter_test/flutter_test.dart';
import 'package:evox_app/main.dart';

void main() {
  testWidgets('EVOX AI renders login gate', (WidgetTester tester) async {
    await tester.pumpWidget(const EvoxAiApp());
    expect(find.text('Authorized Email Access Required'), findsOneWidget);
  });
}
