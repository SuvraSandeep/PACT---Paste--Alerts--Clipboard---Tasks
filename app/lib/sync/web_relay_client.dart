import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'web_pairing_challenge.dart';

enum WebSyncScopeKind { allNotes, folder, topic, singleNote, clipboardOnly }

enum WebAccessMode {
  viewOnly('view_only', 'View only'),
  reviewWrite('review_write', 'Review & save'),
  admin('admin', 'Admin');

  const WebAccessMode(this.wireValue, this.label);

  final String wireValue;
  final String label;
}

class WebSyncScope {
  const WebSyncScope({required this.kind, required this.label, this.targetId});

  final WebSyncScopeKind kind;
  final String label;
  final String? targetId;

  String get wireKind => switch (kind) {
    WebSyncScopeKind.allNotes => 'all_notes',
    WebSyncScopeKind.folder => 'folder',
    WebSyncScopeKind.topic => 'topic',
    WebSyncScopeKind.singleNote => 'note',
    WebSyncScopeKind.clipboardOnly => 'clipboard_only',
  };
}

class WebSyncedNotePayload {
  const WebSyncedNotePayload({
    required this.id,
    required this.body,
    required this.isPinned,
    required this.folderName,
    required this.topicNames,
    required this.hasPhoto,
    required this.updatedAtMs,
  });

  final String id;
  final String body;
  final bool isPinned;
  final String folderName;
  final List<String> topicNames;
  final bool hasPhoto;
  final int updatedAtMs;

  Map<String, Object?> toJson() => {
    'kind': 'note',
    'id': id,
    'body': body,
    'isPinned': isPinned,
    'folderName': folderName,
    'topicNames': topicNames,
    'hasPhoto': hasPhoto,
    'updatedAtMs': updatedAtMs,
  };
}

class WebPreparedSession {
  WebPreparedSession({
    required this.sid,
    required this.shortCode,
    required this.safetyCode,
    required this.confirmDigest,
    required this.expiresAtSeconds,
    required this.nativeToken,
    required this.trafficKeyBytes,
    this.scopeEpoch = 1,
    this.nextSequence = 1,
  });

  final String sid;
  final String? shortCode;
  final String safetyCode;
  final String confirmDigest;
  final int expiresAtSeconds;
  final String nativeToken;
  final Uint8List trafficKeyBytes;
  final int scopeEpoch;
  int nextSequence;

  void wipeKeys() {
    trafficKeyBytes.fillRange(0, trafficKeyBytes.length, 0);
  }
}

class WebBrowserCommand {
  const WebBrowserCommand({
    required this.sequence,
    required this.frameKind,
    required this.messageId,
    required this.payload,
  });

  final int sequence;
  final String frameKind;
  final String messageId;
  final Map<String, Object?> payload;
}

class WebActiveBrowserSession {
  WebActiveBrowserSession({
    required this.prepared,
    required this.scope,
    required this.allowCopy,
    required this.syncedCount,
    required this.digest,
    required this.verifiedAt,
    this.accessMode = WebAccessMode.viewOnly,
    this.allowClipboard = false,
    this.lastBrowserSeq = 0,
    Set<String>? lastPushedIds,
  }) : lastPushedIds = lastPushedIds ?? <String>{};

  final WebPreparedSession prepared;
  WebSyncScope scope;
  bool allowCopy;
  WebAccessMode accessMode;
  bool allowClipboard;
  int lastBrowserSeq;
  int syncedCount;
  String digest;
  DateTime verifiedAt;
  Set<String> lastPushedIds;

  String get sid => prepared.sid;
}

