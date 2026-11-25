import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pact/app/pact_app.dart';

void main() {
  testWidgets('shell shows honest local status and switches sections', (
    tester,
  ) async {
    await tester.pumpWidget(const PactApp());

    expect(find.text('PACT'), findsOneWidget);
    expect(find.text('Your local inbox will live here.'), findsOneWidget);
    expect(
      find.text('App shell only · No data is saved or synced yet'),
      findsOneWidget,
    );

    await tester.tap(find.byIcon(Icons.check_circle_outline));
    await tester.pumpAndSettle();

    expect(find.text('Tasks and reminders will live here.'), findsOneWidget);
  });
}
