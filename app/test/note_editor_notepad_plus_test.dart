import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pact/data/local_item_repository.dart';
import 'package:pact/features/inbox/note_diff_page.dart';
import 'package:pact/features/inbox/note_editor_page.dart';
import 'package:pact/features/inbox/note_text_tools.dart';
import 'package:pact/features/inbox/txt_file_service.dart';
import 'package:pact/settings/appearance_settings.dart';

class _MockItemStore implements ItemStore {
  final items = <LocalItem>[];

  @override
  Future<bool> pasteTextIfAbsent(String body) => throw UnimplementedError();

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

  test('NoteTextTools performs undo-safe case and line transformations', () {
    expect(NoteTextTools.toTitleCase('hello world test'), 'Hello World Test');
    expect(NoteTextTools.toSnakeCase('HelloWorld test'), 'hello_world_test');

    const base = TextEditingValue(
      text: 'alpha\nbeta\n\ngamma',
      selection: TextSelection.collapsed(offset: 7), // inside 'beta'
    );

    final upper = NoteTextTools.transformCase(base, (s) => s.toUpperCase());
    expect(upper.text, 'alpha\nBETA\n\ngamma');

    final dup = NoteTextTools.duplicateLine(base);
    expect(dup.text, 'alpha\nbeta\nbeta\n\ngamma');

    final up = NoteTextTools.moveLineUp(base);
    expect(up.text, 'beta\nalpha\n\ngamma');

    final down = NoteTextTools.moveLineDown(
      const TextEditingValue(
        text: 'alpha\nbeta',
        selection: TextSelection.collapsed(offset: 1),
      ),
    );
    expect(down.text, 'beta\nalpha');

    final del = NoteTextTools.deleteLine(base);
    expect(del.text, 'alpha\n\ngamma');

    final noBlanks = NoteTextTools.removeBlankLines(base);
    expect(noBlanks.text, 'alpha\nbeta\ngamma');

    final sortedAsc = NoteTextTools.sortLines(
      const TextEditingValue(text: 'zebra\napple\nmango'),
      ascending: true,
    );
    expect(sortedAsc.text, 'apple\nmango\nzebra');

    final sortedDesc = NoteTextTools.sortLines(
      const TextEditingValue(text: 'zebra\napple\nmango'),
      ascending: false,
    );
    expect(sortedDesc.text, 'zebra\nmango\napple');
  });

