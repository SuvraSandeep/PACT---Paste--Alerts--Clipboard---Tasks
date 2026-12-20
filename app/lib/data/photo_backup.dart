import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';

import 'local_item_repository.dart';
import 'notes_backup.dart';

/// One photo inside a backup.
class PhotoBackupEntry {
  const PhotoBackupEntry({
    required this.name,
    required this.mimeType,
    required this.sha256Hex,
    required this.length,
    required this.createdAt,
    required this.folderName,
    required this.topicName,
    required this.text,
    this.noteRef,
  });

  final String name;
  final String mimeType;
  final String sha256Hex;
  final int length;
  final int createdAt;
  final String folderName;
  final String topicName;
  final String text;

  /// The backed-up note this photo is attached to, if any.
  final String? noteRef;

  Map<String, Object?> toJson() => {
    'name': name,
    'mime_type': mimeType,
    'sha256_hex': sha256Hex,
    'length': length,
    'created_at': createdAt,
    'folder': folderName,
    'topic': topicName,
    'text': text,
    if (noteRef != null) 'note_ref': noteRef,
  };

  static PhotoBackupEntry fromJson(Object? raw) {
    if (raw is! Map) throw const FormatException('Invalid photo entry.');
    final name = raw['name'];
    final mime = raw['mime_type'];
    final digest = raw['sha256_hex'];
    final length = raw['length'];
    final created = raw['created_at'];
    final folder = raw['folder'];
    final topic = raw['topic'];
    final text = raw['text'];
    final noteRef = raw['note_ref'];
    if (name is! String ||
        name.isEmpty ||
        name.length > 100 ||
        mime is! String ||
        !const ['image/jpeg', 'image/png', 'image/webp'].contains(mime) ||
        digest is! String ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(digest) ||
        length is! int ||
        length < 1 ||
        length > LocalItemRepository.maxPhotoBytes ||
        created is! int ||
        folder is! String ||
        folder.length > 60 ||
        topic is! String ||
        topic.length > 60 ||
        text is! String ||
        text.length > 20000 ||
        (noteRef != null &&
            (noteRef is! String || noteRef.isEmpty || noteRef.length > 64))) {
      throw const FormatException('Invalid photo entry.');
    }
    return PhotoBackupEntry(
      name: name,
      mimeType: mime,
      sha256Hex: digest,
      length: length,
      createdAt: created,
      folderName: folder,
      topicName: topic,
      text: text,
      noteRef: noteRef as String?,
    );
  }
}

class PhotoBackupItem {
  const PhotoBackupItem(this.entry, this.bytes);

  final PhotoBackupEntry entry;
  final Uint8List bytes;
}

const _openFailure = FormatException(
  'Cannot open this backup. Check the file and passphrase.',
);

/// Sealed-record container: magic, 16-byte salt, then records of
/// `4-byte cipher length, 12-byte nonce, cipher text, 16-byte tag`. Every
/// record is AES-256-GCM with one Argon2id key, so large files are read one
/// record at a time.
class _Sealed {
  static const _memory = 19456;
  static final _cipher = AesGcm.with256bits();
  static final _kdf = Argon2id(
    parallelism: 1,
    memory: _memory,
    iterations: 2,
    hashLength: 32,
  );

  static List<int> _random(int count) {
    final random = Random.secure();
    return List<int>.generate(count, (_) => random.nextInt(256));
  }

  static Future<SecretKey> _derive(String passphrase, List<int> salt) => _kdf
      .deriveKey(secretKey: SecretKey(utf8.encode(passphrase)), nonce: salt);

  _Sealed._(this._out, this._key, this._aad);

  final BytesBuilder _out;
  final SecretKey _key;
  final List<int> _aad;

  static Future<_Sealed> start(
    String magic,
    String passphrase,
    List<int> aad,
  ) async {
    if (passphrase.length < 12) {
      throw const FormatException(
        'Use a backup passphrase of at least 12 characters.',
      );
    }
    final salt = _random(16);
    final out = BytesBuilder(copy: false)
      ..add(utf8.encode(magic))
      ..add(salt);
    return _Sealed._(out, await _derive(passphrase, salt), aad);
  }

  Future<void> add(List<int> plain) async {
    final box = await _cipher.encrypt(
      plain,
      secretKey: _key,
      nonce: _random(12),
      aad: _aad,
    );
    final length = ByteData(4)..setUint32(0, box.cipherText.length);
    _out
      ..add(length.buffer.asUint8List())
      ..add(box.nonce)
      ..add(box.cipherText)
      ..add(box.mac.bytes);
    if (_out.length > NotesBackupCodec.maxArchiveBytes) {
      throw const FormatException(
        'This backup would be larger than 200 MB. Delete or move some photos first.',
      );
    }
  }

  Uint8List finish() => _out.takeBytes();
}

class _SealedReader {
  _SealedReader._(this._bytes, this._key, this._aad, this._offset);

  final Uint8List _bytes;
  final SecretKey _key;
  final List<int> _aad;
  int _offset;

