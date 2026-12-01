import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pact/data/local_item_repository.dart';
import 'package:pact/features/inbox/note_editor_page.dart';
import 'package:pact/features/inbox/txt_file_service.dart';
import 'package:pact/settings/appearance_settings.dart';

class _MockItemStore implements ItemStore {
  final items = <LocalItem>[];

  @override
  Future<LocalItem> createText(String body) async {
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
  Future<List<LocalItem>> listItems({String query = ''}) async => items;

  @override
  Future<void> updateText(String id, String body) async {}

  @override
  Future<void> setPinned(String id, {required bool pinned}) async {}

  @override
  Future<void> delete(String id) async {}

  @override
  Future<List<BinnedItem>> listBin({String query = ''}) async => [];

  @override
  Future<LocalItem> restoreFromBin(String id) async =>
      throw UnimplementedError();

  @override
  Future<int> restoreAllFromBin() async => 0;

  @override
  Future<void> deleteForever(String id) async {}

  @override
  Future<void> emptyBin() async {}

  @override
  Future<void> close() async {}
}

class _MockAppearanceStore implements AppearanceStore {
  AppearanceSettings value = const AppearanceSettings();
  @override
  Future<AppearanceSettings> load() async => value;
  @override
  Future<void> save(AppearanceSettings settings) async => value = settings;
}

class _MockTxtFiles implements TxtFileService {
  @override
  Future<TxtDocument?> open() async => null;
  @override
  Future<bool> saveAs(String name, String body) async => true;
}

void main() {
  testWidgets(
    'Keyboard accessory bar and document stats bar render and operate accurately',
    (tester) async {
      final store = _MockItemStore();
      final appearanceStore = _MockAppearanceStore();
      final appearance = AppearanceController(appearanceStore);
      await appearance.load();
      final txtFiles = _MockTxtFiles();

      await tester.pumpWidget(
        MaterialApp(
          home: NoteEditorPage(
            repository: store,
            appearance: appearance,
            txtFiles: txtFiles,
            initialText: '',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify presence of Gutter Line Numbers, Accessory Bar, and Stats Bar
      expect(find.byKey(const Key('note-editor-gutter')), findsOneWidget);
      expect(
        find.byKey(const Key('note-editor-accessory-bar')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('note-editor-stats-bar')), findsOneWidget);

      // Initial stats for empty note
      expect(find.text('Ln 1, Col 1'), findsOneWidget);
      expect(find.text('0 chars'), findsOneWidget);
      expect(find.text('0 words'), findsOneWidget);
      expect(find.text('1 lines'), findsOneWidget);
      expect(find.text('UTF-8'), findsOneWidget);

      // Enter multi-line text into note editor
      final editorFinder = find.byKey(const Key('note-editor-body'));
      await tester.enterText(editorFinder, 'Hello world\nSecond line test');
      await tester.pumpAndSettle();

      // Verify stats update on text entry
      expect(find.text('28 chars'), findsOneWidget);
      expect(find.text('5 words'), findsOneWidget);
      expect(find.text('2 lines'), findsOneWidget);

      // Test inserting Tab (2 spaces) via accessory bar button
      await tester.tap(find.byKey(const Key('accessory-tab')));
      await tester.pumpAndSettle();

      final updatedField = tester.widget<TextField>(editorFinder);
      expect(updatedField.controller!.text, 'Hello world\nSecond line test  ');

      // Test pair insertion (Braces { })
      await tester.tap(find.byKey(const Key('accessory-braces')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(editorFinder).controller!.text,
        'Hello world\nSecond line test  {}',
      );

      // Test operator insertion (Dollar $) inside the pair braces
      await tester.tap(find.byKey(const Key('accessory-dollar')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(editorFinder).controller!.text,
        'Hello world\nSecond line test  {\$}',
      );

      // Test text selection wrapping with parentheses ( )
      final controller = tester.widget<TextField>(editorFinder).controller!;
      controller.selection = const TextSelection(
        baseOffset: 0,
        extentOffset: 5,
      ); // "Hello"
      await tester.pumpAndSettle();

      expect(find.text('Ln 1, Col 1 (5 sel)'), findsOneWidget);

      await tester.tap(find.byKey(const Key('accessory-parens')));
      await tester.pumpAndSettle();

      expect(controller.text, '(Hello) world\nSecond line test  {\$}');

      // Test multiline indent with Tab
      controller.text = 'Line 1\nLine 2';
      controller.selection = const TextSelection(
        baseOffset: 0,
        extentOffset: 13,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('accessory-tab')));
      await tester.pumpAndSettle();

      expect(controller.text, '  Line 1\n  Line 2');

      // Test Monospace and Word Wrap toggles
      expect(find.text('Mono'), findsOneWidget);
      expect(find.text('Wrap'), findsOneWidget);

      await tester.tap(find.byKey(const Key('format-toggle-monospace')));
      await tester.pumpAndSettle();
      expect(appearance.settings.isMonospace, false);
      expect(find.text('Prop'), findsOneWidget);

      await tester.tap(find.byKey(const Key('format-toggle-word-wrap')));
      await tester.pumpAndSettle();
      expect(appearance.settings.wordWrap, false);
      expect(find.text('No Wrap'), findsOneWidget);

      // Restore word wrap and monospace
      await tester.tap(find.byKey(const Key('format-toggle-monospace')));
      await tester.tap(find.byKey(const Key('format-toggle-word-wrap')));
      await tester.pumpAndSettle();
      expect(appearance.settings.isMonospace, true);
      expect(appearance.settings.wordWrap, true);

      // Test Find & Replace panel
      expect(find.byKey(const Key('note-editor-find-bar')), findsNothing);

      await tester.tap(find.byKey(const Key('note-editor-search-toggle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('note-editor-find-bar')), findsOneWidget);

      // Search for "Line"
      await tester.enterText(find.byKey(const Key('find-query-field')), 'Line');
      await tester.pumpAndSettle();
      expect(find.text('1 of 2'), findsOneWidget);

      // Navigate matches
      await tester.tap(find.byKey(const Key('find-next-match')));
      await tester.pumpAndSettle();
      expect(find.text('2 of 2'), findsOneWidget);

      // Toggle Replace row
      await tester.tap(find.byKey(const Key('find-toggle-replace')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('replace-query-field')), findsOneWidget);

      // Replace all occurrences of "Line" with "Item"
      await tester.enterText(
        find.byKey(const Key('replace-query-field')),
        'Item',
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('replace-all-button')));
      await tester.pumpAndSettle();

      expect(controller.text, '  Item 1\n  Item 2');
      expect(find.text('Replaced 2 occurrences.'), findsOneWidget);

      // Close Find Bar
      await tester.tap(find.byKey(const Key('find-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('note-editor-find-bar')), findsNothing);

      // Toggle Gutter Line Numbers off and back on
      await tester.tap(find.byKey(const Key('format-toggle-line-numbers')));
      await tester.pumpAndSettle();
      expect(appearance.settings.showLineNumbers, false);
      expect(find.byKey(const Key('note-editor-gutter')), findsNothing);

      await tester.tap(find.byKey(const Key('format-toggle-line-numbers')));
      await tester.pumpAndSettle();
      expect(appearance.settings.showLineNumbers, true);
      expect(find.byKey(const Key('note-editor-gutter')), findsOneWidget);
    },
  );
}
