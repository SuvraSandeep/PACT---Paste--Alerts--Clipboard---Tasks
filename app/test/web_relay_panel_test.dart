import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pact/data/local_item_repository.dart';
import 'package:pact/features/devices/lan_diagnostic_panel.dart';
import 'package:pact/features/shell/pact_shell.dart';
import 'package:pact/settings/appearance_settings.dart';
import 'package:pact/sync/noise_lan_node.dart';
import 'package:pact/sync/trusted_peer_store.dart';
import 'package:pact/sync/web_relay_client.dart';
import 'package:pact/sync/web_sync_controller.dart';

Future<void> _pumpUntilFound(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 120; i++) {
    if (finder.evaluate().isNotEmpty) return;
    await Future<void>.delayed(const Duration(milliseconds: 25));
    await tester.pump();
  }
}

Future<void> _pumpFrames(WidgetTester tester, [int count = 10]) async {
  for (var i = 0; i < count; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 25));
    await tester.pump();
  }
}

void main() {
  testWidgets('PACT Web pairing failure appears beside Connect browser', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('pact_web_error_');
      LocalItemRepository? repo;
      NoiseLanNode? node;
      try {
        repo = await LocalItemRepository.openAt(
          '${dir.path}${Platform.pathSeparator}notes.sqlite',
        );
        node = await NoiseLanNode.open(repo, testSeed: Uint8List(32));
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: LanDiagnosticPanel(
                autoCheckNearby: false,
                peerStore: TrustedPeerStore(directory: dir),
                webRelayClient: _FakeWebRelayClient(failPairing: true),
                openNode: () async => node!,
              ),
            ),
          ),
        );
        await _pumpFrames(tester, 12);
        final field = find.byKey(const Key('web-sync-code-field'));
        await tester.ensureVisible(field);
        await tester.enterText(field, 'K7M9QP');
        final button = find.byKey(const Key('web-connect-btn'));
        await tester.ensureVisible(button);
        await tester.tap(button);
        await _pumpUntilFound(
          tester,
          find.byKey(const Key('web-connection-result')),
        );
        expect(
          find.textContaining('Could not open browser access choices'),
          findsOneWidget,
        );
      } finally {
        await node?.stopListening();
        await repo?.close();
        await dir.delete(recursive: true);
      }
    });
  });

  testWidgets('LanDiagnosticPanel renders PACT Web pairing & approval dialog', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.runAsync(() async {
      final peerDir = await Directory.systemTemp.createTemp(
        'pact_web_panel_test_',
      );
      LocalItemRepository? repo;
      NoiseLanNode? node;
      final fakeRelay = _FakeWebRelayClient();
      try {
        repo = await LocalItemRepository.openAt(
          '${peerDir.path}${Platform.pathSeparator}notes.sqlite',
        );
        await repo.createText('Note for browser check');
        node = await NoiseLanNode.open(repo, testSeed: Uint8List(32));

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: LanDiagnosticPanel(
                autoCheckNearby: false,
                peerStore: TrustedPeerStore(directory: peerDir),
                webRelayClient: fakeRelay,
                openNode: () async => node!,
              ),
            ),
          ),
        );
        await _pumpFrames(tester, 12);

        final field = find.byKey(const Key('web-sync-code-field'));
        await tester.ensureVisible(field);
        await tester.pump();
        await tester.enterText(field, 'K7M9QP');

        final connectBtn = find.byKey(const Key('web-connect-btn'));
        await tester.ensureVisible(connectBtn);
        await tester.pump();
        await tester.tap(connectBtn);
        await _pumpUntilFound(tester, find.byKey(const Key('web-approve-btn')));

        expect(find.text('111 222 333 444'), findsOneWidget);
        await tester.tap(find.byKey(const Key('web-approve-btn')));
        await _pumpUntilFound(
          tester,
          find.byKey(const Key('web-session-sid-123')),
        );

        expect(fakeRelay.approvedCount, 1);
        expect(find.byKey(const Key('web-session-sid-123')), findsOneWidget);
      } finally {
        await node?.stopListening();
        await repo?.close();
        await peerDir.delete(recursive: true);
      }
    });
  });

  testWidgets(
    'InboxPanel starter guide loads demo notes and PactShell shows live chip',
    (tester) async {
      tester.view.physicalSize = const Size(600, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.runAsync(() async {
        final dir = await Directory.systemTemp.createTemp('pact_phase_a_ui_');
        LocalItemRepository? repo;
        final session = WebActiveBrowserSession(
          prepared: WebPreparedSession(
            sid: 'live-chip-sid',
            shortCode: 'ABCD23',
            safetyCode: '123 456 789 012',
            confirmDigest: 'cd',
            expiresAtSeconds: 9999999999,
            nativeToken: 'nt',
            trafficKeyBytes: WebRelayClient.pad32([9]),
          ),
          scope: const WebSyncScope(
            kind: WebSyncScopeKind.allNotes,
            label: 'All active notes',
          ),
          allowCopy: false,
          syncedCount: 3,
          digest: 'dg',
          verifiedAt: DateTime.now(),
        );
        try {
          repo = await LocalItemRepository.openAt(
            '${dir.path}${Platform.pathSeparator}phase_a.sqlite',
          );
          WebSyncController.instance.addSession(session);
          await tester.pumpWidget(
            MaterialApp(
              home: PactShell(
                appearance: AppearanceController(_MemoryAppearanceStore()),
                openRepository: () async => repo!,
              ),
            ),
          );
          await _pumpUntilFound(
            tester,
            find.byKey(const Key('inbox-load-demo-notes-btn')),
          );
          expect(find.byKey(const Key('shell-web-live-chip')), findsOneWidget);

          final loadBtn = find.byKey(const Key('inbox-load-demo-notes-btn'));
          await tester.ensureVisible(loadBtn);
          await _pumpFrames(tester, 4);
          await tester.tap(loadBtn);
          await _pumpUntilFound(
            tester,
            find.textContaining('PACT SAMPLE · Welcome!'),
          );
          expect(find.textContaining('PACT SAMPLE · Welcome!'), findsOneWidget);

          // Delete demo notes and reload again to ensure pre-existing Demo/Guide collections do not throw.
          for (final item in await repo.listItems()) {
            await repo.delete(item.id);
          }
          await tester.pumpWidget(const SizedBox.shrink());
          await _pumpFrames(tester, 2);
          await tester.pumpWidget(
            MaterialApp(
              home: PactShell(
                appearance: AppearanceController(_MemoryAppearanceStore()),
                openRepository: () async => repo!,
              ),
            ),
          );
          await _pumpUntilFound(
            tester,
            find.byKey(const Key('inbox-load-demo-notes-btn')),
          );
          await tester.ensureVisible(loadBtn);
          await _pumpFrames(tester, 4);
          await tester.tap(loadBtn);
          await _pumpUntilFound(
            tester,
            find.textContaining('PACT SAMPLE · Welcome!'),
          );
          expect(find.textContaining('PACT SAMPLE · Welcome!'), findsWidgets);
        } finally {
          await WebSyncController.instance.removeAndRevoke(session);
          await repo?.close();
          await dir.delete(recursive: true);
        }
      });
    },
  );
}