class WebRelayException implements Exception {
  const WebRelayException(this.message, [this.statusCode]);

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class P256KeyPair {
  const P256KeyPair({
    required this.privateScalar,
    required this.publicKeyBytes,
  });

  final BigInt privateScalar;
  final Uint8List publicKeyBytes;
}

class _JacPoint {
  const _JacPoint(this.x, this.y, this.z);
  final BigInt x;
  final BigInt y;
  final BigInt z;
}

/// Pure-Dart NIST P-256 (secp256r1) ECDH because `package:cryptography`'s
/// `DartEcdh.p256` throws `UnimplementedError` on desktop/headless targets.
abstract final class _P256Ecdh {
  static final _p = BigInt.parse(
    'ffffffff00000001000000000000000000000000ffffffffffffffffffffffff',
    radix: 16,
  );
  static final _a = _p - BigInt.from(3);
  static final _b = BigInt.parse(
    '5ac635d8aa3a93e7b3ebbd55769886bc651d06b0cc53b0f63bce3c3e27d2604b',
    radix: 16,
  );
  static final _n = BigInt.parse(
    'ffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632551',
    radix: 16,
  );
  static final _gx = BigInt.parse(
    '6b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c296',
    radix: 16,
  );
  static final _gy = BigInt.parse(
    '4fe342e2fe1a7f9b8ee7eb4a7c0f9e162bce33576b315ececbb6406837bf51f5',
    radix: 16,
  );
  static final _infinity = _JacPoint(BigInt.zero, BigInt.one, BigInt.zero);

  static P256KeyPair generateKeyPair(Random rng) {
    while (true) {
      final bytes = Uint8List(32);
      for (var i = 0; i < 32; i++) {
        bytes[i] = rng.nextInt(256);
      }
      final d = _bytesToBigInt(bytes);
      if (d <= BigInt.zero || d >= _n) continue;
      final pub = _scalarMult(d, _gx, _gy);
      if (pub.z == BigInt.zero) continue;
      final out = Uint8List(65);
      out[0] = 0x04;
      out.setRange(1, 33, _bigIntTo32(pub.x));
      out.setRange(33, 65, _bigIntTo32(pub.y));
      return P256KeyPair(privateScalar: d, publicKeyBytes: out);
    }
  }

  static Uint8List sharedSecret(BigInt scalar, Uint8List peerUncompressed) {
    final (px, py) = decodeAndValidate(peerUncompressed);
    final pt = _scalarMult(scalar, px, py);
    if (pt.z == BigInt.zero) {
      throw const WebRelayException('Invalid ECDH shared point.');
    }
    return _bigIntTo32(pt.x);
  }

  static (BigInt, BigInt) decodeAndValidate(Uint8List raw) {
    if (raw.length != 65 || raw[0] != 0x04) {
      throw const WebRelayException('Invalid P-256 public key.');
    }
    final x = _bytesToBigInt(raw.sublist(1, 33));
    final y = _bytesToBigInt(raw.sublist(33, 65));
    if (x >= _p || y >= _p) {
      throw const WebRelayException('P-256 coordinate out of field range.');
    }
    final lhs = (y * y) % _p;
    final rhs = (x * x * x + _a * x + _b) % _p;
    if (lhs != rhs) {
      throw const WebRelayException('Peer public key is not on curve P-256.');
    }
    return (x, y);
  }

  static _JacPoint _double(_JacPoint p) {
    if (p.z == BigInt.zero || p.y == BigInt.zero) return _infinity;
    final z2 = (p.z * p.z) % _p;
    final y2 = (p.y * p.y) % _p;
    final y4 = (y2 * y2) % _p;
    final m = (BigInt.from(3) * (p.x + z2) * (p.x - z2)) % _p;
    final s = (BigInt.from(4) * p.x * y2) % _p;
    final x3 = (m * m - BigInt.two * s) % _p;
    final y3 = (m * (s - x3) - BigInt.from(8) * y4) % _p;
    final z3 = (BigInt.two * p.y * p.z) % _p;
    return _JacPoint(x3, y3, z3);
  }

  static _JacPoint _add(_JacPoint p, _JacPoint q) {
    if (p.z == BigInt.zero) return q;
    if (q.z == BigInt.zero) return p;
    final z1z1 = (p.z * p.z) % _p;
    final z2z2 = (q.z * q.z) % _p;
    final u1 = (p.x * z2z2) % _p;
    final u2 = (q.x * z1z1) % _p;
    final s1 = (p.y * q.z * z2z2) % _p;
    final s2 = (q.y * p.z * z1z1) % _p;
    final h = (u2 - u1) % _p;
    final r = (s2 - s1) % _p;
    if (h == BigInt.zero) {
      return r == BigInt.zero ? _double(p) : _infinity;
    }
    final h2 = (h * h) % _p;
    final h3 = (h2 * h) % _p;
    final u1h2 = (u1 * h2) % _p;
    final x3 = (r * r - h3 - BigInt.two * u1h2) % _p;
    final y3 = (r * (u1h2 - x3) - s1 * h3) % _p;
    final z3 = (h * p.z * q.z) % _p;
    return _JacPoint(x3, y3, z3);
  }

