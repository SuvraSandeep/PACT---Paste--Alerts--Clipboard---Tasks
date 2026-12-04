import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pact/data/local_item_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('tasks survive restart and source conversion is idempotent', () async {
    final directory = await Directory.systemTemp.createTemp('pact-task-test-');
    final path = '${directory.path}${Platform.pathSeparator}items.sqlite';
    try {
      var repository = await LocalItemRepository.openAt(path);
      final note = await repository.createText('Submit registration by Friday');
      final first = await repository.createTask(
        title: 'Submit registration',
        sourceItemId: note.id,
        dueAtUtc: DateTime.utc(2026, 12, 11, 12),
      );
      final duplicate = await repository.createTask(
        title: 'Submit registration',
        sourceItemId: note.id,
      );
      expect(duplicate.id, first.id);
      await repository.updateTask(
        first.id,
        title: 'Submit application',
        details: 'Fake competition task',
        dueAtUtc: DateTime.utc(2026, 12, 12, 12),
      );
      await repository.setTaskDone(first.id, done: true);
      await repository.close();
      repository = await LocalItemRepository.openAt(path);
      final restored = (await repository.listTasks()).single;
      expect(restored.id, first.id);
      expect(restored.sourceItemId, note.id);
      expect(restored.title, 'Submit application');
      expect(restored.isDone, isTrue);
      expect(restored.dueAtUtc, DateTime.utc(2026, 12, 12, 12));
      await expectLater(
        repository.updateTask(first.id, title: '', details: 'bad'),
        throwsFormatException,
      );
      expect((await repository.listTasks()).single.title, 'Submit application');
      await repository.deleteTask(first.id);
      expect(await repository.listTasks(), isEmpty);
      expect((await repository.listRemovedTasks()).single.id, first.id);
      expect((await repository.listItems()).single.id, note.id);
      await repository.restoreTask(first.id);
      expect((await repository.listTasks()).single.id, first.id);
      await repository.updateTask(
        first.id,
        title: 'Submit application',
        details: 'Fake competition task',
      );
      expect((await repository.listTasks()).single.dueAtUtc, isNull);
      await repository.deleteTask(first.id);
      final replacement = await repository.createTask(
        title: 'Replacement linked task',
        sourceItemId: note.id,
      );
      await expectLater(repository.restoreTask(first.id), throwsException);
      expect((await repository.listTasks()).single.id, replacement.id);
      expect((await repository.listRemovedTasks()).single.id, first.id);
      await repository.close();
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test(
    'v6 database gains tasks without losing notes or backup registry',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'pact-task-migration-',
      );
      final path = '${directory.path}${Platform.pathSeparator}items.sqlite';
      try {
        final original = await LocalItemRepository.openAt(path);
        final note = await original.createText('Keep after task migration');
        await original.close();
        sqfliteFfiInit();
        final legacy = await databaseFactoryFfi.openDatabase(path);
        await legacy.execute('DROP TABLE tasks');
        await legacy.execute('DROP INDEX IF EXISTS tasks_active_order');
        await legacy.execute('PRAGMA user_version = 6');
        await legacy.close();
        final upgraded = await LocalItemRepository.openAt(path);
        expect((await upgraded.listItems()).single.id, note.id);
        expect(await upgraded.listTasks(), isEmpty);
        expect((await upgraded.backupSnapshot())['notes'], hasLength(1));
        await upgraded.close();
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );
}
