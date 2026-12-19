import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pact/data/local_item_repository.dart';
import 'package:pact/features/inbox/folder_lock_service.dart';
import 'package:pact/features/inbox/note_editor_page.dart';
import 'package:pact/features/inbox/txt_file_service.dart';
import 'package:pact/features/shell/pact_shell.dart';
import 'package:pact/settings/appearance_settings.dart';

final Uint8List _samplePng = Uint8List.fromList(<int>[
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x06,
  0x00,
  0x00,
  0x00,
  0x1F,
  0x15,
  0xC4,
  0x89,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x44,
  0x41,
  0x54,
  0x78,
  0x9C,
  0x63,
  0x60,
  0x60,
  0x60,
  0x60,
  0x00,
  0x00,
  0x00,
  0x05,
  0x00,
  0x01,
  0x5E,
  0xF3,
  0x2A,
  0x3A,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4E,
  0x44,
  0xAE,
  0x42,
  0x60,
  0x82,
]);

class _MemoryAppearanceStore implements AppearanceStore {
  AppearanceSettings value = const AppearanceSettings(
    theme: PactTheme.dark,
    alignment: PactTextAlignment.left,
  );

  @override
  Future<AppearanceSettings> load() async => value;

  @override
  Future<void> save(AppearanceSettings settings) async {
    value = settings;
  }
}

class _CapturingTxtFiles implements TxtFileService {
  String? savedSuggestedName;
  String? savedBody;

  @override
  Future<TxtDocument?> open() async => null;

  @override
  Future<bool> saveAs(String suggestedName, String body) async {
    savedSuggestedName = suggestedName;
    savedBody = body;
    return true;
  }
}

Future<void> _pumpFrames(WidgetTester tester, [int count = 6]) async {
  for (var i = 0; i < count; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 25));
    await tester.pump(const Duration(milliseconds: 40));
  }
}

Future<void> _pumpUntilFound(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 80; i++) {
    if (finder.evaluate().isNotEmpty) return;
    await Future<void>.delayed(const Duration(milliseconds: 25));
    await tester.pump();
  }
}

Future<void> _pumpUntilGone(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 80; i++) {
    if (finder.evaluate().isEmpty) return;
    await Future<void>.delayed(const Duration(milliseconds: 25));
    await tester.pump();
  }
}

