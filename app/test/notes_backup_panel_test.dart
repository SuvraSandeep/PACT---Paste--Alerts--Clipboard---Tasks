import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pact/features/settings/notes_backup_panel.dart';

void main() {
  testWidgets('backup passphrase dialog validates and closes safely', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: NotesBackupPanel(
          openRepository: () async =>
              throw StateError('Not used by this test.'),
        ),
      ),
    );
    await tester.scrollUntilVisible(
      find.text('Create encrypted backup'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Create encrypted backup'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create backup'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('backup-passphrase-error')), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Protect notes backup'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'backup dialog remains usable with large text on a narrow phone',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.8)),
            child: child!,
          ),
          home: NotesBackupPanel(
            openRepository: () async =>
                throw StateError('Not used by this test.'),
          ),
        ),
      );
      await tester.scrollUntilVisible(
        find.text('Create encrypted backup'),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Create encrypted backup'));
      await tester.pumpAndSettle();
      expect(find.text('Protect notes backup'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
