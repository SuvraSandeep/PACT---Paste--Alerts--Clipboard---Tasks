import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pact/data/local_item_repository.dart';
import 'package:pact/sync/web_pairing_challenge.dart';
import 'package:pact/sync/web_relay_client.dart';
import 'package:pact/sync/web_relay_scope_loader.dart';

void main() {
  test(
    'loadScopedNotes restricts to requested scope and excludes binned items',
    () async {
      final dir = await Directory.systemTemp.createTemp('pact_web_repo_');
      final repo = await LocalItemRepository.openAt('${dir.path}/notes.sqlite');
      try {
        final workFolder = await repo.createCollection('folder', 'Work');
        final urgentTopic = await repo.createCollection('topic', 'Urgent');

        final noteWork = await repo.createTextInFolder(
          'Quarterly review draft',
          workFolder.id,
          topicIds: [urgentTopic.id],
        );
        final noteInbox = await repo.createText('Buy milk');
        final binned = await repo.createTextInFolder(
          'Should stay hidden',
          workFolder.id,
        );
        await repo.delete(binned.id);

        final all = await loadScopedWebNotes(
          repo,
          const WebSyncScope(
            kind: WebSyncScopeKind.allNotes,
            label: 'All active notes',
          ),
        );
        expect(all.map((e) => e.id).toSet(), {noteWork.id, noteInbox.id});

        final folderScoped = await loadScopedWebNotes(
          repo,
          WebSyncScope(
            kind: WebSyncScopeKind.folder,
            targetId: workFolder.id,
            label: 'Folder · Work',
          ),
        );
        expect(folderScoped.map((e) => e.id).toList(), [noteWork.id]);
        expect(folderScoped.single.folderName, 'Work');
        expect(folderScoped.single.topicNames, ['Urgent']);

        final single = await loadScopedWebNotes(
          repo,
          WebSyncScope(
            kind: WebSyncScopeKind.singleNote,
            targetId: noteInbox.id,
            label: 'Single note',
          ),
        );
        expect(single.map((e) => e.id).toList(), [noteInbox.id]);
      } finally {
        await repo.close();
        await dir.delete(recursive: true);
      }
    },
  );

  test('startPairing, approveAndSend, and revoke round-trip encrypted envelopes', () async {
    final sha256 = Sha256();
    final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
    final aesGcm = AesGcm.with256bits();

    final browserPair = WebRelayClient.generateP256KeyPair();
    final browserPubB64 = WebRelayClient.encodeBase64Url(
      browserPair.publicKeyBytes,
    );
    final browserDigest = WebRelayClient.encodeBase64Url(
      (await sha256.hash(WebRelayClient.decodeBase64Url(browserPubB64))).bytes,
    );
    final nonceB64 = WebRelayClient.encodeBase64Url(List<int>.filled(16, 7));
    const sid = 'AAAAAAAAAAAAAAAAAAAAAA';
    final exp = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000 + 120;

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final origin = 'http://127.0.0.1:${server.port}';

    String? capturedApproveCipher;
    final capturedFrames = <Map<String, dynamic>>[];
    var revoked = false;
    String? joinedNativePub;
    String? joinedConfirm;

    server.listen((req) async {
      final raw = await utf8.decoder.bind(req).join();
      if (req.method == 'GET' && req.uri.path == '/api/pending/code/K7M9QP') {
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'sid': sid,
              'shortCode': 'K7M9QP',
              'publicKey': browserPubB64,
              'nonce': nonceB64,
              'browserKeyDigest': browserDigest,
              'expiresAtSeconds': exp,
            }),
          );
      } else if (req.method == 'POST' &&
          req.uri.path == '/api/v1/sessions/$sid/join') {
        final body = jsonDecode(raw) as Map<String, dynamic>;
        joinedNativePub = body['nativePublicKey'] as String;
        joinedConfirm = body['confirmDigest'] as String;
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'sid': sid, 'nativeToken': 'native-token-123'}));
      } else if (req.method == 'POST' &&
          req.uri.path == '/api/v1/sessions/$sid/approve') {
        final body = jsonDecode(raw) as Map<String, dynamic>;
        capturedApproveCipher = body['grantCiphertext'] as String;
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'status': 'approved', 'scopeEpoch': 1}));
      } else if (req.method == 'POST' &&
          req.uri.path == '/api/v1/sessions/$sid/frames') {
        final body = jsonDecode(raw) as Map<String, dynamic>;
        for (final f in (body['frames'] as List).cast<Map<String, dynamic>>()) {
          capturedFrames.add(f);
        }
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'accepted': capturedFrames.length}));
      } else if (req.method == 'POST' &&
          req.uri.path == '/api/v1/sessions/$sid/revoke') {
        revoked = true;
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'status': 'ended'}));
      } else {
        req.response.statusCode = 404;
      }
      await req.response.close();
    });

    try {
      final client = WebRelayClient(origin: origin);
      final prepared = await client.startPairing('K7M9QP');
      expect(prepared.sid, sid);
      expect(prepared.safetyCode.length, 15);
      expect(joinedNativePub, isNotNull);

      final shared = SecretKey(
        WebRelayClient.computeP256SharedSecret(
          browserPair.privateScalar,
          WebRelayClient.decodeBase64Url(joinedNativePub!),
        ),
      );
      final transcript =
          'PACT-WEB-V1|$origin|$sid|$browserPubB64|$joinedNativePub|$nonceB64|$exp';
      final salt = (await sha256.hash(utf8.encode(transcript))).bytes;
      final confirmKey = await hkdf.deriveKey(
        secretKey: shared,
        nonce: salt,
        info: utf8.encode('pact-web-confirm-v1'),
      );
      final trafficKey = await hkdf.deriveKey(
        secretKey: shared,
        nonce: salt,
        info: utf8.encode('pact-web-n2b-traffic-v1'),
      );
      final confirmBytes = await confirmKey.extractBytes();
      expect(
        WebRelayClient.formatSafetyCode(confirmBytes),
        prepared.safetyCode,
      );
      expect(joinedConfirm, prepared.confirmDigest);

      const notes = [
        WebSyncedNotePayload(
          id: 'note-1',
          body: 'Encrypted hello',
          isPinned: true,
          folderName: 'Inbox',
          topicNames: ['Demo'],
          hasPhoto: false,
          updatedAtMs: 1700000000000,
        ),
      ];
      final active = await client.approveAndSend(
        prepared: prepared,
        scope: const WebSyncScope(
          kind: WebSyncScopeKind.allNotes,
          label: 'All active notes',
        ),
        allowCopy: true,
        notes: notes,
      );
      expect(active.syncedCount, 1);
      expect(capturedApproveCipher, isNotNull);
      expect(capturedFrames.length, 2);

      final f0 = capturedFrames.first;
      final ctBytes = WebRelayClient.decodeBase64Url(
        f0['ciphertext'] as String,
      );
      final cipherOnly = ctBytes.sublist(0, ctBytes.length - 16);
      final mac = Mac(ctBytes.sublist(ctBytes.length - 16));
      final plain = await aesGcm.decrypt(
        SecretBox(
          cipherOnly,
          nonce: WebRelayClient.decodeBase64Url(f0['nonce'] as String),
          mac: mac,
        ),
        secretKey: trafficKey,
        aad: utf8.encode(
          'PACT-WEB-FRAME-V1|$sid|epoch=1|seq=${f0['sequence']}|msg=${f0['messageId']}',
        ),
      );
      final decoded = jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
      expect(decoded['body'], 'Encrypted hello');

      await client.revoke(prepared);
      expect(revoked, isTrue);
      expect(prepared.trafficKeyBytes.every((b) => b == 0), isTrue);
      client.close(force: true);
    } finally {
      await server.close(force: true);
    }
  });

  test(
    'loadScopedWebNotes exports >100 active notes without SQL LIMIT truncation',
    () async {
      final dir = await Directory.systemTemp.createTemp('pact_web_uncapped_');
      final repo = await LocalItemRepository.openAt('${dir.path}/notes.sqlite');
      try {
        for (var i = 0; i < 115; i++) {
          await repo.createText('Note #$i');
        }
        final all = await loadScopedWebNotes(
          repo,
          const WebSyncScope(
            kind: WebSyncScopeKind.allNotes,
            label: 'All active notes',
          ),
        );
        expect(all.length, 115);
      } finally {
        await repo.close();
        await dir.delete(recursive: true);
      }
    },
  );

  test('encodeNoteOrChunkFrames splits oversized note without tearing surrogate pairs', () {
    final prefix = 'A' * 19999;
    final body = '$prefix😀${'B' * 5000}';
    final frames = WebRelayClient.encodeNoteOrChunkFrames(
      WebSyncedNotePayload(
        id: 'big-1',
        body: body,
        isPinned: false,
        folderName: 'Inbox',
        topicNames: const [],
        hasPhoto: false,
        updatedAtMs: 1,
      ),
    );
    expect(frames.length, 2);
    expect(frames[0]['kind'], 'note_chunk');
    expect(frames[1]['kind'], 'note_chunk');
    final reassembled = '${frames[0]['bodyChunk']}${frames[1]['bodyChunk']}';
    expect(reassembled, body);
  });

  test('WebPairingChallenge supports bounded clock skew tolerance when enabled', () {
    final now = DateTime.utc(2026, 12, 13, 12, 0, 0);
    final exp = (now.millisecondsSinceEpoch ~/ 1000) + 180;
    final uri =
        'https://pact-web-preview.suvra-stg.workers.dev/connect/v1?sid=${WebRelayClient.encodeBase64Url(List.filled(16, 1))}&bk=${WebRelayClient.encodeBase64Url(List.filled(32, 2))}&n=${WebRelayClient.encodeBase64Url(List.filled(16, 3))}&exp=$exp';
    expect(
      () => WebPairingChallenge.parse(
        uri,
        trustedOrigin: WebRelayClient.defaultOrigin,
        now: now,
      ),
      throwsFormatException,
    );
    final parsed = WebPairingChallenge.parse(
      uri,
      trustedOrigin: WebRelayClient.defaultOrigin,
      now: now,
      clockSkewTolerance: const Duration(minutes: 5),
    );
    expect(parsed.expiresAtSeconds, exp);
  });

  test('approveAndSend retries transient 429 and revokes if frame batch fails permanently', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final origin = 'http://127.0.0.1:${server.port}';
    var framePosts = 0;
    var revoked = false;
    server.listen((req) async {
      await req.drain<void>();
      if (req.uri.path.endsWith('/approve')) {
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'status': 'approved', 'scopeEpoch': 1}));
      } else if (req.uri.path.endsWith('/frames')) {
        framePosts++;
        req.response
          ..statusCode = framePosts == 1 ? 429 : 500
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'error': 'busy'}));
      } else if (req.uri.path.endsWith('/revoke')) {
        revoked = true;
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'status': 'ended'}));
      } else {
        req.response.statusCode = 404;
      }
      await req.response.close();
    });

    final client = WebRelayClient(origin: origin);
    try {
      final prepared = WebPreparedSession(
        sid: 'sid-retry-123456789012',
        shortCode: 'ABCD23',
        safetyCode: '111 222 333 444',
        confirmDigest: 'cd',
        expiresAtSeconds: 9999999999,
        nativeToken: 'nt',
        trafficKeyBytes: WebRelayClient.pad32([1, 2, 3]),
      );
      await expectLater(
        () => client.approveAndSend(
          prepared: prepared,
          scope: const WebSyncScope(
            kind: WebSyncScopeKind.allNotes,
            label: 'All active notes',
          ),
          allowCopy: false,
          notes: const [],
        ),
        throwsA(isA<WebRelayException>()),
      );
      expect(framePosts, 2); // 1 transient 429 retry + terminal 500
      expect(revoked, isTrue);
      expect(prepared.trafficKeyBytes.every((b) => b == 0), isTrue);
    } finally {
      client.close(force: true);
      await server.close(force: true);
    }
  });

  test('admin/review access, clipboard frames, and browser-frames round-trip E2EE cleanly', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final origin = 'http://127.0.0.1:${server.port}';
    Map<String, dynamic>? approvedBody;
    final pushedFrames = <Map<String, dynamic>>[];
    var ackedBrowserSeq = 0;

    final prepared = WebPreparedSession(
      sid: 'sid-admin-123456789012',
      shortCode: 'W8N4QR',
      safetyCode: '222 333 444 555',
      confirmDigest: 'cd',
      expiresAtSeconds: 9999999999,
      nativeToken: 'nat-admin',
      trafficKeyBytes: WebRelayClient.pad32([4, 8, 15, 16]),
    );

    final encryptedBrowserWrite = await WebRelayClient.encryptEnvelope(
      trafficKeyBytes: prepared.trafficKeyBytes,
      aadText:
          'PACT-WEB-BFRAME-V1|${prepared.sid}|epoch=1|kind=write|msg=bmsg-12345',
      payload: {'kind': 'note_create', 'body': 'From browser admin'},
    );

    server.listen((req) async {
      final raw = await utf8.decoder.bind(req).join();
      if (req.uri.path.endsWith('/approve')) {
        approvedBody = jsonDecode(raw) as Map<String, dynamic>;
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'status': 'approved', 'scopeEpoch': 1}));
      } else if (req.uri.path.endsWith('/frames')) {
        final parsed = jsonDecode(raw) as Map<String, dynamic>;
        for (final f in (parsed['frames'] as List)) {
          pushedFrames.add(Map<String, dynamic>.from(f as Map));
        }
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'accepted': 1}));
      } else if (req.uri.path.endsWith('/browser-frames')) {
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'state': 'approved',
              'frames': [
                {
                  'sequence': 1,
                  'frameKind': 'write',
                  'messageId': 'bmsg-12345',
                  'scopeEpoch': 1,
                  'nonce': encryptedBrowserWrite.nonceB64,
                  'ciphertext': encryptedBrowserWrite.ciphertextB64,
                },
              ],
            }),
          );
      } else if (req.uri.path.endsWith('/browser-ack')) {
        ackedBrowserSeq = (jsonDecode(raw) as Map)['sequence'] as int;
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'acked': ackedBrowserSeq}));
      } else {
        req.response.statusCode = 404;
      }
      await req.response.close();
    });

    final client = WebRelayClient(origin: origin);
    try {
      final active = await client.approveAndSend(
        prepared: prepared,
        scope: const WebSyncScope(
          kind: WebSyncScopeKind.clipboardOnly,
          label: 'Clipboard sync only',
        ),
        allowCopy: true,
        accessMode: WebAccessMode.admin,
        allowClipboard: true,
        notes: const [],
      );
      expect(approvedBody?['accessMode'], 'admin');
      expect(approvedBody?['allowClipboard'], isTrue);
      expect(active.accessMode, WebAccessMode.admin);
      expect(active.allowClipboard, isTrue);

      await client.pushClipboardFrame(prepared, 'Clip text from native');
      final commands = await client.pullBrowserFrames(prepared, afterSeq: 0);
      expect(commands.single.frameKind, 'write');
      expect(commands.single.payload['body'], 'From browser admin');

      await client.ackBrowserFrames(prepared, commands.single.sequence);
      expect(ackedBrowserSeq, 1);
    } finally {
      client.close(force: true);
      await server.close(force: true);
    }
  });
}
