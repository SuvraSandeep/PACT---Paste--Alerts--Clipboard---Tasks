import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pact/data/local_item_repository.dart';
import 'package:pact/data/notes_backup.dart';

void main() {
  test('encrypted notes backup restores safely and only once', () async {
    final directory = await Directory.systemTemp.createTemp(
      'pact-backup-test-',
    );
    LocalItemRepository? source;
    LocalItemRepository? target;
    try {
      source = await LocalItemRepository.openAt(
        '${directory.path}/source.sqlite',
      );
      target = await LocalItemRepository.openAt(
        '${directory.path}/target.sqlite',
      );
      final kept = await source.createText('Important fake note');
      await source.setPinned(kept.id, pinned: true);
      final deleted = await source.createText('Fake recovery copy');
      await source.delete(deleted.id);
      final bytes = await NotesBackupCodec.encode(
        await source.backupSnapshot(),
        'correct horse battery staple',
      );
      expect(
        String.fromCharCodes(bytes),
        isNot(contains('Important fake note')),
      );
      await expectLater(
        NotesBackupCodec.decode(bytes, 'the wrong passphrase'),
        throwsFormatException,
      );
      final tampered = Uint8List.fromList(bytes);
      tampered[tampered.length ~/ 2] ^= 1;
      await expectLater(
        NotesBackupCodec.decode(tampered, 'correct horse battery staple'),
        throwsFormatException,
      );
      expect(await target.listItems(), isEmpty);
      final backup = await NotesBackupCodec.decode(
        bytes,
        'correct horse battery staple',
      );
      expect(backup.noteCount, 1);
      expect(backup.binCount, 1);
      expect(
        await target.restoreBackupSnapshot(
          backup.archiveId,
          backup.notes,
          backup.bin,
        ),
        2,
      );
      expect((await target.listItems()).single.body, 'Important fake note');
      expect((await target.listItems()).single.isPinned, isTrue);
      expect((await target.listBin()).single.body, 'Fake recovery copy');
      expect(
        await target.restoreBackupSnapshot(
          backup.archiveId,
          backup.notes,
          backup.bin,
        ),
        0,
      );
      expect((await target.listItems()).length, 1);
    } finally {
      await source?.close();
      await target?.close();
      await directory.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
}
