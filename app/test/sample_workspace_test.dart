import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pact/data/local_item_repository.dart';
import 'package:pact/features/inbox/sample_workspace.dart';

void main() {
  test(
    'sample workspace is clearly fake and repeat loading is idempotent',
    () async {
      final dir = await Directory.systemTemp.createTemp('pact_samples_');
      final repo = await LocalItemRepository.openAt(
        '${dir.path}${Platform.pathSeparator}notes.sqlite',
      );
      try {
        expect(await SampleWorkspace.load(repo), 3);
        expect(await SampleWorkspace.load(repo), 0);
        final notes = await repo.listAllCollectionItems();
        expect(notes.length, 3);
        expect(
          notes.every((note) => note.body.startsWith('PACT SAMPLE ·')),
          isTrue,
        );
        final folders = await repo.listCollections('folder');
        expect(
          folders.where((folder) => folder.name == 'PACT Samples').length,
          1,
        );
        final topics = await repo.listCollections('topic');
        expect(topics.where((topic) => topic.name == 'Sample').length, 1);

        final welcome = notes.singleWhere(
          (note) => note.body == SampleWorkspace.welcome,
        );
        await repo.delete(welcome.id);
        expect(await SampleWorkspace.load(repo), 1);
        expect((await repo.listAllCollectionItems()).length, 3);
      } finally {
        await repo.close();
        await dir.delete(recursive: true);
      }
    },
  );
}
