import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pact/data/local_item_repository.dart';
import 'package:pact/features/devices/lan_diagnostic_panel.dart';
import 'package:pact/features/inbox/note_editor_page.dart';
import 'package:pact/features/inbox/txt_file_service.dart';
import 'package:pact/features/shell/pact_shell.dart';
import 'package:pact/settings/appearance_settings.dart';
import 'package:pact/sync/noise_lan_node.dart';
import 'package:pact/sync/trusted_peer_store.dart';
import 'package:pact/sync/web_relay_client.dart';
import 'package:pact/sync/web_sync_controller.dart';

// 1x1 valid transparent PNG bytes for attachment UI and import tests.
final Uint8List _samplePngBytes = Uint8List.fromList(<int>[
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

Future<int> _freePort() async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = server.port;
  await server.close();
  return port;
}

Future<void> _pumpUntilFound(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 80; i++) {
    if (finder.evaluate().isNotEmpty) return;
    await Future<void>.delayed(const Duration(milliseconds: 25));
    await tester.pump();
  }
}

Future<void> _pumpFrames(WidgetTester tester, [int count = 6]) async {
  for (var i = 0; i < count; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 25));
    await tester.pump();
  }
}

class _MemoryAppearanceStore implements AppearanceStore {
  AppearanceSettings _value = const AppearanceSettings();

  @override
  Future<AppearanceSettings> load() async => _value;

  @override
  Future<void> save(AppearanceSettings settings) async {
    _value = settings;
  }
}

