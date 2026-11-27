import 'dart:io';
import 'dart:math';

import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class LocalItem {
  const LocalItem({
    required this.id,
    required this.body,
    required this.createdAt,
    required this.isPinned,
  });

  final String id;
  final String body;
  final DateTime createdAt;
  final bool isPinned;

  factory LocalItem.fromRow(Map<String, Object?> row) => LocalItem(
    id: row['id'] as String,
    body: row['body'] as String,
    createdAt: DateTime.fromMillisecondsSinceEpoch(
      row['created_at'] as int,
      isUtc: true,
    ),
    isPinned: row['is_pinned'] == 1,
  );
}

abstract interface class ItemStore {
  Future<List<LocalItem>> listItems({String query = ''});
  Future<LocalItem> createText(String body);
  Future<void> setPinned(String id, {required bool pinned});
  Future<void> delete(String id);
  Future<void> close();
}

class LocalItemRepository implements ItemStore {
  LocalItemRepository._(this._database);

  static const maxBodyLength = 20000;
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
        version: 1,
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
              is_pinned INTEGER NOT NULL DEFAULT 0 CHECK(is_pinned IN (0, 1))
            )
          ''');
          await database.execute('''
            CREATE INDEX items_inbox_order
            ON items(deleted_at, is_pinned, created_at)
          ''');
        },
      ),
    );
    return LocalItemRepository._(database);
  }

  @override
  Future<List<LocalItem>> listItems({String query = ''}) async {
    final search = query.trim();
    final rows = await _database.rawQuery(
      '''
      SELECT id, body, created_at, is_pinned FROM items
      WHERE deleted_at IS NULL
        AND (? = '' OR instr(lower(body), lower(?)) > 0)
      ORDER BY is_pinned DESC, created_at DESC, id DESC
      LIMIT 100
      ''',
      [search, search],
    );
    return rows.map(LocalItem.fromRow).toList(growable: false);
  }

  @override
  Future<LocalItem> createText(String body) async {
    final value = body.trim();
    if (value.isEmpty) throw ArgumentError('Write something before saving.');
    if (value.length > maxBodyLength) {
      throw ArgumentError('Keep this item under $maxBodyLength characters.');
    }
    final now = DateTime.now().toUtc();
    final id = _newId();
    await _database.insert('items', {
      'id': id,
      'kind': 'text',
      'body': value,
      'created_at': now.millisecondsSinceEpoch,
      'updated_at': now.millisecondsSinceEpoch,
      'is_pinned': 0,
    });
    return LocalItem(id: id, body: value, createdAt: now, isPinned: false);
  }

  @override
  Future<void> setPinned(String id, {required bool pinned}) async {
    final updated = await _database.update(
      'items',
      {
        'is_pinned': pinned ? 1 : 0,
        'updated_at': DateTime.now().toUtc().millisecondsSinceEpoch,
      },
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [id],
    );
    if (updated != 1) throw StateError('This item is no longer available.');
  }

  @override
  Future<void> delete(String id) async {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final updated = await _database.update(
      'items',
      {'deleted_at': now, 'updated_at': now},
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [id],
    );
    if (updated != 1) throw StateError('This item is no longer available.');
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