  static _JacPoint _scalarMult(BigInt k, BigInt ax, BigInt ay) {
    final base = _JacPoint(ax, ay, BigInt.one);
    var acc = _infinity;
    for (var i = k.bitLength - 1; i >= 0; i--) {
      acc = _double(acc);
      if ((k >> i).isOdd) {
        acc = _add(acc, base);
      }
    }
    if (acc.z == BigInt.zero) return _infinity;
    final zInv = acc.z.modInverse(_p);
    final zInv2 = (zInv * zInv) % _p;
    final zInv3 = (zInv2 * zInv) % _p;
    return _JacPoint((acc.x * zInv2) % _p, (acc.y * zInv3) % _p, BigInt.one);
  }

  static BigInt _bytesToBigInt(List<int> bytes) {
    var acc = BigInt.zero;
    for (final b in bytes) {
      acc = (acc << 8) | BigInt.from(b);
    }
    return acc;
  }

  static Uint8List _bigIntTo32(BigInt value) {
    var v = value % _p;
    final out = Uint8List(32);
    for (var i = 31; i >= 0; i--) {
      out[i] = (v & BigInt.from(0xff)).toInt();
      v >>= 8;
    }
    return out;
  }
}

class WebRelayClient {
  WebRelayClient({this.origin = defaultOrigin, HttpClient? httpClient})
    : _httpClient =
          httpClient ??
          (HttpClient()..connectionTimeout = const Duration(seconds: 10));

  static const defaultOrigin = 'https://pact-web-preview.suvra-stg.workers.dev';
  static final _shortCodePattern = RegExp(r'^[A-Za-z0-9]{6}$');
  static final _sha256 = Sha256();
  static final _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
  static final _aesGcm = AesGcm.with256bits();
  static final _rng = Random.secure();

  final String origin;
  final HttpClient _httpClient;

  void close({bool force = false}) => _httpClient.close(force: force);

  static P256KeyPair generateP256KeyPair() => _P256Ecdh.generateKeyPair(_rng);

  static Uint8List computeP256SharedSecret(
    BigInt privateScalar,
    Uint8List peerPublicKeyBytes,
  ) => _P256Ecdh.sharedSecret(privateScalar, peerPublicKeyBytes);

  static String encodeBase64Url(List<int> bytes) =>
      base64UrlEncode(bytes).replaceAll('=', '');

  static Uint8List decodeBase64Url(String value) {
    final normalized = value.padRight((value.length + 3) & ~3, '=');
    return Uint8List.fromList(base64Url.decode(normalized));
  }

  static Uint8List pad32(List<int> raw) {
    if (raw.length == 32) return Uint8List.fromList(raw);
    if (raw.length > 32) {
      final trimmed = raw.sublist(raw.length - 32);
      return Uint8List.fromList(trimmed);
    }
    final out = Uint8List(32);
    out.setRange(32 - raw.length, 32, raw);
    return out;
  }

  static String formatSafetyCode(List<int> confirmKeyBytes) {
    var value = BigInt.zero;
    for (var i = 0; i < 8; i++) {
      value = (value << 8) | BigInt.from(confirmKeyBytes[i]);
    }
    final mod = BigInt.from(1000000000000);
    final digits = (value % mod).toString().padLeft(12, '0');
    return '${digits.substring(0, 3)} ${digits.substring(3, 6)} '
        '${digits.substring(6, 9)} ${digits.substring(9, 12)}';
  }