void main() {
  tearDown(WebSyncController.instance.clearAll);

  test('Smart Tags folder, note photo attachments, and folder move cascade work cleanly', () async {
    final dir = await Directory.systemTemp.createTemp('pact_attach_nfc_');
    final repo = await LocalItemRepository.openAt(
      '${dir.path}${Platform.pathSeparator}items.sqlite',
    );
    try {
      final nfcFolder = await repo.ensureSmartTagsFolder();
      expect(nfcFolder.id, LocalItemRepository.smartTagsFolderId);
      expect(nfcFolder.name, 'Smart Tags (NFC)');

      final work = await repo.createCollection('folder', 'Work');
      final note = await repo.createTextInFolder('Tag body note', nfcFolder.id);
      final imported = await repo.importPhoto(
        'tag-photo.png',
        Stream<List<int>>.value(_samplePngBytes),
        folderId: note.folderId,
        noteId: note.id,
      );
      expect(imported.photo.noteId, note.id);

      final attached = await repo.photosForNote(note.id);
      expect(attached.map((p) => p.id), [imported.photo.id]);
      final batch = await repo.photosForNotes([note.id]);
      expect(batch[note.id]?.length, 1);

      // Moving note cascades folder_id to attached photo.
      await repo.moveItemToFolder(note.id, work.id);
      final movedPhoto = (await repo.photosForNote(note.id)).single;
      expect(movedPhoto.folderId, work.id);

      // Detaching clears note_id without deleting photo or note.
      await repo.detachPhotoFromNote(imported.photo.id);
      expect(await repo.photosForNote(note.id), isEmpty);
      expect(
        (await repo.listPhotos(folderId: work.id)).single.id,
        imported.photo.id,
      );
    } finally {
      await repo.close();
      await dir.delete(recursive: true);
    }
  });

  test('NoiseLanNode clipboard pull & push require explicit opt-in peer permission', () async {
    final dir = await Directory.systemTemp.createTemp('pact_clip_lan_');
    final repoA = await LocalItemRepository.openAt(
      '${dir.path}${Platform.pathSeparator}a.sqlite',
    );
    final repoB = await LocalItemRepository.openAt(
      '${dir.path}${Platform.pathSeparator}b.sqlite',
    );
    final nodeA = await NoiseLanNode.open(
      repoA,
      testSeed: Uint8List.fromList(List.filled(32, 3)),
    );
    final nodeB = await NoiseLanNode.open(
      repoB,
      testSeed: Uint8List.fromList(List.filled(32, 7)),
    );
    var clipboardA = 'initial-a';
    var clipboardB = 'from-device-b';
    nodeA.clipboardReader = () async => clipboardA;
    nodeA.clipboardWriter = (text) async => clipboardA = text;
    nodeB.clipboardReader = () async => clipboardB;
    nodeB.clipboardWriter = (text) async => clipboardB = text;

    try {
      final portA = await _freePort();
      final portB = await _freePort();
      await nodeA.start('127.0.0.1', listenPort: portA);
      await nodeB.start('127.0.0.1', listenPort: portB);
      await repoA.trustOwnDevice(nodeB.peerId, actorId: 'actor-b');
      await repoB.trustOwnDevice(nodeA.peerId, actorId: 'actor-a');

      expect(await repoB.isPeerClipboardAllowed(nodeA.peerId), isFalse);

      // Blocked while allow_clipboard is OFF on Device B.
      await expectLater(
        () => nodeA.pullClipboard('127.0.0.1', nodeB.peerId, remotePort: portB),
        throwsStateError,
      );

      // Enable on Device B -> Get Clipboard & Send Clipboard succeed.
      await repoB.setPeerClipboardAllowed(nodeA.peerId, allowed: true);
      expect(await repoB.isPeerClipboardAllowed(nodeA.peerId), isTrue);

      final pulled = await nodeA.pullClipboard(
        '127.0.0.1',
        nodeB.peerId,
        remotePort: portB,
      );
      expect(pulled, 'from-device-b');

      await nodeA.pushClipboard(
        '127.0.0.1',
        nodeB.peerId,
        'pushed-from-a',
        remotePort: portB,
      );
      expect(clipboardB, 'pushed-from-a');
    } finally {
      await nodeA.close();
      await nodeB.close();
      await repoA.close();
      await repoB.close();
      await dir.delete(recursive: true);
    }
  });

  testWidgets('LanDiagnosticPanel opens QR URL dialog cleanly at top', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('pact_url_qr_');
      final repo = await LocalItemRepository.openAt(
        '${dir.path}${Platform.pathSeparator}notes.sqlite',
      );
      NoiseLanNode? node;
      try {
        node = await NoiseLanNode.open(
          repo,
          testSeed: Uint8List.fromList(List.filled(32, 9)),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: LanDiagnosticPanel(
                openNode: () async => node!,
                peerStore: TrustedPeerStore(directory: dir),
                autoCheckNearby: false,
              ),
            ),
          ),
        );
        await _pumpFrames(tester, 8);
        expect(find.byKey(const Key('pact-web-url-box')), findsOneWidget);
        expect(find.byKey(const Key('pact-web-open-url')), findsOneWidget);
        expect(find.byKey(const Key('pact-web-share-url')), findsOneWidget);

        await tester.tap(find.byKey(const Key('pact-web-qr-url')));
        await _pumpUntilFound(
          tester,
          find.byKey(const Key('pact-web-qr-dialog')),
        );
        expect(find.byKey(const Key('pact-web-qr-dialog')), findsOneWidget);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await _pumpFrames(tester, 2);
        await node?.stopListening();
        await repo.close();
        await dir.delete(recursive: true);
      }
    });
  });

  testWidgets('NoteEditorPage displays attached note photo cleanly', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('pact_editor_attach_');
      final repo = await LocalItemRepository.openAt(
        '${dir.path}${Platform.pathSeparator}notes.sqlite',
      );
      try {
        final note = await repo.createText('Note with image');
        final imported = await repo.importPhoto(
          'receipt.png',
          Stream<List<int>>.value(_samplePngBytes),
          folderId: note.folderId,
          noteId: note.id,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: NoteEditorPage(
              repository: repo,
              appearance: AppearanceController(_MemoryAppearanceStore()),
              txtFiles: const NativeTxtFileService(),
              item: note,
            ),
          ),
        );
        await _pumpUntilFound(
          tester,
          find.byKey(Key('note-attachment-${imported.photo.id}')),
        );
        expect(
          find.byKey(const Key('note-editor-attach-photo')),
          findsOneWidget,
        );
        expect(
          find.byKey(Key('note-attachment-${imported.photo.id}')),
          findsOneWidget,
        );
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await _pumpFrames(tester, 2);
        await repo.close();
        try {
          await dir.delete(recursive: true);
        } catch (_) {}
      }
    });
  });

  testWidgets(
    'PactShell shows Review & Save dialog for incoming Web proposal and saves on approval',
    (tester) async {
      tester.view.physicalSize = const Size(900, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.runAsync(() async {
        final dir = await Directory.systemTemp.createTemp('pact_review_popup_');
        final repo = await LocalItemRepository.openAt(
          '${dir.path}${Platform.pathSeparator}notes.sqlite',
        );
        final prepared = WebPreparedSession(
          sid: 'A' * 22,
          shortCode: 'ABCD23',
          safetyCode: '111 222 333 444',
          confirmDigest: 'cd',
          expiresAtSeconds: 9999999999,
          nativeToken: 'nt',
          trafficKeyBytes: WebRelayClient.pad32([5]),
        );
        try {
          await tester.pumpWidget(
            MaterialApp(
              home: PactShell(
                appearance: AppearanceController(_MemoryAppearanceStore()),
                openRepository: () async => repo,
              ),
            ),
          );
          await _pumpFrames(tester, 8);

          final session = WebActiveBrowserSession(
            prepared: prepared,
            scope: const WebSyncScope(
              kind: WebSyncScopeKind.allNotes,
              label: 'All active notes',
            ),
            allowCopy: false,
            accessMode: WebAccessMode.reviewWrite,
            syncedCount: 0,
            digest: 'd',
            verifiedAt: DateTime.now(),
          );
          WebSyncController.instance.addSession(session);
          WebSyncController.instance.enqueueProposal(
            WebProposal(
              id: 'msg-review-1',
              sid: prepared.sid,
              kind: 'note_create',
              folderName: 'Inbox',
              body: 'Proposed note from browser!',
              createdAt: DateTime.now(),
            ),
          );

          await _pumpUntilFound(
            tester,
            find.byKey(const Key('web-review-proposal-dialog')),
          );
          expect(
            find.byKey(const Key('web-review-proposal-dialog')),
            findsOneWidget,
          );
          await tester.tap(find.byKey(const Key('web-proposal-save-btn')));
          await _pumpFrames(tester, 8);

          final savedNotes = await repo.listItems();
          expect(
            savedNotes.any((n) => n.body == 'Proposed note from browser!'),
            isTrue,
          );
        } finally {
          WebSyncController.instance.clearAll();
          await tester.pumpWidget(const SizedBox.shrink());
          await _pumpFrames(tester, 2);
          await repo.close();
          await dir.delete(recursive: true);
        }
      });
    },
  );

  testWidgets(
    'Smart Tags NFC folder opens from sidebar and shows NFC hardware banner cleanly',
    (tester) async {
      tester.view.physicalSize = const Size(900, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.runAsync(() async {
        final dir = await Directory.systemTemp.createTemp('pact_smart_tags_');
        final repo = await LocalItemRepository.openAt(
          '${dir.path}${Platform.pathSeparator}notes.sqlite',
        );
        try {
          await tester.pumpWidget(
            MaterialApp(
              home: PactShell(
                appearance: AppearanceController(_MemoryAppearanceStore()),
                openRepository: () async => repo,
              ),
            ),
          );
          await _pumpUntilFound(
            tester,
            find.byKey(const Key('sidebar-folders-header')),
          );
          await tester.tap(find.byKey(const Key('sidebar-folders-header')));
          await _pumpFrames(tester, 4);
          await _pumpUntilFound(
            tester,
            find.byKey(const Key('folder-smart-tags')),
          );

          final smartTagBtn = find.byKey(const Key('folder-smart-tags'));
          await tester.ensureVisible(smartTagBtn);
          await _pumpFrames(tester, 4);
          await tester.tap(smartTagBtn);
          await _pumpUntilFound(
            tester,
            find.byKey(const Key('smart-tags-nfc-banner')),
          );
          expect(
            find.byKey(const Key('smart-tags-nfc-banner')),
            findsOneWidget,
          );
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await _pumpFrames(tester, 2);
          await repo.close();
          await dir.delete(recursive: true);
        }
      });
    },
  );
}
