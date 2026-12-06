import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pact/data/local_item_repository.dart';
import 'package:pact/sync/noise_lan_node.dart';

void main() {
  test(
    'person relationship cannot start personal note sync or verification',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'pact-person-noise-',
      );
      NoiseLanNode? node;
      LocalItemRepository? repository;
      try {
        repository = await LocalItemRepository.openAt(
          '${directory.path}${Platform.pathSeparator}owner.sqlite',
        );
        await repository.trustPerson('friend-device', actorId: 'friend-actor');
        node = await NoiseLanNode.open(
          repository,
          testSeed: Uint8List.fromList(List.filled(32, 39)),
        );
        await expectLater(
          node.syncOnce('127.0.0.1', 'friend-device'),
          throwsStateError,
        );
        await expectLater(
          node.verifyTextInventory('127.0.0.1', 'friend-device'),
          throwsStateError,
        );
        expect(await node.pingPeer('127.0.0.1', 'friend-device'), isFalse);
      } finally {
        await node?.close();
        await repository?.close();
        await directory.delete(recursive: true);
      }
    },
  );

  test(
    'Noise pairing and encrypted two-way journal exchange on loopback',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'pact-noise-test-',
      );
      NoiseLanNode? first;
      NoiseLanNode? second;
      LocalItemRepository? firstRepo;
      LocalItemRepository? secondRepo;
      try {
        firstRepo = await LocalItemRepository.openAt(
          '${directory.path}${Platform.pathSeparator}first.sqlite',
        );
        secondRepo = await LocalItemRepository.openAt(
          '${directory.path}${Platform.pathSeparator}second.sqlite',
        );
        first = await NoiseLanNode.open(
          firstRepo,
          testSeed: Uint8List.fromList(List.filled(32, 1)),
        );
        second = await NoiseLanNode.open(
          secondRepo,
          testSeed: Uint8List.fromList(List.filled(32, 2)),
        );
        final firstPort = await _freePort();
        final secondPort = await _freePort();
        await first.start('127.0.0.1', listenPort: firstPort);
        await second.start('127.0.0.1', listenPort: secondPort);
        final pending = first.pairRequests.first;
        final code = await second.requestPairing(
          '127.0.0.1',
          first.peerId,
          remotePort: firstPort,
        );
        final incoming = await pending;
        expect(incoming.peerId, second.peerId);
        expect(code.code, first.comparisonCode(second.peerId));
        expect(incoming.code, code.code);
        await firstRepo.trustOwnDevice(
          second.peerId,
          actorId: incoming.actorId,
        );
        await secondRepo.trustOwnDevice(first.peerId, actorId: code.actorId);
        final phoneItem = await firstRepo.createText('Phone item');
        await secondRepo.createText('Laptop item');
        expect(
          await second.syncOnce(
            '127.0.0.1',
            first.peerId,
            remotePort: firstPort,
          ),
          1,
        );
        expect((await firstRepo.listItems()).length, 2);
        expect((await secondRepo.listItems()).length, 2);
        expect(await firstRepo.acknowledgedLocalSequence(incoming.actorId), 1);
        expect(await secondRepo.acknowledgedLocalSequence(code.actorId), 1);
        expect(
          await second.verifyTextInventory(
            '127.0.0.1',
            first.peerId,
            remotePort: firstPort,
          ),
          2,
        );
        expect((await firstRepo.latestTrustedPeerSnapshot())!.notes.length, 2);
        final peerView = await secondRepo.latestTrustedPeerSnapshot();
        expect(peerView!.notes.length, 2);
        expect(
          peerView.notes.map((item) => item.body),
          containsAll(['Phone item', 'Laptop item']),
        );
        await firstRepo.updateText(phoneItem.id, 'Edited phone note');
        await expectLater(
          second.verifyTextInventory(
            '127.0.0.1',
            first.peerId,
            remotePort: firstPort,
          ),
          throwsStateError,
        );
        expect(
          (await secondRepo.latestTrustedPeerSnapshot())!.notes
              .firstWhere((item) => item.id == phoneItem.id)
              .body,
          'Phone item',
        );
        await second.syncOnce('127.0.0.1', first.peerId, remotePort: firstPort);
        expect(
          (await secondRepo.listItems(query: 'Edited')).single.id,
          phoneItem.id,
        );
        expect(
          await second.verifyTextInventory(
            '127.0.0.1',
            first.peerId,
            remotePort: firstPort,
          ),
          2,
        );
        expect(
          (await secondRepo.latestTrustedPeerSnapshot())!.notes
              .firstWhere((item) => item.id == phoneItem.id)
              .body,
          'Edited phone note',
        );
        await firstRepo.revokePeer(second.peerId);
        await expectLater(
          second.syncOnce('127.0.0.1', first.peerId, remotePort: firstPort),
          throwsA(isA<PeerDisconnectedException>()),
        );
        await secondRepo.revokePeer(first.peerId);
        expect(await secondRepo.latestTrustedPeerSnapshot(), isNull);
      } finally {
        await first?.close();
        await second?.close();
        await firstRepo?.close();
        await secondRepo?.close();
        await directory.delete(recursive: true);
      }
    },
    timeout: const Timeout(Duration(minutes: 1)),
  );
}

Future<int> _freePort() async {
  final listener = await ServerSocket.bind('127.0.0.1', 0);
  final port = listener.port;
  await listener.close();
  return port;
}