  static bool hasMagic(Uint8List bytes, String magic) =>
      bytes.length >= magic.length &&
      utf8.decode(bytes.sublist(0, magic.length), allowMalformed: true) ==
          magic;

  static Future<_SealedReader> open(
    Uint8List bytes,
    String magic,
    String passphrase,
    List<int> aad,
  ) async {
    final header = magic.length + 16;
    if (bytes.length < header + 4 + 12 + 16 ||
        bytes.length > NotesBackupCodec.maxArchiveBytes ||
        !hasMagic(bytes, magic)) {
      throw _openFailure;
    }
    final salt = bytes.sublist(magic.length, header);
    return _SealedReader._(
      bytes,
      await _Sealed._derive(passphrase, salt),
      aad,
      header,
    );
  }

  Future<List<int>> next({required int maxLength}) async {
    final view = ByteData.sublistView(_bytes);
    if (_offset + 4 > _bytes.length) throw _openFailure;
    final length = view.getUint32(_offset);
    _offset += 4;
    if (length > maxLength + 1024 ||
        _offset + 12 + length + 16 > _bytes.length) {
      throw _openFailure;
    }
    final nonce = _bytes.sublist(_offset, _offset + 12);
    _offset += 12;
    final cipherText = _bytes.sublist(_offset, _offset + length);
    _offset += length;
    final mac = _bytes.sublist(_offset, _offset + 16);
    _offset += 16;
    try {
      return await _Sealed._cipher.decrypt(
        SecretBox(cipherText, nonce: nonce, mac: Mac(mac)),
        secretKey: _key,
        aad: _aad,
      );
    } catch (_) {
      throw _openFailure;
    }
  }

  Future<List<PhotoBackupEntry>> manifest() async {
    try {
      final data = jsonDecode(
        utf8.decode(await next(maxLength: 8 * 1024 * 1024)),
      ) as Map<String, dynamic>;
      final raw = data['photos'];
      if (data['format'] != 1 ||
          raw is! List ||
          raw.length > LocalItemRepository.maxPhotoRecords) {
        throw _openFailure;
      }
      return [for (final entry in raw) PhotoBackupEntry.fromJson(entry)];
    } on FormatException {
      throw _openFailure;
    } on TypeError {
      throw _openFailure;
    }
  }

  Stream<PhotoBackupItem> photos(List<PhotoBackupEntry> entries) async* {
    for (final entry in entries) {
      final plain = Uint8List.fromList(
        await next(maxLength: LocalItemRepository.maxPhotoBytes),
      );
      if (plain.length != entry.length ||
          sha256.convert(plain).toString() != entry.sha256Hex) {
        throw _openFailure;
      }
      yield PhotoBackupItem(entry, plain);
    }
  }
}

List<int> _manifestBytes(List<PhotoBackupItem> photos) => utf8.encode(
  jsonEncode({
    'format': 1,
    'photos': [for (final photo in photos) photo.entry.toJson()],
  }),
);

/// Older photo-only backup files (`.pactphotos`). New backups use
/// [FullBackupCodec]; this stays so earlier files can still be restored.
class PhotoBackupCodec {
  static const maxArchiveBytes = NotesBackupCodec.maxArchiveBytes;
  static const magic = 'PACTPH1\n';
  static final _aad = utf8.encode('PACT-photos-backup-v1');

  static bool matches(Uint8List bytes) => _SealedReader.hasMagic(bytes, magic);

  static Future<Uint8List> encode(
    List<PhotoBackupItem> photos,
    String passphrase,
  ) async {
    final sealed = await _Sealed.start(magic, passphrase, _aad);
    await sealed.add(_manifestBytes(photos));
    for (final photo in photos) {
      await sealed.add(photo.bytes);
    }
    return sealed.finish();
  }

  static Stream<PhotoBackupItem> decode(
    Uint8List bytes,
    String passphrase,
  ) async* {
    final reader = await _SealedReader.open(bytes, magic, passphrase, _aad);
    yield* reader.photos(await reader.manifest());
  }
}

/// Opened full backup: notes are read; photos are read on demand.
class FullBackupContents {
  FullBackupContents._(this.notes, this.photoEntries, this._reader);

  final NotesBackup notes;
  final List<PhotoBackupEntry> photoEntries;
  final _SealedReader _reader;
  bool _photosRead = false;

  /// Each photo is checked against its size and SHA-256 before it is given.
  Stream<PhotoBackupItem> photos() {
    if (_photosRead) throw StateError('Photos were already read.');
    _photosRead = true;
    return _reader.photos(photoEntries);
  }
}

/// One encrypted file with notes, Recycle Bin copies, folders, topics and
/// photos (including photos attached to notes). Up to 200 MB.
class FullBackupCodec {
  static const magic = 'PACTBK3\n';
  static final _aad = utf8.encode('PACT-full-backup-v3');

  static bool matches(Uint8List bytes) => _SealedReader.hasMagic(bytes, magic);

