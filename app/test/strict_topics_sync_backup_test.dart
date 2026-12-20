import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pact/data/local_item_repository.dart';
import 'package:pact/data/photo_backup.dart';
import 'package:pact/features/inbox/photo_viewer_page.dart';

void main() {
  // A tiny valid image; extra trailing bytes give distinct photos.
  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/lXcAAAAASUVORK5CYII=',
  );
  List<int> variant(int marker) => [...png, marker];

  Future<void> withRepositories(
    int count,
    Future<void> Function(List<LocalItemRepository> repos) body,
  ) async {
    final dir = await Directory.systemTemp.createTemp('pact-strict-');
    final repos = <LocalItemRepository>[
      for (var i = 0; i < count; i++)
        await LocalItemRepository.openAt('${dir.path}/r$i.sqlite'),
    ];
    try {
      await body(repos);
    } finally {
      for (final repo in repos) {
        await repo.close();
      }
      await dir.delete(recursive: true);
    }
  }

  test('a topic name exists only once across all folders', () async {
    await withRepositories(1, (repos) async {
      final repo = repos.single;
      final work = await repo.createCollection('folder', 'Work');
      final home = await repo.createCollection('folder', 'Home');
      await repo.createCollection('topic', 'Ideas', parentFolderId: work.id);
      await expectLater(
        repo.createCollection('topic', 'ideas', parentFolderId: home.id),
        throwsArgumentError,
      );
      final other = await repo.createCollection(
        'topic',
        'Plans',
        parentFolderId: home.id,
      );
      await expectLater(
        repo.renameCollection(other.id, 'IDEAS'),
        throwsArgumentError,
      );
    });
  });

  test('duplicate topic names are renamed the same way everywhere', () async {
    await withRepositories(1, (repos) async {
      final repo = repos.single;
      final a = await repo.createCollection('folder', 'A');
      final b = await repo.createCollection('folder', 'B');
      final first = await repo.createCollection(
        'topic',
        'Trip',
        parentFolderId: a.id,
      );
      final second = await repo.createCollection(
        'topic',
        'Other',
        parentFolderId: b.id,
      );
      // Simulate older data: force a duplicate name past the rule.
      await repo.debugForceTopicName(second.id, 'trip');

      expect(await repo.repairTopicNames(), 1);

      final names = {
        for (final topic in await repo.listCollections('topic'))
          topic.id: topic.name,
      };
      expect(names[first.id], 'Trip');
      expect(names[second.id], 'trip (2)');
      expect(await repo.repairTopicNames(), 0);
    });
  });

  test('older photos sharing a name keep only the oldest', () async {
    await withRepositories(1, (repos) async {
      final repo = repos.single;
      final topic = await repo.createCollection('topic', 'Receipt');
      final older = await repo.importPhoto(
        'a.png',
        Stream.value(variant(1)),
        topicIds: [topic.id],
      );
      final newer = await repo.importPhoto('b.png', Stream.value(variant(2)));
      await repo.debugForcePhotoTopics(newer.photo.id, [
        topic.id,
      ], createdAt: older.photo.createdAt.millisecondsSinceEpoch + 1000);

      expect(await repo.repairPhotoNames(), 1);
      expect((await repo.activePhotoById(older.photo.id))!.topicIds, [
        topic.id,
      ]);
      expect((await repo.activePhotoById(newer.photo.id))!.topicIds, isEmpty);
    });
  });

  test('folder and name changes sync to the paired copy', () async {
    await withRepositories(2, (repos) async {
      final phone = repos[0];
      final laptop = repos[1];
      final saved = await phone.importPhoto('a.png', Stream.value(png));
      final entry = (await phone.photoManifest()).single;
      await laptop.receivePhoto(entry, Stream.value(png));

      // The phone renames the photo; the laptop already has the file.
      final folder = await phone.createCollection('folder', 'Trips');
      final topic = await phone.createCollection(
        'topic',
        'Beach',
        parentFolderId: folder.id,
      );
      await phone.organizePhoto(
        saved.photo.id,
        folderId: folder.id,
        topicIds: [topic.id],
      );
      // The collections reach the laptop through normal note sync; mimic it.
      final laptopFolder = await laptop.createCollection('folder', 'Trips2');
      final laptopTopic = await laptop.createCollection(
        'topic',
        'Beach2',
        parentFolderId: laptopFolder.id,
      );
      final remote = {
        ...(await phone.photoManifest()).single,
        'folder_id': laptopFolder.id,
        'topic_ids': [laptopTopic.id],
        'updated_at': (entry['updated_at'] as int) + 1000,
      };

      expect(await laptop.applyRemotePhotoMetadata(remote), isTrue);
      final updated = (await laptop.activePhotoById(saved.photo.id))!;
      expect(updated.folderId, laptopFolder.id);
      expect(updated.topicIds, [laptopTopic.id]);
      // Applying the same version again changes nothing.
      expect(await laptop.applyRemotePhotoMetadata(remote), isFalse);
      // An older version never overwrites a newer one.
      final stale = {...remote, 'updated_at': 1, 'folder_id': 'inbox'};
      expect(await laptop.applyRemotePhotoMetadata(stale), isFalse);
    });
  });

  test('photo backup restores photos with folder, name and text', () async {
    await withRepositories(2, (repos) async {
      final source = repos[0];
      final target = repos[1];
      final folder = await source.createCollection('folder', 'Documents');
      final saved = await source.importPhoto(
        'scan.png',
        Stream.value(variant(4)),
        folderId: folder.id,
      );
      final named = await source.organizePhotoNamed(
        saved.photo.id,
        folderId: folder.id,
        name: 'Passport',
      );
      await source.setPhotoText(named.id, 'Fake passport text');

      final items = await PhotoBackupService(source).collect();
      final bytes = await PhotoBackupCodec.encode(
        items,
        'a long fake passphrase',
      );
      await expectLater(
        PhotoBackupCodec.decode(bytes, 'the wrong passphrase!').toList(),
        throwsFormatException,
      );

      final summary = await PhotoBackupService(target)
          .restore(bytes, 'a long fake passphrase');
      expect(summary.restored, 1);
      final restored = (await target.listPhotos()).single;
      final topics = await target.listCollections('topic');
      expect(topics.single.name, 'Passport');
      expect(restored.topicIds, [topics.single.id]);
      expect(await target.listPhotos(query: 'fake passport'), hasLength(1));

      // Restoring twice adds nothing.
      final again = await PhotoBackupService(target)
          .restore(bytes, 'a long fake passphrase');
      expect(again.restored, 0);
      expect(again.alreadyHere, 1);
    });
  });

  test('name suggestions come from the first title-like lines', () {
    expect(
      suggestPhotoNames('  \n12/03/2026\nInvoice  4711\nAcme Fake Ltd\nTotal'),
      ['Invoice 4711', 'Acme Fake Ltd', 'Total'],
    );
    expect(suggestPhotoNames('---\n1234'), isEmpty);
  });

  test('Bin retention can be changed', () async {
    final before = LocalItemRepository.binRetention;
    addTearDown(() => LocalItemRepository.binRetention = before);
    LocalItemRepository.binRetention = const Duration(days: 7);
    expect(LocalItemRepository.binRetentionLabel, 'for 7 days');
    LocalItemRepository.binRetention = const Duration(days: 3650);
    expect(LocalItemRepository.binRetentionLabel, 'until you empty it');
  });
}
