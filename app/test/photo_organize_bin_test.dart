import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pact/data/local_item_repository.dart';

void main() {
  // A tiny valid image; extra trailing bytes give distinct photos.
  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/lXcAAAAASUVORK5CYII=',
  );
  List<int> variant(int marker) => [...png, marker];

  Future<void> withRepository(
    Future<void> Function(LocalItemRepository repo) body,
  ) async {
    final dir = await Directory.systemTemp.createTemp('pact-photo-organize-');
    final repo = await LocalItemRepository.openAt('${dir.path}/a.sqlite');
    try {
      await body(repo);
    } finally {
      await repo.close();
      await dir.delete(recursive: true);
    }
  }

  test('a folder holds many photos but a topic names only one', () async {
    await withRepository((repo) async {
      final folder = await repo.createCollection('folder', 'Trips');
      final first = await repo.importPhoto(
        'one.png',
        Stream.value(variant(1)),
        folderId: folder.id,
      );
      final second = await repo.importPhoto(
        'two.png',
        Stream.value(variant(2)),
        folderId: folder.id,
      );
      expect(await repo.listPhotos(folderId: folder.id), hasLength(2));

      final beach = await repo.organizePhotoNamed(
        first.photo.id,
        folderId: folder.id,
        name: 'Beach',
      );
      await expectLater(
        repo.organizePhotoNamed(
          second.photo.id,
          folderId: folder.id,
          name: 'beach',
        ),
        throwsStateError,
      );
      final topics = await repo.listCollections(
        'topic',
        parentFolderId: folder.id,
      );
      expect(topics.single.name, 'Beach');
      expect(beach.topicIds, [topics.single.id]);
      expect((await repo.activePhotoById(second.photo.id))!.topicIds, isEmpty);

      // Renaming reuses the photo's own topic instead of leaving a stray one.
      final sunset = await repo.organizePhotoNamed(
        beach.id,
        folderId: folder.id,
        name: 'Sunset',
      );
      final renamed = await repo.listCollections(
        'topic',
        parentFolderId: folder.id,
      );
      expect(renamed.single.name, 'Sunset');
      expect(renamed.single.id, topics.single.id);
      expect(sunset.topicIds, [topics.single.id]);

      // Importing into a topic that already names a photo is refused.
      await expectLater(
        repo.importPhoto(
          'three.png',
          Stream.value(variant(3)),
          folderId: folder.id,
          topicIds: [renamed.single.id],
        ),
        throwsStateError,
      );

      // An empty name clears the topic, and the unused topic is removed.
      final cleared = await repo.organizePhotoNamed(
        sunset.id,
        folderId: folder.id,
        name: '',
      );
      expect(cleared.topicIds, isEmpty);
      expect(
        await repo.listCollections('topic', parentFolderId: folder.id),
        isEmpty,
      );
    });
  });

  test('a topic cannot name both a photo and a note', () async {
    await withRepository((repo) async {
      final noteTopic = await repo.createCollection('topic', 'Plans');
      await repo.createTextInFolder(
        'Fake plan',
        LocalItemRepository.inboxFolderId,
        topicIds: [noteTopic.id],
      );
      final photo = await repo.importPhoto('one.png', Stream.value(png));
      // Photo cannot take a topic that a note uses.
      await expectLater(
        repo.organizePhotoNamed(
          photo.photo.id,
          folderId: LocalItemRepository.inboxFolderId,
          name: 'Plans',
        ),
        throwsStateError,
      );
      // A note cannot take a topic that names a photo.
      final named = await repo.organizePhotoNamed(
        photo.photo.id,
        folderId: LocalItemRepository.inboxFolderId,
        name: 'Passport',
      );
      expect(await repo.photoNamedTopicIds(), {named.topicIds.single});
      await expectLater(
        repo.createTextInFolder(
          'Another note',
          LocalItemRepository.inboxFolderId,
          topicIds: named.topicIds,
        ),
        throwsStateError,
      );
      // Notes still share their own topics freely.
      await repo.createTextInFolder(
        'Second plan',
        LocalItemRepository.inboxFolderId,
        topicIds: [noteTopic.id],
      );
    });
  });

  test('photos attached to a note never claim the note topic', () async {
    await withRepository((repo) async {
      final topic = await repo.createCollection('topic', 'Receipts');
      final note = await repo.createTextInFolder(
        'Fake receipt note',
        LocalItemRepository.inboxFolderId,
        topicIds: [topic.id],
      );
      await repo.importPhoto(
        'a.png',
        Stream.value(variant(1)),
        topicIds: [topic.id],
        noteId: note.id,
      );
      await repo.importPhoto(
        'b.png',
        Stream.value(variant(2)),
        topicIds: [topic.id],
        noteId: note.id,
      );
      expect(await repo.photoNamedTopicIds(), isEmpty);
      await repo.createTextInFolder(
        'Another receipt note',
        LocalItemRepository.inboxFolderId,
        topicIds: [topic.id],
      );
    });
  });

  test('moving a photo to another folder keeps its name', () async {
    await withRepository((repo) async {
      final a = await repo.createCollection('folder', 'Alpha');
      final b = await repo.createCollection('folder', 'Beta');
      final photo = await repo.importPhoto(
        'one.png',
        Stream.value(variant(1)),
        folderId: a.id,
      );
      final named = await repo.organizePhotoNamed(
        photo.photo.id,
        folderId: a.id,
        name: 'Map',
      );
      final moved = await repo.organizePhotoNamed(
        named.id,
        folderId: b.id,
        name: 'Map',
      );
      expect(moved.folderId, b.id);
      expect(moved.id, isNot(named.id));
      final topic = (await repo.listCollections(
        'topic',
        parentFolderId: b.id,
      )).single;
      expect(topic.name, 'Map');
      expect(moved.topicIds, [topic.id]);
      // The old ID is a deletion record, so paired devices drop it.
      expect(await repo.activePhotoById(named.id), isNull);
      expect(await repo.listPhotos(), hasLength(1));
      final manifest = await repo.photoManifest();
      expect(
        manifest.where((entry) => entry['deleted_at'] != null),
        hasLength(2),
      );
      // The topic left behind in the old folder is removed.
      expect(
        await repo.listCollections('topic', parentFolderId: a.id),
        isEmpty,
      );
    });
  });

  test('searching photos matches name, topic and kept text', () async {
    await withRepository((repo) async {
      final photo = await repo.importPhoto('IMG_0001.png', Stream.value(png));
      final named = await repo.organizePhotoNamed(
        photo.photo.id,
        folderId: LocalItemRepository.inboxFolderId,
        name: 'Passport copy',
      );
      expect(await repo.listPhotos(query: 'passport'), hasLength(1));
      expect(await repo.listPhotos(query: 'IMG_0001'), hasLength(1));
      expect(await repo.listPhotos(query: 'invoice'), isEmpty);
      await repo.setPhotoText(named.id, 'Invoice 4711 total 25.00');
      expect(await repo.listPhotos(query: 'invoice 4711'), hasLength(1));
      // Kept text survives a move to a new photo ID.
      final scans = await repo.createCollection('folder', 'Scans');
      final moved = await repo.organizePhotoNamed(
        named.id,
        folderId: scans.id,
        name: 'Passport copy',
      );
      expect(moved.id, isNot(named.id));
      expect(await repo.listPhotos(query: 'invoice 4711'), hasLength(1));
    });
  });

  test('emptying the Bin removes every binned photo at once', () async {
    await withRepository((repo) async {
      for (var i = 1; i <= 3; i++) {
        final saved = await repo.importPhoto(
          'p$i.png',
          Stream.value(variant(i)),
        );
        await repo.movePhotoToBin(saved.photo.id);
      }
      final note = await repo.createText('Fake note');
      await repo.delete(note.id);
      expect(await repo.listPhotos(inBin: true), hasLength(3));
      expect(await repo.listBin(), hasLength(1));

      await repo.emptyBin();

      expect(await repo.listPhotos(inBin: true), isEmpty);
      expect(await repo.listBin(), isEmpty);
    });
  });

  test('restore all brings back notes and photos', () async {
    await withRepository((repo) async {
      final saved = await repo.importPhoto('p.png', Stream.value(png));
      await repo.movePhotoToBin(saved.photo.id);
      final note = await repo.createText('Fake note');
      await repo.delete(note.id);

      expect(await repo.restoreAllFromBin(), 2);

      expect(await repo.listPhotos(), hasLength(1));
      expect(await repo.listItems(), hasLength(1));
      expect(await repo.listPhotos(inBin: true), isEmpty);
    });
  });

  test('listing a large photo library loads topics in batches', () async {
    await withRepository((repo) async {
      final topic = await repo.createCollection('topic', 'Bulk');
      await repo.importPhoto(
        'named.png',
        Stream.value(variant(0)),
        topicIds: [topic.id],
      );
      for (var i = 1; i <= 450; i++) {
        await repo.importPhoto(
          'p$i.png',
          Stream.value([...png, i % 256, i ~/ 256, 7]),
        );
      }
      final photos = await repo.listPhotos();
      expect(photos, hasLength(451));
      expect(photos.where((p) => p.topicIds.isNotEmpty), hasLength(1));
    });
  });

  test('replacing photo content keeps folder, name, topic and text', () async {
    await withRepository((repo) async {
      final folder = await repo.createCollection('folder', 'Docs');
      final original = await repo.importPhoto(
        'receipt.png',
        Stream.value(variant(1)),
        folderId: folder.id,
      );
      final named = await repo.organizePhotoNamed(
        original.photo.id,
        folderId: folder.id,
        name: 'Receipt',
      );
      await repo.setPhotoText(named.id, 'Fake total 12.00');

      final replaced = await repo.replacePhotoContent(
        named.id,
        Stream.value(variant(9)),
      );

      expect(replaced.alreadyPresent, isFalse);
      expect(replaced.photo.id, isNot(named.id));
      expect(replaced.photo.folderId, folder.id);
      expect(replaced.photo.topicIds, named.topicIds);
      expect(await repo.listPhotos(query: 'total 12.00'), hasLength(1));
      final active = await repo.listPhotos();
      expect(active.single.id, replaced.photo.id);
      expect((await repo.listPhotos(inBin: true)).single.id, named.id);

      // Undo: importing the earlier bytes again swaps them back.
      final undone = await repo.replacePhotoContent(
        replaced.photo.id,
        Stream.value(variant(1)),
      );
      expect(undone.alreadyPresent, isFalse);
      expect(undone.photo.topicIds, named.topicIds);
      expect((await repo.listPhotos()).single.id, undone.photo.id);

      // Identical bytes change nothing.
      final same = await repo.replacePhotoContent(
        undone.photo.id,
        Stream.value(variant(1)),
      );
      expect(same.alreadyPresent, isTrue);
      expect((await repo.listPhotos()).single.id, undone.photo.id);
    });
  });
}
