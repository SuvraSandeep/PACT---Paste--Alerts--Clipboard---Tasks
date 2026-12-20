import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pact/app/pact_app.dart';
import 'package:pact/data/local_item_repository.dart';
import 'package:pact/features/devices/lan_diagnostic_panel.dart';
import 'package:pact/features/inbox/txt_file_service.dart';
import 'package:pact/settings/appearance_settings.dart';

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
  Future<bool> pasteTextIfAbsent(String body) async {
    final value = body.trim();
    if (items.any((item) => item.body == value)) return false;
    await createText(value);
    return true;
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

class _AppearanceStore implements AppearanceStore {
  AppearanceSettings value = const AppearanceSettings();
  @override
  Future<AppearanceSettings> load() async => value;
  @override
  Future<void> save(AppearanceSettings settings) async {
    value = settings;
  }
}

class _TxtFiles implements TxtFileService {
  String? exported;
  @override
  Future<TxtDocument?> open() async =>
      const TxtDocument(name: 'draft.txt', body: 'Imported text');
  @override
  Future<bool> saveAs(String name, String body) async {
    exported = body;
    return true;
  }
}

class _PendingTxtFiles extends _TxtFiles {
  final completeExport = Completer<bool>();
  @override
  Future<bool> saveAs(String name, String body) => completeExport.future;
}

void main() {
  testWidgets('Android shell shows document scan and camera actions', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await tester.pumpWidget(
      PactApp(openRepository: () async => _MemoryStore()),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('scan-document')), findsOneWidget);
    expect(find.byKey(const Key('take-photo')), findsOneWidget);
    expect(find.byKey(const Key('open-files-shell')), findsOneWidget);
  });

  testWidgets(
    'Paste shows existing note feedback without creating a duplicate',
    (tester) async {
      final store = _MemoryStore();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.getData') {
              return {'text': 'Fake clipboard note'};
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });
      await tester.pumpWidget(
        PactApp(
          openRepository: () async => store,
          appearanceStore: _AppearanceStore(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('quick-paste')));
      await tester.pumpAndSettle();
      expect(store.items, hasLength(1));

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('quick-paste')));
      await tester.pumpAndSettle();
      expect(store.items, hasLength(1));
      expect(
        find.text('This text is already saved on this device.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('Settings theme and alignment change the app and editor', (
    tester,
  ) async {
    final appearance = _AppearanceStore();
    await tester.pumpWidget(
      PactApp(
        openRepository: () async => _MemoryStore(),
        appearanceStore: appearance,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('theme-light')));
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.byKey(const Key('theme-light')))).brightness,
      Brightness.light,
    );
    expect(appearance.value.theme, PactTheme.light);
    await tester.tap(find.byIcon(Icons.inbox_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('new-note')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Align center'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('note-editor-body')))
          .textAlign,
      TextAlign.center,
    );
    expect(appearance.value.alignment, PactTextAlignment.center);
  });

  testWidgets('Open .txt edits a copy and exports its current text', (
    tester,
  ) async {
    final store = _MemoryStore();
    final files = _TxtFiles();
    await tester.pumpWidget(
      PactApp(
        openRepository: () async => store,
        appearanceStore: _AppearanceStore(),
        txtFiles: files,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-files')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Text file (.txt)'));
    await tester.pumpAndSettle();
    expect(find.text('draft.txt'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('note-editor-body')),
      'Edited import',
    );
    await tester.tap(find.byTooltip('Save as .txt'));
    await tester.pumpAndSettle();
    expect(files.exported, 'Edited import');
    expect(store.items, isEmpty);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(store.items.single.body, 'Edited import');
  });

  testWidgets('export in progress keeps editor open and disables PACT save', (
    tester,
  ) async {
    final store = _MemoryStore();
    final files = _PendingTxtFiles();
    await tester.pumpWidget(
      PactApp(openRepository: () async => store, txtFiles: files),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-files')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Text file (.txt)'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('note-editor-body')), 'Draft');
    await tester.tap(find.byTooltip('Save as .txt'));
    await tester.pump();
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Save'))
          .onPressed,
      isNull,
    );
    await tester.tap(find.byTooltip('Back to notes'));
    await tester.pump();
    expect(find.byKey(const Key('note-editor-body')), findsOneWidget);
    expect(store.items, isEmpty);
    files.completeExport.complete(false);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Save'))
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('recovered edit is visible and opens review guidance', (
    tester,
  ) async {
    final store = _MemoryStore();
    store.items.addAll([
      LocalItem(
        id: 'original',
        body: 'Winning edit',
        createdAt: DateTime.utc(2026),
        isPinned: false,
      ),
      LocalItem(
        id: 'conflict-test',
        body: 'Recovered edit body',
        createdAt: DateTime.utc(2026),
        isPinned: false,
      ),
    ]);
    await tester.pumpWidget(PactApp(openRepository: () async => store));
    await tester.pumpAndSettle();
    expect(find.textContaining('Review two edits'), findsOneWidget);
    await tester.drag(find.byType(ListView).last, const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('Recovered edit'), findsOneWidget);
    await tester.tap(find.byKey(const Key('note-conflict-test')));
    await tester.pumpAndSettle();
    expect(find.text('Review recovered edit'), findsOneWidget);
    expect(
      find.textContaining('This copy preserves a competing edit'),
      findsOneWidget,
    );
  });

  testWidgets('Phone layout control switches from one to two columns', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = _MemoryStore();
    await store.createText('First');
    await store.createText('Second');
    await tester.pumpWidget(
      PactApp(
        openRepository: () async => store,
        appearanceStore: _AppearanceStore(),
      ),
    );
    await tester.pumpAndSettle();
    final before = tester.getSize(find.byKey(const Key('note-1'))).width;
    await tester.tap(find.byTooltip('Show grid'));
    await tester.pumpAndSettle();
    final after = tester.getSize(find.byKey(const Key('note-1'))).width;
    expect(after, lessThan(before * 0.7));
    expect(find.byTooltip('Note actions'), findsWidgets);
  });

  testWidgets('list and grid expose Bin and long press opens note actions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = _MemoryStore();
    await store.createText('Action test note');
    await tester.pumpWidget(
      PactApp(
        openRepository: () async => store,
        appearanceStore: _AppearanceStore(),
      ),
    );
    await tester.pumpAndSettle();
    final note = find.byKey(const Key('note-1'));

    expect(find.byTooltip('Move note to Recycle Bin'), findsOneWidget);
    await tester.tap(find.byTooltip('Move note to Recycle Bin'));
    await tester.pumpAndSettle();
    expect(find.text('Move note to Recycle Bin?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    await tester.longPress(note);
    await tester.pumpAndSettle();
    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('Copy'), findsOneWidget);
    expect(find.text('Pin'), findsOneWidget);
    expect(find.text('Move to Bin'), findsOneWidget);
    await tester.tap(find.text('Move to Bin'));
    await tester.pumpAndSettle();
    expect(find.text('Move note to Recycle Bin?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Show grid'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Move note to Recycle Bin'), findsOneWidget);
    await tester.longPress(note);
    await tester.pumpAndSettle();
    expect(find.text('Move to Bin'), findsOneWidget);
  });

  testWidgets(
    'Recycle Bin explains local-only retention and is reachable from navigation',
    (tester) async {
      await tester.pumpWidget(
        PactApp(openRepository: () async => _MemoryStore()),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('sidebar-spaces-header')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byIcon(Icons.delete_outline),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();
      await tester.tap(find.byIcon(Icons.delete_outline).first);
      await tester.pumpAndSettle();
      expect(find.text('Recycle Bin'), findsWidgets);
      expect(find.textContaining('Bin copies never sync'), findsOneWidget);
      expect(find.textContaining('for 30 days'), findsOneWidget);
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
        find.text('Nothing saved yet. Tap New Note to capture.'),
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

      await tester.tap(find.byKey(const Key('sidebar-spaces-header')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Tasks'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tasks'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Tasks are saved on this device. Task sync and reminders are still being built.',
        ),
        findsOneWidget,
      );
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
    expect(find.text('All notes'), findsWidgets);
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
    await tester.scrollUntilVisible(
      find.byKey(const Key('devices-radar-hub')),
      240,
      scrollable: find
          .descendant(of: devices, matching: find.byType(Scrollable))
          .first,
    );
    expect(find.byKey(const Key('devices-radar-hub')), findsOneWidget);
    await tester.tap(find.byIcon(Icons.inbox_outlined));
    await tester.pumpAndSettle();
    expect(tester.state(devices), same(originalState));
  });

  testWidgets(
    'device tabs explain an unverified peer without hiding local notes',
    (tester) async {
      final store = _MemoryStore();
      await store.createText('Local draft');
      await tester.pumpWidget(PactApp(openRepository: () async => store));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('note-1')), findsOneWidget);
      await tester.tap(find.byKey(const Key('connected-device-tab')));
      await tester.pumpAndSettle();
      expect(find.textContaining('No verified peer view yet'), findsOneWidget);
      expect(find.byKey(const Key('note-1')), findsNothing);
      await tester.tap(find.byKey(const Key('this-device-tab')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('note-1')), findsOneWidget);
    },
  );

  testWidgets(
    'Sidebar keeps Notes and To-Do separate, supports category filters and New To-Do',
    (tester) async {
      final store = _MemoryStore();
      await store.createText(
        'Socket sample\nfinal s = await Socket.connect(ip, 43127);',
      );
      await store.createText('[x] Handshake\n[ ] Gutter numbers');
      await tester.pumpWidget(
        PactApp(
          openRepository: () async => store,
          appearanceStore: _AppearanceStore(),
        ),
      );
      await tester.pumpAndSettle();

      // Notes section excludes To-Do lists; no inline #todo filter inside Notes.
      expect(find.byKey(const Key('floating-capture-capsule')), findsNothing);
      expect(find.byKey(const Key('sidebar-collapse-btn')), findsOneWidget);
      expect(find.text('#code'), findsNWidgets(2));
      expect(find.text('1 of 2 complete'), findsNothing);

      await tester.tap(find.byKey(const Key('sidebar-view-code')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Socket sample'), findsOneWidget);

      await tester.tap(find.byKey(const Key('this-device-tab')));
      await tester.pumpAndSettle();
      expect(find.text('1 of 2 complete'), findsNothing);

      // Dedicated To-Do section displays To-Do items separately and lets you add lines.
      await tester.tap(find.byKey(const Key('sidebar-spaces-header')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('sidebar-section-todo')));
      await tester.pumpAndSettle();
      expect(find.text('1 of 2 complete'), findsOneWidget);
      expect(find.textContaining('Socket sample'), findsNothing);

      await tester.tap(find.byKey(const Key('new-todo')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('note-editor-topic-name')), findsOneWidget);
      expect(find.byKey(const Key('todo-line-check-0')), findsOneWidget);
      expect(find.byKey(const Key('todo-line-text-0')), findsOneWidget);
    },
  );
}
