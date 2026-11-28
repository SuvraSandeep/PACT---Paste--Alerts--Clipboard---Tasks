import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pact/data/local_item_repository.dart';

void main() {
  test('text survives restart; search, pin, and deletion persist', () async {
    final directory = await Directory.systemTemp.createTemp('pact-inbox-test-');
    final path = '${directory.path}${Platform.pathSeparator}items.sqlite';
    try {
      var repository = await LocalItemRepository.openAt(path);
      final first = await repository.createText('A saved thought');
      await repository.createText('Another item');
      expect((await repository.listItems()).length, 2);
      expect((await repository.listItems(query: 'SAVED')).single.id, first.id);
      await repository.setPinned(first.id, pinned: true);
      await repository.close();

      repository = await LocalItemRepository.openAt(path);
      final reopened = await repository.listItems();
      expect(reopened.first.id, first.id);
      expect(reopened.first.isPinned, isTrue);
      await repository.delete(first.id);
      expect((await repository.listItems()).length, 1);
      await repository.close();
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test('blank and oversized text never enter the database', () async {
    final directory = await Directory.systemTemp.createTemp('pact-input-test-');
    try {
      final repository = await LocalItemRepository.openAt(
        '${directory.path}${Platform.pathSeparator}items.sqlite',
      );
      await expectLater(repository.createText('  '), throwsArgumentError);
      await expectLater(
        repository.createText('x' * (LocalItemRepository.maxBodyLength + 1)),
        throwsArgumentError,
      );
      expect(await repository.listItems(), isEmpty);
      await repository.close();
    } finally {
      await directory.delete(recursive: true);
    }
  });
}
