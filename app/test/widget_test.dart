import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pact/app/pact_app.dart';
import 'package:pact/data/local_item_repository.dart';
import 'package:pact/features/devices/lan_diagnostic_panel.dart';

class _MemoryStore implements ItemStore {
  _MemoryStore({this.failSave = false});

  final bool failSave;
  final items = <LocalItem>[];

  @override
  Future<LocalItem> createText(String body) async {
    if (failSave) throw StateError('Simulated disk failure');
    final item = LocalItem(
      id: '${items.length + 1}',
      body: body,
      createdAt: DateTime.utc(2026),
      isPinned: false,
    );
    items.add(item);
    return item;
  }

  @override
  Future<List<LocalItem>> listItems({String query = ''}) async =>
      items.where((item) => item.body.contains(query)).toList();

  @override
  Future<void> setPinned(String id, {required bool pinned}) async {}

  @override
  Future<void> delete(String id) async {}

  @override
  Future<void> close() async {}
}

void main() {
  testWidgets('inbox saves an item and shell switches sections', (
    tester,
  ) async {
    final store = _MemoryStore();
    await tester.pumpWidget(PactApp(openRepository: () async => store));
    await tester.pumpAndSettle();

    expect(find.text('PACT'), findsOneWidget);
    expect(
      find.text('Nothing saved yet. Add your first item above.'),
      findsOneWidget,
    );
    await tester.enterText(find.byKey(const Key('inbox-draft')), 'Keep this');
    await tester.tap(find.text('Save locally'));
    await tester.pumpAndSettle();
    expect(find.text('Keep this'), findsOneWidget);
    expect(find.text('Saved locally'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.check_circle_outline));
    await tester.pumpAndSettle();
    expect(find.text('Tasks and reminders will live here.'), findsOneWidget);
  });

  testWidgets('failed save keeps the draft and shows a retry message', (
    tester,
  ) async {
    final store = _MemoryStore(failSave: true);
    await tester.pumpWidget(PactApp(openRepository: () async => store));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('inbox-draft')),
      'Do not lose this',
    );
    await tester.tap(find.text('Save locally'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Your draft is still here'), findsOneWidget);
    expect(find.text('Do not lose this'), findsOneWidget);
    expect(store.items, isEmpty);
  });

  testWidgets('Devices session state survives tab changes', (tester) async {
    await tester.pumpWidget(
      PactApp(openRepository: () async => _MemoryStore()),
    );
    await tester.pumpAndSettle();

    final devices = find.byType(LanDiagnosticPanel, skipOffstage: false);
    final originalState = tester.state(devices);
    await tester.tap(find.byIcon(Icons.devices_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.inbox_outlined));
    await tester.pumpAndSettle();
    expect(tester.state(devices), same(originalState));
  });
}
