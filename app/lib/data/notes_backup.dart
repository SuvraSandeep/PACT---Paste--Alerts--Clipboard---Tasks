import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'local_item_repository.dart';

class NotesBackup {
  const NotesBackup({
    required this.archiveId,
    required this.notes,
    required this.bin,
  });

  final String archiveId;
  final List<Map<String, Object?>> notes;
  final List<Map<String, Object?>> bin;

  int get noteCount => notes.length;
  int get binCount => bin.length;
}

/// Versioned, passphrase-encrypted note content. Peer keys, trust and sync
/// history are deliberately excluded so a restored phone must pair again.
class NotesBackupCodec {
  static const maxArchiveBytes = 20 * 1024 * 1024;
  static const maxItems = 10000;
  static const _memory = 19456; // KiB, per the Argon2id OWASP profile.
  static const _iterations = 2;
  static const _parallelism = 1;
  static final _cipher = AesGcm.with256bits();
  static final _kdf = Argon2id(
    parallelism: _parallelism,
    memory: _memory,
    iterations: _iterations,
    hashLength: 32,
  );
  static final _aad = utf8.encode('PACT-notes-backup-v1');

  static List<int> _random(int count) {
    final random = Random.secure();
    return List<int>.generate(count, (_) => random.nextInt(256));
  }

  static Future<Uint8List> encode(
    Map<String, Object?> snapshot,
    String passphrase,
  ) async {
    if (passphrase.length < 12) {
      throw const FormatException(
        'Use a backup passphrase of at least 12 characters.',
      );
    }
    final notes = _validateItems(snapshot['notes'], isBin: false);
    final bin = _validateItems(snapshot['bin'], isBin: true);
    final archiveId = _random(16)
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    final plain = utf8.encode(
      jsonEncode({
        'format': 1,
        'archive_id': archiveId,
        'notes': notes,
        'bin': bin,
      }),
    );
    if (plain.length > maxArchiveBytes ~/ 2) {
      throw const FormatException('Too many notes for one backup file.');
    }
    final salt = _random(16);
    final nonce = _random(12);
    final key = await _kdf.deriveKey(
      secretKey: SecretKey(utf8.encode(passphrase)),
      nonce: salt,
    );
    final box = await _cipher.encrypt(
      plain,
      secretKey: key,
      nonce: nonce,
      aad: _aad,
    );
    final output = Uint8List.fromList(
      utf8.encode(
        jsonEncode({
          'format': 1,
          'kdf': 'argon2id-19mib-2-1',
          'cipher': 'aes-256-gcm',
          'salt': base64Encode(salt),
          'nonce': base64Encode(box.nonce),
          'ciphertext': base64Encode(box.cipherText),
          'mac': base64Encode(box.mac.bytes),
        }),
      ),
    );
    if (output.length > maxArchiveBytes) {
      throw const FormatException('Backup file exceeds the size limit.');
    }
    return output;
  }

  static Future<NotesBackup> decode(Uint8List bytes, String passphrase) async {
    if (bytes.isEmpty || bytes.length > maxArchiveBytes) {
      throw const FormatException('Unsupported backup size.');
    }
    try {
      final envelope = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      if (envelope['format'] != 1 ||
          envelope['kdf'] != 'argon2id-19mib-2-1' ||
          envelope['cipher'] != 'aes-256-gcm') {
        throw const FormatException('Unsupported backup format.');
      }
      final salt = base64Decode(envelope['salt'] as String);
      final nonce = base64Decode(envelope['nonce'] as String);
      final mac = base64Decode(envelope['mac'] as String);
      final ciphertext = base64Decode(envelope['ciphertext'] as String);
      if (salt.length != 16 ||
          nonce.length != 12 ||
          mac.length != 16 ||
          ciphertext.length > maxArchiveBytes ~/ 2) {
        throw const FormatException('Invalid backup envelope.');
      }
      final key = await _kdf.deriveKey(
        secretKey: SecretKey(utf8.encode(passphrase)),
        nonce: salt,
      );
      final plain = await _cipher.decrypt(
        SecretBox(ciphertext, nonce: nonce, mac: Mac(mac)),
        secretKey: key,
        aad: _aad,
      );
      final data = jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
      final archiveId = data['archive_id'];
      if (data['format'] != 1 ||
          archiveId is! String ||
          !RegExp(r'^[a-f0-9]{32}$').hasMatch(archiveId)) {
        throw const FormatException('Invalid backup contents.');
      }
      return NotesBackup(
        archiveId: archiveId,
        notes: _validateItems(data['notes'], isBin: false),
        bin: _validateItems(data['bin'], isBin: true),
      );
    } catch (_) {
      // Do not disclose whether a passphrase, MAC, or untrusted file failed.
      throw const FormatException(
        'Cannot open this backup. Check the file and passphrase.',
      );
    }
  }

  static List<Map<String, Object?>> _validateItems(
    Object? raw, {
    required bool isBin,
  }) {
    if (raw is! List || raw.length > maxItems) {
      throw const FormatException('Invalid backup item count.');
    }
    return [for (final item in raw) _validateItem(item, isBin: isBin)];
  }

  static Map<String, Object?> _validateItem(
    Object? raw, {
    required bool isBin,
  }) {
    if (raw is! Map) throw const FormatException('Invalid backup note.');
    final body = raw['body'];
    final createdAt = raw['created_at'];
    final pinned = raw['is_pinned'];
    final deletedAt = raw['deleted_at'];
    if (body is! String ||
        body.trim().isEmpty ||
        body.length > LocalItemRepository.maxBodyLength ||
        createdAt is! int ||
        createdAt < 0 ||
        (pinned != 0 && pinned != 1) ||
        (isBin && (deletedAt is! int || deletedAt < createdAt))) {
      throw const FormatException('Invalid backup note.');
    }
    return {
      'body': body,
      'created_at': createdAt,
      'is_pinned': pinned,
      if (isBin) 'deleted_at': deletedAt,
    };
  }
}