  static Future<String> computeNotesDigest(
    List<WebSyncedNotePayload> notes,
  ) async {
    final sorted = List<WebSyncedNotePayload>.from(notes)
      ..sort((a, b) => a.id.compareTo(b.id));
    final buffer = StringBuffer('${sorted.length}\n');
    for (final n in sorted) {
      buffer.write(
        '${n.id}|${n.isPinned ? 1 : 0}|${n.hasPhoto ? 1 : 0}|'
        '${n.folderName}|${n.topicNames.join(',')}|${n.body}\n',
      );
    }
    final digest = await _sha256.hash(utf8.encode(buffer.toString()));
    return encodeBase64Url(digest.bytes);
  }

  static Future<
    ({String confirmDigest, String safetyCode, Uint8List trafficKeyBytes})
  >
  deriveTranscriptKeys({
    required P256KeyPair nativeKeyPair,
    required String browserPubB64,
    required String nativePubB64,
    required String origin,
    required String sid,
    required String nonceB64,
    required int expiresAtSeconds,
  }) async {
    final browserPubBytes = decodeBase64Url(browserPubB64);
    final sharedBytes = _P256Ecdh.sharedSecret(
      nativeKeyPair.privateScalar,
      browserPubBytes,
    );
    final sharedSecret = SecretKey(sharedBytes);

    final transcript =
        'PACT-WEB-V1|$origin|$sid|$browserPubB64|$nativePubB64|'
        '$nonceB64|$expiresAtSeconds';
    final salt = (await _sha256.hash(utf8.encode(transcript))).bytes;

    final confirmSecret = await _hkdf.deriveKey(
      secretKey: sharedSecret,
      nonce: salt,
      info: utf8.encode('pact-web-confirm-v1'),
    );
    final confirmBytes = Uint8List.fromList(await confirmSecret.extractBytes());

    final trafficSecret = await _hkdf.deriveKey(
      secretKey: sharedSecret,
      nonce: salt,
      info: utf8.encode('pact-web-n2b-traffic-v1'),
    );
    final trafficBytes = Uint8List.fromList(await trafficSecret.extractBytes());

    final proofPrefix = utf8.encode('confirm-proof|');
    final proofInput = Uint8List(proofPrefix.length + confirmBytes.length)
      ..setRange(0, proofPrefix.length, proofPrefix)
      ..setRange(
        proofPrefix.length,
        proofPrefix.length + confirmBytes.length,
        confirmBytes,
      );
    final proofDigest = await _sha256.hash(proofInput);
    final confirmDigest = encodeBase64Url(proofDigest.bytes);
    final safetyCode = formatSafetyCode(confirmBytes);

    confirmBytes.fillRange(0, confirmBytes.length, 0);
    return (
      confirmDigest: confirmDigest,
      safetyCode: safetyCode,
      trafficKeyBytes: trafficBytes,
    );
  }

  static Future<({String nonceB64, String ciphertextB64})> encryptEnvelope({
    required Uint8List trafficKeyBytes,
    required String aadText,
    required Map<String, Object?> payload,
  }) async {
    final nonce = Uint8List(12);
    for (var i = 0; i < nonce.length; i++) {
      nonce[i] = _rng.nextInt(256);
    }
    final plainBytes = utf8.encode(jsonEncode(payload));
    final secretBox = await _aesGcm.encrypt(
      plainBytes,
      secretKey: SecretKey(trafficKeyBytes),
      nonce: nonce,
      aad: utf8.encode(aadText),
    );
    final combined =
        Uint8List(secretBox.cipherText.length + secretBox.mac.bytes.length)
          ..setRange(0, secretBox.cipherText.length, secretBox.cipherText)
          ..setRange(
            secretBox.cipherText.length,
            secretBox.cipherText.length + secretBox.mac.bytes.length,
            secretBox.mac.bytes,
          );
    return (
      nonceB64: encodeBase64Url(nonce),
      ciphertextB64: encodeBase64Url(combined),
    );
  }

  static Future<Map<String, Object?>> decryptEnvelope({
    required Uint8List trafficKeyBytes,
    required String nonceB64,
    required String ciphertextB64,
    required String aadText,
  }) async {
    final nonce = decodeBase64Url(nonceB64);
    final combined = decodeBase64Url(ciphertextB64);
    if (nonce.length != 12 || combined.length < 16) {
      throw const WebRelayException('Malformed encrypted relay frame.');
    }
    final cipher = combined.sublist(0, combined.length - 16);
    final macBytes = combined.sublist(combined.length - 16);
    final plain = await _aesGcm.decrypt(
      SecretBox(cipher, nonce: nonce, mac: Mac(macBytes)),
      secretKey: SecretKey(trafficKeyBytes),
      aad: utf8.encode(aadText),
    );
    final decoded = jsonDecode(utf8.decode(plain));
    if (decoded is! Map) {
      throw const WebRelayException('Invalid encrypted relay payload.');
    }
    return Map<String, Object?>.from(decoded);
  }