  static Future<Uint8List> encode(
    Map<String, Object?> snapshot,
    List<PhotoBackupItem> photos,
    String passphrase,
  ) async {
    final notes = NotesBackupCodec.plainNotes(snapshot);
    final sealed = await _Sealed.start(magic, passphrase, _aad);
    await sealed.add(notes);
    await sealed.add(_manifestBytes(photos));
    for (final photo in photos) {
      await sealed.add(photo.bytes);
    }
    return sealed.finish();
  }

  static Future<FullBackupContents> decode(
    Uint8List bytes,
    String passphrase,
  ) async {
    final reader = await _SealedReader.open(bytes, magic, passphrase, _aad);
    NotesBackup notes;
    try {
      notes = NotesBackupCodec.parsePlainNotes(
        await reader.next(maxLength: NotesBackupCodec.maxNotesBytes),
      );
    } on FormatException {
      throw _openFailure;
    } on TypeError {
      throw _openFailure;
    }
    return FullBackupContents._(notes, await reader.manifest(), reader);
  }
}

/// What a photo restore did.
class PhotoRestoreSummary {
  const PhotoRestoreSummary({
    required this.restored,
    required this.alreadyHere,
    required this.skipped,
    required this.unnamed,
  });

  final int restored;
  final int alreadyHere;
  final int skipped;

  /// Restored photos whose name could not be kept because it is in use.
  final int unnamed;
}

/// Reads photos from the repository into a backup and back.
class PhotoBackupService {
  const PhotoBackupService(this.repository);

  final LocalItemRepository repository;

  /// Every active photo, including private folders and photos attached to
  /// notes (they keep a link to their note).
  Future<List<PhotoBackupItem>> collect() async {
    final folders = {
      for (final folder in await repository.listCollections('folder'))
        folder.id: folder.name,
    };
    final topics = {
      for (final topic in await repository.listCollections('topic'))
        topic.id: topic.name,
    };
    final items = <PhotoBackupItem>[];
    var total = 0;
    for (final photo in await repository.photosForBackup()) {
      final file = File(photo.filePath);
      if (!await file.exists()) continue;
      total += photo.byteLength;
      if (total > NotesBackupCodec.maxArchiveBytes - 8 * 1024 * 1024) {
        throw const FormatException(
          'This backup would be larger than 200 MB. Delete or move some photos first.',
        );
      }
      items.add(
        PhotoBackupItem(
          PhotoBackupEntry(
            name: photo.name,
            mimeType: photo.mimeType,
            sha256Hex: photo.sha256Hex,
            length: photo.byteLength,
            createdAt: photo.createdAt.millisecondsSinceEpoch,
            folderName: folders[photo.folderId] ?? 'Inbox',
            topicName: photo.noteId != null
                ? ''
                : photo.topicIds
                      .map((id) => topics[id] ?? '')
                      .firstWhere((name) => name.isNotEmpty, orElse: () => ''),
            text: await repository.photoText(photo.id),
            noteRef: photo.noteId,
          ),
          await file.readAsBytes(),
        ),
      );
    }
    return items;
  }

  Future<PhotoRestoreSummary> restore(Uint8List bytes, String passphrase) =>
      restoreItems(PhotoBackupCodec.decode(bytes, passphrase));

  /// Saves each photo as a new copy. [noteIds] maps backed-up note refs to the
  /// notes restored from the same file; attached photos follow their note.
  Future<PhotoRestoreSummary> restoreItems(
    Stream<PhotoBackupItem> items, {
    Map<String, String> noteIds = const {},
  }) async {
    var restored = 0;
    var alreadyHere = 0;
    var skipped = 0;
    var unnamed = 0;
    final folderIds = <String, String>{
      for (final folder in await repository.listCollections('folder'))
        folder.name.toLowerCase(): folder.id,
    };
    await for (final item in items) {
      try {
        final newNoteId = item.entry.noteRef == null
            ? null
            : noteIds[item.entry.noteRef];
        var folderId = LocalItemRepository.inboxFolderId;
        if (newNoteId == null) {
          final key = item.entry.folderName.toLowerCase();
          final known = folderIds[key];
          if (known != null) {
            folderId = known;
          } else if (key.isNotEmpty) {
            folderId = (await repository.createCollection(
              'folder',
              item.entry.folderName,
            )).id;
            folderIds[key] = folderId;
          }
        }
        final result = await repository.importPhoto(
          item.entry.name,
          Stream.value(item.bytes),
          folderId: folderId,
          noteId: newNoteId,
        );
        if (result.alreadyPresent) {
          alreadyHere++;
          continue;
        }
        restored++;
        if (item.entry.text.isNotEmpty) {
          await repository.setPhotoText(result.photo.id, item.entry.text);
        }
        if (newNoteId == null && item.entry.topicName.isNotEmpty) {
          try {
            await repository.organizePhotoNamed(
              result.photo.id,
              folderId: folderId,
              name: item.entry.topicName,
            );
          } catch (_) {
            unnamed++;
          }
        }
      } catch (_) {
        skipped++;
      }
    }
    return PhotoRestoreSummary(
      restored: restored,
      alreadyHere: alreadyHere,
      skipped: skipped,
      unnamed: unnamed,
    );
  }
}