void main() {
  testWidgets(
    'Note uses Topic name instead of first line, To-Do is a separate checkable section, and Photos filters public photo-notes',
    (tester) async {
      tester.view.physicalSize = const Size(1180, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.runAsync(() async {
        final dir = await Directory.systemTemp.createTemp(
          'pact_topic_todo_test_',
        );
        final repo = await LocalItemRepository.openAt(
          '${dir.path}${Platform.pathSeparator}test.sqlite',
        );
        final appearance = AppearanceController(_MemoryAppearanceStore());
        await appearance.load();
        final txtFiles = _CapturingTxtFiles();

        try {
          // 1) A public note with attached photo
          final photoTopic = await repo.createCollection('topic', 'Trip Snaps');
          final photoNote = await repo.createTextInFolder(
            'First line is regular body\nSecond line details',
            LocalItemRepository.inboxFolderId,
            topicIds: [photoTopic.id],
          );
          await repo.importPhoto(
            'beach.png',
            Stream<List<int>>.value(_samplePng),
            folderId: LocalItemRepository.inboxFolderId,
            noteId: photoNote.id,
          );

          // 2) A private locked folder note with attached photo (must be excluded in Photos filter)
          final secretFolder = await repo.createCollection(
            'folder',
            'Private Docs',
            isLocked: true,
            passcodeHash: await hashFolderPasscode('1234'),
          );
          final secretTopic = await repo.createCollection(
            'topic',
            'Passport',
            parentFolderId: secretFolder.id,
          );
          final secretNote = await repo.createTextInFolder(
            'Secret scan note',
            secretFolder.id,
            topicIds: [secretTopic.id],
          );
          await repo.importPhoto(
            'passport.png',
            Stream<List<int>>.value(_samplePng),
            folderId: secretFolder.id,
            noteId: secretNote.id,
          );

          await tester.pumpWidget(
            MaterialApp(
              home: PactShell(
                openRepository: () async => repo,
                appearance: appearance,
                txtFiles: txtFiles,
              ),
            ),
          );
          await _pumpUntilFound(
            tester,
            find.byKey(Key('note-${photoNote.id}')),
          );
          await _pumpFrames(tester);

          // 1. Topic ('Trip Snaps') is shown as note name, and line 1 stays intact inside body.
          expect(find.text('Trip Snaps'), findsWidgets);
          expect(
            find.text('First line is regular body\nSecond line details'),
            findsOneWidget,
          );

          // Create a new note via NoteEditorPage with explicit Topic name + multi-line body
          await tester.tap(find.byKey(const Key('new-note')));
          await _pumpUntilFound(
            tester,
            find.byKey(const Key('note-editor-topic-name')),
          );
          await _pumpFrames(tester, 12);

          await tester.enterText(
            find.byKey(const Key('note-editor-topic-name')),
            'Meeting Brief',
          );
          await tester.enterText(
            find.byKey(const Key('note-editor-body')),
            'Line one body\nLine two body',
          );
          await _pumpFrames(tester, 4);
          await tester.tap(find.byTooltip('Save as .txt'));
          await _pumpFrames(tester, 6);
          // Exporting uses Topic name, NEVER first line of body!
          expect(txtFiles.savedSuggestedName, 'Meeting Brief');

          await tester.tap(find.text('Save'));
          await _pumpUntilGone(
            tester,
            find.byKey(const Key('note-editor-body')),
          );
          await _pumpUntilFound(
            tester,
            find.text('Line one body\nLine two body'),
          );
          await _pumpFrames(tester, 12);

          expect(find.text('Meeting Brief'), findsWidgets);
          expect(find.text('Line one body\nLine two body'), findsOneWidget);

          // 2. Photos filter shows ONLY notes with photos attached, excluding notes without
          //    photos ('Meeting Brief') and excluding private photos ('Passport').
          await tester.tap(find.byKey(const Key('sidebar-view-photos')));
          await _pumpUntilGone(
            tester,
            find.text('Line one body\nLine two body'),
          );
          await _pumpFrames(tester);
          expect(find.byKey(Key('note-${photoNote.id}')), findsOneWidget);
          expect(find.text('Line one body\nLine two body'), findsNothing);
          expect(find.text('Passport'), findsNothing);
          expect(find.text('Secret scan note'), findsNothing);

          // Return to All notes
          await tester.tap(find.byKey(const Key('this-device-tab')));
          await _pumpUntilFound(
            tester,
            find.text('Line one body\nLine two body'),
          );
          await _pumpFrames(tester);
          expect(find.text('Meeting Brief'), findsWidgets);

          // 3. Dedicated To-Do section: completely separate from Notes, Folder->Topic hierarchy,
          //    and ANY plain line can be marked done!
          await tester.tap(find.byKey(const Key('sidebar-spaces-header')));
          await _pumpFrames(tester);
          await tester.ensureVisible(
            find.byKey(const Key('sidebar-section-todo')),
          );
          await _pumpFrames(tester);
          await tester.tap(find.byKey(const Key('sidebar-section-todo')));
          await _pumpUntilFound(
            tester,
            find.byKey(const Key('todo-all-folders')),
          );
          await _pumpFrames(tester);

          // Notes must not leak into To-Do!
          expect(find.byKey(Key('note-${photoNote.id}')), findsNothing);
          expect(
            find.text('First line is regular body\nSecond line details'),
            findsNothing,
          );
          expect(find.text('Line one body\nLine two body'), findsNothing);
          expect(find.byKey(const Key('todo-all-folders')), findsOneWidget);
          expect(find.byKey(const Key('todo-new-folder')), findsOneWidget);
          expect(find.byKey(const Key('todo-new-topic')), findsOneWidget);

          await tester.tap(find.byKey(const Key('new-todo')));
          await _pumpUntilFound(
            tester,
            find.byKey(const Key('todo-line-text-0')),
          );
          await _pumpFrames(tester, 20);

          await tester.enterText(
            find.byKey(const Key('note-editor-topic-name')),
            'Groceries',
          );
          await tester.enterText(
            find.byKey(const Key('todo-line-text-0')),
            'Buy milk',
          );
          await tester.tap(find.byKey(const Key('todo-add-line')));
          await _pumpUntilFound(
            tester,
            find.byKey(const Key('todo-line-text-1')),
          );
          await _pumpFrames(tester, 4);

          await tester.enterText(
            find.byKey(const Key('todo-line-text-1')),
            'Call mom',
          );
          // Mark line 0 done inside the editor
          await tester.tap(find.byKey(const Key('todo-line-check-0')));
          await _pumpFrames(tester, 4);

          await tester.tap(find.text('Save'));
          await _pumpUntilGone(
            tester,
            find.byKey(const Key('todo-line-text-0')),
          );
          await _pumpUntilFound(tester, find.text('1 of 2 complete'));
          await _pumpFrames(tester, 12);

          expect(find.text('Groceries'), findsWidgets);
          expect(find.text('Buy milk'), findsOneWidget);
          expect(find.text('Call mom'), findsOneWidget);
          expect(find.text('1 of 2 complete'), findsOneWidget);

          // Tap line 1 directly on card to mark it done too!
          final savedTodos = (await repo.listItems())
              .where((item) => isTodoNoteBody(item.body))
              .toList();
          expect(savedTodos, hasLength(1));
          await tester.tap(
            find.byKey(Key('todo-card-toggle-${savedTodos.single.id}-1')),
          );
          await _pumpUntilFound(tester, find.text('2 of 2 complete'));
          await _pumpFrames(tester);

          final reloadedTodo = (await repo.activeTextNote(
            savedTodos.single.id,
          ))!;
          expect(reloadedTodo.body, '[x] Buy milk\n[x] Call mom');

          // Switch back to Notes -> To-Do list MUST NOT appear in Notes!
          await tester.tap(find.byKey(const Key('this-device-tab')));
          await _pumpUntilFound(
            tester,
            find.text('Line one body\nLine two body'),
          );
          await _pumpFrames(tester);
          expect(find.byKey(Key('note-${savedTodos.single.id}')), findsNothing);
          expect(find.text('Buy milk'), findsNothing);
          expect(find.text('Call mom'), findsNothing);
          expect(find.text('Meeting Brief'), findsWidgets);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await _pumpFrames(tester, 3);
          appearance.dispose();
          await repo.close();
          try {
            if (await dir.exists()) await dir.delete(recursive: true);
          } catch (_) {}
        }
      });
    },
  );
}