  Future<WebPreparedSession> startPairing(String rawQrOrCode) async {
    final cleaned = rawQrOrCode.trim();
    if (cleaned.isEmpty) {
      throw const WebRelayException(
        'Enter a 6-character code or scan the QR URL.',
      );
    }

    late final Map<String, dynamic> pending;
    String? shortCode;
    WebPairingChallenge? parsedChallenge;

    if (_shortCodePattern.hasMatch(cleaned)) {
      shortCode = cleaned.toUpperCase();
      pending = await _requestJson(
        'GET',
        '/api/pending/code/$shortCode',
        headers: const {'PACT-Native-Lookup': '1'},
      );
    } else {
      try {
        parsedChallenge = WebPairingChallenge.parse(
          cleaned,
          trustedOrigin: origin,
          clockSkewTolerance: const Duration(minutes: 5),
        );
      } on FormatException catch (e) {
        throw WebRelayException(e.message);
      }
      pending = await _requestJson(
        'GET',
        '/api/pending/${parsedChallenge.sessionId}',
        headers: const {'PACT-Native-Lookup': '1'},
      );
    }

    final sid = pending['sid'] as String?;
    final browserPubB64 = pending['publicKey'] as String?;
    final nonceB64 = pending['nonce'] as String?;
    final digest = pending['browserKeyDigest'] as String?;
    final expiresAt = pending['expiresAtSeconds'] as int?;
    shortCode ??= pending['shortCode'] as String?;

    if (sid == null ||
        browserPubB64 == null ||
        nonceB64 == null ||
        digest == null ||
        expiresAt == null) {
      throw const WebRelayException(
        'Pending browser request returned incomplete data.',
      );
    }

    final actualDigest = encodeBase64Url(
      (await _sha256.hash(decodeBase64Url(browserPubB64))).bytes,
    );
    if (actualDigest != digest) {
      throw const WebRelayException('Browser key digest mismatch.');
    }
    if (parsedChallenge != null &&
        (parsedChallenge.browserKeyDigest != digest ||
            parsedChallenge.nonce != nonceB64 ||
            parsedChallenge.expiresAtSeconds != expiresAt)) {
      throw const WebRelayException(
        'QR payload does not match relay challenge.',
      );
    }

    final nativeKeyPair = generateP256KeyPair();
    final nativePubB64 = encodeBase64Url(nativeKeyPair.publicKeyBytes);

    final derived = await deriveTranscriptKeys(
      nativeKeyPair: nativeKeyPair,
      browserPubB64: browserPubB64,
      nativePubB64: nativePubB64,
      origin: origin,
      sid: sid,
      nonceB64: nonceB64,
      expiresAtSeconds: expiresAt,
    );

    final joined = await _requestJson(
      'POST',
      '/api/v1/sessions/$sid/join',
      body: {
        'nativePublicKey': nativePubB64,
        'confirmDigest': derived.confirmDigest,
      },
    );
    final nativeToken = joined['nativeToken'] as String?;
    if (nativeToken == null || nativeToken.isEmpty) {
      derived.trafficKeyBytes.fillRange(0, derived.trafficKeyBytes.length, 0);
      throw const WebRelayException('Relay rejected pairing join.');
    }

    return WebPreparedSession(
      sid: sid,
      shortCode: shortCode,
      safetyCode: derived.safetyCode,
      confirmDigest: derived.confirmDigest,
      expiresAtSeconds: expiresAt,
      nativeToken: nativeToken,
      trafficKeyBytes: derived.trafficKeyBytes,
    );
  }

  static const _maxInlineBodyChars = 20000;