class _FakeWebRelayClient extends WebRelayClient {
  _FakeWebRelayClient({this.failPairing = false});

  final bool failPairing;
  int approvedCount = 0;

  @override
  Future<WebPreparedSession> startPairing(String rawQrOrCode) async {
    if (failPairing) throw const WebRelayException('Fake pairing failure');
    return WebPreparedSession(
      sid: 'sid-123',
      shortCode: 'K7M9QP',
      safetyCode: '111 222 333 444',
      confirmDigest: 'confirm-digest-123',
      expiresAtSeconds: 9999999999,
      nativeToken: 'native-tok',
      trafficKeyBytes: WebRelayClient.pad32([1, 2, 3]),
    );
  }

  @override
  Future<WebActiveBrowserSession> approveAndSend({
    required WebPreparedSession prepared,
    required WebSyncScope scope,
    required bool allowCopy,
    required List<WebSyncedNotePayload> notes,
    WebAccessMode accessMode = WebAccessMode.viewOnly,
    bool allowClipboard = false,
    bool sendApprove = true,
    Set<String> previouslySentIds = const {},
  }) async {
    approvedCount++;
    return WebActiveBrowserSession(
      prepared: prepared,
      scope: scope,
      allowCopy: allowCopy,
      accessMode: accessMode,
      allowClipboard: allowClipboard || accessMode == WebAccessMode.admin,
      syncedCount: notes.length,
      digest: 'digest-1',
      verifiedAt: DateTime.now(),
    );
  }

  @override
  Future<List<WebBrowserCommand>> pullBrowserFrames(
    WebPreparedSession prepared, {
    required int afterSeq,
  }) async => const [];

  @override
  Future<void> ackBrowserFrames(
    WebPreparedSession prepared,
    int sequence,
  ) async {}

  @override
  Future<void> revoke(WebPreparedSession prepared) async {
    prepared.wipeKeys();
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
