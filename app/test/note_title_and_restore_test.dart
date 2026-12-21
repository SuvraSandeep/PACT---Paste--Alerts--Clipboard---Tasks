import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pact/data/local_item_repository.dart';
import 'package:pact/features/inbox/document_capture_service.dart';
import 'package:pact/features/inbox/note_editor_page.dart';
import 'package:pact/features/inbox/note_title.dart';
import 'package:pact/features/inbox/txt_file_service.dart';
import 'package:pact/settings/appearance_settings.dart';

class _MemoryAppearanceStore implements AppearanceStore {
  AppearanceSettings value = const AppearanceSettings();

  @override
  Future<AppearanceSettings> load() async => value;

  @override
  Future<void> save(AppearanceSettings settings) async => value = settings;
}

class _NoTxtFiles implements TxtFileService {
  @override
  Future<TxtDocument?> open() async => null;

  @override
  Future<bool> saveAs(String suggestedName, String body) async => false;
}

Future<void> _pumpFrames(WidgetTester tester, [int count = 6]) async {
  for (var i = 0; i < count; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 25));
    await tester.pump(const Duration(milliseconds: 40));
  }
}

Future<void> _pumpUntil(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 80; i++) {
    if (done()) return;
    await Future<void>.delayed(const Duration(milliseconds: 25));
    await tester.pump();
  }
}

Future<LocalItemRepository> _openRepository() async {
  final dir = await Directory.systemTemp.createTemp('pact_title_test_');
  return LocalItemRepository.openAt(
    '${dir.path}${Platform.pathSeparator}test.sqlite',
  );
}

/// Opens the editor from a launcher page and records what it returns.
Future<void> _openEditor(
  WidgetTester tester,
  LocalItemRepository repo,
  AppearanceController appearance,
  void Function(bool?) onClosed, {
  LocalItem? item,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              key: const Key('launch-editor'),
              onPressed: () async {
                final saved = await Navigator.push<bool>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => NoteEditorPage(
                      repository: repo,
                      appearance: appearance,
                      txtFiles: _NoTxtFiles(),
                      item: item,
                    ),
                  ),
                );
                onClosed(saved);
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(const Key('launch-editor')));
  await _pumpUntil(
    tester,
    () => find.byKey(const Key('note-editor-topic-name')).evaluate().isNotEmpty,
  );
  await _pumpFrames(tester);
}