  testWidgets(
    'Markdown preview toggles cleanly and interactive checkboxes update body',
    (tester) async {
      final store = _MockItemStore();
      final appearance = AppearanceController(_MockAppearanceStore());
      await appearance.load();

      await tester.pumpWidget(
        MaterialApp(
          home: NoteEditorPage(
            repository: store,
            appearance: appearance,
            txtFiles: _MockTxtFiles(),
            initialText: '# Release Checklist\n- [ ] Verify offline sync',
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('format-toggle-markdown-preview')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('note-markdown-preview')), findsOneWidget);
      expect(find.text('Release Checklist'), findsOneWidget);
      expect(find.byKey(const Key('note-editor-accessory-bar')), findsNothing);

      // Tap the task row to check it off
      await tester.tap(find.byKey(const Key('md-task-line-1')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('format-toggle-markdown-preview')));
      await tester.pumpAndSettle();

      final controller = tester
          .widget<TextField>(find.byKey(const Key('note-editor-body')))
          .controller!;
      expect(controller.text, '# Release Checklist\n- [x] Verify offline sync');
    },
  );

  testWidgets(
    'Regex search matches patterns, supports capture groups, and handles invalid regex safely',
    (tester) async {
      final store = _MockItemStore();
      final appearance = AppearanceController(_MockAppearanceStore());
      await appearance.load();

      await tester.pumpWidget(
        MaterialApp(
          home: NoteEditorPage(
            repository: store,
            appearance: appearance,
            txtFiles: _MockTxtFiles(),
            initialText: 'Task 12 and Task 45',
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('note-editor-search-toggle')));
      await tester.pumpAndSettle();

      // Enable Regex mode
      await tester.tap(find.byKey(const Key('find-regex-toggle')));
      await tester.pumpAndSettle();

      // Invalid regex displays safely without throwing
      await tester.enterText(find.byKey(const Key('find-query-field')), '[bad');
      await tester.pumpAndSettle();
      expect(find.text('Invalid regex'), findsOneWidget);

      // Valid capture pattern
      await tester.enterText(
        find.byKey(const Key('find-query-field')),
        r'Task (\d+)',
      );
      await tester.pumpAndSettle();
      expect(find.text('1 of 2'), findsOneWidget);

      await tester.tap(find.byKey(const Key('find-toggle-replace')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('replace-query-field')),
        r'#$1',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('replace-all-button')));
      await tester.pumpAndSettle();

      final controller = tester
          .widget<TextField>(find.byKey(const Key('note-editor-body')))
          .controller!;
      expect(controller.text, '#12 and #45');
    },
  );

  testWidgets(
    'Multi-tab switcher preserves isolated drafts and keeps UI hidden until 2+ tabs open',
    (tester) async {
      final store = _MockItemStore();
      await store.createText('Saved Note Alpha\nDetails here');
      final appearance = AppearanceController(_MockAppearanceStore());
      await appearance.load();

      await tester.pumpWidget(
        MaterialApp(
          home: NoteEditorPage(
            repository: store,
            appearance: appearance,
            txtFiles: _MockTxtFiles(),
            initialText: 'First Draft',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Single tab hides tab strip
      expect(find.byKey(const Key('note-editor-tab-strip')), findsNothing);

      // Open note picker & pick saved note in new tab
      await tester.tap(find.byKey(const Key('note-editor-add-tab')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('tab-picker-note-1')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('note-editor-tab-strip')), findsOneWidget);
      var controller = tester
          .widget<TextField>(find.byKey(const Key('note-editor-body')))
          .controller!;
      expect(controller.text, 'Saved Note Alpha\nDetails here');

      // Switch back to Tab 0 and confirm draft preserved
      await tester.tap(find.byKey(const Key('editor-tab-0')));
      await tester.pumpAndSettle();
      controller = tester
          .widget<TextField>(find.byKey(const Key('note-editor-body')))
          .controller!;
      expect(controller.text, 'First Draft');

      // Close Tab 1 cleanly
      await tester.tap(find.byKey(const Key('editor-tab-close-1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('note-editor-tab-strip')), findsNothing);
    },
  );

  testWidgets(
    'NoteDiffPage computes diffs and merges competing conflict notes',
    (tester) async {
      final diff = computeLineDiff('a\nb', 'a\nc\nd');
      expect(diff.where((h) => h.kind == DiffLineKind.added).length, 2);
      expect(diff.where((h) => h.kind == DiffLineKind.removed).length, 1);

      final store = _MockItemStore();
      final orig = LocalItem(
        id: 'n1',
        body: 'Line One\nOriginal Two',
        createdAt: DateTime.utc(2026),
        isPinned: false,
      );
      final conflict = LocalItem(
        id: 'conflict-n1-123',
        body: 'Line One\nConflict Two',
        createdAt: DateTime.utc(2026),
        isPinned: false,
      );
      store.items.addAll([orig, conflict]);

      final appearance = AppearanceController(_MockAppearanceStore());
      await appearance.load();

      await tester.pumpWidget(
        MaterialApp(
          home: NoteEditorPage(
            repository: store,
            appearance: appearance,
            txtFiles: _MockTxtFiles(),
            item: conflict,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('conflict-compare-button')));
      await tester.pumpAndSettle();

      expect(find.byType(NoteDiffPage), findsOneWidget);
      expect(find.text('+1 added'), findsOneWidget);
      expect(find.text('-1 removed'), findsOneWidget);

      await tester.tap(find.byKey(const Key('diff-merge-both')));
      await tester.pumpAndSettle();

      final controller = tester
          .widget<TextField>(find.byKey(const Key('note-editor-body')))
          .controller!;
      expect(controller.text, contains('Conflict Two'));
      expect(controller.text, contains('Original Two'));
    },
  );
}