  static List<Map<String, Object?>> encodeNoteOrChunkFrames(
    WebSyncedNotePayload note,
  ) {
    if (note.body.length <= _maxInlineBodyChars) {
      return [note.toJson()];
    }
    final slices = <String>[];
    var start = 0;
    while (start < note.body.length) {
      var end = min(start + _maxInlineBodyChars, note.body.length);
      if (end < note.body.length) {
        final code = note.body.codeUnitAt(end - 1);
        if (code >= 0xD800 && code <= 0xDBFF && end - 1 > start) {
          end--;
        }
      }
      slices.add(note.body.substring(start, end));
      start = end;
    }
    return [
      for (var i = 0; i < slices.length; i++)
        {
          'kind': 'note_chunk',
          'id': note.id,
          'chunkIndex': i,
          'chunkCount': slices.length,
          'bodyChunk': slices[i],
          if (i == 0) ...{
            'isPinned': note.isPinned,
            'folderName': note.folderName,
            'topicNames': note.topicNames,
            'hasPhoto': note.hasPhoto,
            'updatedAtMs': note.updatedAtMs,
          },
        },
    ];
  }

  Future<WebActiveBrowserSession> approveAndSend({
    required WebPreparedSession prepared,
    required WebSyncScope scope,
    required bool allowCopy,
    required List<WebSyncedNotePayload> notes,
    WebAccessMode accessMode = WebAccessMode.viewOnly,
    bool allowClipboard = false,
    bool sendApprove = true,
    Set<String> previouslySentIds = const {},
  }) async {
    final digest = await computeNotesDigest(notes);
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final currentIds = {for (final n in notes) n.id};
    final removedIds = previouslySentIds.difference(currentIds);
    final effectiveClipboard =
        allowClipboard ||
        accessMode == WebAccessMode.admin ||
        scope.kind == WebSyncScopeKind.clipboardOnly;

    if (sendApprove) {
      final grantEnv = await encryptEnvelope(
        trafficKeyBytes: prepared.trafficKeyBytes,
        aadText:
            'PACT-WEB-GRANT-V1|${prepared.sid}|epoch=${prepared.scopeEpoch}',
        payload: {
          'scopeKind': scope.wireKind,
          'scopeLabel': scope.label,
          'allowCopy': allowCopy,
          'accessMode': accessMode.wireValue,
          'allowClipboard': effectiveClipboard,
          'itemCount': notes.length,
          'expectedDigest': digest,
          'approvedAtMs': nowMs,
        },
      );
      await _requestJson(
        'POST',
        '/api/v1/sessions/${prepared.sid}/approve',
        headers: {'Authorization': 'Bearer ${prepared.nativeToken}'},
        body: {
          'grantCiphertext': '${grantEnv.nonceB64}.${grantEnv.ciphertextB64}',
          'accessMode': accessMode.wireValue,
          'allowClipboard': effectiveClipboard,
        },
      );
    }

    final framePayloads = <Map<String, Object?>>[
      for (final id in removedIds) {'kind': 'note_remove', 'id': id},
      for (final note in notes) ...encodeNoteOrChunkFrames(note),
      {
        'kind': 'sync_complete',
        'itemCount': notes.length,
        'expectedDigest': digest,
        'syncedAtMs': nowMs,
      },
    ];

    try {
      const chunkSize = 25;
      for (var i = 0; i < framePayloads.length; i += chunkSize) {
        final end = min(i + chunkSize, framePayloads.length);
        final batch = <Map<String, Object?>>[];
        for (var j = i; j < end; j++) {
          final seq = prepared.nextSequence++;
          final msgId =
              'msg-${prepared.scopeEpoch}-$seq-${_rng.nextInt(1 << 20)}';
          final enc = await encryptEnvelope(
            trafficKeyBytes: prepared.trafficKeyBytes,
            aadText:
                'PACT-WEB-FRAME-V1|${prepared.sid}|epoch=${prepared.scopeEpoch}|seq=$seq|msg=$msgId',
            payload: framePayloads[j],
          );
          batch.add({
            'sequence': seq,
            'messageId': msgId,
            'scopeEpoch': prepared.scopeEpoch,
            'nonce': enc.nonceB64,
            'ciphertext': enc.ciphertextB64,
          });
        }
        await _postFramesWithBackoff(
          sid: prepared.sid,
          nativeToken: prepared.nativeToken,
          batch: batch,
        );
      }
    } catch (_) {
      if (sendApprove) {
        try {
          await revoke(prepared);
        } catch (_) {}
      }
      rethrow;
    }

    return WebActiveBrowserSession(
      prepared: prepared,
      scope: scope,
      allowCopy: allowCopy,
      accessMode: accessMode,
      allowClipboard: effectiveClipboard,
      syncedCount: notes.length,
      digest: digest,
      verifiedAt: DateTime.now(),
      lastPushedIds: currentIds,
    );
  }

