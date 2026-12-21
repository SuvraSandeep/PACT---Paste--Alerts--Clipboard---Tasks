import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../features/inbox/folder_lock_service.dart';

class LocalItem {
  const LocalItem({
    required this.id,
    required this.body,
    required this.createdAt,
    required this.isPinned,
    this.folderId = LocalItemRepository.inboxFolderId,
    this.topicIds = const [],
  });

  final String id;
  final String body;
  final DateTime createdAt;
  final bool isPinned;
  final String folderId;
  final List<String> topicIds;
  bool get isConflictCopy => id.startsWith('conflict-');

  factory LocalItem.fromRow(Map<String, Object?> row) => LocalItem(
    id: row['id'] as String,
    body: row['body'] as String,
    createdAt: DateTime.fromMillisecondsSinceEpoch(
      row['created_at'] as int,
      isUtc: true,
    ),
    isPinned: row['is_pinned'] == 1,
    folderId: row['folder_id'] as String? ?? LocalItemRepository.inboxFolderId,
  );
}

class PactCollection {
  const PactCollection({
    required this.id,
    required this.name,
    required this.kind,
    this.parentFolderId,
    this.isLocked = false,
    this.hasPasscode = false,
  });

  final String id;
  final String name;
  final String kind;
  final String? parentFolderId;
  final bool isLocked;
  final bool hasPasscode;

  factory PactCollection.fromRow(Map<String, Object?> row) => PactCollection(
    id: row['id'] as String,
    name: row['name'] as String,
    kind: row['kind'] as String,
    parentFolderId: row['parent_folder_id'] as String?,
    isLocked: row['is_locked'] == 1,
    hasPasscode: ((row['lock_hash'] as String?) ?? '').isNotEmpty,
  );
}

class LocalPhoto {
  const LocalPhoto({
    required this.id,
    required this.name,
    required this.mimeType,
    required this.byteLength,
    required this.sha256Hex,
    required this.createdAt,
    required this.folderId,
    required this.topicIds,
    required this.filePath,
    this.noteId,
    this.deletedAt,
  });

  final String id;
  final String name;
  final String mimeType;
  final int byteLength;
  final String sha256Hex;
  final DateTime createdAt;
  final DateTime? deletedAt;
  final String folderId;
  final List<String> topicIds;
  final String filePath;
  final String? noteId;
}

class PhotoImportResult {
  const PhotoImportResult(this.photo, {required this.alreadyPresent});
  final LocalPhoto photo;
  final bool alreadyPresent;
}

class LocalTask {
  const LocalTask({
    required this.id,
    required this.title,
    required this.details,
    required this.createdAt,
    required this.updatedAt,
    required this.isDone,
    this.dueAtUtc,
    this.sourceItemId,
  });

  final String id;
  final String title;
  final String details;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? dueAtUtc;
  final String? sourceItemId;
  final bool isDone;

  factory LocalTask.fromRow(Map<String, Object?> row) => LocalTask(
    id: row['id'] as String,
    title: row['title'] as String,
    details: row['details'] as String,
    createdAt: DateTime.fromMillisecondsSinceEpoch(
      row['created_at'] as int,
      isUtc: true,
    ),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(
      row['updated_at'] as int,
      isUtc: true,
    ),
    dueAtUtc: row['due_at_utc'] == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(
            row['due_at_utc'] as int,
            isUtc: true,
          ),
    sourceItemId: row['source_item_id'] as String?,
    isDone: row['is_done'] == 1,
  );
}

class PeerNoteSnapshot {
  const PeerNoteSnapshot({
    required this.peerId,
    required this.verifiedAt,
    required this.digest,
    required this.notes,
  });

  final String peerId;
  final DateTime verifiedAt;
  final String digest;
  final List<LocalItem> notes;
}

enum PeerRelationship {
  ownDevice('own_device'),
  person('person');

  const PeerRelationship(this.storageValue);
  final String storageValue;

  static PeerRelationship fromStorage(String value) =>
      PeerRelationship.values.firstWhere((item) => item.storageValue == value);
}

class TrustedPeerEntry {
  const TrustedPeerEntry({
    required this.peerId,
    required this.actorId,
    required this.addedAt,
    required this.relationship,
    this.allowClipboard = false,
  });

  final String peerId;
  final String actorId;
  final DateTime addedAt;
  final PeerRelationship relationship;
  final bool allowClipboard;
}

/// A device-local authorization record. No note body or delivery state is
/// stored here; person delivery uses a separate authenticated channel.
class ViewShareGrant {
  const ViewShareGrant({
    required this.id,
    required this.itemId,
    required this.peerId,
    required this.createdAt,
    required this.expiresAt,
    this.revokedAt,
  });

  final String id;
  final String itemId;
  final String peerId;
  final DateTime createdAt;
  final DateTime expiresAt;
  final DateTime? revokedAt;

  factory ViewShareGrant.fromRow(Map<String, Object?> row) => ViewShareGrant(
    id: row['grant_id'] as String,
    itemId: row['item_id'] as String,
    peerId: row['peer_id'] as String,
    createdAt: DateTime.fromMillisecondsSinceEpoch(
      row['created_at'] as int,
      isUtc: true,
    ),
    expiresAt: DateTime.fromMillisecondsSinceEpoch(
      row['expires_at'] as int,
      isUtc: true,
    ),
    revokedAt: row['revoked_at'] == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(
            row['revoked_at'] as int,
            isUtc: true,
          ),
  );
}

class ReceivedViewNote {
  const ReceivedViewNote({
    required this.grantId,
    required this.senderPeerId,
    required this.sourceItemId,
    required this.body,
    required this.receivedAt,
    required this.expiresAt,
  });

  final String grantId;
  final String senderPeerId;
  final String sourceItemId;
  final String body;
  final DateTime receivedAt;
  final DateTime expiresAt;

  factory ReceivedViewNote.fromRow(Map<String, Object?> row) =>
      ReceivedViewNote(
        grantId: row['grant_id'] as String,
        senderPeerId: row['sender_peer_id'] as String,
        sourceItemId: row['source_item_id'] as String,
        body: row['body'] as String,
        receivedAt: DateTime.fromMillisecondsSinceEpoch(
          row['received_at'] as int,
          isUtc: true,
        ),
        expiresAt: DateTime.fromMillisecondsSinceEpoch(
          row['expires_at'] as int,
          isUtc: true,
        ),
      );
}

class BinnedItem {
  const BinnedItem({
    required this.id,
    required this.body,
    required this.createdAt,
    required this.deletedAt,
    required this.isPinned,
  });
  final String id;
  final String body;
  final DateTime createdAt;
  final DateTime deletedAt;
  final bool isPinned;

  factory BinnedItem.fromRow(Map<String, Object?> row) => BinnedItem(
    id: row['id'] as String,
    body: row['body'] as String,
    createdAt: DateTime.fromMillisecondsSinceEpoch(
      row['created_at'] as int,
      isUtc: true,
    ),
    deletedAt: DateTime.fromMillisecondsSinceEpoch(
      row['deleted_at'] as int,
      isUtc: true,
    ),
    isPinned: row['is_pinned'] == 1,
  );
}

/// An immutable local change waiting to be reconciled with a trusted peer.
/// This journal is not a delivery receipt or an authenticated transport.
class LocalChange {
  const LocalChange({
    required this.actorId,
    required this.sequence,
    required this.itemId,
    required this.action,
    required this.snapshot,
  });

  final String actorId;
  final int sequence;
  final String itemId;
  final String action;
  final Map<String, Object?> snapshot;

  factory LocalChange.fromRow(Map<String, Object?> row) => LocalChange(
    actorId: row['actor_id'] as String,
    sequence: row['actor_seq'] as int,
    itemId: row['entity_id'] as String,
    action: row['action'] as String,
    snapshot: Map<String, Object?>.from(
      jsonDecode(row['snapshot_json'] as String) as Map,
    ),
  );
}

abstract interface class ItemStore {
  Future<List<LocalItem>> listItems({String query = ''});
  Future<LocalItem> createText(String body);

  /// Returns false when the same text is already an active note.
  Future<bool> pasteTextIfAbsent(String body);
  Future<void> updateText(String id, String body);
  Future<void> setPinned(String id, {required bool pinned});
  Future<void> delete(String id);
  Future<List<BinnedItem>> listBin({String query = ''});
  Future<LocalItem> restoreFromBin(String id);
  Future<int> restoreAllFromBin();
  Future<void> deleteForever(String id);
  Future<void> emptyBin();
  Future<void> close();
}

class LocalItemRepository implements ItemStore {
  LocalItemRepository._(this._database);

  static const maxBodyLength = 20000;
  static const schemaVersion = 16;
  static const maxPhotoBytes = 25 * 1024 * 1024;
  static const maxLocalPhotoBytes = 250 * 1024 * 1024;
  static const maxPhotoRecords = 1000;
  static const inboxFolderId = 'inbox';
  static const smartTagsFolderId = 'nfc-tags';

  /// How long Recycle Bin recovery copies are kept. Settings can change it.
  static Duration binRetention = const Duration(days: 30);

  static String get binRetentionLabel {
    final days = binRetention.inDays;
    return days >= 3650 ? 'until you empty it' : 'for $days days';
  }

  static const maxViewGrantLifetime = Duration(days: 30);
  static const _databaseName = 'pact.sqlite';
  final Database _database;

  static Future<LocalItemRepository> openDefault() async {
    final directory = await getApplicationSupportDirectory();
    await directory.create(recursive: true);
    return openAt('${directory.path}${Platform.pathSeparator}$_databaseName');
  }

