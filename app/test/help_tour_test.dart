import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pact/features/help/pact_help_panel.dart';
import 'package:pact/settings/appearance_settings.dart';

void main() {
  test('tour completion flag survives appearance serialization', () {
    const initial = AppearanceSettings();
    expect(initial.tourSeen, isFalse);
    final restored = AppearanceSettings.fromJson(
      initial.copyWith(tourSeen: true).toJson(),
    );
    expect(restored.tourSeen, isTrue);
    expect(AppearanceSettings.fromJson(<String, dynamic>{}).tourSeen, isFalse);
  });

  testWidgets('tour can be skipped and replayed at a specific section', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => FilledButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => const PactTourDialog(),
              ),
              child: const Text('Open tour'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open tour'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Notes and folders'), findsOneWidget);
    await tester.tap(find.byKey(const Key('tour-next')));
    await tester.pump();
    expect(find.textContaining('To-Do'), findsWidgets);
    await tester.tap(find.byKey(const Key('tour-skip')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pact-first-run-tour')), findsNothing);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: PactTourDialog(startAt: PactGuideTopic.devices)),
      ),
    );
    expect(find.textContaining('Connect your devices'), findsOneWidget);
    expect(find.textContaining('12 safety-code digits'), findsOneWidget);
  });

  testWidgets('help contains section guidance and a replay action', (
    tester,
  ) async {
    PactGuideTopic? replayTopic;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PactHelpPanel(
            initialTopic: PactGuideTopic.devices,
            onStartTour: (topic) => replayTopic = topic,
          ),
        ),
      ),
    );
    await tester.scrollUntilVisible(
      find.byKey(const Key('help-topic-devices')),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const Key('help-topic-devices')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('help-tour-devices')));
    await tester.pump();
    expect(find.textContaining('same reachable Wi-Fi'), findsOneWidget);
    await tester.tap(find.byKey(const Key('help-tour-devices')));
    expect(replayTopic, PactGuideTopic.devices);
    await tester.scrollUntilVisible(
      find.byKey(const Key('help-replay-tour')),
      -250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('help-replay-tour')));
    expect(replayTopic, isNull);
  });
}