  Future<void> pushClipboardFrame(
    WebPreparedSession prepared,
    String text,
  ) async {
    final seq = prepared.nextSequence++;
    final msgId = 'clip-${prepared.scopeEpoch}-$seq-${_rng.nextInt(1 << 20)}';
    final enc = await encryptEnvelope(
      trafficKeyBytes: prepared.trafficKeyBytes,
      aadText:
          'PACT-WEB-FRAME-V1|${prepared.sid}|epoch=${prepared.scopeEpoch}|seq=$seq|msg=$msgId',
      payload: {
        'kind': 'clipboard_sync',
        'text': text,
        'updatedAtMs': DateTime.now().toUtc().millisecondsSinceEpoch,
      },
    );
    await _postFramesWithBackoff(
      sid: prepared.sid,
      nativeToken: prepared.nativeToken,
      batch: [
        {
          'sequence': seq,
          'messageId': msgId,
          'scopeEpoch': prepared.scopeEpoch,
          'nonce': enc.nonceB64,
          'ciphertext': enc.ciphertextB64,
        },
      ],
    );
  }

  /// Tells the browser whether text it sent reached this device's clipboard,
  /// so PACT Web can show an honest delivered or failed state.
  Future<void> pushClipboardAck(
    WebPreparedSession prepared, {
    required bool ok,
    required int chars,
    String? message,
  }) async {
    final seq = prepared.nextSequence++;
    final msgId = 'cack-${prepared.scopeEpoch}-$seq-${_rng.nextInt(1 << 20)}';
    final enc = await encryptEnvelope(
      trafficKeyBytes: prepared.trafficKeyBytes,
      aadText:
          'PACT-WEB-FRAME-V1|${prepared.sid}|epoch=${prepared.scopeEpoch}|seq=$seq|msg=$msgId',
      payload: {
        'kind': 'clipboard_ack',
        'ok': ok,
        'chars': chars,
        'message': ?message,
        'updatedAtMs': DateTime.now().toUtc().millisecondsSinceEpoch,
      },
    );
    await _postFramesWithBackoff(
      sid: prepared.sid,
      nativeToken: prepared.nativeToken,
      batch: [
        {
          'sequence': seq,
          'messageId': msgId,
          'scopeEpoch': prepared.scopeEpoch,
          'nonce': enc.nonceB64,
          'ciphertext': enc.ciphertextB64,
        },
      ],
    );
  }

  Future<void> pushProposalNotice(
    WebPreparedSession prepared,
    String message,
  ) async {
    final seq = prepared.nextSequence++;
    final msgId = 'prop-${prepared.scopeEpoch}-$seq-${_rng.nextInt(1 << 20)}';
    final enc = await encryptEnvelope(
      trafficKeyBytes: prepared.trafficKeyBytes,
      aadText:
          'PACT-WEB-FRAME-V1|${prepared.sid}|epoch=${prepared.scopeEpoch}|seq=$seq|msg=$msgId',
      payload: {'kind': 'proposal_notice', 'message': message},
    );
    await _postFramesWithBackoff(
      sid: prepared.sid,
      nativeToken: prepared.nativeToken,
      batch: [
        {
          'sequence': seq,
          'messageId': msgId,
          'scopeEpoch': prepared.scopeEpoch,
          'nonce': enc.nonceB64,
          'ciphertext': enc.ciphertextB64,
        },
      ],
    );
  }

