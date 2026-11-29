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
  Future<void> updateText(String id, String body) async {
    if (failSave) throw StateError('Simulated disk failure');
    final index = items.indexWhere((item) => item.id == id);
    if (index < 0) throw StateError('Missing note');
    final old = items[index];
    items[index] = LocalItem(
      id: old.id,
      body: body,
      createdAt: old.createdAt,
      isPinned: old.isPinned,
    );
  }

  @override
  Future<void> setPinned(String id, {required bool pinned}) async {}

  @override
  Future<void> delete(String id) async {}

  @override
  Future<List<BinnedItem>> listBin({String query = ''}) async => [];

  @override
  Future<LocalItem> restoreFromBin(String id) async =>
      throw StateError('Missing');

  @override
  Future<int> restoreAllFromBin() async => 0;

  @override
  Future<void> deleteForever(String id) async {}

  @override
  Future<void> emptyBin() async {}

  @override
  Future<void> close() async {}
}

void main() {
  testWidgets(
    'Recycle Bin explains local-only retention and is reachable from navigation',
    (tester) async {
      await tester.pumpWidget(
        PactApp(openRepository: () async => _MemoryStore()),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.delete_outline).first);
      await tester.pumpAndSettle();
      expect(find.text('Recycle Bin'), findsWidgets);
      expect(
        find.textContaining('Recovery copies are never synced'),
        findsOneWidget,
      );
      expect(find.textContaining('30 days after deletion'), findsOneWidget);
    },
  );
  testWidgets(
    'note opens full screen, saves, edits, and shell switches sections',
    (tester) async {
      final store = _MemoryStore();
      await tester.pumpWidget(PactApp(openRepository: () async => store));
      await tester.pumpAndSettle();

      expect(find.text('PACT'), findsOneWidget);
      expect(
        find.text('Nothing saved yet. Start with a note above.'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('new-note')));
      await tester.pumpAndSettle();
      expect(find.text('New note'), findsOneWidget);
      expect(find.byKey(const Key('inbox-search')), findsNothing);
      await tester.enterText(
        find.byKey(const Key('note-editor-body')),
        'Keep this',
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Keep this'), findsOneWidget);
      expect(find.text('Saved on this device'), findsOneWidget);

      await tester.drag(find.byType(ListView).last, const Offset(0, -220));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('note-1')));
      await tester.pumpAndSettle();
      expect(find.text('Edit note'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('note-editor-body')),
        'Updated note',
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Updated note'), findsOneWidget);
      expect(store.items.single.body, 'Updated note');

      await tester.tap(find.byIcon(Icons.check_circle_outline));
      await tester.pumpAndSettle();
      expect(find.text('Tasks and reminders will live here.'), findsOneWidget);
    },
  );

  testWidgets('failed save keeps the draft and shows a retry message', (
    tester,
  ) async {
    final store = _MemoryStore(failSave: true);
    await tester.pumpWidget(PactApp(openRepository: () async => store));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('new-note')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('note-editor-body')),
      'Do not lose this',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Your changes are still here'), findsOneWidget);
    expect(find.text('Do not lose this'), findsOneWidget);
    expect(store.items, isEmpty);
  });

  testWidgets('leaving a changed note asks before discarding it', (
    tester,
  ) async {
    final store = _MemoryStore();
    await tester.pumpWidget(PactApp(openRepository: () async => store));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('new-note')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('note-editor-body')),
      'Unsaved',
    );
    await tester.tap(find.byTooltip('Back to notes'));
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('Unsaved'), findsOneWidget);
    await tester.tap(find.byTooltip('Back to notes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(store.items, isEmpty);
    expect(find.text('Your notes'), findsOneWidget);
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