void main() {
  testWidgets(
    'a title on its own saves a note, and reopening shows the title once',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.runAsync(() async {
        final repo = await _openRepository();
        final appearance = AppearanceController(_MemoryAppearanceStore());
        await appearance.load();
        bool? closedWith;
        try {
          await _openEditor(tester, repo, appearance, (v) => closedWith = v);
          expect(find.text('Title'), findsOneWidget);
          await tester.enterText(
            find.byKey(const Key('note-editor-topic-name')),
            'Shopping (fake)',
          );
          await _pumpFrames(tester, 2);
          await tester.tap(find.text('Save'));
          await _pumpUntil(tester, () => closedWith != null);
          expect(closedWith, isTrue);
          await _pumpUntil(
            tester,
            () => find.byKey(const Key('note-editor-body')).evaluate().isEmpty,
          );

          final notes = await repo.listItems();
          expect(notes, hasLength(1));
          expect(notes.single.body, 'Shopping (fake)');
          final topics = await repo.listCollections('topic');
          expect(topics.single.name, 'Shopping (fake)');
          expect(notes.single.topicIds, [topics.single.id]);

          // Reopening shows the title, and an empty note under it.
          closedWith = null;
          await _openEditor(
            tester,
            repo,
            appearance,
            (v) => closedWith = v,
            item: notes.single,
          );
          await _pumpUntil(
            tester,
            () => find.text('Shopping (fake)').evaluate().isNotEmpty,
          );
          final body = tester.widget<TextField>(
            find.byKey(const Key('note-editor-body')),
          );
          expect(body.controller!.text, isEmpty);
        } finally {
          await repo.close();
        }
      });
    },
  );

  testWidgets('an empty note is refused before any topic is created', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.runAsync(() async {
      final repo = await _openRepository();
      final appearance = AppearanceController(_MemoryAppearanceStore());
      await appearance.load();
      try {
        await _openEditor(tester, repo, appearance, (_) {});
        await tester.tap(find.text('Save'));
        await _pumpFrames(tester, 4);
        expect(
          find.text('Write a title or a note before saving.'),
          findsOneWidget,
        );
        expect(await repo.listItems(), isEmpty);
        expect(await repo.listCollections('topic'), isEmpty);
      } finally {
        await repo.close();
      }
    });
  });

  testWidgets(
    'a title used in another folder is explained while typing and can be saved there',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.runAsync(() async {
        final repo = await _openRepository();
        final appearance = AppearanceController(_MemoryAppearanceStore());
        await appearance.load();
        bool? closedWith;
        try {
          final work = await repo.createCollection('folder', 'Work (fake)');
          final topic = await repo.createCollection(
            'topic',
            'Sprint plan',
            parentFolderId: work.id,
          );
          await _openEditor(tester, repo, appearance, (v) => closedWith = v);
          await tester.enterText(
            find.byKey(const Key('note-editor-topic-name')),
            'sprint PLAN',
          );
          await _pumpFrames(tester, 2);
          expect(
            find.textContaining('is already a title in Work (fake)'),
            findsOneWidget,
          );
          await tester.tap(
            find.byKey(const Key('note-editor-use-title-folder')),
          );
          // The field's error text fades out.
          await _pumpFrames(tester, 10);
          expect(find.textContaining('is already a title'), findsNothing);

          await tester.enterText(
            find.byKey(const Key('note-editor-body')),
            'Fake agenda',
          );
          await _pumpFrames(tester, 2);
          await tester.tap(find.text('Save'));
          await _pumpUntil(tester, () => closedWith != null);
          expect(closedWith, isTrue);
          final note = (await repo.listItems()).single;
          expect(note.folderId, work.id);
          expect(note.topicIds, [topic.id]);
        } finally {
          await repo.close();
        }
      });
    },
  );

  testWidgets('Enter in the title moves to the note and Ctrl+S saves', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.runAsync(() async {
      final repo = await _openRepository();
      final appearance = AppearanceController(_MemoryAppearanceStore());
      await appearance.load();
      bool? closedWith;
      try {
        await _openEditor(tester, repo, appearance, (v) => closedWith = v);
        await tester.tap(find.byKey(const Key('note-editor-topic-name')));
        await tester.enterText(
          find.byKey(const Key('note-editor-topic-name')),
          'Ideas (fake)',
        );
        await tester.testTextInput.receiveAction(TextInputAction.next);
        await _pumpFrames(tester, 2);
        final body = tester.widget<TextField>(
          find.byKey(const Key('note-editor-body')),
        );
        expect(body.focusNode!.hasFocus, isTrue);

        await tester.enterText(
          find.byKey(const Key('note-editor-body')),
          'Fake idea one',
        );
        await _pumpFrames(tester, 2);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await _pumpUntil(tester, () => closedWith != null);
        expect(closedWith, isTrue);
        expect((await repo.listItems()).single.body, 'Fake idea one');
      } finally {
        await repo.close();
      }
    });
  });

  test('restoring a note from the Bin keeps its title', () async {
    final repo = await _openRepository();
    try {
      final topic = await repo.createCollection('topic', 'Recipe (fake)');
      final note = await repo.createTextInFolder(
        'Fake toast steps',
        LocalItemRepository.inboxFolderId,
        topicIds: [topic.id],
      );
      await repo.delete(note.id);
      final restored = await repo.restoreFromBin(note.id);
      expect(restored.topicIds, [topic.id]);
      final listed = (await repo.listItems()).single;
      expect(listed.topicIds, [topic.id]);

      final second = await repo.createTextInFolder(
        'Second fake note',
        LocalItemRepository.inboxFolderId,
        topicIds: [topic.id],
      );
      await repo.delete(second.id);
      expect(await repo.restoreAllFromBin(), 1);
      final all = await repo.listItems();
      expect(all.every((item) => item.topicIds.contains(topic.id)), isTrue);
    } finally {
      await repo.close();
    }
  });

  test('text scan errors explain the cause without photo content', () {
    final converter = TextScanException.from(
      PlatformException(
        code: 'InputImageConverterError',
        message: 'java.lang.IllegalArgumentException',
      ),
    );
    expect(converter.code, 'InputImageConverterError');
    expect(converter.userMessage, contains('could not be read'));

    final other = TextScanException.from(
      PlatformException(code: 'TextRecognizerError', message: 'boom'),
    );
    expect(other.userMessage, contains('code TextRecognizerError'));

    final file = TextScanException.from(
      const FileSystemException('missing', '/fake/path.image'),
    );
    expect(file.userMessage, isNot(contains('/fake/path')));
  });
  testWidgets(
    'a note without a name gets one from its first line, never a shared one',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.runAsync(() async {
        final repo = await _openRepository();
        final appearance = AppearanceController(_MemoryAppearanceStore());
        await appearance.load();
        try {
          for (var i = 0; i < 2; i++) {
            bool? closedWith;
            await tester.pumpWidget(const SizedBox.shrink());
            await _pumpFrames(tester, 2);
            await _openEditor(tester, repo, appearance, (v) => closedWith = v);
            // A new note starts with the cursor in its name.
            final name = tester.widget<TextField>(
              find.byKey(const Key('note-editor-topic-name')),
            );
            expect(name.focusNode!.hasFocus, isTrue);
            await tester.enterText(
              find.byKey(const Key('note-editor-body')),
              '# Fake groceries\nmilk and bread',
            );
            await _pumpFrames(tester, 2);
            // The automatic name is shown before saving.
            expect(find.text('Fake groceries'), findsOneWidget);
            expect(
              find.text('Automatic name. Type to change it.'),
              findsOneWidget,
            );
            await tester.tap(find.text('Save'));
            await _pumpUntil(tester, () => closedWith != null);
            expect(closedWith, isTrue);
            await _pumpUntil(
              tester,
              () =>
                  find.byKey(const Key('note-editor-body')).evaluate().isEmpty,
            );
          }
          final names = (await repo.listCollections('topic'))
              .map((t) => t.name)
              .toSet();
          expect(names, {'Fake groceries', 'Fake groceries (2)'});
          final notes = await repo.listItems();
          expect(notes.every((n) => n.topicIds.length == 1), isTrue);
          expect(notes.first.topicIds, isNot(notes.last.topicIds));
        } finally {
          await repo.close();
        }
      });
    },
  );

  test('automatic names read like names', () {
    final day = DateTime(2026, 12, 20);
    expect(defaultNoteTitle('# Plan\nmore', now: day), 'Plan');
    expect(defaultNoteTitle('- [ ] buy milk', now: day), 'buy milk');
    expect(defaultNoteTitle('```\ncode', now: day), 'code');
    expect(defaultNoteTitle('   \n***', now: day), 'Note 20 Dec 2026');
    expect(
      defaultNoteTitle('[ ] milk', todo: true, now: day),
      'To-do list 20 Dec 2026',
    );
    final long = defaultNoteTitle(
      'This fake first line is much longer than any sensible note name',
      now: day,
    );
    expect(long.length, lessThanOrEqualTo(autoTitleMaxLength));
    expect(long.endsWith(' '), isFalse);
  });

  test('available topic names skip names already in use', () async {
    final repo = await _openRepository();
    try {
      expect(await repo.availableTopicName('Ideas (fake)'), 'Ideas (fake)');
      await repo.createCollection('topic', 'Ideas (fake)');
      expect(await repo.availableTopicName('ideas (FAKE)'), 'ideas (FAKE) (2)');
      expect(await repo.availableTopicName('   '), 'Note');
    } finally {
      await repo.close();
    }
  });
}
