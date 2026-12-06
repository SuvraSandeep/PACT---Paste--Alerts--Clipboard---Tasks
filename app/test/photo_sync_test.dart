import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pact/data/local_item_repository.dart';
import 'package:pact/sync/noise_lan_node.dart';

Future<int> _freePort() async {
  final socket = await ServerSocket.bind('127.0.0.1', 0);
  final port = socket.port;
  await socket.close();
  return port;
}

void main() {
  // A tiny valid image; tests use no personal photos.
  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/lXcAAAAASUVORK5CYII=',
  );

  test(
    'photo import rejects video, deduplicates and restores under a new ID',
    () async {
      final dir = await Directory.systemTemp.createTemp('pact-photo-store-');
      final repo = await LocalItemRepository.openAt('${dir.path}/a.sqlite');
      try {
        final topic = await repo.createCollection('topic', 'Trip');
        final first = await repo.importPhoto(
          'fake.png',
          Stream.value(png),
          topicIds: [topic.id],
        );
        expect(first.alreadyPresent, isFalse);
        expect(
          (await repo.listPhotos(topicId: topic.id)).single.id,
          first.photo.id,
        );
        final duplicate = await repo.importPhoto('fake.png', Stream.value(png));
        expect(duplicate.alreadyPresent, isTrue);
        await expectLater(
          repo.importPhoto('movie.mp4', Stream.value([0, 0, 0, 1])),
          throwsFormatException,
        );
        await repo.movePhotoToBin(first.photo.id);
        expect(await repo.listPhotos(), isEmpty);
        expect((await repo.listPhotos(inBin: true)).single.id, first.photo.id);
        await repo.restorePhotoFromBin(first.photo.id);
        expect(await repo.listPhotos(inBin: true), isEmpty);
        expect((await repo.listPhotos()).single.id, isNot(first.photo.id));
        expect((await repo.listPhotos(topicId: topic.id)).single.topicIds, [
          topic.id,
        ]);
      } finally {
        await repo.close();
        await dir.delete(recursive: true);
      }
    },
  );

  test('owned devices exchange, verify and delete photos over Noise', () async {
    final dir = await Directory.systemTemp.createTemp('pact-photo-lan-');
    final a = await LocalItemRepository.openAt('${dir.path}/a.sqlite');
    final b = await LocalItemRepository.openAt('${dir.path}/b.sqlite');
    final nodeA = await NoiseLanNode.open(
      a,
      testSeed: Uint8List.fromList(List.filled(32, 41)),
    );
    final nodeB = await NoiseLanNode.open(
      b,
      testSeed: Uint8List.fromList(List.filled(32, 42)),
    );
    try {
      final portA = await _freePort();
      final portB = await _freePort();
      await nodeA.start('127.0.0.1', listenPort: portA);
      await nodeB.start('127.0.0.1', listenPort: portB);
      await a.trustOwnDevice(nodeB.peerId, actorId: await b.localDeviceId());
      await b.trustOwnDevice(nodeA.peerId, actorId: await a.localDeviceId());
      final photo = (await a.importPhoto('fake.png', Stream.value(png))).photo;
      await nodeA.syncOnce('127.0.0.1', nodeB.peerId, remotePort: portB);
      expect((await b.listPhotos()).single.sha256Hex, photo.sha256Hex);
      expect(nodeA.lastPhotoTransferDelta.sent, 1);
      await nodeA.verifyTextInventory(
        '127.0.0.1',
        nodeB.peerId,
        remotePort: portB,
      );
      expect(nodeA.lastVerifiedPhotoCount, 1);
      await b.movePhotoToBin(photo.id);
      await nodeB.syncOnce('127.0.0.1', nodeA.peerId, remotePort: portA);
      expect(await a.listPhotos(), isEmpty);
      expect((await b.listPhotos(inBin: true)).single.id, photo.id);
      expect(await a.listPhotos(inBin: true), isEmpty);
      await nodeA.verifyTextInventory(
        '127.0.0.1',
        nodeB.peerId,
        remotePort: portB,
      );
      expect(nodeA.lastVerifiedPhotoCount, 0);
    } finally {
      await nodeA.close();
      await nodeB.close();
      await a.close();
      await b.close();
      await dir.delete(recursive: true);
    }
  });
}
