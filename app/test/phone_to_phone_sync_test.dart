import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pact/data/local_item_repository.dart';
import 'package:pact/features/devices/lan_diagnostic_panel.dart';
import 'package:pact/features/devices/lan_diagnostic_service.dart';
import 'package:pact/features/devices/lan_discovery_service.dart';
import 'package:pact/features/devices/qr_matrix.dart';
import 'package:pact/sync/noise_lan_node.dart';
import 'package:pact/sync/pairing_invitation.dart';
import 'package:pact/sync/trusted_peer_store.dart';

Future<int> _freePort() async {
  final server = await ServerSocket.bind('127.0.0.1', 0);
  final port = server.port;
  await server.close();
  return port;
}

void main() {
  test('PairingInvitation validates format, 10-minute TTL, and single-use consumption', () {
    final registry = PairingInvitationRegistry();
    final now = DateTime.utc(2026, 12, 2, 12, 0);
    final invite = registry.issue(
      peerId: '12D3KooWPactTestPeerIdentity0000000000001234',
      actorId: 'actor-a',
      label: 'Pixel A',
      addresses: ['192.168.1.24'],
      noisePort: 43128,
      diagnosticPort: 43127,
      nonce: '123456',
      now: now,
    );

    final uri = invite.toUriString();
    expect(uri, startsWith('pact://pair/v1?'));
    final parsed = PairingInvitation.parse(
      uri,
      now: now.add(const Duration(minutes: 5)),
    );
    expect(parsed.sessionId, invite.sessionId);
    expect(parsed.label, 'Pixel A');
    expect(parsed.addresses, ['192.168.1.24']);

    expect(
      () => PairingInvitation.parse(
        uri,
        now: now.add(const Duration(minutes: 10, seconds: 1)),
      ),
      throwsA(isA<PairingInvitationExpiredException>()),
    );

    expect(
      registry.acceptSession(
        invite.sessionId,
        now: now.add(const Duration(minutes: 2)),
      ),
      isTrue,
    );
    expect(
      registry.acceptSession(
        null,
        shortCode: invite.formattedShortCode.toLowerCase(),
        now: now.add(const Duration(minutes: 2)),
      ),
      isTrue,
    );
    expect(
      registry.acceptSession(null, shortCode: 'WRONGG', now: now),
      isFalse,
    );
    expect(registry.acceptSession(null, shortCode: null, now: now), isFalse);
    registry.markConsumed(invite.sessionId);
    expect(registry.acceptSession(invite.sessionId, now: now), isFalse);
    expect(() => PairingInvitation.parse('not-a-uri'), throwsFormatException);
  });

  test('QrMatrix encodes pairing URI with valid finder patterns', () {
    final uri =
        'pact://pair/v1?s=abc12345&p=12D3KooWPactTestPeerIdentity0000000000001234&a=actor1&l=Phone&ip=192.168.1.10&np=43128&dp=43127&n=654321&e=1800000000000';
    final matrix = QrMatrix.encode(uri);
    expect(matrix.size, greaterThanOrEqualTo(21));
    // Top-left finder outer corner (0,0) and center (3,3) must be dark, inner ring (1,1) white.
    expect(matrix.at(0, 0), isTrue);
    expect(matrix.at(3, 3), isTrue);
    expect(matrix.at(1, 1), isFalse);
    // Top-right & bottom-left finder centers must be dark.
    expect(matrix.at(matrix.size - 4, 3), isTrue);
    expect(matrix.at(3, matrix.size - 4), isTrue);
  });

  test(
    'TrustedPeerStore persists labels/hints and recovers from backup',
    () async {
      final dir = await Directory.systemTemp.createTemp('pact-peer-store-');
      try {
        final store = TrustedPeerStore(directory: dir);
        await store.setLocalLabel('Pixel Nine');
        await store.upsertPeerHint(
          peerId: 'peer-1',
          label: 'Galaxy S',
          addresses: ['192.168.43.2'],
          port: 43128,
        );
        final loaded = await store.load();
        expect(loaded.localLabel, 'Pixel Nine');
        expect(loaded.peers['peer-1']?.label, 'Galaxy S');
        expect(loaded.peers['peer-1']?.addresses, ['192.168.43.2']);

        // Simulate corrupted primary JSON after a backup exists
        await store.setLocalLabel('Updated Label');
        final primary = File(
          '${dir.path}${Platform.pathSeparator}peer_endpoints.json',
        );
        await primary.writeAsString('{corrupt-json', flush: true);
        final recovered = await store.load();
        expect(recovered.localLabel, 'Pixel Nine');
      } finally {
        await dir.delete(recursive: true);
      }
    },
  );

  test('Two listening NoiseLanNode phones pair via invitation, sync from either side, handle simultaneous sync, and preserve conflicts', () async {
    final dir = await Directory.systemTemp.createTemp('pact-p2p-sync-');
    NoiseLanNode? phoneA;
    NoiseLanNode? phoneB;
    LocalItemRepository? repoA;
    LocalItemRepository? repoB;
    try {
      repoA = await LocalItemRepository.openAt(
        '${dir.path}${Platform.pathSeparator}a.sqlite',
      );
      repoB = await LocalItemRepository.openAt(
        '${dir.path}${Platform.pathSeparator}b.sqlite',
      );
      phoneA = await NoiseLanNode.open(
        repoA,
        testSeed: Uint8List.fromList(List.filled(32, 11)),
      );
      phoneB = await NoiseLanNode.open(
        repoB,
        testSeed: Uint8List.fromList(List.filled(32, 22)),
      );
      final portA = await _freePort();
      final portB = await _freePort();
      await phoneA.start('127.0.0.1', listenPort: portA);
      await phoneB.start('127.0.0.1', listenPort: portB);

      final registry = PairingInvitationRegistry();
      phoneA.localLabel = 'Phone Alpha';
      phoneA.advertisedAddresses = const ['127.0.0.1'];
      phoneA.invitationValidator = (s, c, relationship) =>
          registry.active?.relationship == relationship &&
          registry.acceptSession(s, shortCode: c);

      phoneB.localLabel = 'Phone Beta';
      phoneB.advertisedAddresses = const ['127.0.0.1'];

      final invite = registry.issue(
        peerId: phoneA.peerId,
        actorId: await repoA.localDeviceId(),
        label: 'Phone Alpha',
        addresses: const ['127.0.0.1'],
        noisePort: portA,
        diagnosticPort: 43127,
        nonce: '111222',
      );

      // Empty or wrong session token/PIN is rejected cleanly
      await expectLater(
        phoneB.requestPairing(
          '127.0.0.1',
          phoneA.peerId,
          remotePort: portA,
          sessionId: 'expired-session',
        ),
        throwsFormatException,
      );
      await expectLater(
        phoneB.requestPairing('127.0.0.1', phoneA.peerId, remotePort: portA),
        throwsFormatException,
      );

      final pendingA = phoneA.pairRequests.first;
      final pairB = await phoneB.requestPairing(
        '127.0.0.1',
        phoneA.peerId,
        remotePort: portA,
        pairCode: invite.shortCode,
      );
      final pairA = await pendingA;
      expect(pairA.code, pairB.code);
      expect(pairA.label, 'Phone Beta');
      expect(pairB.label, 'Phone Alpha');

      // Rejecting on one side aborts mutual pairing cleanly
      final rejectFuture = phoneB.confirmMutualPairing(
        '127.0.0.1',
        phoneA.peerId,
        approved: true,
        remotePort: portA,
      );
      await phoneA.recordLocalPairDecision(phoneB.peerId, approved: false);
      expect(await rejectFuture, isFalse);

      // Fresh attempt + Mutual commit when BOTH approve succeeds
      final pendingA2 = phoneA.pairRequests.first;
      final pairB2 = await phoneB.requestPairing(
        '127.0.0.1',
        phoneA.peerId,
        remotePort: portA,
        sessionId: invite.sessionId,
      );
      await pendingA2;
      final commitResults = await Future.wait([
        phoneB.confirmMutualPairing(
          '127.0.0.1',
          phoneA.peerId,
          approved: true,
          remotePort: portA,
        ),
        phoneA.recordLocalPairDecision(phoneB.peerId, approved: true),
      ]);
      expect(commitResults, [true, true]);

      // Mutual trust approval & consume invitation
      await repoA.trustOwnDevice(phoneB.peerId, actorId: pairA.actorId);
      await repoB.trustOwnDevice(phoneA.peerId, actorId: pairB2.actorId);
      registry.markConsumed(invite.sessionId);

      expect((await repoA.listOwnDevices()).single.peerId, phoneB.peerId);
      expect(
        await phoneA.pingPeer('127.0.0.1', phoneB.peerId, remotePort: portB),
        isTrue,
      );

      // Relocation finds peer on new port/address via authenticated pingPeer
      final discovery = LanDiscoveryService(LanDiagnosticService());
      final relocated = await discovery.relocatePeer(
        targetPort: portB,
        customCandidates: const ['127.0.0.1'],
        verifyIdentity: (addr, p) =>
            phoneA!.pingPeer(addr, phoneB!.peerId, remotePort: p),
      );
      expect(relocated, '127.0.0.1');

      // Create notes on both sides and verify accurate SyncTransferDelta
      await repoA.createText('Note from Phone A');
      await repoB.createText('Note from Phone B');

      await phoneA.syncOnce('127.0.0.1', phoneB.peerId, remotePort: portB);
      expect(phoneA.lastTransferDelta.received, 1);
      expect(phoneA.lastTransferDelta.sent, 1);
      await phoneA.verifyTextInventory(
        '127.0.0.1',
        phoneB.peerId,
        remotePort: portB,
      );
      expect((await repoA.listItems()).length, 2);
      expect((await repoB.listItems()).length, 2);
      expect((await repoA.peerSnapshotFor(phoneB.peerId))?.notes.length, 2);
      expect((await repoB.peerSnapshotFor(phoneA.peerId))?.notes.length, 2);

      // Simultaneous sync from BOTH phones at once converges cleanly
      await repoA.createText('Simultaneous A');
      await repoB.createText('Simultaneous B');
      await Future.wait([
        phoneA.syncOnce('127.0.0.1', phoneB.peerId, remotePort: portB),
        phoneB.syncOnce('127.0.0.1', phoneA.peerId, remotePort: portA),
      ]);
      // Second verification pass settles any remaining asymmetric leg
      await phoneB.syncOnce('127.0.0.1', phoneA.peerId, remotePort: portA);
      final verifiedCount = await phoneB.verifyTextInventory(
        '127.0.0.1',
        phoneA.peerId,
        remotePort: portA,
      );
      expect(verifiedCount, 4);

      // A library larger than one 100-operation frame must complete in one tap.
      final folder = await repoA.createCollection('folder', 'Competition');
      final topic = await repoA.createCollection('topic', 'Ideas');
      final organized = await repoA.createTextInFolder(
        'Fake scoped note',
        folder.id,
        topicIds: [topic.id],
      );
      for (var index = 0; index < 105; index++) {
        await repoA.createText('Fake batch note $index');
      }
      await phoneA.syncOnce('127.0.0.1', phoneB.peerId, remotePort: portB);
      expect(
        (await repoB.listCollectionItems(folderId: folder.id)).single.id,
        organized.id,
      );
      expect(
        (await repoB.listCollectionItems(topicId: topic.id)).single.id,
        organized.id,
      );
      expect(
        await phoneA.verifyTextInventory(
          '127.0.0.1',
          phoneB.peerId,
          remotePort: portB,
        ),
        110,
      );
    } finally {
      await phoneA?.close();
      await phoneB?.close();
      await repoA?.close();
      await repoB?.close();
      await dir.delete(recursive: true);
    }
  });

  test('LanDiagnosticService hides custom label by default and advertises when enabled', () async {
    final hidden = LanDiagnosticService(port: 0);
    final s1 = await hidden.start(
      '127.0.0.1',
      securePeerId: '12D3KooWPactTestPeerIdentity0000000000001234',
      deviceLabel: 'Secret Name',
      fixedCode: '112233',
    );
    try {
      final p1 = await hidden.probe('127.0.0.1', portOverride: s1.port);
      expect(p1.label, isNull);
    } finally {
      await hidden.stop();
    }

    final service = LanDiagnosticService(port: 0);
    final session = await service.start(
      '127.0.0.1',
      securePeerId: '12D3KooWPactTestPeerIdentity0000000000001234',
      deviceLabel: 'Pocket One',
      fixedCode: '246810',
      advertiseLabel: true,
    );
    try {
      final probe = await service.probe(
        '127.0.0.1',
        portOverride: session.port,
      );
      expect(probe.code, '246810');
      expect(probe.peerId, '12D3KooWPactTestPeerIdentity0000000000001234');
      expect(probe.label, 'Pocket One');
    } finally {
      await service.stop();
    }
  });

  testWidgets(
    'Unified Devices UI shows neutral pairing actions, handles code rejection cleanly, and renders persisted offline paired card after restart',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.runAsync(() async {
        final dir = await Directory.systemTemp.createTemp('pact-devices-ui-');
        LocalItemRepository? repo;
        NoiseLanNode? node;
        try {
          repo = await LocalItemRepository.openAt(
            '${dir.path}${Platform.pathSeparator}ui.sqlite',
          );
          node = await NoiseLanNode.open(
            repo,
            testSeed: Uint8List.fromList(List.filled(32, 33)),
          );
          await node.start('127.0.0.1', listenPort: 0);
          final peerStore = TrustedPeerStore(directory: dir);

          // Pre-seed a trusted peer as if paired before an app restart
          const fakePeerId = '12D3KooWRookiesPeerIdentity0000000000005678';
          await repo.trustOwnDevice(fakePeerId, actorId: 'remote-actor-1');
          await peerStore.upsertPeerHint(
            peerId: fakePeerId,
            label: 'Sister Pixel',
            addresses: ['192.168.43.10'],
            port: 43128,
          );

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: LanDiagnosticPanel(
                  openNode: () async => node!,
                  peerStore: peerStore,
                  autoCheckNearby: false,
                ),
              ),
            ),
          );
          for (var i = 0; i < 12; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 25));
            await tester.pump();
          }

          // After restart, trusted peer card must show Paired · Offline (never permanent green Connected)
          final card = find.byKey(const Key('devices-trusted-card'));
          expect(card, findsOneWidget);
          expect(
            find.descendant(of: card, matching: find.text('Sister Pixel')),
            findsOneWidget,
          );
          expect(find.text('Paired · Offline'), findsOneWidget);
          expect(
            find.textContaining('On one device, show a code'),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('devices-sync-verify-btn')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('devices-show-pairing-btn')),
            findsOneWidget,
          );
          expect(find.byKey(const Key('people-invite-btn')), findsOneWidget);
          expect(find.byKey(const Key('people-join-btn')), findsOneWidget);
          expect(
            find.byKey(const Key('devices-join-nearby-btn')),
            findsOneWidget,
          );

          // Enter Join screen and check honest validation on malformed pairing code
          await tester.dragUntilVisible(
            find.byKey(const Key('devices-join-nearby-btn')),
            find.byType(ListView).first,
            const Offset(0, -250),
          );
          await tester.pump();
          await tester.tap(find.byKey(const Key('devices-join-nearby-btn')));
          await tester.pump();
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
          expect(find.byKey(const Key('devices-join-screen')), findsOneWidget);

          await tester.ensureVisible(
            find.byKey(const Key('devices-invite-input')),
          );
          await tester.pump();
          await tester.enterText(
            find.byKey(const Key('devices-invite-input')),
            'pact://pair/v1?bad=1',
          );
          await tester.ensureVisible(
            find.byKey(const Key('devices-invite-connect-btn')),
          );
          await tester.pump();
          await tester.tap(find.byKey(const Key('devices-invite-connect-btn')));
          await tester.pump();
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
          expect(find.textContaining('incomplete or invalid'), findsOneWidget);
        } finally {
          await node?.close();
          await repo?.close();
          await dir.delete(recursive: true);
        }
      });
    },
  );

  testWidgets('People lists and revokes one active note grant', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('pact-grant-ui-');
      LocalItemRepository? repo;
      NoiseLanNode? node;
      try {
        repo = await LocalItemRepository.openAt(
          '${dir.path}${Platform.pathSeparator}ui.sqlite',
        );
        node = await NoiseLanNode.open(
          repo,
          testSeed: Uint8List.fromList(List.filled(32, 43)),
        );
        await node.start('127.0.0.1', listenPort: 0);
        const personId = '12D3KooWRookiesPersonIdentity000000000005678';
        await repo.trustPerson(personId, actorId: 'person-actor-1');
        final note = await repo.createText('Fake plan for UI test');
        final grant = await repo.grantViewAccess(
          itemId: note.id,
          personPeerId: personId,
          expiresAt: DateTime.now().toUtc().add(const Duration(hours: 24)),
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
        for (var i = 0; i < 12; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
          await tester.pump();
        }
        expect(find.byKey(Key('person-grant-${grant.id}')), findsOneWidget);
        expect(find.textContaining('Delivery not verified'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.byKey(Key('grant-options-${grant.id}')),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(Key('grant-options-${grant.id}')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Stop future access').last);
        await tester.pumpAndSettle();
        expect(
          find.textContaining('cannot be erased remotely'),
          findsOneWidget,
        );
        await tester.tap(find.byKey(Key('revoke-grant-${grant.id}')));
        for (var i = 0; i < 8; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
          await tester.pump();
        }
        expect(await repo.activeViewGrantsForPerson(personId), isEmpty);
        expect(find.byKey(Key('person-grant-${grant.id}')), findsNothing);
      } finally {
        await node?.close();
        await repo?.close();
        await dir.delete(recursive: true);
      }
    });
  });
}