  Future<List<WebBrowserCommand>> pullBrowserFrames(
    WebPreparedSession prepared, {
    required int afterSeq,
  }) async {
    final data = await _requestJson(
      'GET',
      '/api/v1/sessions/${prepared.sid}/browser-frames?after=$afterSeq',
      headers: {'Authorization': 'Bearer ${prepared.nativeToken}'},
    );
    final rawFrames = data['frames'];
    if (rawFrames is! List) return const [];
    final commands = <WebBrowserCommand>[];
    for (final raw in rawFrames) {
      if (raw is! Map) continue;
      final seq = raw['sequence'];
      final frameKind = raw['frameKind'];
      final msgId = raw['messageId'];
      final epoch = raw['scopeEpoch'];
      final nonce = raw['nonce'];
      final ciphertext = raw['ciphertext'];
      if (seq is! int ||
          frameKind is! String ||
          msgId is! String ||
          epoch != prepared.scopeEpoch ||
          nonce is! String ||
          ciphertext is! String) {
        continue;
      }
      final payload = await decryptEnvelope(
        trafficKeyBytes: prepared.trafficKeyBytes,
        nonceB64: nonce,
        ciphertextB64: ciphertext,
        aadText:
            'PACT-WEB-BFRAME-V1|${prepared.sid}|epoch=$epoch|kind=$frameKind|msg=$msgId',
      );
      commands.add(
        WebBrowserCommand(
          sequence: seq,
          frameKind: frameKind,
          messageId: msgId,
          payload: payload,
        ),
      );
    }
    return commands;
  }

  Future<void> ackBrowserFrames(
    WebPreparedSession prepared,
    int sequence,
  ) async {
    await _requestJson(
      'POST',
      '/api/v1/sessions/${prepared.sid}/browser-ack',
      headers: {'Authorization': 'Bearer ${prepared.nativeToken}'},
      body: {'sequence': sequence},
    );
  }

  Future<void> deny(WebPreparedSession prepared) async {
    try {
      await _requestJson(
        'POST',
        '/api/v1/sessions/${prepared.sid}/deny',
        headers: {'Authorization': 'Bearer ${prepared.nativeToken}'},
        body: const <String, Object?>{},
      );
    } finally {
      prepared.wipeKeys();
    }
  }

  Future<void> revoke(WebPreparedSession prepared) async {
    try {
      await _requestJson(
        'POST',
        '/api/v1/sessions/${prepared.sid}/revoke',
        headers: {'Authorization': 'Bearer ${prepared.nativeToken}'},
        body: const <String, Object?>{},
      );
    } finally {
      prepared.wipeKeys();
    }
  }

  Future<void> _postFramesWithBackoff({
    required String sid,
    required String nativeToken,
    required List<Map<String, Object?>> batch,
  }) async {
    const delaysMs = [600, 1200, 2400];
    for (var attempt = 0; ; attempt++) {
      try {
        await _requestJson(
          'POST',
          '/api/v1/sessions/$sid/frames',
          headers: {'Authorization': 'Bearer $nativeToken'},
          body: {'frames': batch},
        );
        return;
      } on WebRelayException catch (e) {
        final transient = e.statusCode == 429 || e.statusCode == 503;
        if (!transient || attempt >= delaysMs.length) rethrow;
        await Future<void>.delayed(Duration(milliseconds: delaysMs[attempt]));
      }
    }
  }

  Future<Map<String, dynamic>> _requestJson(
    String method,
    String path, {
    Map<String, String> headers = const {},
    Object? body,
  }) async {
    const timeout = Duration(seconds: 15);
    final uri = Uri.parse('$origin$path');
    final request = await _httpClient.openUrl(method, uri).timeout(timeout);
    headers.forEach(request.headers.set);
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.add(utf8.encode(jsonEncode(body)));
    }
    final response = await request.close().timeout(timeout);
    final text = await response.transform(utf8.decoder).join().timeout(timeout);
    Map<String, dynamic> decoded = const {};
    if (text.trim().isNotEmpty) {
      final parsed = jsonDecode(text);
      if (parsed is Map<String, dynamic>) decoded = parsed;
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final err = decoded['error'] as String?;
      throw WebRelayException(
        err ?? 'Relay request failed (${response.statusCode}).',
        response.statusCode,
      );
    }
    return decoded;
  }
}