  static Future<LocalItemRepository> openAt(String path) async {
    sqfliteFfiInit();
    final database = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        onConfigure: (database) async {
          await database.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: (database, version) async {
          await database.execute('''
            CREATE TABLE items (
              id TEXT PRIMARY KEY,
              kind TEXT NOT NULL CHECK(kind = 'text'),
              body TEXT NOT NULL,
              created_at INTEGER NOT NULL,
              updated_at INTEGER NOT NULL,
              deleted_at INTEGER,
              is_pinned INTEGER NOT NULL DEFAULT 0 CHECK(is_pinned IN (0, 1)),
              folder_id TEXT NOT NULL DEFAULT 'inbox'
            )
          ''');
          await database.execute('''
            CREATE INDEX items_inbox_order
            ON items(deleted_at, is_pinned, created_at)
          ''');
          await _createJournalSchema(database);
          await _createReplicationSchema(database);
          await _createBinSchema(database);
          await _createPeerSnapshotSchema(database);
          await _createBackupSchema(database);
          await _createTaskSchema(database);
          await _createViewShareGrantSchema(database);
          await _createReceivedViewNoteSchema(database);
          await _createCollectionSchema(database, isUpgrade: false);
          await _createPhotoSchema(database);
          await _createLocalStatsSchema(database);
        },
        onUpgrade: (database, oldVersion, newVersion) async {
          if (oldVersion < 2) {
            await _createJournalSchema(database);
            await _createReplicationSchema(database);
            final legacy = await database.query(
              'items',
              orderBy: 'created_at ASC, id ASC',
            );
            for (final item in legacy) {
              await _appendSnapshot(
                database,
                item['id'] as String,
                item['deleted_at'] == null ? 'upsert' : 'delete',
                legacy: true,
              );
            }
          }
          if (oldVersion < 3) {
            if (oldVersion >= 2) await _createReplicationSchema(database);
            final identity = (await database.query(
              'local_identity',
              limit: 1,
            )).single;
            final last = await database.rawQuery('''
              SELECT entity_id, MAX(actor_seq) AS actor_seq
              FROM local_operations GROUP BY entity_id
            ''');
            for (final row in last) {
              await database.update(
                'items',
                {
                  'last_actor': identity['device_id'],
                  'last_seq': row['actor_seq'],
                },
                where: 'id = ?',
                whereArgs: [row['entity_id']],
              );
            }
          }
          if (oldVersion < 4) {
            await _createBinSchema(database);
            // Pre-v4 deletions had no reliable origin marker. Do not invent
            // recoverable copies for deletions received from another device.
          }
          if (oldVersion < 5) await _createPeerSnapshotSchema(database);
          if (oldVersion < 6) await _createBackupSchema(database);
          if (oldVersion < 7) await _createTaskSchema(database);
          if (oldVersion < 8) await _ensurePeerRelationshipColumn(database);
          if (oldVersion < 9) await _createViewShareGrantSchema(database);
          if (oldVersion < 10) await _createReceivedViewNoteSchema(database);
          if (oldVersion < 11) {
            await _createCollectionSchema(database, isUpgrade: true);
          }
          if (oldVersion < 12) await _createPhotoSchema(database);
          if (oldVersion < 13) await _upgradeToHierarchyAndLock(database);
          if (oldVersion < 14) {
            await _upgradeToAttachmentsAndClipboard(database);
          }
          if (oldVersion < 15) await _ensurePhotoColumns(database);
          if (oldVersion < 16) await _createLocalStatsSchema(database);
        },
      ),
    );
    final repository = LocalItemRepository._(database);
    await repository.purgeExpiredBin();
    await repository.purgeExpiredPhotos();
    try {
      await repository.repairTopicNames();
      await repository.repairPhotoNames();
    } catch (_) {
      // Name repair is retried at the next start; opening must not fail.
    }
    return repository;
  }

  static Future<void> _upgradeToHierarchyAndLock(
    DatabaseExecutor executor,
  ) async {
    final collectionCols = await executor.rawQuery(
      'PRAGMA table_info(collections)',
    );
    final colNames = collectionCols.map((c) => c['name'] as String).toSet();
    if (!colNames.contains('parent_folder_id')) {
      await executor.execute(
        'ALTER TABLE collections ADD COLUMN parent_folder_id TEXT',
      );
    }
    if (!colNames.contains('is_locked')) {
      await executor.execute(
        'ALTER TABLE collections ADD COLUMN is_locked INTEGER NOT NULL DEFAULT 0 CHECK(is_locked IN (0, 1))',
      );
    }
    if (!colNames.contains('lock_hash')) {
      await executor.execute(
        'ALTER TABLE collections ADD COLUMN lock_hash TEXT',
      );
    }
    await executor.execute(
      "UPDATE collections SET parent_folder_id = 'inbox' "
      "WHERE kind = 'topic' AND parent_folder_id IS NULL",
    );
    final binCols = await executor.rawQuery('PRAGMA table_info(recycle_bin)');
    if (!binCols.any((c) => c['name'] == 'folder_id')) {
      await executor.execute(
        "ALTER TABLE recycle_bin ADD COLUMN folder_id TEXT NOT NULL DEFAULT 'inbox'",
      );
    }
  }

  /// Adds the v15 photo columns. `ocr_text` and `phash` stay on this device;
  /// `updated_at` versions folder/topic changes so paired devices can agree.
  /// Local-only counters for the About page. Never synced or backed up.
  static Future<void> _createLocalStatsSchema(DatabaseExecutor executor) async {
    await executor.execute('''
      CREATE TABLE IF NOT EXISTS note_opens (
        item_id TEXT PRIMARY KEY,
        open_count INTEGER NOT NULL DEFAULT 0,
        last_opened_at INTEGER NOT NULL
      )
    ''');
    await executor.execute('''
      CREATE TABLE IF NOT EXISTS local_counters (
        key TEXT PRIMARY KEY,
        value INTEGER NOT NULL
      )
    ''');
    await executor.insert('local_counters', {
      'key': 'open_tracking_since',
      'value': DateTime.now().toUtc().millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  Future<void> _bumpCounter(String key, [int by = 1]) async {
    if (by <= 0) return;
    try {
      await _database.rawInsert(
        '''
        INSERT INTO local_counters(key, value) VALUES(?, ?)
        ON CONFLICT(key) DO UPDATE SET value = value + excluded.value
        ''',
        [key, by],
      );
    } catch (_) {
      // Counters are decoration; never block a real action.
    }
  }

  /// Remembers that a note was opened, for the About page. Stays local.
  Future<void> recordNoteOpened(String itemId) async {
    try {
      await _database.rawInsert(
        '''
        INSERT INTO note_opens(item_id, open_count, last_opened_at)
        VALUES(?, 1, ?)
        ON CONFLICT(item_id) DO UPDATE SET
          open_count = open_count + 1,
          last_opened_at = excluded.last_opened_at
        ''',
        [itemId, _nowMs],
      );
    } catch (_) {
      // Counting opens must never stop a note from opening.
    }
  }

  static Future<void> _ensurePhotoColumns(DatabaseExecutor executor) async {
    final photoCols = await executor.rawQuery('PRAGMA table_info(photos)');
    if (photoCols.isEmpty) return;
    final names = photoCols.map((c) => c['name'] as String).toSet();
    if (!names.contains('ocr_text')) {
      await executor.execute('ALTER TABLE photos ADD COLUMN ocr_text TEXT');
    }
    if (!names.contains('phash')) {
      await executor.execute('ALTER TABLE photos ADD COLUMN phash TEXT');
    }
    if (!names.contains('updated_at')) {
      await executor.execute(
        'ALTER TABLE photos ADD COLUMN updated_at INTEGER NOT NULL DEFAULT 0',
      );
      await executor.execute('UPDATE photos SET updated_at = created_at');
    }
  }

  static Future<void> _upgradeToAttachmentsAndClipboard(
    DatabaseExecutor executor,
  ) async {
    final photoCols = await executor.rawQuery('PRAGMA table_info(photos)');
    if (photoCols.isNotEmpty && !photoCols.any((c) => c['name'] == 'note_id')) {
      await executor.execute('ALTER TABLE photos ADD COLUMN note_id TEXT');
      await executor.execute(
        'CREATE INDEX IF NOT EXISTS photos_note_id ON photos(note_id, deleted_at)',
      );
    }
    final peerCols = await executor.rawQuery(
      'PRAGMA table_info(trusted_peers)',
    );
    if (peerCols.isNotEmpty &&
        !peerCols.any((c) => c['name'] == 'allow_clipboard')) {
      await executor.execute(
        'ALTER TABLE trusted_peers ADD COLUMN allow_clipboard INTEGER NOT NULL DEFAULT 0 CHECK(allow_clipboard IN (0, 1))',
      );
    }
  }

  static Future<void> _createCollectionSchema(
    DatabaseExecutor executor, {
    required bool isUpgrade,
  }) async {
    await executor.execute('''
      CREATE TABLE IF NOT EXISTS collections (
        id TEXT PRIMARY KEY,
        kind TEXT NOT NULL CHECK(kind IN ('folder', 'topic')),
        name TEXT NOT NULL,
        name_key TEXT NOT NULL,
        parent_folder_id TEXT,
        is_locked INTEGER NOT NULL DEFAULT 0 CHECK(is_locked IN (0, 1)),
        lock_hash TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        last_actor TEXT,
        last_seq INTEGER
      )
    ''');
    await executor.execute('''
      CREATE INDEX IF NOT EXISTS collections_active_name
      ON collections(kind, deleted_at, name_key)
    ''');
    await executor.insert('collections', {
      'id': inboxFolderId,
      'kind': 'folder',
      'name': 'Inbox',
      'name_key': 'inbox',
      'created_at': 0,
      'updated_at': 0,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    if (isUpgrade) {
      final columns = await executor.rawQuery('PRAGMA table_info(items)');
      if (!columns.any((column) => column['name'] == 'folder_id')) {
        await executor.execute(
          "ALTER TABLE items ADD COLUMN folder_id TEXT NOT NULL DEFAULT 'inbox'",
        );
      }
    }
    await executor.execute('''
      CREATE INDEX IF NOT EXISTS items_active_folder
      ON items(deleted_at, folder_id, created_at)
    ''');
    await executor.execute('''
      CREATE TABLE IF NOT EXISTS item_topics (
        item_id TEXT NOT NULL,
        topic_id TEXT NOT NULL,
        PRIMARY KEY(item_id, topic_id)
      )
    ''');
    await executor.execute(
      'CREATE INDEX IF NOT EXISTS item_topics_topic ON item_topics(topic_id, item_id)',
    );
  }

  static Future<void> _createPhotoSchema(DatabaseExecutor executor) async {
    await executor.execute('''
      CREATE TABLE IF NOT EXISTS photos (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        mime_type TEXT NOT NULL,
        byte_length INTEGER NOT NULL,
        sha256_hex TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        deleted_at INTEGER,
        folder_id TEXT NOT NULL DEFAULT 'inbox',
        note_id TEXT,
        ocr_text TEXT,
        phash TEXT,
        updated_at INTEGER NOT NULL DEFAULT 0,
        bin_local INTEGER NOT NULL DEFAULT 0 CHECK(bin_local IN (0, 1))
      )
    ''');
    await executor.execute('''
      CREATE INDEX IF NOT EXISTS photos_active_folder
      ON photos(deleted_at, folder_id, created_at)
    ''');
    await executor.execute('''
      CREATE INDEX IF NOT EXISTS photos_note_id
      ON photos(note_id, deleted_at)
    ''');
    await executor.execute('''
      CREATE TABLE IF NOT EXISTS photo_topics (
        photo_id TEXT NOT NULL,
        topic_id TEXT NOT NULL,
        PRIMARY KEY(photo_id, topic_id)
      )
    ''');
    await executor.execute('''
      CREATE INDEX IF NOT EXISTS photo_topics_topic
      ON photo_topics(topic_id, photo_id)
    ''');
  }

  static Future<void> _createBinSchema(DatabaseExecutor executor) async {
    await executor.execute('''
      CREATE TABLE recycle_bin (
        id TEXT PRIMARY KEY, body TEXT NOT NULL, created_at INTEGER NOT NULL,
        deleted_at INTEGER NOT NULL, is_pinned INTEGER NOT NULL,
        folder_id TEXT NOT NULL DEFAULT 'inbox'
      )
    ''');
    await executor.execute(
      'CREATE INDEX recycle_bin_expiry ON recycle_bin(deleted_at)',
    );
  }

  static Future<void> _createBackupSchema(DatabaseExecutor executor) async {
    await executor.execute('''
      CREATE TABLE imported_backups (
        archive_id TEXT PRIMARY KEY,
        imported_at INTEGER NOT NULL
      )
    ''');
  }

  static Future<void> _createTaskSchema(DatabaseExecutor executor) async {
    await executor.execute('''
      CREATE TABLE tasks (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        details TEXT NOT NULL DEFAULT '',
        due_at_utc INTEGER,
        source_item_id TEXT,
        is_done INTEGER NOT NULL DEFAULT 0 CHECK(is_done IN (0, 1)),
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER
      )
    ''');
    await executor.execute(
      'CREATE INDEX tasks_active_order ON tasks(deleted_at, is_done, due_at_utc)',
    );
    await executor.execute('''
      CREATE UNIQUE INDEX tasks_one_active_per_note
      ON tasks(source_item_id)
      WHERE source_item_id IS NOT NULL AND deleted_at IS NULL
    ''');
  }

  /// Exports note content only. Device identity, trust, and sync history stay
  /// on this device; restored notes receive new IDs and local journal entries.
  Future<Map<String, Object?>> backupSnapshot() async {
    await purgeExpiredBin();
    return _database.transaction((transaction) async {
      final active = await transaction.query(
        'items',
        columns: ['id', 'body', 'created_at', 'is_pinned', 'folder_id'],
        where: 'deleted_at IS NULL',
        orderBy: 'created_at ASC, id ASC',
      );
      final bin = await transaction.query(
        'recycle_bin',
        columns: ['body', 'created_at', 'deleted_at', 'is_pinned'],
        orderBy: 'deleted_at ASC, id ASC',
      );
      final notes = <Map<String, Object?>>[];
      for (final note in active) {
        final topics = await transaction.query(
          'item_topics',
          columns: ['topic_id'],
          where: 'item_id = ?',
          whereArgs: [note['id']],
          orderBy: 'topic_id',
        );
        notes.add({
          'ref': note['id'],
          'body': note['body'],
          'created_at': note['created_at'],
          'is_pinned': note['is_pinned'],
          'folder_id': note['folder_id'],
          'topic_ids': topics.map((row) => row['topic_id']).toList(),
        });
      }
      final collections = await transaction.query(
        'collections',
        columns: ['id', 'kind', 'name'],
        where: 'deleted_at IS NULL',
        orderBy: 'id',
      );
      return <String, Object?>{
        'notes': notes,
        'bin': bin,
        'collections': collections,
      };
    });
  }

  /// A validated archive is merged atomically. Reimporting the same archive
  /// is a no-op, and no old peer identity or trust is activated.
  Future<int> restoreBackupSnapshot(
    String archiveId,
    List<Map<String, Object?>> notes,
    List<Map<String, Object?>> bin, {
    List<Map<String, Object?>> collections = const [],
  }) async => (await restoreBackupSnapshotMapped(
    archiveId,
    notes,
    bin,
    collections: collections,
  )).count;

  /// Like [restoreBackupSnapshot], and also returns which new note ID each
  /// backed-up note (its `ref`) received, so attached photos can follow.
  Future<({int count, Map<String, String> noteIds})>
  restoreBackupSnapshotMapped(
    String archiveId,
    List<Map<String, Object?>> notes,
    List<Map<String, Object?>> bin, {
    List<Map<String, Object?>> collections = const [],
  }) async {
    if (!RegExp(r'^[a-f0-9]{32}$').hasMatch(archiveId)) {
      throw const FormatException('Invalid backup identifier.');
    }
    final noteIds = <String, String>{};
    final count = await _database.transaction((transaction) async {
      final prior = await transaction.query(
        'imported_backups',
        where: 'archive_id = ?',
        whereArgs: [archiveId],
        limit: 1,
      );
      if (prior.isNotEmpty) return 0;
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final collectionIds = <String, String>{inboxFolderId: inboxFolderId};
      for (final collection in collections) {
        final oldId = collection['id'] as String;
        final kind = collection['kind'] as String;
        final name = _collectionName(collection['name'] as String);
        if (oldId == inboxFolderId) continue;
        _checkCollectionKind(kind);
        final existing = await transaction.query(
          'collections',
          columns: ['id'],
          where: 'kind = ? AND name_key = ? AND deleted_at IS NULL',
          whereArgs: [kind, name.toLowerCase()],
          limit: 1,
        );
        if (existing.isNotEmpty) {
          collectionIds[oldId] = existing.single['id'] as String;
          continue;
        }
        final newId = _newId();
        await transaction.insert('collections', {
          'id': newId,
          'kind': kind,
          'name': name,
          'name_key': name.toLowerCase(),
          'created_at': now,
          'updated_at': now,
        });
        await _appendCollectionSnapshot(transaction, newId, 'upsert');
        collectionIds[oldId] = newId;
      }
      for (final note in notes) {
        final id = _newId();
        final ref = note['ref'];
        if (ref is String) noteIds[ref] = id;
        final folderId = collectionIds[note['folder_id']] ?? inboxFolderId;
        final topicIds =
            (note['topic_ids'] as List?)?.cast<String>() ?? const <String>[];
        await transaction.insert('items', {
          'id': id,
          'kind': 'text',
          'body': note['body'],
          'created_at': note['created_at'],
          'updated_at': now,
          'is_pinned': note['is_pinned'],
          'folder_id': folderId,
        });
        for (final oldTopicId in topicIds) {
          final topicId = collectionIds[oldTopicId];
          if (topicId == null) continue;
          await transaction.insert('item_topics', {
            'item_id': id,
            'topic_id': topicId,
          });
        }
        await _appendSnapshot(transaction, id, 'upsert');
      }
      final cutoff = now - binRetention.inMilliseconds;
      var binImported = 0;
      for (final note in bin) {
        final deletedAt = note['deleted_at'] as int;
        if (deletedAt <= cutoff) continue;
        await transaction.insert('recycle_bin', {
          'id': _newId(),
          'body': note['body'],
          'created_at': note['created_at'],
          'deleted_at': deletedAt,
          'is_pinned': note['is_pinned'],
        });
        binImported++;
      }
      await transaction.insert('imported_backups', {
        'archive_id': archiveId,
        'imported_at': now,
      });
      return notes.length + binImported;
    });
    return (count: count, noteIds: noteIds);
  }

  /// Every active photo, including private folders and photos attached to
  /// notes, for the encrypted backup.
  Future<List<LocalPhoto>> photosForBackup() async {
    final rows = await _database.query(
      'photos',
      where: 'deleted_at IS NULL',
      orderBy: 'created_at ASC, id ASC',
      limit: maxPhotoRecords,
    );
    return _photosFromRows(rows);
  }

  static String _taskTitle(String value) {
    final title = value.trim();
    if (title.isEmpty || title.length > 200) {
      throw const FormatException('Task title must be 1–200 characters.');
    }
    return title;
  }

  static String _taskDetails(String value) {
    if (value.length > maxBodyLength) {
      throw const FormatException('Task details are too long.');
    }
    return value;
  }

  static int? _taskDue(DateTime? value) {
    if (value == null) return null;
    final milliseconds = value.toUtc().millisecondsSinceEpoch;
    if (milliseconds < 0 || milliseconds > 4102444800000) {
      throw const FormatException('Choose a due date before 2100.');
    }
    return milliseconds;
  }

  Future<List<LocalTask>> listTasks() async {
    final rows = await _database.query(
      'tasks',
      where: 'deleted_at IS NULL',
      orderBy: 'is_done ASC, due_at_utc ASC, created_at DESC, id DESC',
    );
    return rows.map(LocalTask.fromRow).toList();
  }

  Future<List<LocalTask>> listRemovedTasks() async {
    final rows = await _database.query(
      'tasks',
      where: 'deleted_at IS NOT NULL',
      orderBy: 'deleted_at DESC, id DESC',
    );
    return rows.map(LocalTask.fromRow).toList();
  }

  Future<LocalTask> createTask({
    required String title,
    String details = '',
    DateTime? dueAtUtc,
    String? sourceItemId,
  }) async {
    final validTitle = _taskTitle(title);
    final validDetails = _taskDetails(details);
    final due = _taskDue(dueAtUtc);
    return _database.transaction((transaction) async {
      if (sourceItemId != null) {
        final source = await transaction.query(
          'items',
          where: 'id = ? AND deleted_at IS NULL',
          whereArgs: [sourceItemId],
          limit: 1,
        );
        if (source.isEmpty) throw StateError('Source note is unavailable.');
        final existing = await transaction.query(
          'tasks',
          where: 'source_item_id = ? AND deleted_at IS NULL',
          whereArgs: [sourceItemId],
          limit: 1,
        );
        if (existing.isNotEmpty) return LocalTask.fromRow(existing.single);
      }
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final id = _newId();
      await transaction.insert('tasks', {
        'id': id,
        'title': validTitle,
        'details': validDetails,
        'due_at_utc': due,
        'source_item_id': sourceItemId,
        'is_done': 0,
        'created_at': now,
        'updated_at': now,
      });
      return LocalTask.fromRow(
        (await transaction.query(
          'tasks',
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        )).single,
      );
    });
  }

  Future<void> updateTask(
    String id, {
    required String title,
    required String details,
    DateTime? dueAtUtc,
  }) async {
    final validTitle = _taskTitle(title);
    final validDetails = _taskDetails(details);
    final due = _taskDue(dueAtUtc);
    final changed = await _database.update(
      'tasks',
      {
        'title': validTitle,
        'details': validDetails,
        'due_at_utc': due,
        'updated_at': DateTime.now().toUtc().millisecondsSinceEpoch,
      },
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [id],
    );
    if (changed != 1) throw StateError('Task is unavailable.');
  }

  Future<void> setTaskDone(String id, {required bool done}) async {
    final changed = await _database.update(
      'tasks',
      {
        'is_done': done ? 1 : 0,
        'updated_at': DateTime.now().toUtc().millisecondsSinceEpoch,
      },
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [id],
    );
    if (changed != 1) throw StateError('Task is unavailable.');
  }

  Future<void> deleteTask(String id) async {
    final changed = await _database.update(
      'tasks',
      {'deleted_at': DateTime.now().toUtc().millisecondsSinceEpoch},
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [id],
    );
    if (changed != 1) throw StateError('Task is unavailable.');
  }

  Future<void> restoreTask(String id) async {
    final changed = await _database.update(
      'tasks',
      {
        'deleted_at': null,
        'updated_at': DateTime.now().toUtc().millisecondsSinceEpoch,
      },
      where: 'id = ? AND deleted_at IS NOT NULL',
      whereArgs: [id],
    );
    if (changed != 1) throw StateError('Task is unavailable.');
  }

  static Future<void> _createPeerSnapshotSchema(
    DatabaseExecutor executor,
  ) async {
    await executor.execute('''
      CREATE TABLE peer_snapshot_state (
        peer_id TEXT PRIMARY KEY,
        verified_at INTEGER NOT NULL,
        digest TEXT NOT NULL
      )
    ''');
    await executor.execute('''
      CREATE TABLE peer_note_snapshots (
        peer_id TEXT NOT NULL,
        id TEXT NOT NULL,
        body TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        is_pinned INTEGER NOT NULL,
        PRIMARY KEY(peer_id, id),
        FOREIGN KEY(peer_id) REFERENCES peer_snapshot_state(peer_id)
          ON DELETE CASCADE
      )
    ''');
  }

  static Future<void> _createJournalSchema(DatabaseExecutor executor) async {
    await executor.execute('''
      CREATE TABLE local_identity (
        singleton INTEGER PRIMARY KEY CHECK(singleton = 1),
        device_id TEXT NOT NULL,
        next_seq INTEGER NOT NULL CHECK(next_seq > 0)
      )
    ''');
    await executor.insert('local_identity', {
      'singleton': 1,
      'device_id': _newId(),
      'next_seq': 1,
    });
    await executor.execute('''
      CREATE TABLE local_operations (
        actor_id TEXT NOT NULL,
        actor_seq INTEGER NOT NULL CHECK(actor_seq > 0),
        entity_id TEXT NOT NULL,
        action TEXT NOT NULL CHECK(action IN ('upsert', 'delete')),
        snapshot_json TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        PRIMARY KEY(actor_id, actor_seq)
      )
    ''');
    await executor.execute('''
      CREATE INDEX local_operations_entity
      ON local_operations(entity_id, actor_seq)
    ''');
  }

  static Future<void> _createReplicationSchema(
    DatabaseExecutor executor,
  ) async {
    await executor.execute('ALTER TABLE items ADD COLUMN last_actor TEXT');
    await executor.execute('ALTER TABLE items ADD COLUMN last_seq INTEGER');
    await executor.execute('''
      CREATE TABLE peer_progress (
        peer_id TEXT PRIMARY KEY,
        received_seq INTEGER NOT NULL DEFAULT 0 CHECK(received_seq >= 0),
        acknowledged_local_seq INTEGER NOT NULL DEFAULT 0
          CHECK(acknowledged_local_seq >= 0)
      )
    ''');
    await executor.execute('''
      CREATE TABLE received_operations (
        actor_id TEXT NOT NULL,
        actor_seq INTEGER NOT NULL CHECK(actor_seq > 0),
        entity_id TEXT NOT NULL,
        action TEXT NOT NULL CHECK(action IN ('upsert', 'delete')),
        snapshot_json TEXT NOT NULL,
        PRIMARY KEY(actor_id, actor_seq)
      )
    ''');
    await executor.execute('''
      CREATE TABLE trusted_peers (
        peer_id TEXT PRIMARY KEY,
        actor_id TEXT NOT NULL UNIQUE,
        added_at INTEGER NOT NULL,
        relationship TEXT NOT NULL DEFAULT 'own_device'
          CHECK(relationship IN ('own_device', 'person')),
        allow_clipboard INTEGER NOT NULL DEFAULT 0 CHECK(allow_clipboard IN (0, 1))
      )
    ''');
  }

  static Future<void> _ensurePeerRelationshipColumn(
    DatabaseExecutor executor,
  ) async {
    final columns = await executor.rawQuery('PRAGMA table_info(trusted_peers)');
    if (columns.any((column) => column['name'] == 'relationship')) return;
    // Older approved pairings are the owner's own devices. Preserve them and
    // their journal cursors; person sharing must never be inferred on upgrade.
    await executor.execute('''
      ALTER TABLE trusted_peers ADD COLUMN relationship TEXT NOT NULL
        DEFAULT 'own_device' CHECK(relationship IN ('own_device', 'person'))
    ''');
  }

  static Future<void> _createViewShareGrantSchema(
    DatabaseExecutor executor,
  ) async {
    await executor.execute('''
      CREATE TABLE IF NOT EXISTS view_share_grants (
        grant_id TEXT PRIMARY KEY,
        item_id TEXT NOT NULL REFERENCES items(id),
        peer_id TEXT NOT NULL,
        role TEXT NOT NULL CHECK(role = 'view'),
        created_at INTEGER NOT NULL,
        expires_at INTEGER NOT NULL CHECK(expires_at > created_at),
        revoked_at INTEGER
      )
    ''');
    await executor.execute('''
      CREATE UNIQUE INDEX IF NOT EXISTS one_open_view_grant_per_note_peer
      ON view_share_grants(item_id, peer_id) WHERE revoked_at IS NULL
    ''');
    // Any actual body change, including one received from the owner's other
    // device, invalidates approval for the earlier selected content.
    await executor.execute('''
      CREATE TRIGGER IF NOT EXISTS revoke_view_grants_on_body_change
      AFTER UPDATE OF body ON items WHEN OLD.body != NEW.body
      BEGIN
        UPDATE view_share_grants SET revoked_at = NEW.updated_at
        WHERE item_id = NEW.id AND revoked_at IS NULL;
      END
    ''');
    await executor.execute('''
      CREATE TRIGGER IF NOT EXISTS revoke_view_grants_on_note_delete
      AFTER UPDATE OF deleted_at ON items
      WHEN OLD.deleted_at IS NULL AND NEW.deleted_at IS NOT NULL
      BEGIN
        UPDATE view_share_grants SET revoked_at = NEW.updated_at
        WHERE item_id = NEW.id AND revoked_at IS NULL;
      END
    ''');
  }

  static Future<void> _createReceivedViewNoteSchema(
    DatabaseExecutor executor,
  ) async {
    await executor.execute('''
      CREATE TABLE IF NOT EXISTS received_view_notes (
        grant_id TEXT PRIMARY KEY,
        sender_peer_id TEXT NOT NULL,
        source_item_id TEXT NOT NULL,
        body TEXT NOT NULL,
        received_at INTEGER NOT NULL,
        expires_at INTEGER NOT NULL
      )
    ''');
    await executor.execute('''
      CREATE INDEX IF NOT EXISTS received_view_notes_expiry
      ON received_view_notes(expires_at)
    ''');
  }

  static Future<bool> _isFolderLockedTx(
    DatabaseExecutor executor,
    String? folderId,
  ) async {
    if (folderId == null) return false;
    final rows = await executor.query(
      'collections',
      columns: ['is_locked'],
      where: "id = ? AND kind = 'folder' AND deleted_at IS NULL",
      whereArgs: [folderId],
      limit: 1,
    );
    return rows.isNotEmpty && rows.single['is_locked'] == 1;
  }

  static Future<void> _appendSnapshot(
    DatabaseExecutor executor,
    String id,
    String action, {
    bool legacy = false,
  }) async {
    final identity = (await executor.query('local_identity', limit: 1)).single;
    final item = (await executor.query(
      'items',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    )).single;
    if (!legacy &&
        await _isFolderLockedTx(executor, item['folder_id'] as String?)) {
      return;
    }
    final sequence = identity['next_seq'] as int;
    final topicRows = legacy
        ? <Map<String, Object?>>[]
        : await executor.query(
            'item_topics',
            columns: ['topic_id'],
            where: 'item_id = ?',
            whereArgs: [id],
            orderBy: 'topic_id',
          );
    final snapshot = <String, Object?>{
      'schema': legacy ? 1 : 3,
      'id': item['id'],
      'kind': item['kind'],
      'body': action == 'delete' ? '' : item['body'],
      'created_at': item['created_at'],
      'updated_at': item['updated_at'],
      'deleted_at': item['deleted_at'],
      'is_pinned': item['is_pinned'],
      if (!legacy) 'folder_id': item['folder_id'],
      if (!legacy)
        'topic_ids': topicRows.map((row) => row['topic_id']).toList(),
      if (!legacy) 'base_actor': item['last_actor'],
      if (!legacy) 'base_seq': item['last_seq'],
    };
    await executor.insert('local_operations', {
      'actor_id': identity['device_id'],
      'actor_seq': sequence,
      'entity_id': id,
      'action': action,
      'snapshot_json': jsonEncode(snapshot),
      'created_at': DateTime.now().toUtc().millisecondsSinceEpoch,
    });
    await executor.update('local_identity', {
      'next_seq': sequence + 1,
    }, where: 'singleton = 1');
    await executor.update(
      'items',
      {'last_actor': identity['device_id'], 'last_seq': sequence},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  static Future<void> _appendCollectionSnapshot(
    DatabaseExecutor executor,
    String id,
    String action,
  ) async {
    final identity = (await executor.query('local_identity', limit: 1)).single;
    final collection = (await executor.query(
      'collections',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    )).single;
    if (collection['kind'] == 'folder' && collection['is_locked'] == 1) {
      return;
    }
    if (collection['kind'] == 'topic' &&
        await _isFolderLockedTx(
          executor,
          collection['parent_folder_id'] as String?,
        )) {
      return;
    }
    final sequence = identity['next_seq'] as int;
    final snapshot = <String, Object?>{
      'schema': 3,
      'id': id,
      'kind': collection['kind'],
      'name': collection['name'],
      if (collection['parent_folder_id'] != null)
        'parent_folder_id': collection['parent_folder_id'],
      'created_at': collection['created_at'],
      'updated_at': collection['updated_at'],
      'deleted_at': collection['deleted_at'],
    };
    await executor.insert('local_operations', {
      'actor_id': identity['device_id'],
      'actor_seq': sequence,
      'entity_id': id,
      'action': action,
      'snapshot_json': jsonEncode(snapshot),
      'created_at': DateTime.now().toUtc().millisecondsSinceEpoch,
    });
    await executor.update('local_identity', {
      'next_seq': sequence + 1,
    }, where: 'singleton = 1');
    await executor.update(
      'collections',
      {'last_actor': identity['device_id'], 'last_seq': sequence},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Only the authenticated sync coordinator may call this after verifying the
  /// transport peer identity. The database validates sequence and payloads.
  /// The returned sequence is safe to acknowledge after this transaction ends.
  Future<int> applyAuthenticatedChanges(
    String peerId,
    List<LocalChange> changes,
  ) async {
    final applied = await _applyAuthenticatedChanges(peerId, changes);
    // A paired device may have created a topic name that is already used
    // here. Both devices rename the newer one the same way.
    try {
      await repairTopicNames();
      await repairPhotoNames();
    } catch (_) {
      // Repair is retried on the next sync and at start-up.
    }
    return applied;
  }

  Future<int> _applyAuthenticatedChanges(
    String peerId,
    List<LocalChange> changes,
  ) async {
    if (peerId.isEmpty || peerId.length > 256 || changes.length > 100) {
      throw const FormatException('Invalid peer or batch size.');
    }
    if (changes.any((change) => change.actorId != peerId)) {
      throw const FormatException('Operation actor does not match peer.');
    }
    return _database.transaction((transaction) async {
      if (!await _isTrustedActor(transaction, peerId)) {
        throw StateError('Peer is not trusted.');
      }
      await transaction.insert('peer_progress', {
        'peer_id': peerId,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
      final progress = (await transaction.query(
        'peer_progress',
        where: 'peer_id = ?',
        whereArgs: [peerId],
      )).single;
      var cursor = progress['received_seq'] as int;
      final acknowledgedByPeer = progress['acknowledged_local_seq'] as int;
      final localActor =
          (await transaction.query(
                'local_identity',
                limit: 1,
              )).single['device_id']
              as String;
      for (final change in changes) {
        if (change.sequence <= cursor) {
          final prior = await transaction.query(
            'received_operations',
            where: 'actor_id = ? AND actor_seq = ?',
            whereArgs: [peerId, change.sequence],
            limit: 1,
          );
          if (prior.isEmpty ||
              prior.single['entity_id'] != change.itemId ||
              prior.single['action'] != change.action ||
              prior.single['snapshot_json'] !=
                  jsonEncode(_validateSnapshot(change))) {
            throw const FormatException('Conflicting repeated operation.');
          }
          continue;
        }
        if (change.sequence != cursor + 1) {
          throw StateError('Missing peer operation before ${change.sequence}.');
        }
        final snapshot = _validateSnapshot(change);
        if (snapshot['kind'] == 'folder' || snapshot['kind'] == 'topic') {
          if (change.itemId == inboxFolderId) {
            throw const FormatException('Inbox is built in.');
          }
          final existingCollection = await transaction.query(
            'collections',
            where: 'id = ?',
            whereArgs: [change.itemId],
            limit: 1,
          );
          if (existingCollection.isNotEmpty &&
              existingCollection.single['kind'] != snapshot['kind']) {
            throw const FormatException('Collection ID changed type.');
          }
          if (existingCollection.isEmpty ||
              _remoteWins(existingCollection.single, snapshot, change)) {
            final preservedParent = snapshot['kind'] == 'topic'
                ? (snapshot['parent_folder_id'] as String? ??
                      existingCollection.firstOrNull?['parent_folder_id']
                          as String? ??
                      inboxFolderId)
                : null;
            await transaction.insert('collections', {
              'id': snapshot['id'],
              'kind': snapshot['kind'],
              'name': snapshot['name'],
              'name_key': (snapshot['name'] as String).toLowerCase(),
              'parent_folder_id': preservedParent,
              'is_locked': existingCollection.firstOrNull?['is_locked'] ?? 0,
              'lock_hash': existingCollection.firstOrNull?['lock_hash'],
              'created_at': snapshot['created_at'],
              'updated_at': snapshot['updated_at'],
              'deleted_at': snapshot['deleted_at'],
              'last_actor': change.actorId,
              'last_seq': change.sequence,
            }, conflictAlgorithm: ConflictAlgorithm.replace);
            if (snapshot['deleted_at'] != null) {
              if (snapshot['kind'] == 'topic') {
                await transaction.delete(
                  'item_topics',
                  where: 'topic_id = ?',
                  whereArgs: [change.itemId],
                );
                await transaction.delete(
                  'photo_topics',
                  where: 'topic_id = ?',
                  whereArgs: [change.itemId],
                );
              } else {
                await transaction.update(
                  'items',
                  {'folder_id': inboxFolderId},
                  where: 'folder_id = ? AND deleted_at IS NULL',
                  whereArgs: [change.itemId],
                );
                await transaction.update(
                  'photos',
                  {'folder_id': inboxFolderId},
                  where: 'folder_id = ? AND deleted_at IS NULL',
                  whereArgs: [change.itemId],
                );
              }
            }
          }
          await transaction.insert('received_operations', {
            'actor_id': change.actorId,
            'actor_seq': change.sequence,
            'entity_id': change.itemId,
            'action': change.action,
            'snapshot_json': jsonEncode(snapshot),
          });
          cursor = change.sequence;
          continue;
        }
        final existing = await transaction.query(
          'items',
          where: 'id = ?',
          whereArgs: [change.itemId],
          limit: 1,
        );
        final shouldApply =
            existing.isEmpty || _remoteWins(existing.single, snapshot, change);
        final localTopicIds = existing.isEmpty
            ? <String>[]
            : (await transaction.query(
                'item_topics',
                columns: ['topic_id'],
                where: 'item_id = ?',
                whereArgs: [change.itemId],
                orderBy: 'topic_id',
              )).map((row) => row['topic_id'] as String).toList();
        final remoteTopicIds =
            (snapshot['topic_ids'] as List<String>? ?? const <String>[])
                .toList()
              ..sort();
        final metadataDiffers =
            snapshot['schema'] == 3 &&
            existing.isNotEmpty &&
            (existing.single['folder_id'] != snapshot['folder_id'] ||
                jsonEncode(localTopicIds) != jsonEncode(remoteTopicIds));
        if (existing.isNotEmpty &&
            (existing.single['body'] != snapshot['body'] || metadataDiffers) &&
            _competesWithLocal(
              existing.single,
              snapshot,
              localActor,
              acknowledgedByPeer,
            )) {
          final loser = shouldApply
              ? <String, Object?>{
                  ...existing.single,
                  'topic_ids': localTopicIds,
                }
              : snapshot;
          final loserActor = shouldApply
              ? existing.single['last_actor'] as String?
              : change.actorId;
          final loserSequence = shouldApply
              ? existing.single['last_seq'] as int?
              : change.sequence;
          if (loserActor != null &&
              loserSequence != null &&
              (loser['body'] as String).isNotEmpty) {
            await _preserveCompetingVersion(
              transaction,
              change.itemId,
              loserActor,
              loserSequence,
              loser,
            );
          }
        }
        if (shouldApply) {
          if (snapshot['schema'] == 3 && snapshot['deleted_at'] == null) {
            final folder = await transaction.query(
              'collections',
              columns: ['id'],
              where: "id = ? AND kind = 'folder' AND deleted_at IS NULL",
              whereArgs: [snapshot['folder_id']],
              limit: 1,
            );
            if (folder.isEmpty) {
              throw const FormatException(
                'Note refers to an unavailable folder.',
              );
            }
            for (final topicId in snapshot['topic_ids'] as List<String>) {
              final topic = await transaction.query(
                'collections',
                columns: ['id'],
                where: "id = ? AND kind = 'topic' AND deleted_at IS NULL",
                whereArgs: [topicId],
                limit: 1,
              );
              if (topic.isEmpty) {
                throw const FormatException(
                  'Note refers to an unavailable topic.',
                );
              }
            }
          }
          final row = <String, Object?>{
            'id': snapshot['id'],
            'kind': snapshot['kind'],
            'body': snapshot['body'],
            'created_at': snapshot['created_at'],
            'updated_at': snapshot['updated_at'],
            'deleted_at': snapshot['deleted_at'],
            'is_pinned': snapshot['is_pinned'],
            'folder_id': snapshot['folder_id'] ?? inboxFolderId,
            'last_actor': change.actorId,
            'last_seq': change.sequence,
          };
          await transaction.insert(
            'items',
            row,
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
          await transaction.delete(
            'item_topics',
            where: 'item_id = ?',
            whereArgs: [change.itemId],
          );
          for (final topicId
              in (snapshot['topic_ids'] as List<String>? ?? const [])) {
            await transaction.insert('item_topics', {
              'item_id': change.itemId,
              'topic_id': topicId,
            });
          }
        }
        await transaction.insert('received_operations', {
          'actor_id': change.actorId,
          'actor_seq': change.sequence,
          'entity_id': change.itemId,
          'action': change.action,
          'snapshot_json': jsonEncode(snapshot),
        });
        cursor = change.sequence;
      }
      await transaction.update(
        'peer_progress',
        {'received_seq': cursor},
        where: 'peer_id = ?',
        whereArgs: [peerId],
      );
      return cursor;
    });
  }

  static Map<String, Object?> _validateSnapshot(LocalChange change) {
    final source = change.snapshot;
    final schema = source['schema'];
    if (schema == 3 &&
        (source['kind'] == 'folder' || source['kind'] == 'topic')) {
      final id = source['id'];
      final name = source['name'];
      final created = source['created_at'];
      final updated = source['updated_at'];
      final deleted = source['deleted_at'];
      if (id is! String ||
          id != change.itemId ||
          id.length > 128 ||
          name is! String ||
          name.trim().isEmpty ||
          name.length > 60 ||
          created is! int ||
          updated is! int ||
          created < 0 ||
          updated < created ||
          (deleted != null && (deleted is! int || deleted < created)) ||
          (change.action == 'delete') != (deleted != null)) {
        throw const FormatException('Invalid collection snapshot.');
      }
      return {
        'schema': 3,
        'id': id,
        'kind': source['kind'],
        'name': name,
        'created_at': created,
        'updated_at': updated,
        'deleted_at': deleted,
      };
    }
    if ((schema != 1 && schema != 2 && schema != 3) ||
        source['id'] != change.itemId ||
        source['kind'] != 'text' ||
        change.itemId.isEmpty ||
        change.itemId.length > 128 ||
        change.sequence < 1 ||
        !{'upsert', 'delete'}.contains(change.action)) {
      throw const FormatException('Unsupported or invalid operation.');
    }
    final body = source['body'];
    final created = source['created_at'];
    final updated = source['updated_at'];
    final deleted = source['deleted_at'];
    final pinned = source['is_pinned'];
    if (body is! String ||
        body.length > maxBodyLength ||
        created is! int ||
        updated is! int ||
        created < 0 ||
        updated < created ||
        (deleted != null && (deleted is! int || deleted < created)) ||
        (pinned != 0 && pinned != 1) ||
        (change.action == 'delete') != (deleted != null)) {
      throw const FormatException('Invalid item snapshot.');
    }
    final baseActor = source['base_actor'];
    final baseSequence = source['base_seq'];
    if ((schema == 2 || schema == 3) &&
        !((baseActor == null && baseSequence == null) ||
            (baseActor is String &&
                baseActor.isNotEmpty &&
                baseActor.length <= 256 &&
                baseSequence is int &&
                baseSequence > 0))) {
      throw const FormatException('Invalid note revision.');
    }
    final folderId = source['folder_id'];
    final topicIds = source['topic_ids'];
    if (schema == 3 &&
        (folderId is! String ||
            folderId.isEmpty ||
            folderId.length > 128 ||
            topicIds is! List ||
            topicIds.length > 20 ||
            topicIds.any(
              (id) => id is! String || id.isEmpty || id.length > 128,
            ) ||
            topicIds.toSet().length != topicIds.length)) {
      throw const FormatException('Invalid note collection metadata.');
    }
    return {
      // Keep the schema-1 canonical record byte-for-byte compatible with
      // received_operations written by earlier PACT previews.
      if (schema == 2 || schema == 3) 'schema': schema,
      'id': change.itemId,
      'kind': 'text',
      'body': deleted == null ? body : '',
      'created_at': created,
      'updated_at': updated,
      'deleted_at': deleted,
      'is_pinned': pinned,
      if (schema == 3) 'folder_id': folderId,
      if (schema == 3) 'topic_ids': List<String>.from(topicIds as List),
      if (schema == 2 || schema == 3) 'base_actor': baseActor,
      if (schema == 2 || schema == 3) 'base_seq': baseSequence,
    };
  }

  static bool _competesWithLocal(
    Map<String, Object?> local,
    Map<String, Object?> remote,
    String localActor,
    int acknowledgedByPeer,
  ) {
    if (remote['schema'] == 2 || remote['schema'] == 3) {
      return local['last_actor'] != remote['base_actor'] ||
          local['last_seq'] != remote['base_seq'];
    }
    // Older queued operations have no base revision. Preserve a locally
    // unacknowledged competing body conservatively during the upgrade.
    return local['last_actor'] == localActor &&
        ((local['last_seq'] as int?) ?? 0) > acknowledgedByPeer;
  }

  static Future<void> _preserveCompetingVersion(
    DatabaseExecutor executor,
    String sourceId,
    String actor,
    int sequence,
    Map<String, Object?> loser,
  ) async {
    final digest = sha256.convert(utf8.encode('$sourceId|$actor|$sequence'));
    final id = 'conflict-$digest';
    final prior = await executor.query(
      'items',
      columns: ['id'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    // A user may already have edited or deleted the recovered copy.
    if (prior.isNotEmpty) return;
    final time = loser['updated_at'] as int;
    final proposedFolder = loser['folder_id'] as String? ?? inboxFolderId;
    final availableFolder = await executor.query(
      'collections',
      columns: ['id'],
      where: "id = ? AND kind = 'folder' AND deleted_at IS NULL",
      whereArgs: [proposedFolder],
      limit: 1,
    );
    final folderId = availableFolder.isEmpty ? inboxFolderId : proposedFolder;
    await executor.insert('items', {
      'id': id,
      'kind': 'text',
      'body': loser['body'],
      'created_at': time,
      'updated_at': time,
      'deleted_at': null,
      'is_pinned': 0,
      'folder_id': folderId,
    });
    for (final topicId
        in (loser['topic_ids'] as List<String>? ?? const <String>[])) {
      final availableTopic = await executor.query(
        'collections',
        columns: ['id'],
        where: "id = ? AND kind = 'topic' AND deleted_at IS NULL",
        whereArgs: [topicId],
        limit: 1,
      );
      if (availableTopic.isNotEmpty) {
        await executor.insert('item_topics', {
          'item_id': id,
          'topic_id': topicId,
        });
      }
    }
    await _appendSnapshot(executor, id, 'upsert');
  }

  static bool _remoteWins(
    Map<String, Object?> local,
    Map<String, Object?> remote,
    LocalChange change,
  ) {
    // No restore operation exists. A tombstone beats any later upsert.
    if (local['deleted_at'] != null && remote['deleted_at'] == null) {
      return false;
    }
    if (local['deleted_at'] == null && remote['deleted_at'] != null) {
      return true;
    }
    final time = (remote['updated_at'] as int).compareTo(
      local['updated_at'] as int,
    );
    if (time != 0) return time > 0;
    final actor = change.actorId.compareTo(
      (local['last_actor'] as String?) ?? '',
    );
    if (actor != 0) return actor > 0;
    return change.sequence > ((local['last_seq'] as int?) ?? 0);
  }

  Future<int> receivedSequence(String peerId) async {
    final rows = await _database.query(
      'peer_progress',
      columns: ['received_seq'],
      where: 'peer_id = ?',
      whereArgs: [peerId],
    );
    return rows.isEmpty ? 0 : rows.single['received_seq'] as int;
  }

  Future<void> trustOwnDevice(String peerId, {String? actorId}) =>
      _trustVerifiedPeer(
        peerId,
        actorId: actorId,
        relationship: PeerRelationship.ownDevice,
      );

  /// Records an identity for future selected-item sharing. Existing personal
  /// note sync does not authorize this relationship.
  Future<void> trustPerson(String peerId, {String? actorId}) =>
      _trustVerifiedPeer(
        peerId,
        actorId: actorId,
        relationship: PeerRelationship.person,
      );

  Future<void> _trustVerifiedPeer(
    String peerId, {
    String? actorId,
    required PeerRelationship relationship,
  }) async {
    final actor = actorId ?? peerId;
    if (peerId.isEmpty ||
        peerId.length > 256 ||
        actor.isEmpty ||
        actor.length > 256) {
      throw ArgumentError('Invalid peer identity.');
    }
    await _database.transaction((transaction) async {
      final existing = await transaction.query(
        'trusted_peers',
        columns: ['actor_id', 'relationship'],
        where: 'peer_id = ?',
        whereArgs: [peerId],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        if (existing.single['actor_id'] != actor) {
          throw StateError('This peer changed its journal identity.');
        }
        if (existing.single['relationship'] != relationship.storageValue) {
          throw StateError(
            'Peer relationship cannot change without revoking trust.',
          );
        }
        return;
      }
      await transaction.insert('trusted_peers', {
        'peer_id': peerId,
        'actor_id': actor,
        'added_at': DateTime.now().toUtc().millisecondsSinceEpoch,
        'relationship': relationship.storageValue,
      });
    });
  }

  Future<PeerRelationship?> peerRelationship(String peerId) async {
    final rows = await _database.query(
      'trusted_peers',
      columns: ['relationship'],
      where: 'peer_id = ?',
      whereArgs: [peerId],
      limit: 1,
    );
    return rows.isEmpty
        ? null
        : PeerRelationship.fromStorage(rows.single['relationship'] as String);
  }

  Future<bool> isOwnDevice(String peerId) => _isOwnDevice(_database, peerId);

  /// Only this actor may use the existing full personal-note protocol.
  Future<String?> personalSyncActorId(String peerId) async {
    final rows = await _database.query(
      'trusted_peers',
      columns: ['actor_id'],
      where: 'peer_id = ? AND relationship = ?',
      whereArgs: [peerId, PeerRelationship.ownDevice.storageValue],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.single['actor_id'] as String;
  }

  static Future<bool> _isOwnDevice(
    DatabaseExecutor executor,
    String peerId,
  ) async {
    final rows = await executor.query(
      'trusted_peers',
      columns: ['peer_id'],
      where: 'peer_id = ? AND relationship = ?',
      whereArgs: [peerId, PeerRelationship.ownDevice.storageValue],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  static Future<bool> _isTrustedActor(
    DatabaseExecutor executor,
    String actorId,
  ) async {
    final rows = await executor.query(
      'trusted_peers',
      columns: ['peer_id'],
      where: 'actor_id = ? AND relationship = ?',
      whereArgs: [actorId, PeerRelationship.ownDevice.storageValue],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  /// Prepares view access to exactly one current text note for one verified
  /// person identity. It does not deliver content or imply recipient acceptance.
  Future<ViewShareGrant> grantViewAccess({
    required String itemId,
    required String personPeerId,
    required DateTime expiresAt,
    DateTime? now,
  }) async {
    final clock = (now ?? DateTime.now()).toUtc();
    final expiry = expiresAt.toUtc();
    if (!expiry.isAfter(clock) ||
        expiry.isAfter(clock.add(maxViewGrantLifetime))) {
      throw ArgumentError('Choose an expiry within the next 30 days.');
    }
    return _database.transaction((transaction) async {
      final person = await transaction.query(
        'trusted_peers',
        columns: ['peer_id'],
        where: 'peer_id = ? AND relationship = ?',
        whereArgs: [personPeerId, PeerRelationship.person.storageValue],
        limit: 1,
      );
      if (person.isEmpty) {
        throw StateError('This person identity is not verified.');
      }
      final note = await transaction.query(
        'items',
        columns: ['id'],
        where: 'id = ? AND kind = ? AND deleted_at IS NULL',
        whereArgs: [itemId, 'text'],
        limit: 1,
      );
      if (note.isEmpty) throw StateError('This note is not available.');
      await transaction.update(
        'view_share_grants',
        {'revoked_at': clock.millisecondsSinceEpoch},
        where:
            'item_id = ? AND peer_id = ? AND revoked_at IS NULL '
            'AND expires_at <= ?',
        whereArgs: [itemId, personPeerId, clock.millisecondsSinceEpoch],
      );
      final existing = await transaction.query(
        'view_share_grants',
        columns: ['grant_id'],
        where: 'item_id = ? AND peer_id = ? AND revoked_at IS NULL',
        whereArgs: [itemId, personPeerId],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        throw StateError('This note already has view access for that person.');
      }
      final grant = ViewShareGrant(
        id: _newId(),
        itemId: itemId,
        peerId: personPeerId,
        createdAt: clock,
        expiresAt: expiry,
      );
      await transaction.insert('view_share_grants', {
        'grant_id': grant.id,
        'item_id': grant.itemId,
        'peer_id': grant.peerId,
        'role': 'view',
        'created_at': clock.millisecondsSinceEpoch,
        'expires_at': expiry.millisecondsSinceEpoch,
      });
      return grant;
    });
  }

  /// This scoped authorization check is repeated just before a selected note
  /// leaves the owner device over the person-view transport.
  Future<LocalItem?> viewableNoteForGrant({
    required String grantId,
    required String personPeerId,
    DateTime? now,
  }) async {
    final clock = (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch;
    final rows = await _database.rawQuery(
      '''
      SELECT i.id, i.body, i.created_at, i.is_pinned
      FROM view_share_grants g
      JOIN trusted_peers p ON p.peer_id = g.peer_id
      JOIN items i ON i.id = g.item_id
      WHERE g.grant_id = ? AND g.peer_id = ? AND g.role = 'view'
        AND g.revoked_at IS NULL AND g.expires_at > ?
        AND p.relationship = 'person'
        AND i.kind = 'text' AND i.deleted_at IS NULL
      LIMIT 1
    ''',
      [grantId, personPeerId, clock],
    );
    return rows.isEmpty ? null : LocalItem.fromRow(rows.single);
  }

  Future<ViewShareGrant?> activeViewGrantForPerson({
    required String grantId,
    required String personPeerId,
    DateTime? now,
  }) async {
    final clock = (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch;
    final rows = await _database.rawQuery(
      '''
      SELECT g.* FROM view_share_grants g
      JOIN trusted_peers p ON p.peer_id = g.peer_id
      JOIN items i ON i.id = g.item_id
      WHERE g.grant_id = ? AND g.peer_id = ? AND g.role = 'view'
        AND g.revoked_at IS NULL AND g.expires_at > ?
        AND p.relationship = 'person'
        AND i.kind = 'text' AND i.deleted_at IS NULL
      LIMIT 1
    ''',
      [grantId, personPeerId, clock],
    );
    return rows.isEmpty ? null : ViewShareGrant.fromRow(rows.single);
  }

  Future<List<ViewShareGrant>> activeViewGrantsForNote(
    String itemId, {
    DateTime? now,
  }) async {
    final clock = (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch;
    final rows = await _database.rawQuery(
      '''
      SELECT g.* FROM view_share_grants g
      JOIN trusted_peers p ON p.peer_id = g.peer_id
      JOIN items i ON i.id = g.item_id
      WHERE g.item_id = ? AND g.role = 'view'
        AND g.revoked_at IS NULL AND g.expires_at > ?
        AND p.relationship = 'person'
        AND i.kind = 'text' AND i.deleted_at IS NULL
      ORDER BY g.created_at DESC
    ''',
      [itemId, clock],
    );
    return rows.map(ViewShareGrant.fromRow).toList(growable: false);
  }

  Future<List<ViewShareGrant>> activeViewGrantsForPerson(
    String personPeerId, {
    DateTime? now,
  }) async {
    final clock = (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch;
    final rows = await _database.rawQuery(
      '''
      SELECT g.* FROM view_share_grants g
      JOIN trusted_peers p ON p.peer_id = g.peer_id
      JOIN items i ON i.id = g.item_id
      WHERE g.peer_id = ? AND g.role = 'view'
        AND g.revoked_at IS NULL AND g.expires_at > ?
        AND p.relationship = 'person'
        AND i.kind = 'text' AND i.deleted_at IS NULL
      ORDER BY g.created_at DESC
    ''',
      [personPeerId, clock],
    );
    return rows.map(ViewShareGrant.fromRow).toList(growable: false);
  }

  /// Revocation blocks later reads. It cannot erase a copy already received.
  Future<bool> revokeViewGrant(String grantId, {DateTime? now}) async {
    final clock = (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch;
    final changed = await _database.update(
      'view_share_grants',
      {'revoked_at': clock},
      where: 'grant_id = ? AND revoked_at IS NULL',
      whereArgs: [grantId],
    );
    return changed == 1;
  }

  /// Called only after an authenticated Noise person-share stream and local
  /// acceptance. Returns false for a byte-identical retry, never overwrites.
  Future<bool> receiveAcceptedViewNote({
    required String senderPeerId,
    required String grantId,
    required String sourceItemId,
    required String body,
    required DateTime expiresAt,
    DateTime? now,
  }) async {
    final clock = (now ?? DateTime.now()).toUtc();
    final expiry = expiresAt.toUtc();
    if (senderPeerId.isEmpty ||
        senderPeerId.length > 256 ||
        grantId.length > 80 ||
        grantId.isEmpty ||
        sourceItemId.length > 80 ||
        sourceItemId.isEmpty ||
        body.trim().isEmpty ||
        body.length > maxBodyLength ||
        !expiry.isAfter(clock) ||
        expiry.isAfter(clock.add(maxViewGrantLifetime))) {
      throw const FormatException('Invalid shared note.');
    }
    return _database.transaction((transaction) async {
      final person = await transaction.query(
        'trusted_peers',
        columns: ['peer_id'],
        where: 'peer_id = ? AND relationship = ?',
        whereArgs: [senderPeerId, PeerRelationship.person.storageValue],
        limit: 1,
      );
      if (person.isEmpty) throw StateError('Sender is not a verified person.');
      final old = await transaction.query(
        'received_view_notes',
        where: 'grant_id = ?',
        whereArgs: [grantId],
        limit: 1,
      );
      if (old.isNotEmpty) {
        final prior = old.single;
        if (prior['sender_peer_id'] != senderPeerId ||
            prior['source_item_id'] != sourceItemId ||
            prior['body'] != body ||
            prior['expires_at'] != expiry.millisecondsSinceEpoch) {
          throw const FormatException('Conflicting repeated share.');
        }
        return false;
      }
      await transaction.insert('received_view_notes', {
        'grant_id': grantId,
        'sender_peer_id': senderPeerId,
        'source_item_id': sourceItemId,
        'body': body,
        'received_at': clock.millisecondsSinceEpoch,
        'expires_at': expiry.millisecondsSinceEpoch,
      });
      return true;
    });
  }

  Future<List<ReceivedViewNote>> receivedViewNotes({DateTime? now}) async {
    final clock = (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch;
    await _database.delete(
      'received_view_notes',
      where: 'expires_at <= ?',
      whereArgs: [clock],
    );
    final rows = await _database.query(
      'received_view_notes',
      orderBy: 'received_at DESC',
    );
    return rows.map(ReceivedViewNote.fromRow).toList(growable: false);
  }

  /// An authenticated original sender may ask whether its accepted copy is
  /// still present. This never exposes a copy to a different paired person.
  Future<ReceivedViewNote?> receivedViewNoteForSender({
    required String grantId,
    required String senderPeerId,
    DateTime? now,
  }) async {
    final clock = (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch;
    final rows = await _database.rawQuery(
      '''
      SELECT v.* FROM received_view_notes v
      JOIN trusted_peers p ON p.peer_id = v.sender_peer_id
      WHERE v.grant_id = ? AND v.sender_peer_id = ?
        AND v.expires_at > ? AND p.relationship = 'person'
      LIMIT 1
    ''',
      [grantId, senderPeerId, clock],
    );
    return rows.isEmpty ? null : ReceivedViewNote.fromRow(rows.single);
  }

  Future<void> revokePeer(String peerId) async {
    // Preserve receive/ack history. Re-approving the same identity must not
    // replay old operations as new or erase a durable delivery cursor.
    await _database.transaction((transaction) async {
      await transaction.update(
        'view_share_grants',
        {'revoked_at': DateTime.now().toUtc().millisecondsSinceEpoch},
        where: 'peer_id = ? AND revoked_at IS NULL',
        whereArgs: [peerId],
      );
      await transaction.delete(
        'received_view_notes',
        where: 'sender_peer_id = ?',
        whereArgs: [peerId],
      );
      await transaction.delete(
        'peer_snapshot_state',
        where: 'peer_id = ?',
        whereArgs: [peerId],
      );
      await transaction.delete(
        'trusted_peers',
        where: 'peer_id = ?',
        whereArgs: [peerId],
      );
    });
  }

  Future<int> acknowledgedLocalSequence(String peerId) async {
    final rows = await _database.query(
      'peer_progress',
      columns: ['acknowledged_local_seq'],
      where: 'peer_id = ?',
      whereArgs: [peerId],
    );
    return rows.isEmpty ? 0 : rows.single['acknowledged_local_seq'] as int;
  }

  /// Called only after a verified peer confirms its durable receive cursor.
  Future<void> recordAuthenticatedAcknowledgment(
    String peerId,
    int sequence,
  ) async {
    if (peerId.isEmpty || sequence < 0) {
      throw ArgumentError('Invalid acknowledgment.');
    }
    await _database.transaction((transaction) async {
      if (!await _isTrustedActor(transaction, peerId)) {
        throw StateError('Peer is not trusted.');
      }
      final identity = (await transaction.query(
        'local_identity',
        limit: 1,
      )).single;
      final maximum = (identity['next_seq'] as int) - 1;
      if (sequence > maximum) {
        throw StateError('Peer acknowledged unsent data.');
      }
      await transaction.insert('peer_progress', {
        'peer_id': peerId,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
      await transaction.rawUpdate(
        '''
        UPDATE peer_progress SET acknowledged_local_seq = ?
        WHERE peer_id = ? AND acknowledged_local_seq < ?
      ''',
        [sequence, peerId, sequence],
      );
    });
  }

  Future<String> localDeviceId() async =>
      (await _database.query('local_identity', limit: 1)).single['device_id']
          as String;

  /// Returns committed local changes in order. A future sync coordinator must
  /// authorize the peer before reading or acknowledging these records.
  Future<List<LocalChange>> localChangesAfter(
    int sequence, {
    int limit = 100,
  }) async {
    if (sequence < 0) throw RangeError.value(sequence, 'sequence');
    if (limit < 1 || limit > 500) {
      throw RangeError.range(limit, 1, 500, 'limit');
    }
    final rows = await _database.query(
      'local_operations',
      where: 'actor_seq > ?',
      whereArgs: [sequence],
      orderBy: 'actor_seq ASC',
      limit: limit,
    );
    return rows.map(LocalChange.fromRow).toList(growable: false);
  }

  @override
  Future<List<LocalItem>> listItems({String query = ''}) async {
    return listCollectionItems(query: query);
  }

  Future<List<LocalItem>> listAllCollectionItems({
    String query = '',
    String? folderId,
    String? topicId,
    bool allowLocked = false,
  }) => _queryCollectionItems(
    query: query,
    folderId: folderId,
    topicId: topicId,
    allowLocked: allowLocked,
  );

  Future<List<LocalItem>> listCollectionItems({
    String query = '',
    String? folderId,
    String? topicId,
    bool allowLocked = false,
  }) => _queryCollectionItems(
    query: query,
    folderId: folderId,
    topicId: topicId,
    limit: 100,
    allowLocked: allowLocked,
  );

  Future<List<LocalItem>> _queryCollectionItems({
    String query = '',
    String? folderId,
    String? topicId,
    int? limit,
    bool allowLocked = false,
  }) async {
    if (folderId != null &&
        !allowLocked &&
        await _isFolderLockedTx(_database, folderId)) {
      return const [];
    }
    if (topicId != null && !allowLocked) {
      final tRows = await _database.query(
        'collections',
        columns: ['parent_folder_id'],
        where: "id = ? AND kind = 'topic' AND deleted_at IS NULL",
        whereArgs: [topicId],
        limit: 1,
      );
      if (tRows.isNotEmpty &&
          await _isFolderLockedTx(
            _database,
            tRows.single['parent_folder_id'] as String?,
          )) {
        return const [];
      }
    }
    final search = query.trim();
    final limitClause = limit == null ? '' : 'LIMIT $limit';
    final lockedGuard = folderId == null || !allowLocked
        ? "AND NOT EXISTS (SELECT 1 FROM collections cf WHERE cf.id = i.folder_id AND cf.kind = 'folder' AND cf.deleted_at IS NULL AND cf.is_locked = 1)"
        : '';
    final rows = await _database.rawQuery(
      '''
      SELECT i.id, i.body, i.created_at, i.is_pinned, i.folder_id
      FROM items i
      WHERE i.deleted_at IS NULL
        $lockedGuard
        AND (? = '' OR instr(lower(i.body), lower(?)) > 0)
        AND (? IS NULL OR i.folder_id = ?)
        AND (? IS NULL OR EXISTS (
          SELECT 1 FROM item_topics it
          WHERE it.item_id = i.id AND it.topic_id = ?
        ))
      ORDER BY i.is_pinned DESC, i.created_at DESC, i.id DESC
      $limitClause
      ''',
      [search, search, folderId, folderId, topicId, topicId],
    );
    final items = <LocalItem>[];
    for (final row in rows) {
      final base = LocalItem.fromRow(row);
      items.add(
        LocalItem(
          id: base.id,
          body: base.body,
          createdAt: base.createdAt,
          isPinned: base.isPinned,
          folderId: base.folderId,
          topicIds: await topicIdsForItem(base.id),
        ),
      );
    }
    return items;
  }

  Directory get _photoDirectory => Directory(
    '${File(_database.path).parent.path}${Platform.pathSeparator}pact_photos',
  );

  String _photoPath(String id) =>
      '${_photoDirectory.path}${Platform.pathSeparator}$id.image';

  static String _photoMime(List<int> header) {
    if (header.length >= 3 &&
        header[0] == 0xff &&
        header[1] == 0xd8 &&
        header[2] == 0xff) {
      return 'image/jpeg';
    }
    if (header.length >= 8 &&
        const [
          137,
          80,
          78,
          71,
          13,
          10,
          26,
          10,
        ].asMap().entries.every((entry) => header[entry.key] == entry.value)) {
      return 'image/png';
    }
    if (header.length >= 12 &&
        utf8.decode(header.sublist(0, 4)) == 'RIFF' &&
        utf8.decode(header.sublist(8, 12)) == 'WEBP') {
      return 'image/webp';
    }
    throw const FormatException(
      'Choose a JPEG, PNG or WebP photo. Video and other files are not supported.',
    );
  }

  LocalPhoto _buildPhoto(Map<String, Object?> row, List<String> topicIds) {
    final id = row['id'] as String;
    return LocalPhoto(
      id: id,
      name: row['name'] as String,
      mimeType: row['mime_type'] as String,
      byteLength: row['byte_length'] as int,
      sha256Hex: row['sha256_hex'] as String,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        row['created_at'] as int,
        isUtc: true,
      ),
      deletedAt: row['deleted_at'] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(
              row['deleted_at'] as int,
              isUtc: true,
            ),
      folderId: row['folder_id'] as String,
      topicIds: topicIds,
      filePath: _photoPath(id),
      noteId: row['note_id'] as String?,
    );
  }

  Future<LocalPhoto> _photoFromRow(Map<String, Object?> row) async =>
      (await _photosFromRows([row])).single;

  /// Loads topics for many photos with a few queries instead of one per photo.
  Future<List<LocalPhoto>> _photosFromRows(
    List<Map<String, Object?>> rows,
  ) async {
    if (rows.isEmpty) return const [];
    final topicsByPhoto = <String, List<String>>{};
    const chunkSize = 400;
    for (var start = 0; start < rows.length; start += chunkSize) {
      final ids = [
        for (final row in rows.skip(start).take(chunkSize)) row['id'] as String,
      ];
      final marks = List.filled(ids.length, '?').join(',');
      final topicRows = await _database.rawQuery(
        'SELECT photo_id, topic_id FROM photo_topics WHERE photo_id IN ($marks) ORDER BY topic_id',
        ids,
      );
      for (final entry in topicRows) {
        (topicsByPhoto[entry['photo_id'] as String] ??= <String>[]).add(
          entry['topic_id'] as String,
        );
      }
    }
    return [
      for (final row in rows)
        _buildPhoto(
          row,
          topicsByPhoto[row['id'] as String] ?? const <String>[],
        ),
    ];
  }

  Future<PactCollection> ensureSmartTagsFolder() async {
    final existing = await _database.query(
      'collections',
      where: "id = ? AND kind = 'folder' AND deleted_at IS NULL",
      whereArgs: [smartTagsFolderId],
      limit: 1,
    );
    if (existing.isNotEmpty) return PactCollection.fromRow(existing.single);
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await _database.transaction((transaction) async {
      await transaction.insert('collections', {
        'id': smartTagsFolderId,
        'kind': 'folder',
        'name': 'Smart Tags (NFC)',
        'name_key': 'smart tags (nfc)',
        'created_at': now,
        'updated_at': now,
        'deleted_at': null,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      await _appendCollectionSnapshot(transaction, smartTagsFolderId, 'upsert');
    });
    final row = (await _database.query(
      'collections',
      where: 'id = ?',
      whereArgs: [smartTagsFolderId],
      limit: 1,
    )).single;
    return PactCollection.fromRow(row);
  }

  Future<PhotoImportResult> importPhoto(
    String suppliedName,
    Stream<List<int>> bytes, {
    String folderId = inboxFolderId,
    List<String> topicIds = const [],
    String? noteId,
  }) async {
    var resolvedFolderId = folderId;
    if (noteId != null) {
      final noteRows = await _database.query(
        'items',
        columns: ['folder_id'],
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [noteId],
        limit: 1,
      );
      if (noteRows.isEmpty) {
        throw StateError('Target note is no longer active.');
      }
      resolvedFolderId = noteRows.single['folder_id'] as String;
    }
    final folder = await _database.query(
      'collections',
      columns: ['id'],
      where: "id = ? AND kind = 'folder' AND deleted_at IS NULL",
      whereArgs: [resolvedFolderId],
      limit: 1,
    );
    if (folder.isEmpty) throw StateError('Choose an available folder.');
    if (topicIds.length > 20 || topicIds.toSet().length != topicIds.length) {
      throw ArgumentError('Choose up to 20 distinct topics.');
    }
    for (final topicId in topicIds) {
      final topic = await _database.query(
        'collections',
        columns: ['id'],
        where: "id = ? AND kind = 'topic' AND deleted_at IS NULL",
        whereArgs: [topicId],
        limit: 1,
      );
      if (topic.isEmpty) throw StateError('Choose an available topic.');
      if (noteId == null &&
          (await topicHasPhoto(topicId) || await topicHasNote(topicId))) {
        throw StateError(
          'This topic already names another photo or note. Each photo needs its own name.',
        );
      }
    }
    final name = suppliedName
        .replaceAll(String.fromCharCode(92), '/')
        .split('/')
        .last
        .replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '_')
        .trim();
    final safeName = name.isEmpty
        ? 'Photo'
        : name.length > 100
        ? name.substring(0, 100)
        : name;
    await _photoDirectory.create(recursive: true);
    final id = _newId();
    final temporary = File('${_photoPath(id)}.part');
    final destination = File(_photoPath(id));
    var length = 0;
    final header = <int>[];
    final output = await temporary.open(mode: FileMode.write);
    var copied = false;
    try {
      await for (final chunk in bytes) {
        length += chunk.length;
        if (length > maxPhotoBytes) {
          throw const FormatException('Photo exceeds the 25 MB local limit.');
        }
        if (header.length < 12) {
          header.addAll(chunk.take(12 - header.length));
        }
        await output.writeFrom(chunk);
      }
      await output.flush();
      copied = true;
    } finally {
      try {
        await output.close();
      } finally {
        if (!copied && await temporary.exists()) await temporary.delete();
      }
    }
    try {
      if (length == 0) throw const FormatException('This photo is empty.');
      final mime = _photoMime(header);
      final digest = (await sha256.bind(temporary.openRead()).first).toString();
      final existing = await _database.query(
        'photos',
        where: 'sha256_hex = ? AND deleted_at IS NULL',
        whereArgs: [digest],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        final existingId = existing.single['id'] as String;
        if (!await File(_photoPath(existingId)).exists()) {
          throw StateError(
            'An existing PACT photo is missing its file. Repair the photo store before importing it again.',
          );
        }
        if (noteId != null && existing.single['note_id'] == null) {
          await _database.update(
            'photos',
            {
              'note_id': noteId,
              'folder_id': resolvedFolderId,
              'updated_at': _nowMs,
            },
            where: 'id = ?',
            whereArgs: [existingId],
          );
          final refreshed = (await _database.query(
            'photos',
            where: 'id = ?',
            whereArgs: [existingId],
          )).single;
          return PhotoImportResult(
            await _photoFromRow(refreshed),
            alreadyPresent: true,
          );
        }
        return PhotoImportResult(
          await _photoFromRow(existing.single),
          alreadyPresent: true,
        );
      }
      final used = await _database.rawQuery(
        'SELECT COALESCE(SUM(byte_length), 0) AS total FROM photos WHERE deleted_at IS NULL OR bin_local = 1',
      );
      if ((used.single['total'] as int) + length > maxLocalPhotoBytes) {
        throw const FormatException(
          'PACT photo storage is full (250 MB limit). Remove old photos before importing more.',
        );
      }
      final count = await _database.rawQuery(
        'SELECT COUNT(*) AS total FROM photos WHERE deleted_at IS NULL OR bin_local = 1',
      );
      if ((count.single['total'] as int) >= maxPhotoRecords) {
        throw const FormatException(
          'PACT has reached its 1,000-photo local limit.',
        );
      }
      await temporary.rename(destination.path);
      try {
        await _database.transaction((transaction) async {
          await transaction.insert('photos', {
            'id': id,
            'name': safeName,
            'mime_type': mime,
            'byte_length': length,
            'sha256_hex': digest,
            'created_at': DateTime.now().toUtc().millisecondsSinceEpoch,
            'folder_id': resolvedFolderId,
            'note_id': noteId,
            'updated_at': _nowMs,
          });
          for (final topicId in topicIds) {
            await transaction.insert('photo_topics', {
              'photo_id': id,
              'topic_id': topicId,
            });
          }
        });
      } catch (_) {
        if (await destination.exists()) await destination.delete();
        rethrow;
      }
      final row = (await _database.query(
        'photos',
        where: 'id = ?',
        whereArgs: [id],
      )).single;
      return PhotoImportResult(await _photoFromRow(row), alreadyPresent: false);
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
  }

  Future<List<LocalPhoto>> listPhotos({
    String query = '',
    String? folderId,
    String? topicId,
    String? noteId,
    bool inBin = false,
    bool allowLocked = false,
  }) async {
    if (folderId != null &&
        !allowLocked &&
        await _isFolderLockedTx(_database, folderId)) {
      return const [];
    }
    if (inBin) await purgeExpiredPhotos();
    final search = query.trim();
    final lockedGuard = folderId == null || !allowLocked
        ? "AND NOT EXISTS (SELECT 1 FROM collections cf WHERE cf.id = p.folder_id AND cf.kind = 'folder' AND cf.deleted_at IS NULL AND cf.is_locked = 1)"
        : '';
    final rows = await _database.rawQuery(
      '''
      SELECT p.* FROM photos p
      WHERE ${inBin ? 'p.deleted_at IS NOT NULL AND p.bin_local = 1' : 'p.deleted_at IS NULL'}
        $lockedGuard
        AND (? = '' OR instr(lower(p.name), lower(?)) > 0 OR EXISTS (
          SELECT 1 FROM photo_topics pt
          JOIN collections pc ON pc.id = pt.topic_id
          WHERE pt.photo_id = p.id AND instr(lower(pc.name), lower(?)) > 0
        ) OR instr(lower(COALESCE(p.ocr_text, '')), lower(?)) > 0)
        AND (? IS NULL OR p.folder_id = ?)
        AND (? IS NULL OR p.note_id = ?)
        AND (? IS NULL OR EXISTS (
          SELECT 1 FROM photo_topics t
          WHERE t.photo_id = p.id AND t.topic_id = ?
        ))
      ORDER BY p.created_at DESC, p.id DESC LIMIT $maxPhotoRecords
    ''',
      [
        search,
        search,
        search,
        search,
        folderId,
        folderId,
        noteId,
        noteId,
        topicId,
        topicId,
      ],
    );
    return _photosFromRows(rows);
  }

  /// Returns an active photo, or null when it was deleted or never existed.
  Future<LocalPhoto?> activePhotoById(String id) async {
    final rows = await _database.query(
      'photos',
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : await _photoFromRow(rows.single);
  }

  Future<List<LocalPhoto>> photosForNote(
    String noteId, {
    bool allowLocked = false,
  }) => listPhotos(noteId: noteId, allowLocked: allowLocked);

  Future<Map<String, List<LocalPhoto>>> photosForNotes(
    List<String> noteIds, {
    bool allowLocked = false,
  }) async {
    if (noteIds.isEmpty) return const {};
    final placeholders = List.filled(noteIds.length, '?').join(',');
    final lockedGuard = allowLocked
        ? ''
        : "AND NOT EXISTS (SELECT 1 FROM collections cf WHERE cf.id = p.folder_id AND cf.kind = 'folder' AND cf.deleted_at IS NULL AND cf.is_locked = 1)";
    final rows = await _database.rawQuery('''
      SELECT p.* FROM photos p
      WHERE p.deleted_at IS NULL
        AND p.note_id IN ($placeholders)
        $lockedGuard
      ORDER BY p.created_at ASC, p.id ASC
    ''', noteIds);
    final grouped = <String, List<LocalPhoto>>{};
    for (final photo in await _photosFromRows(rows)) {
      final targetNote = photo.noteId;
      if (targetNote != null) {
        (grouped[targetNote] ??= <LocalPhoto>[]).add(photo);
      }
    }
    return grouped;
  }

  Future<void> attachPhotoToNote(String photoId, String noteId) async {
    await _database.transaction((transaction) async {
      final noteRows = await transaction.query(
        'items',
        columns: ['folder_id'],
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [noteId],
        limit: 1,
      );
      if (noteRows.isEmpty) throw StateError('Note is unavailable.');
      final updated = await transaction.update(
        'photos',
        {
          'note_id': noteId,
          'folder_id': noteRows.single['folder_id'] as String,
          'updated_at': _nowMs,
        },
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [photoId],
      );
      if (updated == 0) throw StateError('Photo is unavailable.');
    });
  }

  Future<void> detachPhotoFromNote(String photoId) async {
    await _database.update(
      'photos',
      {'note_id': null, 'updated_at': _nowMs},
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [photoId],
    );
  }

  Future<List<Map<String, Object?>>> photoManifest() async {
    final rows = await _database.rawQuery('''
      SELECT p.* FROM photos p
      WHERE NOT EXISTS (
        SELECT 1 FROM collections cf
        WHERE cf.id = p.folder_id AND cf.kind = 'folder'
          AND cf.deleted_at IS NULL AND cf.is_locked = 1
      )
      ORDER BY p.id ASC
    ''');
    if (rows.length > maxPhotoRecords) {
      throw StateError('Too many photo records to sync safely.');
    }
    final manifest = <Map<String, Object?>>[];
    final photos = await _photosFromRows(rows);
    for (var index = 0; index < photos.length; index++) {
      final photo = photos[index];
      final updatedAt = rows[index]['updated_at'] as int? ?? 0;
      manifest.add({
        'id': photo.id,
        'name': photo.name,
        'mime_type': photo.mimeType,
        'byte_length': photo.byteLength,
        'sha256_hex': photo.sha256Hex,
        'created_at': photo.createdAt.millisecondsSinceEpoch,
        'deleted_at': photo.deletedAt?.millisecondsSinceEpoch,
        'folder_id': photo.folderId,
        if (photo.noteId != null) 'note_id': photo.noteId,
        'topic_ids': photo.topicIds,
        // Deleted entries use their deletion time so both devices agree.
        'updated_at':
            photo.deletedAt?.millisecondsSinceEpoch ??
            (updatedAt == 0
                ? photo.createdAt.millisecondsSinceEpoch
                : updatedAt),
      });
    }
    return manifest;
  }

  static Map<String, Object?> validatePhotoManifestEntry(Object? raw) {
    if (raw is! Map) throw const FormatException('Invalid photo manifest.');
    final id = raw['id'];
    final name = raw['name'];
    final mime = raw['mime_type'];
    final length = raw['byte_length'];
    final digest = raw['sha256_hex'];
    final created = raw['created_at'];
    final deleted = raw['deleted_at'];
    final folder = raw['folder_id'];
    final noteId = raw['note_id'];
    final topics = raw['topic_ids'];
    final updated = raw['updated_at'];
    if (id is! String ||
        !RegExp(r'^[a-f0-9-]{36}$').hasMatch(id) ||
        name is! String ||
        name.isEmpty ||
        name.length > 100 ||
        mime is! String ||
        !const ['image/jpeg', 'image/png', 'image/webp'].contains(mime) ||
        length is! int ||
        length < 1 ||
        length > maxPhotoBytes ||
        digest is! String ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(digest) ||
        created is! int ||
        created < 0 ||
        (deleted != null && (deleted is! int || deleted < created)) ||
        folder is! String ||
        folder.isEmpty ||
        folder.length > 256 ||
        (noteId != null &&
            (noteId is! String || noteId.isEmpty || noteId.length > 64)) ||
        topics is! List ||
        topics.length > 20 ||
        topics.any((topic) => topic is! String || topic.length > 256) ||
        (updated != null && (updated is! int || updated < 0))) {
      throw const FormatException('Invalid photo manifest.');
    }
    final topicIds = List<String>.from(topics)..sort();
    if (topicIds.toSet().length != topicIds.length) {
      throw const FormatException('Duplicate photo topic.');
    }
    return {
      'id': id,
      'name': name,
      'mime_type': mime,
      'byte_length': length,
      'sha256_hex': digest,
      'created_at': created,
      'deleted_at': deleted,
      'folder_id': folder,
      'note_id': ?noteId,
      'topic_ids': topicIds,
      'updated_at': updated ?? created,
    };
  }

  Future<bool> hasVerifiedPhoto(String id, String expectedDigest) async {
    final rows = await _database.query(
      'photos',
      columns: ['sha256_hex', 'byte_length', 'deleted_at'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty || rows.single['deleted_at'] != null) return false;
    if (rows.single['sha256_hex'] != expectedDigest) {
      throw const FormatException('Photo ID has different content.');
    }
    final file = File(_photoPath(id));
    if (!await file.exists() ||
        await file.length() != rows.single['byte_length']) {
      return false;
    }
    return (await sha256.bind(file.openRead()).first).toString() ==
        expectedDigest;
  }

  Future<bool> isPhotoTombstoned(String id) async {
    final rows = await _database.query(
      'photos',
      columns: ['deleted_at'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isNotEmpty && rows.single['deleted_at'] != null;
  }

  File photoFileForSync(String id) {
    if (!RegExp(r'^[a-f0-9-]{36}$').hasMatch(id)) {
      throw const FormatException('Invalid photo ID.');
    }
    return File(_photoPath(id));
  }

  Future<void> applyRemotePhotoTombstone(Object? raw) async {
    final entry = validatePhotoManifestEntry(raw);
    final deleted = entry['deleted_at'] as int?;
    if (deleted == null) return;
    final id = entry['id'] as String;
    final rows = await _database.query(
      'photos',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isNotEmpty && rows.single['sha256_hex'] != entry['sha256_hex']) {
      throw const FormatException('Photo ID has different content.');
    }
    if (rows.isEmpty) {
      await _database.transaction((transaction) async {
        await transaction.insert(
          'photos',
          {...entry, 'bin_local': 0}..remove('topic_ids'),
        );
        for (final topicId in entry['topic_ids'] as List<String>) {
          await transaction.insert('photo_topics', {
            'photo_id': id,
            'topic_id': topicId,
          });
        }
      });
    } else {
      final prior = rows.single['deleted_at'] as int?;
      final priorUpdated = rows.single['updated_at'] as int? ?? 0;
      await _database.update(
        'photos',
        {
          'deleted_at': prior == null ? deleted : min(prior, deleted),
          'updated_at': max(priorUpdated, entry['updated_at'] as int),
        },
        where: 'id = ?',
        whereArgs: [id],
      );
    }
    if (rows.isEmpty || rows.single['bin_local'] != 1) {
      final file = File(_photoPath(id));
      if (await file.exists()) await file.delete();
    }
  }

  Future<void> receivePhoto(Object? raw, Stream<List<int>> bytes) async {
    final entry = validatePhotoManifestEntry(raw);
    if (entry['deleted_at'] != null) {
      throw const FormatException('Deleted photo cannot be transferred.');
    }
    final id = entry['id'] as String;
    final prior = await _database.query(
      'photos',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (prior.isNotEmpty && prior.single['deleted_at'] != null) {
      throw const FormatException('Photo was deleted here.');
    }
    if (prior.isNotEmpty && prior.single['sha256_hex'] != entry['sha256_hex']) {
      throw const FormatException('Photo ID has different content.');
    }
    if (prior.isEmpty) {
      final usage = await _database.rawQuery(
        'SELECT COALESCE(SUM(byte_length), 0) AS total, COUNT(*) AS records FROM photos WHERE deleted_at IS NULL OR bin_local = 1',
      );
      if ((usage.single['total'] as int) + (entry['byte_length'] as int) >
              maxLocalPhotoBytes ||
          (usage.single['records'] as int) >= maxPhotoRecords) {
        throw StateError(
          'Not enough PACT photo storage. Free space and retry sync.',
        );
      }
    }
    await _photoDirectory.create(recursive: true);
    final temporary = File('${_photoPath(id)}.incoming');
    final output = await temporary.open(mode: FileMode.write);
    var length = 0;
    var completed = false;
    final header = <int>[];
    try {
      await for (final chunk in bytes) {
        length += chunk.length;
        if (length > maxPhotoBytes) {
          throw const FormatException('Photo transfer exceeds its limit.');
        }
        if (header.length < 12) header.addAll(chunk.take(12 - header.length));
        await output.writeFrom(chunk);
      }
      await output.flush();
      completed = true;
    } finally {
      try {
        await output.close();
      } finally {
        if (!completed && await temporary.exists()) await temporary.delete();
      }
    }
    try {
      if (length != entry['byte_length'] ||
          _photoMime(header) != entry['mime_type'] ||
          (await sha256.bind(temporary.openRead()).first).toString() !=
              entry['sha256_hex']) {
        throw const FormatException('Photo bytes failed verification.');
      }
      final folder = await _database.query(
        'collections',
        columns: ['id'],
        where: "id = ? AND kind = 'folder' AND deleted_at IS NULL",
        whereArgs: [entry['folder_id']],
        limit: 1,
      );
      if (folder.isEmpty) {
        throw const FormatException('Photo folder is unavailable.');
      }
      for (final topicId in entry['topic_ids'] as List<String>) {
        final topic = await _database.query(
          'collections',
          columns: ['id'],
          where: "id = ? AND kind = 'topic' AND deleted_at IS NULL",
          whereArgs: [topicId],
          limit: 1,
        );
        if (topic.isEmpty) {
          throw const FormatException('Photo topic is unavailable.');
        }
      }
      final destination = File(_photoPath(id));
      await temporary.rename(destination.path);
      try {
        await _database.transaction((transaction) async {
          if (prior.isEmpty) {
            await transaction.insert(
              'photos',
              {...entry, 'bin_local': 0}..remove('topic_ids'),
            );
          }
          await transaction.delete(
            'photo_topics',
            where: 'photo_id = ?',
            whereArgs: [id],
          );
          for (final topicId in entry['topic_ids'] as List<String>) {
            await transaction.insert('photo_topics', {
              'photo_id': id,
              'topic_id': topicId,
            });
          }
        });
      } catch (_) {
        if (await destination.exists()) await destination.delete();
        rethrow;
      }
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
  }

  Future<({int count, String digest})> photoInventory() async {
    final manifest = await photoManifest();
    var active = 0;
    for (final entry in manifest) {
      if (entry['deleted_at'] == null) {
        active++;
        if (!await hasVerifiedPhoto(
          entry['id'] as String,
          entry['sha256_hex'] as String,
        )) {
          throw StateError('A PACT photo is missing or damaged.');
        }
      }
    }
    // updated_at is left out so a device on the previous v16 build still
    // computes the same digest when nothing differs.
    final comparable = [
      for (final entry in manifest) {...entry}..remove('updated_at'),
    ];
    final digest = sha256
        .convert(utf8.encode(jsonEncode(comparable)))
        .toString();
    return (count: active, digest: digest);
  }

  Future<void> organizePhoto(
    String id, {
    required String folderId,
    required List<String> topicIds,
    bool enforceNames = true,
  }) async {
    if (topicIds.toSet().length != topicIds.length || topicIds.length > 20) {
      throw ArgumentError('Choose up to 20 distinct topics.');
    }
    await _database.transaction((transaction) async {
      final photo = await transaction.query(
        'photos',
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [id],
        limit: 1,
      );
      if (photo.isEmpty) throw StateError('Photo is missing.');
      final folder = await transaction.query(
        'collections',
        where: "id = ? AND kind = 'folder' AND deleted_at IS NULL",
        whereArgs: [folderId],
        limit: 1,
      );
      if (folder.isEmpty) throw StateError('Folder is missing.');
      for (final topicId in topicIds) {
        final topic = await transaction.query(
          'collections',
          where: "id = ? AND kind = 'topic' AND deleted_at IS NULL",
          whereArgs: [topicId],
          limit: 1,
        );
        if (topic.isEmpty) throw StateError('Topic is missing.');
        if (!enforceNames) continue;
        final taken = await transaction.rawQuery(
          '''
          SELECT 1 FROM photo_topics t JOIN photos p ON p.id = t.photo_id
          WHERE t.topic_id = ? AND p.deleted_at IS NULL AND p.note_id IS NULL AND p.id != ?
          LIMIT 1
          ''',
          [topicId, id],
        );
        final usedByNote = await transaction.rawQuery(
          '''
          SELECT 1 FROM item_topics it JOIN items i ON i.id = it.item_id
          WHERE it.topic_id = ? AND i.deleted_at IS NULL LIMIT 1
          ''',
          [topicId],
        );
        if (taken.isNotEmpty || usedByNote.isNotEmpty) {
          throw StateError(
            'This topic already names another photo or note. Each photo needs its own name.',
          );
        }
      }
      await transaction.update(
        'photos',
        {'folder_id': folderId, 'updated_at': _nowMs},
        where: 'id = ?',
        whereArgs: [id],
      );
      await transaction.delete(
        'photo_topics',
        where: 'photo_id = ?',
        whereArgs: [id],
      );
      for (final topicId in topicIds) {
        await transaction.insert('photo_topics', {
          'photo_id': id,
          'topic_id': topicId,
        });
      }
    });
  }

  /// A topic acts as the photo's name, so one topic can name only one active
  /// photo. Binned photos release their name.
  Future<bool> topicHasPhoto(String topicId, {String? exceptPhotoId}) async {
    final rows = await _database.rawQuery(
      '''
      SELECT 1 FROM photo_topics t JOIN photos p ON p.id = t.photo_id
      WHERE t.topic_id = ? AND p.deleted_at IS NULL AND p.note_id IS NULL
        AND (? IS NULL OR p.id != ?)
      LIMIT 1
      ''',
      [topicId, exceptPhotoId, exceptPhotoId],
    );
    return rows.isNotEmpty;
  }

  /// True when an active note uses [topicId]. A topic that names a photo may
  /// not also be used by a note.
  Future<bool> topicHasNote(String topicId) async {
    final rows = await _database.rawQuery(
      '''
      SELECT 1 FROM item_topics it JOIN items i ON i.id = it.item_id
      WHERE it.topic_id = ? AND i.deleted_at IS NULL LIMIT 1
      ''',
      [topicId],
    );
    return rows.isNotEmpty;
  }

  /// Topics that currently name an active photo. Notes may not use them.
  Future<Set<String>> photoNamedTopicIds() async {
    final rows = await _database.rawQuery('''
      SELECT DISTINCT t.topic_id FROM photo_topics t
      JOIN photos p ON p.id = t.photo_id
      WHERE p.deleted_at IS NULL AND p.note_id IS NULL
    ''');
    return {for (final row in rows) row['topic_id'] as String};
  }

  static Future<void> _rejectPhotoNamedTopics(
    DatabaseExecutor executor,
    Iterable<String> topicIds,
  ) async {
    for (final topicId in topicIds) {
      final rows = await executor.rawQuery(
        '''
        SELECT 1 FROM photo_topics t JOIN photos p ON p.id = t.photo_id
        WHERE t.topic_id = ? AND p.deleted_at IS NULL AND p.note_id IS NULL
        LIMIT 1
        ''',
        [topicId],
      );
      if (rows.isNotEmpty) {
        throw StateError(
          'That topic names a photo. Choose a different topic for notes.',
        );
      }
    }
  }

  Future<void> _moveTopicToFolder(String topicId, String folderId) async {
    await _database.transaction((transaction) async {
      final rows = await transaction.query(
        'collections',
        where: "id = ? AND kind = 'topic' AND deleted_at IS NULL",
        whereArgs: [topicId],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('This topic is gone.');
      final parent =
          rows.single['parent_folder_id'] as String? ?? inboxFolderId;
      if (parent == folderId) return;
      await transaction.update(
        'collections',
        {
          'parent_folder_id': folderId,
          'updated_at': max(
            DateTime.now().toUtc().millisecondsSinceEpoch,
            (rows.single['updated_at'] as int) + 1,
          ),
        },
        where: 'id = ?',
        whereArgs: [topicId],
      );
      await _appendCollectionSnapshot(transaction, topicId, 'upsert');
    });
  }

  static int get _nowMs => DateTime.now().toUtc().millisecondsSinceEpoch;

  /// Marks photos that use [topicId] as changed so paired devices copy the
  /// new folder/topic information.
  static Future<void> _touchPhotosOfTopic(
    DatabaseExecutor executor,
    String topicId,
  ) async {
    await executor.rawUpdate(
      '''
      UPDATE photos SET updated_at = ?
      WHERE deleted_at IS NULL
        AND id IN (SELECT photo_id FROM photo_topics WHERE topic_id = ?)
      ''',
      [_nowMs, topicId],
    );
  }

  /// Test helper: writes a topic name without the uniqueness rule, to imitate
  /// data from older versions.
  @visibleForTesting
  Future<void> debugForceTopicName(String id, String name) async {
    await _database.update(
      'collections',
      {'name': name, 'name_key': name.toLowerCase()},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Test helper: sets photo topics without the uniqueness rule.
  @visibleForTesting
  Future<void> debugForcePhotoTopics(
    String id,
    List<String> topicIds, {
    int? createdAt,
  }) async {
    await _database.transaction((transaction) async {
      await transaction.delete(
        'photo_topics',
        where: 'photo_id = ?',
        whereArgs: [id],
      );
      for (final topicId in topicIds) {
        await transaction.insert('photo_topics', {
          'photo_id': id,
          'topic_id': topicId,
        });
      }
      if (createdAt != null) {
        await transaction.update(
          'photos',
          {'created_at': createdAt},
          where: 'id = ?',
          whereArgs: [id],
        );
      }
    });
  }

  /// Topic names are unique across all folders. Older data, or two devices
  /// that created the same name before syncing, can leave duplicates. The
  /// oldest topic keeps its name; later ones become "Name (2)", "Name (3)".
  /// The order is the same on every device, so syncing settles on one result.
  Future<int> repairTopicNames() async {
    final rows = await _database.query(
      'collections',
      columns: ['id', 'name', 'name_key'],
      where: "kind = 'topic' AND deleted_at IS NULL",
      orderBy: 'name_key, created_at, id',
    );
    final taken = <String>{for (final row in rows) row['name_key'] as String};
    final seen = <String>{};
    var renamed = 0;
    for (final row in rows) {
      final key = row['name_key'] as String;
      if (seen.add(key)) continue;
      final base = row['name'] as String;
      var number = 2;
      String candidate;
      do {
        final suffix = ' ($number)';
        final room = 60 - suffix.length;
        candidate =
            '${base.length > room ? base.substring(0, room).trim() : base}$suffix';
        number++;
      } while (taken.contains(candidate.toLowerCase()));
      try {
        await renameCollection(row['id'] as String, candidate);
        taken.add(candidate.toLowerCase());
        renamed++;
      } catch (_) {
        continue;
      }
    }
    return renamed;
  }

  /// Makes names unique after older data or a sync left two photos on one
  /// topic, or a photo and a note on one topic. The oldest photo keeps the
  /// name unless a note uses it; the others lose the topic and their file name
  /// shows again. Every device reaches the same result, so syncing converges.
  Future<int> repairPhotoNames() async {
    final rows = await _database.rawQuery('''
      SELECT t.topic_id AS topic_id, p.id AS photo_id
      FROM photo_topics t JOIN photos p ON p.id = t.photo_id
      WHERE p.deleted_at IS NULL AND p.note_id IS NULL
      ORDER BY t.topic_id, p.created_at ASC, p.id ASC
    ''');
    final byTopic = <String, List<String>>{};
    for (final row in rows) {
      (byTopic[row['topic_id'] as String] ??= <String>[]).add(
        row['photo_id'] as String,
      );
    }
    var repaired = 0;
    for (final entry in byTopic.entries) {
      final usedByNote = await topicHasNote(entry.key);
      final losers = usedByNote ? entry.value : entry.value.skip(1).toList();
      for (final photoId in losers) {
        await _database.transaction((transaction) async {
          await transaction.delete(
            'photo_topics',
            where: 'photo_id = ? AND topic_id = ?',
            whereArgs: [photoId, entry.key],
          );
          await transaction.update(
            'photos',
            {'updated_at': _nowMs},
            where: 'id = ?',
            whereArgs: [photoId],
          );
        });
        repaired++;
      }
    }
    return repaired;
  }

  /// Applies folder/topic changes made on a paired device when its copy of the
  /// photo is newer. Returns true when this device changed. Missing folders,
  /// topics or notes are skipped and retried at the next sync.
  Future<bool> applyRemotePhotoMetadata(Object? raw) async {
    final entry = validatePhotoManifestEntry(raw);
    if (entry['deleted_at'] != null) return false;
    final id = entry['id'] as String;
    final rows = await _database.query(
      'photos',
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty || rows.single['sha256_hex'] != entry['sha256_hex']) {
      return false;
    }
    final local = rows.single;
    final localTopics = [
      for (final row in await _database.query(
        'photo_topics',
        columns: ['topic_id'],
        where: 'photo_id = ?',
        whereArgs: [id],
        orderBy: 'topic_id',
      ))
        row['topic_id'] as String,
    ];
    final remoteTopics = List<String>.from(entry['topic_ids'] as List);
    String canonical(String folder, String? note, List<String> topics) =>
        '$folder|${note ?? ''}|${topics.join(',')}';
    final localCanonical = canonical(
      local['folder_id'] as String,
      local['note_id'] as String?,
      localTopics,
    );
    final remoteCanonical = canonical(
      entry['folder_id'] as String,
      entry['note_id'] as String?,
      remoteTopics,
    );
    final localAt = local['updated_at'] as int? ?? 0;
    final remoteAt = entry['updated_at'] as int;
    final remoteWins =
        remoteAt > localAt ||
        (remoteAt == localAt && remoteCanonical.compareTo(localCanonical) > 0);
    if (!remoteWins) return false;
    if (remoteCanonical == localCanonical) {
      if (remoteAt == localAt) return false;
      await _database.update(
        'photos',
        {'updated_at': remoteAt},
        where: 'id = ?',
        whereArgs: [id],
      );
      return true;
    }
    final folder = await _database.query(
      'collections',
      columns: ['id'],
      where: "id = ? AND kind = 'folder' AND deleted_at IS NULL",
      whereArgs: [entry['folder_id']],
      limit: 1,
    );
    if (folder.isEmpty) return false;
    for (final topicId in remoteTopics) {
      final topic = await _database.query(
        'collections',
        columns: ['id'],
        where: "id = ? AND kind = 'topic' AND deleted_at IS NULL",
        whereArgs: [topicId],
        limit: 1,
      );
      if (topic.isEmpty) return false;
    }
    final noteId = entry['note_id'] as String?;
    if (noteId != null) {
      final note = await _database.query(
        'items',
        columns: ['id'],
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [noteId],
        limit: 1,
      );
      if (note.isEmpty) return false;
    }
    await _database.transaction((transaction) async {
      await transaction.update(
        'photos',
        {
          'folder_id': entry['folder_id'],
          'note_id': noteId,
          'updated_at': remoteAt,
        },
        where: 'id = ?',
        whereArgs: [id],
      );
      await transaction.delete(
        'photo_topics',
        where: 'photo_id = ?',
        whereArgs: [id],
      );
      for (final topicId in remoteTopics) {
        await transaction.insert('photo_topics', {
          'photo_id': id,
          'topic_id': topicId,
        });
      }
    });
    return true;
  }

  /// Counts shown on the About page. Locked private folders are left out.
  Future<({int notes, int neverEdited, int photos, int namedPhotos, int inBin})>
  aboutStats() async {
    const unlocked = '''
      NOT EXISTS (
        SELECT 1 FROM collections cf
        WHERE cf.id = folder_id AND cf.kind = 'folder'
          AND cf.deleted_at IS NULL AND cf.is_locked = 1
      )
    ''';
    int count(List<Map<String, Object?>> rows) =>
        (rows.single['total'] as int?) ?? 0;
    final notes = count(
      await _database.rawQuery(
        'SELECT COUNT(*) AS total FROM items WHERE deleted_at IS NULL AND $unlocked',
      ),
    );
    final neverEdited = count(
      await _database.rawQuery(
        'SELECT COUNT(*) AS total FROM items WHERE deleted_at IS NULL AND updated_at <= created_at AND $unlocked',
      ),
    );
    final photos = count(
      await _database.rawQuery(
        'SELECT COUNT(*) AS total FROM photos WHERE deleted_at IS NULL AND $unlocked',
      ),
    );
    final namedPhotos = count(
      await _database.rawQuery('''
        SELECT COUNT(DISTINCT p.id) AS total FROM photos p
        JOIN photo_topics t ON t.photo_id = p.id
        WHERE p.deleted_at IS NULL AND p.note_id IS NULL
      '''),
    );
    final binNotes = count(
      await _database.rawQuery('SELECT COUNT(*) AS total FROM recycle_bin'),
    );
    final binPhotos = count(
      await _database.rawQuery(
        'SELECT COUNT(*) AS total FROM photos WHERE deleted_at IS NOT NULL AND bin_local = 1',
      ),
    );
    return (
      notes: notes,
      neverEdited: neverEdited,
      photos: photos,
      namedPhotos: namedPhotos,
      inBin: binNotes + binPhotos,
    );
  }

  /// "Year in review" numbers for the About page, counted on this device.
  /// Private folders are left out.
  Future<PactReview> reviewStats() async {
    const unlocked = '''
      NOT EXISTS (
        SELECT 1 FROM collections cf
        WHERE cf.id = i.folder_id AND cf.kind = 'folder'
          AND cf.deleted_at IS NULL AND cf.is_locked = 1
      )
    ''';
    final notes = await _database.rawQuery(
      'SELECT i.created_at, length(i.body) AS size FROM items i '
      'WHERE i.deleted_at IS NULL AND $unlocked',
    );
    final byDay = <String, int>{};
    var longest = 0;
    for (final row in notes) {
      final local = DateTime.fromMillisecondsSinceEpoch(
        row['created_at'] as int,
        isUtc: true,
      ).toLocal();
      const days = [
        'Monday',
        'Tuesday',
        'Wednesday',
        'Thursday',
        'Friday',
        'Saturday',
        'Sunday',
      ];
      final day = days[local.weekday - 1];
      byDay[day] = (byDay[day] ?? 0) + 1;
      final size = row['size'] as int? ?? 0;
      if (size > longest) longest = size;
    }
    String? busiestDay;
    var busiestCount = 0;
    byDay.forEach((day, count) {
      if (count > busiestCount) {
        busiestDay = day;
        busiestCount = count;
      }
    });
    final topic = await _database.rawQuery('''
      SELECT c.name AS name, COUNT(*) AS uses FROM item_topics t
      JOIN items i ON i.id = t.item_id
      JOIN collections c ON c.id = t.topic_id
      WHERE i.deleted_at IS NULL AND c.deleted_at IS NULL AND $unlocked
      GROUP BY c.id ORDER BY uses DESC, c.name_key ASC LIMIT 1
    ''');
    final neverOpened = await _database.rawQuery(
      'SELECT COUNT(*) AS total FROM items i '
      'WHERE i.deleted_at IS NULL AND $unlocked '
      'AND NOT EXISTS (SELECT 1 FROM note_opens o WHERE o.item_id = i.id)',
    );
    final counters = {
      for (final row in await _database.query('local_counters'))
        row['key'] as String: row['value'] as int,
    };
    final photos = await _database.rawQuery('''
      SELECT COUNT(*) AS total,
        SUM(CASE WHEN p.note_id IS NULL AND NOT EXISTS (
          SELECT 1 FROM photo_topics t WHERE t.photo_id = p.id
        ) THEN 1 ELSE 0 END) AS unnamed
      FROM photos p WHERE p.deleted_at IS NULL
    ''');
    final folders = await _database.rawQuery(
      "SELECT COUNT(*) AS total FROM collections WHERE kind = 'folder' AND deleted_at IS NULL",
    );
    return PactReview(
      notes: notes.length,
      busiestDay: busiestDay,
      busiestDayCount: busiestCount,
      longestNote: longest,
      topTopic: topic.isEmpty ? null : topic.single['name'] as String,
      topTopicUses: topic.isEmpty ? 0 : topic.single['uses'] as int,
      neverOpened: (neverOpened.single['total'] as int?) ?? 0,
      openTrackingSince: counters['open_tracking_since'] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(
              counters['open_tracking_since']!,
              isUtc: true,
            ),
      deleted: counters['deleted'] ?? 0,
      restored: counters['restored'] ?? 0,
      photos: (photos.single['total'] as int?) ?? 0,
      unnamedPhotos: (photos.single['unnamed'] as int?) ?? 0,
      folders: (folders.single['total'] as int?) ?? 0,
    );
  }

  /// Searchable text kept for a photo (empty when none).
  Future<String> photoText(String id) async {
    final rows = await _database.query(
      'photos',
      columns: ['ocr_text'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? '' : (rows.single['ocr_text'] as String? ?? '');
  }

  /// Active standalone photos that have no similarity fingerprint yet.
  Future<List<LocalPhoto>> photosWithoutHash() async {
    final rows = await _database.rawQuery('''
      SELECT p.* FROM photos p
      WHERE p.deleted_at IS NULL AND p.note_id IS NULL AND p.phash IS NULL
      ORDER BY p.created_at DESC, p.id DESC
    ''');
    return _photosFromRows(rows);
  }

  Future<void> setPhotoHash(String id, String hash) async {
    await _database.update(
      'photos',
      {'phash': hash},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Groups of photos whose fingerprints differ by at most [maxDistance] of 64
  /// bits. Locked-folder photos are never grouped.
  Future<List<List<LocalPhoto>>> similarPhotoGroups({
    int maxDistance = 6,
  }) async {
    final rows = await _database.rawQuery('''
      SELECT p.* FROM photos p
      WHERE p.deleted_at IS NULL AND p.note_id IS NULL AND p.phash IS NOT NULL
        AND NOT EXISTS (
          SELECT 1 FROM collections cf
          WHERE cf.id = p.folder_id AND cf.kind = 'folder'
            AND cf.deleted_at IS NULL AND cf.is_locked = 1
        )
      ORDER BY p.created_at ASC, p.id ASC
    ''');
    final hashes = <List<int>>[];
    for (final row in rows) {
      final parts = (row['phash'] as String).split(':');
      hashes.add([
        int.tryParse(parts.first, radix: 16) ?? 0,
        int.tryParse(parts.length > 1 ? parts[1] : '0', radix: 16) ?? 0,
      ]);
    }
    int bits(int value) {
      var v = value & 0xffffffff;
      var count = 0;
      while (v != 0) {
        v &= v - 1;
        count++;
      }
      return count;
    }

    final parent = List<int>.generate(rows.length, (i) => i);
    int find(int i) {
      while (parent[i] != i) {
        parent[i] = parent[parent[i]];
        i = parent[i];
      }
      return i;
    }

    for (var i = 0; i < rows.length; i++) {
      for (var j = i + 1; j < rows.length; j++) {
        if (bits(hashes[i][0] ^ hashes[j][0]) +
                bits(hashes[i][1] ^ hashes[j][1]) <=
            maxDistance) {
          parent[find(j)] = find(i);
        }
      }
    }
    final photos = await _photosFromRows(rows);
    final groups = <int, List<LocalPhoto>>{};
    for (var i = 0; i < rows.length; i++) {
      (groups[find(i)] ??= <LocalPhoto>[]).add(photos[i]);
    }
    return [
      for (final group in groups.values)
        if (group.length > 1) group,
    ];
  }

  /// Stores text found by Scan for text so the photo can be searched. The text
  /// stays on this device. Empty text clears it.
  Future<void> setPhotoText(String id, String text) async {
    final clean = text.trim();
    await _database.update(
      'photos',
      {
        'ocr_text': clean.isEmpty
            ? null
            : (clean.length > 20000 ? clean.substring(0, 20000) : clean),
      },
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [id],
    );
  }

  /// Moves a photo to [folderId] and makes [name] its unique topic. An empty
  /// name clears the topic so the photo shows its file name again.
  ///
  /// Folder and topic changes are saved as a new photo ID (the old ID becomes a
  /// deletion record) because paired devices only compare photo IDs, not edits.
  /// Returns the photo as it exists afterwards; its ID changes when anything
  /// changed.
  Future<LocalPhoto> organizePhotoNamed(
    String id, {
    required String folderId,
    required String name,
  }) async {
    final old = await activePhotoById(id);
    if (old == null) throw StateError('Photo is missing.');
    if (old.noteId != null) {
      throw StateError('This photo belongs to a note. Move the note instead.');
    }
    final folder = await _database.query(
      'collections',
      columns: ['id'],
      where: "id = ? AND kind = 'folder' AND deleted_at IS NULL",
      whereArgs: [folderId],
      limit: 1,
    );
    if (folder.isEmpty) throw StateError('Folder is missing.');
    var topicIds = <String>[];
    if (name.trim().isNotEmpty) {
      final topicName = _collectionName(name);
      // Topic names are unique across every folder.
      final existing = await _database.query(
        'collections',
        columns: ['id', 'parent_folder_id'],
        where: "kind = 'topic' AND name_key = ? AND deleted_at IS NULL",
        whereArgs: [topicName.toLowerCase()],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        final topicId = existing.single['id'] as String;
        final ownTopic = old.topicIds.contains(topicId);
        if (await topicHasPhoto(topicId, exceptPhotoId: id) ||
            (!ownTopic && await topicHasNote(topicId))) {
          throw StateError(
            'The name "$topicName" is already used by another photo or note. Topic names are unique everywhere. Choose a different name.',
          );
        }
        final parent =
            existing.single['parent_folder_id'] as String? ?? inboxFolderId;
        if (parent != folderId) await _moveTopicToFolder(topicId, folderId);
        topicIds = [topicId];
      } else {
        String? reusable;
        for (final candidate in old.topicIds) {
          final live = await _database.query(
            'collections',
            columns: ['id'],
            where: "id = ? AND kind = 'topic' AND deleted_at IS NULL",
            whereArgs: [candidate],
            limit: 1,
          );
          if (live.isEmpty) continue;
          if (!await topicHasNote(candidate) &&
              !await topicHasPhoto(candidate, exceptPhotoId: id)) {
            reusable = candidate;
            break;
          }
        }
        if (reusable != null) {
          await renameCollection(reusable, topicName);
          await _moveTopicToFolder(reusable, folderId);
          topicIds = [reusable];
        } else {
          topicIds = [
            (await createCollection(
              'topic',
              topicName,
              parentFolderId: folderId,
            )).id,
          ];
        }
      }
    }
    final sameTopics =
        old.topicIds.length == topicIds.length &&
        old.topicIds.every(topicIds.contains);
    if (old.folderId == folderId && sameTopics) return old;
    final moved = await _rehomePhoto(
      old,
      folderId: folderId,
      topicIds: topicIds,
    );
    // A topic that only named this photo is no longer needed.
    for (final oldTopic in old.topicIds) {
      if (topicIds.contains(oldTopic)) continue;
      try {
        if (!await topicHasNote(oldTopic) && !await topicHasPhoto(oldTopic)) {
          await deleteCollection(oldTopic);
        }
      } catch (_) {
        // An unused leftover topic is harmless; the photo move already worked.
      }
    }
    return moved;
  }

  /// Copies [old] to a new photo ID with a new folder and topics, then turns
  /// the old ID into a deletion record and removes its file.
  Future<LocalPhoto> _rehomePhoto(
    LocalPhoto old, {
    required String folderId,
    required List<String> topicIds,
  }) async {
    final source = File(_photoPath(old.id));
    if (!await source.exists()) throw StateError('Photo file is missing.');
    final newId = _newId();
    final copy = File(_photoPath(newId));
    await source.copy(copy.path);
    try {
      await _database.transaction((transaction) async {
        final rows = await transaction.query(
          'photos',
          where: 'id = ? AND deleted_at IS NULL',
          whereArgs: [old.id],
          limit: 1,
        );
        if (rows.isEmpty) throw StateError('Photo is missing.');
        for (final topicId in topicIds) {
          final taken = await transaction.rawQuery(
            '''
            SELECT 1 FROM photo_topics t JOIN photos p ON p.id = t.photo_id
            WHERE t.topic_id = ? AND p.deleted_at IS NULL AND p.note_id IS NULL AND p.id != ?
            LIMIT 1
            ''',
            [topicId, old.id],
          );
          if (taken.isNotEmpty) {
            throw StateError(
              'Another photo already uses this name. Choose a different name.',
            );
          }
        }
        await transaction.insert('photos', {
          'id': newId,
          'name': old.name,
          'mime_type': old.mimeType,
          'byte_length': old.byteLength,
          'sha256_hex': old.sha256Hex,
          'created_at': old.createdAt.millisecondsSinceEpoch,
          'folder_id': folderId,
          'note_id': old.noteId,
          'ocr_text': rows.single['ocr_text'],
          'phash': rows.single['phash'],
          'updated_at': _nowMs,
        });
        for (final topicId in topicIds) {
          await transaction.insert('photo_topics', {
            'photo_id': newId,
            'topic_id': topicId,
          });
        }
        await transaction.update(
          'photos',
          {
            'deleted_at': DateTime.now().toUtc().millisecondsSinceEpoch,
            'bin_local': 0,
          },
          where: 'id = ?',
          whereArgs: [old.id],
        );
      });
    } catch (_) {
      if (await copy.exists()) await copy.delete();
      rethrow;
    }
    if (await source.exists()) await source.delete();
    return (await activePhotoById(newId))!;
  }

  /// Saves edited pixels (for example an enhanced copy) as the same photo from
  /// the user's point of view: the new file keeps the old photo's folder, name,
  /// topic, note and searchable text, and the original moves to this device's
  /// Bin so the edit can be undone.
  Future<PhotoImportResult> replacePhotoContent(
    String oldId,
    Stream<List<int>> bytes,
  ) async {
    final rows = await _database.query(
      'photos',
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [oldId],
      limit: 1,
    );
    if (rows.isEmpty) throw StateError('Photo is missing.');
    final old = await _photoFromRow(rows.single);
    final imported = await importPhoto(
      old.name,
      bytes,
      folderId: old.folderId,
      noteId: old.noteId,
    );
    if (imported.alreadyPresent) return imported;
    final newId = imported.photo.id;
    try {
      await movePhotoToBin(oldId);
      await organizePhoto(
        newId,
        folderId: old.folderId,
        topicIds: old.topicIds,
        enforceNames: false,
      );
      await _database.update(
        'photos',
        {'ocr_text': rows.single['ocr_text']},
        where: 'id = ?',
        whereArgs: [newId],
      );
    } catch (_) {
      await _database.update(
        'photos',
        {'deleted_at': null, 'bin_local': 0},
        where: 'id = ?',
        whereArgs: [oldId],
      );
      await movePhotoToBin(newId);
      await deletePhotoForever(newId);
      rethrow;
    }
    return PhotoImportResult(
      (await activePhotoById(newId))!,
      alreadyPresent: false,
    );
  }

  Future<void> movePhotoToBin(String id) async {
    final moved = await _database.update(
      'photos',
      {
        'deleted_at': DateTime.now().toUtc().millisecondsSinceEpoch,
        'bin_local': 1,
      },
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [id],
    );
    await _bumpCounter('deleted', moved);
  }

  Future<void> restorePhotoFromBin(String id) async {
    await _restorePhotoFromBin(id);
    await _bumpCounter('restored');
  }

  Future<void> _restorePhotoFromBin(String id) async {
    final rows = await _database.query(
      'photos',
      where: 'id = ? AND deleted_at IS NOT NULL AND bin_local = 1',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) throw StateError('Photo is no longer in this Bin.');
    final source = File(_photoPath(id));
    if (!await source.exists()) throw StateError('Bin photo file is missing.');
    final newId = _newId();
    final copy = File(_photoPath(newId));
    await source.copy(copy.path);
    try {
      await _database.transaction((transaction) async {
        final row = rows.single;
        final savedFolder = await transaction.query(
          'collections',
          columns: ['id'],
          where: "id = ? AND kind = 'folder' AND deleted_at IS NULL",
          whereArgs: [row['folder_id']],
          limit: 1,
        );
        await transaction.insert('photos', {
          'id': newId,
          'name': row['name'],
          'mime_type': row['mime_type'],
          'byte_length': row['byte_length'],
          'sha256_hex': row['sha256_hex'],
          'created_at': DateTime.now().toUtc().millisecondsSinceEpoch,
          'folder_id': savedFolder.isEmpty ? inboxFolderId : row['folder_id'],
          'updated_at': _nowMs,
        });
        final topics = await transaction.query(
          'photo_topics',
          columns: ['topic_id'],
          where: 'photo_id = ?',
          whereArgs: [id],
        );
        for (final topic in topics) {
          final taken = await transaction.rawQuery(
            '''
            SELECT 1 FROM photo_topics t JOIN photos p ON p.id = t.photo_id
            WHERE t.topic_id = ? AND p.deleted_at IS NULL AND p.note_id IS NULL AND p.id != ?
            LIMIT 1
            ''',
            [topic['topic_id'], newId],
          );
          if (taken.isNotEmpty) continue;
          await transaction.insert('photo_topics', {
            'photo_id': newId,
            'topic_id': topic['topic_id'],
          });
        }
        await transaction.update(
          'photos',
          {'bin_local': 0},
          where: 'id = ?',
          whereArgs: [id],
        );
      });
      await source.delete();
    } catch (_) {
      if (await copy.exists()) await copy.delete();
      rethrow;
    }
  }

  Future<void> deletePhotoForever(String id) async {
    await _database.update(
      'photos',
      {'bin_local': 0},
      where: 'id = ? AND deleted_at IS NOT NULL',
      whereArgs: [id],
    );
    final file = File(_photoPath(id));
    if (await file.exists()) await file.delete();
  }

  /// Permanently removes every photo recovery copy held in this device's Bin.
  Future<int> emptyPhotoBin() async {
    final rows = await _database.query(
      'photos',
      columns: ['id'],
      where: 'deleted_at IS NOT NULL AND bin_local = 1',
    );
    for (final row in rows) {
      await deletePhotoForever(row['id'] as String);
    }
    return rows.length;
  }

  /// Restores every visible Bin photo as a new photo. A photo that cannot be
  /// restored (for example, a missing file) stays in the Bin.
  Future<int> restoreAllPhotosFromBin() async {
    final rows = await _database.rawQuery('''
      SELECT p.id FROM photos p
      WHERE p.deleted_at IS NOT NULL AND p.bin_local = 1
        AND NOT EXISTS (
          SELECT 1 FROM collections cf
          WHERE cf.id = p.folder_id AND cf.kind = 'folder'
            AND cf.deleted_at IS NULL AND cf.is_locked = 1
        )
      ORDER BY p.deleted_at ASC, p.id ASC
    ''');
    var restored = 0;
    for (final row in rows) {
      try {
        await restorePhotoFromBin(row['id'] as String);
        restored++;
      } catch (_) {
        continue;
      }
    }
    return restored;
  }

  Future<void> purgeExpiredPhotos({DateTime? now}) async {
    final cutoff = (now ?? DateTime.now().toUtc())
        .subtract(binRetention)
        .millisecondsSinceEpoch;
    final expired = await _database.query(
      'photos',
      columns: ['id'],
      where: 'deleted_at IS NOT NULL AND bin_local = 1 AND deleted_at <= ?',
      whereArgs: [cutoff],
    );
    for (final row in expired) {
      await deletePhotoForever(row['id'] as String);
    }
  }

  Future<List<PactCollection>> listCollections(
    String kind, {
    String? parentFolderId,
  }) async {
    _checkCollectionKind(kind);
    final filterByParent = kind == 'topic' && parentFolderId != null;
    final rows = await _database.query(
      'collections',
      where: filterByParent
          ? "kind = ? AND deleted_at IS NULL AND COALESCE(parent_folder_id, 'inbox') = ?"
          : 'kind = ? AND deleted_at IS NULL',
      whereArgs: filterByParent ? [kind, parentFolderId] : [kind],
      orderBy: kind == 'folder'
          ? "CASE WHEN id = 'inbox' THEN 0 ELSE 1 END, name_key, id"
          : 'name_key, id',
    );
    return rows.map(PactCollection.fromRow).toList(growable: false);
  }

  static void _checkCollectionKind(String kind) {
    if (kind != 'folder' && kind != 'topic') {
      throw ArgumentError('Unknown collection type.');
    }
  }

  /// A topic name based on [base] that no active topic uses yet, in any
  /// folder: [base] itself, or "base (2)", "base (3)" and so on. Used for the
  /// automatic name of a note saved without one.
  Future<String> availableTopicName(String base) async {
    var clean = base.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), ' ').trim();
    if (clean.isEmpty) clean = 'Note';
    if (clean.length > 54) clean = clean.substring(0, 54).trim();
    final rows = await _database.query(
      'collections',
      columns: ['name_key'],
      where: "kind = 'topic' AND deleted_at IS NULL",
    );
    final taken = {for (final row in rows) row['name_key'] as String};
    if (!taken.contains(clean.toLowerCase())) return clean;
    for (var number = 2; number < 1000; number++) {
      final candidate = '$clean ($number)';
      if (!taken.contains(candidate.toLowerCase())) return candidate;
    }
    return '$clean (${_newId().substring(0, 6)})';
  }

  static String _collectionName(String name) {
    final clean = name.trim();
    if (clean.isEmpty ||
        clean.length > 60 ||
        RegExp(r'[\x00-\x1F\x7F]').hasMatch(clean)) {
      throw ArgumentError('Use a name of 1–60 visible characters.');
    }
    return clean;
  }

  static Future<void> _ensureUniqueCollectionName(
    DatabaseExecutor executor,
    String kind,
    String name,
    String? exceptId,
  ) async {
    final existing = await executor.query(
      'collections',
      columns: ['id'],
      where:
          'kind = ? AND name_key = ? AND deleted_at IS NULL'
          '${exceptId == null ? '' : ' AND id != ?'}',
      whereArgs: [kind, name.toLowerCase(), ?exceptId],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      throw ArgumentError(
        kind == 'topic'
            ? 'A topic with this name already exists. Topic names are unique across all folders.'
            : 'A $kind with this name already exists.',
      );
    }
  }

  Future<PactCollection> createCollection(
    String kind,
    String name, {
    String? parentFolderId,
    bool isLocked = false,
    String? passcodeHash,
  }) async {
    _checkCollectionKind(kind);
    final clean = _collectionName(name);
    final resolvedParent = kind == 'topic'
        ? (parentFolderId ?? inboxFolderId)
        : null;
    final lockedFlag = kind == 'folder' && isLocked;
    final id = _newId();
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await _database.transaction((transaction) async {
      if (resolvedParent != null) {
        final parent = await transaction.query(
          'collections',
          columns: ['id'],
          where: "id = ? AND kind = 'folder' AND deleted_at IS NULL",
          whereArgs: [resolvedParent],
          limit: 1,
        );
        if (parent.isEmpty) {
          throw StateError('Choose an existing parent folder for this topic.');
        }
      }
      await _ensureUniqueCollectionName(transaction, kind, clean, null);
      await transaction.insert('collections', {
        'id': id,
        'kind': kind,
        'name': clean,
        'name_key': clean.toLowerCase(),
        'parent_folder_id': resolvedParent,
        'is_locked': lockedFlag ? 1 : 0,
        'lock_hash': lockedFlag ? passcodeHash : null,
        'created_at': now,
        'updated_at': now,
      });
      await _appendCollectionSnapshot(transaction, id, 'upsert');
    });
    return PactCollection(
      id: id,
      name: clean,
      kind: kind,
      parentFolderId: resolvedParent,
      isLocked: lockedFlag,
      hasPasscode: lockedFlag && (passcodeHash ?? '').isNotEmpty,
    );
  }

  Future<void> setFolderLocked(
    String folderId, {
    required bool locked,
    String? passcodeHash,
  }) async {
    await _database.transaction((transaction) async {
      final rows = await transaction.query(
        'collections',
        columns: ['id', 'updated_at'],
        where: "id = ? AND kind = 'folder' AND deleted_at IS NULL",
        whereArgs: [folderId],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('This folder is unavailable.');
      await transaction.update(
        'collections',
        {
          'is_locked': locked ? 1 : 0,
          'lock_hash': locked ? passcodeHash : null,
          'updated_at': max(
            DateTime.now().toUtc().millisecondsSinceEpoch,
            (rows.single['updated_at'] as int) + 1,
          ),
        },
        where: 'id = ?',
        whereArgs: [folderId],
      );
    });
  }

  Future<bool> checkFolderPasscode(String folderId, String passcode) async {
    final rows = await _database.query(
      'collections',
      columns: ['lock_hash'],
      where: "id = ? AND kind = 'folder' AND deleted_at IS NULL",
      whereArgs: [folderId],
      limit: 1,
    );
    if (rows.isEmpty) return false;
    return verifyFolderPasscode(passcode, rows.single['lock_hash'] as String?);
  }

  Future<void> renameCollection(String id, String name) async {
    if (id == inboxFolderId) throw StateError('Inbox cannot be renamed.');
    final clean = _collectionName(name);
    await _database.transaction((transaction) async {
      final rows = await transaction.query(
        'collections',
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('This folder or topic is gone.');
      final kind = rows.single['kind'] as String;
      await _ensureUniqueCollectionName(transaction, kind, clean, id);
      await transaction.update(
        'collections',
        {
          'name': clean,
          'name_key': clean.toLowerCase(),
          'updated_at': max(
            DateTime.now().toUtc().millisecondsSinceEpoch,
            (rows.single['updated_at'] as int) + 1,
          ),
        },
        where: 'id = ?',
        whereArgs: [id],
      );
      await _appendCollectionSnapshot(transaction, id, 'upsert');
    });
  }

  Future<void> deleteCollection(String id) async {
    if (id == inboxFolderId) throw StateError('Inbox cannot be deleted.');
    await _database.transaction((transaction) async {
      final rows = await transaction.query(
        'collections',
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('This folder or topic is gone.');
      final kind = rows.single['kind'] as String;
      if (kind == 'folder') {
        final notes = await transaction.query(
          'items',
          columns: ['id', 'updated_at'],
          where: 'folder_id = ? AND deleted_at IS NULL',
          whereArgs: [id],
        );
        for (final note in notes) {
          await transaction.update(
            'items',
            {
              'folder_id': inboxFolderId,
              'updated_at': max(
                DateTime.now().toUtc().millisecondsSinceEpoch,
                (note['updated_at'] as int) + 1,
              ),
            },
            where: 'id = ?',
            whereArgs: [note['id']],
          );
          await _appendSnapshot(transaction, note['id'] as String, 'upsert');
        }
        await transaction.update(
          'photos',
          {'folder_id': inboxFolderId, 'updated_at': _nowMs},
          where: 'folder_id = ? AND deleted_at IS NULL',
          whereArgs: [id],
        );
        // Clean up child topics nested inside the deleted folder.
        final childTopics = await transaction.query(
          'collections',
          columns: ['id', 'updated_at'],
          where:
              "kind = 'topic' AND parent_folder_id = ? AND deleted_at IS NULL",
          whereArgs: [id],
        );
        final topicDeleteTs = DateTime.now().toUtc().millisecondsSinceEpoch;
        for (final topicRow in childTopics) {
          final topicId = topicRow['id'] as String;
          await transaction.delete(
            'item_topics',
            where: 'topic_id = ?',
            whereArgs: [topicId],
          );
          await _touchPhotosOfTopic(transaction, topicId);
          await transaction.delete(
            'photo_topics',
            where: 'topic_id = ?',
            whereArgs: [topicId],
          );
          await transaction.update(
            'collections',
            {
              'deleted_at': topicDeleteTs,
              'updated_at': max(
                topicDeleteTs,
                (topicRow['updated_at'] as int) + 1,
              ),
            },
            where: 'id = ?',
            whereArgs: [topicId],
          );
          await _appendCollectionSnapshot(transaction, topicId, 'delete');
        }
      } else {
        final notes = await transaction.rawQuery(
          '''
          SELECT i.id, i.updated_at FROM items i
          JOIN item_topics t ON t.item_id = i.id
          WHERE t.topic_id = ? AND i.deleted_at IS NULL
        ''',
          [id],
        );
        await transaction.delete(
          'item_topics',
          where: 'topic_id = ?',
          whereArgs: [id],
        );
        await _touchPhotosOfTopic(transaction, id);
        await transaction.delete(
          'photo_topics',
          where: 'topic_id = ?',
          whereArgs: [id],
        );
        for (final note in notes) {
          await transaction.update(
            'items',
            {
              'updated_at': max(
                DateTime.now().toUtc().millisecondsSinceEpoch,
                (note['updated_at'] as int) + 1,
              ),
            },
            where: 'id = ?',
            whereArgs: [note['id']],
          );
          await _appendSnapshot(transaction, note['id'] as String, 'upsert');
        }
      }
      final deletedAt = DateTime.now().toUtc().millisecondsSinceEpoch;
      await transaction.update(
        'collections',
        {
          'deleted_at': deletedAt,
          'updated_at': max(deletedAt, (rows.single['updated_at'] as int) + 1),
        },
        where: 'id = ?',
        whereArgs: [id],
      );
      await _appendCollectionSnapshot(transaction, id, 'delete');
    });
  }

  Future<List<String>> topicIdsForItem(String itemId) async {
    final rows = await _database.query(
      'item_topics',
      columns: ['topic_id'],
      where: 'item_id = ?',
      whereArgs: [itemId],
      orderBy: 'topic_id',
    );
    return rows.map((row) => row['topic_id'] as String).toList(growable: false);
  }

  Future<void> moveItemToFolder(String itemId, String folderId) async {
    await _database.transaction((transaction) async {
      final folder = await transaction.query(
        'collections',
        columns: ['id'],
        where: "id = ? AND kind = 'folder' AND deleted_at IS NULL",
        whereArgs: [folderId],
        limit: 1,
      );
      final item = await transaction.query(
        'items',
        columns: ['id', 'folder_id'],
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [itemId],
        limit: 1,
      );
      if (folder.isEmpty || item.isEmpty) {
        throw StateError('Folder or note is unavailable.');
      }
      if (item.single['folder_id'] == folderId) return;
      final previous = await transaction.query(
        'items',
        columns: ['updated_at'],
        where: 'id = ?',
        whereArgs: [itemId],
        limit: 1,
      );
      await transaction.update(
        'items',
        {
          'folder_id': folderId,
          'updated_at': max(
            DateTime.now().toUtc().millisecondsSinceEpoch,
            (previous.single['updated_at'] as int) + 1,
          ),
        },
        where: 'id = ?',
        whereArgs: [itemId],
      );
      await transaction.update(
        'photos',
        {'folder_id': folderId, 'updated_at': _nowMs},
        where: 'note_id = ? AND deleted_at IS NULL',
        whereArgs: [itemId],
      );
      await _appendSnapshot(transaction, itemId, 'upsert');
    });
  }

  Future<void> setItemTopics(String itemId, List<String> topicIds) async {
    final selected = topicIds.toSet();
    if (selected.length > 20) throw ArgumentError('Choose up to 20 topics.');
    await _database.transaction((transaction) async {
      final item = await transaction.query(
        'items',
        columns: ['id'],
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [itemId],
        limit: 1,
      );
      if (item.isEmpty) throw StateError('This note is unavailable.');
      for (final id in selected) {
        final topic = await transaction.query(
          'collections',
          columns: ['id'],
          where: "id = ? AND kind = 'topic' AND deleted_at IS NULL",
          whereArgs: [id],
          limit: 1,
        );
        if (topic.isEmpty) throw StateError('A selected topic is unavailable.');
      }
      final old = await transaction.query(
        'item_topics',
        columns: ['topic_id'],
        where: 'item_id = ?',
        whereArgs: [itemId],
      );
      await _rejectPhotoNamedTopics(
        transaction,
        selected.where((id) => !old.any((row) => row['topic_id'] == id)),
      );
      if (old.map((row) => row['topic_id']).toSet().containsAll(selected) &&
          old.length == selected.length) {
        return;
      }
      await transaction.delete(
        'item_topics',
        where: 'item_id = ?',
        whereArgs: [itemId],
      );
      for (final id in selected) {
        await transaction.insert('item_topics', {
          'item_id': itemId,
          'topic_id': id,
        });
      }
      final previous = await transaction.query(
        'items',
        columns: ['updated_at'],
        where: 'id = ?',
        whereArgs: [itemId],
        limit: 1,
      );
      await transaction.update(
        'items',
        {
          'updated_at': max(
            DateTime.now().toUtc().millisecondsSinceEpoch,
            (previous.single['updated_at'] as int) + 1,
          ),
        },
        where: 'id = ?',
        whereArgs: [itemId],
      );
      await _appendSnapshot(transaction, itemId, 'upsert');
    });
  }

  Future<void> organizeItem(
    String itemId, {
    required String folderId,
    required List<String> topicIds,
  }) async {
    final selected = topicIds.toSet();
    if (selected.length > 20) throw ArgumentError('Choose up to 20 topics.');
    await _database.transaction((transaction) async {
      final item = await transaction.query(
        'items',
        columns: ['folder_id', 'updated_at'],
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [itemId],
        limit: 1,
      );
      if (item.isEmpty) throw StateError('This note is unavailable.');
      final folder = await transaction.query(
        'collections',
        columns: ['id'],
        where: "id = ? AND kind = 'folder' AND deleted_at IS NULL",
        whereArgs: [folderId],
        limit: 1,
      );
      if (folder.isEmpty) throw StateError('Choose an available folder.');
      for (final id in selected) {
        final topic = await transaction.query(
          'collections',
          columns: ['id'],
          where: "id = ? AND kind = 'topic' AND deleted_at IS NULL",
          whereArgs: [id],
          limit: 1,
        );
        if (topic.isEmpty) throw StateError('A selected topic is unavailable.');
      }
      final oldTopics = await transaction.query(
        'item_topics',
        columns: ['topic_id'],
        where: 'item_id = ?',
        whereArgs: [itemId],
      );
      await _rejectPhotoNamedTopics(
        transaction,
        selected.where(
          (topicId) => !oldTopics.any((row) => row['topic_id'] == topicId),
        ),
      );
      if (item.single['folder_id'] == folderId &&
          oldTopics.length == selected.length &&
          oldTopics.every((row) => selected.contains(row['topic_id']))) {
        return;
      }
      await transaction.update(
        'items',
        {
          'folder_id': folderId,
          'updated_at': max(
            DateTime.now().toUtc().millisecondsSinceEpoch,
            (item.single['updated_at'] as int) + 1,
          ),
        },
        where: 'id = ?',
        whereArgs: [itemId],
      );
      await transaction.update(
        'photos',
        {'folder_id': folderId, 'updated_at': _nowMs},
        where: 'note_id = ? AND deleted_at IS NULL',
        whereArgs: [itemId],
      );
      await transaction.delete(
        'item_topics',
        where: 'item_id = ?',
        whereArgs: [itemId],
      );
      for (final id in selected) {
        await transaction.insert('item_topics', {
          'item_id': itemId,
          'topic_id': id,
        });
      }
      await _appendSnapshot(transaction, itemId, 'upsert');
    });
  }

  Future<LocalItem?> activeTextNote(
    String id, {
    bool includeLocked = true,
  }) async {
    final rows = await _database.query(
      'items',
      columns: ['id', 'body', 'created_at', 'is_pinned', 'folder_id'],
      where: 'id = ? AND kind = ? AND deleted_at IS NULL',
      whereArgs: [id, 'text'],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final item = LocalItem.fromRow(rows.single);
    if (!includeLocked && await _isFolderLockedTx(_database, item.folderId)) {
      return null;
    }
    return LocalItem(
      id: item.id,
      body: item.body,
      createdAt: item.createdAt,
      isPinned: item.isPinned,
      folderId: item.folderId,
      topicIds: await topicIdsForItem(item.id),
    );
  }

  @override
  Future<LocalItem> createText(String body) =>
      createTextInFolder(body, inboxFolderId);

  Future<LocalItem> createTextInFolder(
    String body,
    String folderId, {
    List<String> topicIds = const [],
  }) async {
    final value = body.trim();
    if (value.isEmpty) throw ArgumentError('Write something before saving.');
    if (value.length > maxBodyLength) {
      throw ArgumentError('Keep this item under $maxBodyLength characters.');
    }
    final now = DateTime.now().toUtc();
    final id = _newId();
    await _database.transaction((transaction) async {
      final folder = await transaction.query(
        'collections',
        columns: ['id'],
        where: "id = ? AND kind = 'folder' AND deleted_at IS NULL",
        whereArgs: [folderId],
        limit: 1,
      );
      if (folder.isEmpty) throw StateError('Choose an available folder.');
      if (topicIds.toSet().length != topicIds.length || topicIds.length > 20) {
        throw ArgumentError('Choose up to 20 different topics.');
      }
      for (final topicId in topicIds) {
        final topic = await transaction.query(
          'collections',
          columns: ['id'],
          where: "id = ? AND kind = 'topic' AND deleted_at IS NULL",
          whereArgs: [topicId],
          limit: 1,
        );
        if (topic.isEmpty) throw StateError('Choose an available topic.');
      }
      await _rejectPhotoNamedTopics(transaction, topicIds);
      await transaction.insert('items', {
        'id': id,
        'kind': 'text',
        'body': value,
        'created_at': now.millisecondsSinceEpoch,
        'updated_at': now.millisecondsSinceEpoch,
        'is_pinned': 0,
        'folder_id': folderId,
      });
      for (final topicId in topicIds) {
        await transaction.insert('item_topics', {
          'item_id': id,
          'topic_id': topicId,
        });
      }
      await _appendSnapshot(transaction, id, 'upsert');
    });
    return LocalItem(
      id: id,
      body: value,
      createdAt: now,
      isPinned: false,
      folderId: folderId,
      topicIds: topicIds,
    );
  }

  @override
  Future<bool> pasteTextIfAbsent(String body) async {
    final value = body.trim();
    if (value.isEmpty) throw ArgumentError('No text is available to paste.');
    if (value.length > maxBodyLength) {
      throw ArgumentError('Keep this item under $maxBodyLength characters.');
    }
    return _database.transaction((transaction) async {
      final existing = await transaction.rawQuery(
        '''
        SELECT i.id FROM items i
        WHERE i.kind = 'text' AND i.deleted_at IS NULL AND i.body = ?
          AND NOT EXISTS (
            SELECT 1 FROM collections cf
            WHERE cf.id = i.folder_id AND cf.kind = 'folder'
              AND cf.deleted_at IS NULL AND cf.is_locked = 1
          )
        LIMIT 1
        ''',
        [value],
      );
      if (existing.isNotEmpty) return false;
      final id = _newId();
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await transaction.insert('items', {
        'id': id,
        'kind': 'text',
        'body': value,
        'created_at': now,
        'updated_at': now,
        'is_pinned': 0,
      });
      await _appendSnapshot(transaction, id, 'upsert');
      return true;
    });
  }

  @override
  Future<void> updateText(String id, String body) async {
    final value = body.trim();
    if (value.isEmpty) throw ArgumentError('Write something before saving.');
    if (value.length > maxBodyLength) {
      throw ArgumentError('Keep this item under $maxBodyLength characters.');
    }
    await _database.transaction((transaction) async {
      final current = await transaction.query(
        'items',
        columns: ['updated_at'],
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [id],
        limit: 1,
      );
      if (current.isEmpty) {
        throw StateError('This note is no longer available.');
      }
      final previousTime = current.single['updated_at'] as int;
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final updated = await transaction.update(
        'items',
        {'body': value, 'updated_at': max(now, previousTime + 1)},
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [id],
      );
      if (updated != 1) throw StateError('This note is no longer available.');
      await _appendSnapshot(transaction, id, 'upsert');
    });
  }

  /// Canonical snapshot of all supported text notes, including tombstones.
  /// A peer compares this only after completing a trusted sync exchange.
  Future<({int count, int activeCount, String digest})> textInventory() =>
      _textInventory(_database);

  static Future<({int count, int activeCount, String digest})> _textInventory(
    DatabaseExecutor executor,
  ) async {
    final rows = await executor.query(
      'items',
      columns: [
        'id',
        'kind',
        'body',
        'created_at',
        'updated_at',
        'deleted_at',
        'is_pinned',
        'folder_id',
      ],
      where: 'kind = ?',
      whereArgs: ['text'],
      orderBy: 'id ASC',
    );
    final canonical = <Map<String, Object?>>[];
    for (final row in rows) {
      final topics = await executor.query(
        'item_topics',
        columns: ['topic_id'],
        where: 'item_id = ?',
        whereArgs: [row['id']],
        orderBy: 'topic_id',
      );
      canonical.add({
        ...row,
        'body': row['deleted_at'] == null ? row['body'] : '',
        'topic_ids': topics.map((topic) => topic['topic_id']).toList(),
      });
    }
    final collections = await executor.query(
      'collections',
      columns: ['id', 'kind', 'name', 'created_at', 'updated_at', 'deleted_at'],
      orderBy: 'id',
    );
    final digest = sha256
        .convert(
          utf8.encode(
            jsonEncode({'notes': canonical, 'collections': collections}),
          ),
        )
        .toString();
    return (
      count: rows.length,
      activeCount: rows.where((row) => row['deleted_at'] == null).length,
      digest: digest,
    );
  }

  /// A point-in-time peer view, stored only after authenticated verification.
  Future<void> recordVerifiedPeerSnapshot(
    String peerId,
    String expectedDigest,
  ) async {
    await _database.transaction((transaction) async {
      if (!await _isOwnDevice(transaction, peerId)) {
        throw StateError('Peer is no longer trusted.');
      }
      final inventory = await _textInventory(transaction);
      if (inventory.digest != expectedDigest) {
        throw StateError('Notes changed during verification. Retry sync.');
      }
      final rows = await transaction.query(
        'items',
        columns: ['id', 'body', 'created_at', 'is_pinned'],
        where: 'kind = ? AND deleted_at IS NULL',
        whereArgs: ['text'],
      );
      await transaction.insert('peer_snapshot_state', {
        'peer_id': peerId,
        'verified_at': DateTime.now().toUtc().millisecondsSinceEpoch,
        'digest': expectedDigest,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      await transaction.delete(
        'peer_note_snapshots',
        where: 'peer_id = ?',
        whereArgs: [peerId],
      );
      for (final row in rows) {
        await transaction.insert('peer_note_snapshots', {
          'peer_id': peerId,
          ...row,
        });
      }
    });
  }

  Future<List<TrustedPeerEntry>> listOwnDevices() async {
    final rows = await _database.query(
      'trusted_peers',
      columns: [
        'peer_id',
        'actor_id',
        'added_at',
        'relationship',
        'allow_clipboard',
      ],
      where: 'relationship = ?',
      whereArgs: [PeerRelationship.ownDevice.storageValue],
      orderBy: 'added_at DESC',
    );
    return rows
        .map(
          (row) => TrustedPeerEntry(
            peerId: row['peer_id'] as String,
            actorId: row['actor_id'] as String,
            relationship: PeerRelationship.fromStorage(
              row['relationship'] as String,
            ),
            addedAt: DateTime.fromMillisecondsSinceEpoch(
              row['added_at'] as int,
              isUtc: true,
            ),
            allowClipboard: row['allow_clipboard'] == 1,
          ),
        )
        .toList(growable: false);
  }

  Future<void> setPeerClipboardAllowed(
    String peerId, {
    required bool allowed,
  }) async {
    await _database.update(
      'trusted_peers',
      {'allow_clipboard': allowed ? 1 : 0},
      where: 'peer_id = ? AND relationship = ?',
      whereArgs: [peerId, PeerRelationship.ownDevice.storageValue],
    );
  }

  Future<bool> isPeerClipboardAllowed(String peerId) async {
    final rows = await _database.query(
      'trusted_peers',
      columns: ['allow_clipboard'],
      where: 'peer_id = ? AND relationship = ?',
      whereArgs: [peerId, PeerRelationship.ownDevice.storageValue],
      limit: 1,
    );
    return rows.isNotEmpty && rows.single['allow_clipboard'] == 1;
  }

  Future<List<TrustedPeerEntry>> listPeople() async {
    final rows = await _database.query(
      'trusted_peers',
      columns: ['peer_id', 'actor_id', 'added_at', 'relationship'],
      where: 'relationship = ?',
      whereArgs: [PeerRelationship.person.storageValue],
      orderBy: 'added_at DESC',
    );
    return rows
        .map(
          (row) => TrustedPeerEntry(
            peerId: row['peer_id'] as String,
            actorId: row['actor_id'] as String,
            relationship: PeerRelationship.fromStorage(
              row['relationship'] as String,
            ),
            addedAt: DateTime.fromMillisecondsSinceEpoch(
              row['added_at'] as int,
              isUtc: true,
            ),
          ),
        )
        .toList(growable: false);
  }

  Future<PeerNoteSnapshot?> peerSnapshotFor(String peerId) async {
    final states = await _database.rawQuery(
      '''
      SELECT s.peer_id, s.verified_at, s.digest
      FROM peer_snapshot_state s
      JOIN trusted_peers p ON p.peer_id = s.peer_id
      WHERE s.peer_id = ? AND p.relationship = 'own_device'
      LIMIT 1
      ''',
      [peerId],
    );
    if (states.isEmpty) return null;
    final state = states.single;
    final rows = await _database.query(
      'peer_note_snapshots',
      columns: ['id', 'body', 'created_at', 'is_pinned'],
      where: 'peer_id = ?',
      whereArgs: [peerId],
      orderBy: 'is_pinned DESC, created_at DESC, id DESC',
    );
    return PeerNoteSnapshot(
      peerId: peerId,
      verifiedAt: DateTime.fromMillisecondsSinceEpoch(
        state['verified_at'] as int,
        isUtc: true,
      ),
      digest: state['digest'] as String,
      notes: rows.map(LocalItem.fromRow).toList(growable: false),
    );
  }

  Future<PeerNoteSnapshot?> latestTrustedPeerSnapshot() async {
    final states = await _database.rawQuery('''
      SELECT s.peer_id, s.verified_at, s.digest
      FROM peer_snapshot_state s JOIN trusted_peers p ON p.peer_id = s.peer_id
      WHERE p.relationship = 'own_device'
      ORDER BY s.verified_at DESC LIMIT 1
    ''');
    if (states.isEmpty) return null;
    final state = states.single;
    final peerId = state['peer_id'] as String;
    final rows = await _database.query(
      'peer_note_snapshots',
      columns: ['id', 'body', 'created_at', 'is_pinned'],
      where: 'peer_id = ?',
      whereArgs: [peerId],
      orderBy: 'is_pinned DESC, created_at DESC, id DESC',
    );
    return PeerNoteSnapshot(
      peerId: peerId,
      verifiedAt: DateTime.fromMillisecondsSinceEpoch(
        state['verified_at'] as int,
        isUtc: true,
      ),
      digest: state['digest'] as String,
      notes: rows.map(LocalItem.fromRow).toList(growable: false),
    );
  }

  @override
  Future<void> setPinned(String id, {required bool pinned}) async {
    await _database.transaction((transaction) async {
      final current = await transaction.query(
        'items',
        columns: ['updated_at'],
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [id],
        limit: 1,
      );
      if (current.isEmpty) {
        throw StateError('This item is no longer available.');
      }
      final previousTime = current.single['updated_at'] as int;
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final updated = await transaction.update(
        'items',
        {'is_pinned': pinned ? 1 : 0, 'updated_at': max(now, previousTime + 1)},
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [id],
      );
      if (updated != 1) throw StateError('This item is no longer available.');
      await _appendSnapshot(transaction, id, 'upsert');
    });
  }

  @override
  Future<void> delete(String id) async {
    await _deleteNote(id);
    await _bumpCounter('deleted');
  }

  Future<void> _deleteNote(String id) async {
    await _database.transaction((transaction) async {
      final current = await transaction.query(
        'items',
        columns: ['body', 'created_at', 'updated_at', 'is_pinned', 'folder_id'],
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [id],
        limit: 1,
      );
      if (current.isEmpty) {
        throw StateError('This item is no longer available.');
      }
      final previousTime = current.single['updated_at'] as int;
      final now = max(
        DateTime.now().toUtc().millisecondsSinceEpoch,
        previousTime + 1,
      );
      await transaction.insert('recycle_bin', {
        'id': id,
        'body': current.single['body'],
        'created_at': current.single['created_at'],
        'deleted_at': now,
        'is_pinned': current.single['is_pinned'],
        'folder_id': current.single['folder_id'] as String? ?? inboxFolderId,
      });
      final updated = await transaction.update(
        'items',
        {'body': '', 'deleted_at': now, 'updated_at': now},
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [id],
      );
      if (updated != 1) throw StateError('This item is no longer available.');
      await _appendSnapshot(transaction, id, 'delete');
    });
  }

  Future<void> purgeExpiredBin({DateTime? now}) async {
    final cutoff = (now ?? DateTime.now().toUtc())
        .subtract(binRetention)
        .millisecondsSinceEpoch;
    await _database.delete(
      'recycle_bin',
      where: 'deleted_at <= ?',
      whereArgs: [cutoff],
    );
  }

  @override
  Future<List<BinnedItem>> listBin({String query = ''}) async {
    await purgeExpiredBin();
    final search = query.trim();
    final rows = await _database.rawQuery(
      '''
      SELECT b.id, b.body, b.created_at, b.deleted_at, b.is_pinned
      FROM recycle_bin b
      WHERE (? = '' OR instr(lower(b.body), lower(?)) > 0)
        AND NOT EXISTS (
          SELECT 1 FROM collections cf
          WHERE cf.id = b.folder_id AND cf.kind = 'folder'
            AND cf.deleted_at IS NULL AND cf.is_locked = 1
        )
      ORDER BY b.deleted_at DESC, b.id DESC LIMIT 100
    ''',
      [search, search],
    );
    return rows.map(BinnedItem.fromRow).toList(growable: false);
  }

  @override
  Future<LocalItem> restoreFromBin(String id) async {
    final restored = await _restoreNoteFromBin(id);
    await _bumpCounter('restored');
    return restored;
  }

  /// A deleted note keeps its topic links on this device. A restored note
  /// gets a new ID, so copy the topics that still exist and do not name a
  /// photo; the topic is the note's title.
  static Future<List<String>> _carryTopicsToRestored(
    DatabaseExecutor executor,
    String oldId,
    String newId,
  ) async {
    final rows = await executor.rawQuery(
      '''
      SELECT it.topic_id FROM item_topics it
      JOIN collections c ON c.id = it.topic_id
      WHERE it.item_id = ? AND c.kind = 'topic' AND c.deleted_at IS NULL
        AND NOT EXISTS (
          SELECT 1 FROM photo_topics pt JOIN photos p ON p.id = pt.photo_id
          WHERE pt.topic_id = it.topic_id AND p.deleted_at IS NULL
            AND p.note_id IS NULL
        )
      ORDER BY it.topic_id
      LIMIT 20
      ''',
      [oldId],
    );
    final ids = [for (final row in rows) row['topic_id'] as String];
    for (final topicId in ids) {
      await executor.insert('item_topics', {
        'item_id': newId,
        'topic_id': topicId,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    return ids;
  }

  Future<LocalItem> _restoreNoteFromBin(String id) async {
    await purgeExpiredBin();
    return _database.transaction((transaction) async {
      final rows = await transaction.query(
        'recycle_bin',
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw StateError('This note is no longer in the Recycle Bin.');
      }
      final old = BinnedItem.fromRow(rows.single);
      final savedFolderId =
          rows.single['folder_id'] as String? ?? inboxFolderId;
      final folderActive = (await transaction.query(
        'collections',
        columns: ['id'],
        where: "id = ? AND kind = 'folder' AND deleted_at IS NULL",
        whereArgs: [savedFolderId],
        limit: 1,
      )).isNotEmpty;
      final targetFolderId = folderActive ? savedFolderId : inboxFolderId;
      final restoredId = _newId();
      final now = DateTime.now().toUtc();
      await transaction.insert('items', {
        'id': restoredId,
        'kind': 'text',
        'body': old.body,
        'created_at': now.millisecondsSinceEpoch,
        'updated_at': now.millisecondsSinceEpoch,
        'is_pinned': old.isPinned ? 1 : 0,
        'folder_id': targetFolderId,
      });
      final topicIds = await _carryTopicsToRestored(
        transaction,
        id,
        restoredId,
      );
      await _appendSnapshot(transaction, restoredId, 'upsert');
      await transaction.delete('recycle_bin', where: 'id = ?', whereArgs: [id]);
      return LocalItem(
        id: restoredId,
        body: old.body,
        createdAt: now,
        isPinned: old.isPinned,
        folderId: targetFolderId,
        topicIds: topicIds,
      );
    });
  }

  @override
  Future<int> restoreAllFromBin() async {
    await purgeExpiredBin();
    final restoredNotes = await _database.transaction((transaction) async {
      final rows = await transaction.rawQuery('''
        SELECT b.* FROM recycle_bin b
        WHERE NOT EXISTS (
          SELECT 1 FROM collections cf
          WHERE cf.id = b.folder_id AND cf.kind = 'folder'
            AND cf.deleted_at IS NULL AND cf.is_locked = 1
        )
        ORDER BY b.deleted_at ASC, b.id ASC
      ''');
      for (final row in rows) {
        final old = BinnedItem.fromRow(row);
        final savedFolderId = row['folder_id'] as String? ?? inboxFolderId;
        final folderActive = (await transaction.query(
          'collections',
          columns: ['id'],
          where: "id = ? AND kind = 'folder' AND deleted_at IS NULL",
          whereArgs: [savedFolderId],
          limit: 1,
        )).isNotEmpty;
        final targetFolderId = folderActive ? savedFolderId : inboxFolderId;
        final id = _newId();
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        await transaction.insert('items', {
          'id': id,
          'kind': 'text',
          'body': old.body,
          'created_at': now,
          'updated_at': now,
          'is_pinned': old.isPinned ? 1 : 0,
          'folder_id': targetFolderId,
        });
        await _carryTopicsToRestored(transaction, old.id, id);
        await _appendSnapshot(transaction, id, 'upsert');
        await transaction.delete(
          'recycle_bin',
          where: 'id = ?',
          whereArgs: [old.id],
        );
      }
      return rows.length;
    });
    await _bumpCounter('restored', restoredNotes);
    final restoredPhotos = await restoreAllPhotosFromBin();
    return restoredNotes + restoredPhotos;
  }

  @override
  Future<void> deleteForever(String id) async {
    final count = await _database.delete(
      'recycle_bin',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (count == 0) {
      throw StateError('This note is no longer in the Recycle Bin.');
    }
  }

  @override
  Future<void> emptyBin() async {
    await _database.delete('recycle_bin');
    await emptyPhotoBin();
  }

  @override
  Future<void> close() => _database.close();

  static String _newId() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }
}

/// Numbers for the About page's year in review. Counted on this device.
class PactReview {
  const PactReview({
    required this.notes,
    required this.busiestDay,
    required this.busiestDayCount,
    required this.longestNote,
    required this.topTopic,
    required this.topTopicUses,
    required this.neverOpened,
    required this.openTrackingSince,
    required this.deleted,
    required this.restored,
    required this.photos,
    required this.unnamedPhotos,
    required this.folders,
  });

  final int notes;
  final String? busiestDay;
  final int busiestDayCount;
  final int longestNote;
  final String? topTopic;
  final int topTopicUses;
  final int neverOpened;
  final DateTime? openTrackingSince;
  final int deleted;
  final int restored;
  final int photos;
  final int unnamedPhotos;
  final int folders;
}
