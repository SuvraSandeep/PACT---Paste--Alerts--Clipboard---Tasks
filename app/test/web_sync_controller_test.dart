import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pact/sync/web_relay_client.dart';
import 'package:pact/sync/web_sync_controller.dart';

class _FakeRelay extends WebRelayClient {
  _FakeRelay(this.commands);

  final List<WebBrowserCommand> commands;
  final acks = <int>[];
  final clipboardAcks = <({bool ok, int chars, String? message})>[];
  final notices = <String>[];

  @override
  Future<List<WebBrowserCommand>> pullBrowserFrames(
    WebPreparedSession prepared, {
    required int afterSeq,
  }) async => commands.where((c) => c.sequence > afterSeq).toList();

  @override
  Future<void> ackBrowserFrames(
    WebPreparedSession prepared,
    int sequence,
  ) async => acks.add(sequence);

  @override
  Future<void> pushClipboardAck(
    WebPreparedSession prepared, {
    required bool ok,
    required int chars,
    String? message,
  }) async => clipboardAcks.add((ok: ok, chars: chars, message: message));

  @override
  Future<void> pushProposalNotice(
    WebPreparedSession prepared,
    String message,
  ) async => notices.add(message);
}

WebActiveBrowserSession _session() => WebActiveBrowserSession(
  prepared: WebPreparedSession(
    sid: 'sid-controller-12345678',
    shortCode: 'ABCD23',
    safetyCode: '111 222 333 444',
    confirmDigest: 'cd',
    expiresAtSeconds: 9999999999,
    nativeToken: 'nt',
    trafficKeyBytes: Uint8List(32),
  ),
  scope: const WebSyncScope(
    kind: WebSyncScopeKind.allNotes,
    label: 'All active notes',
  ),
  allowCopy: true,
  accessMode: WebAccessMode.admin,
  allowClipboard: true,
  syncedCount: 0,
  digest: '',
  verifiedAt: DateTime.now(),
);

void main() {
  test(
    'a failed browser write does not block clipboard text sent after it',
    () async {
      final relay = _FakeRelay(const [
        WebBrowserCommand(
          sequence: 1,
          frameKind: 'write',
          messageId: 'msg-write-1',
          payload: {
            'kind': 'note_create',
            'title': 'Fake list',
            'body': 'Fake body',
          },
        ),
        WebBrowserCommand(
          sequence: 2,
          frameKind: 'clipboard',
          messageId: 'msg-clip-2',
          payload: {'kind': 'clipboard_push', 'text': 'Fake clip text'},
        ),
      ]);
      final controller = WebSyncController(relayClient: relay);
      WebProposal? seen;
      String? copied;
      controller.onAdminProposal = (session, proposal) async {
        seen = proposal;
        throw StateError('Cannot modify locked private folders.');
      };
      controller.onClipboardPushReceived = (session, text) async {
        copied = text;
      };
      final session = _session();
      controller.addSession(session);
      try {
        await controller.pollCommandsNow();
        expect(seen?.title, 'Fake list');
        expect(relay.notices.single, startsWith('Could not save:'));
        expect(copied, 'Fake clip text');
        expect(relay.clipboardAcks.single.ok, isTrue);
        expect(relay.clipboardAcks.single.chars, 14);
        expect(relay.acks, [2]);
        expect(session.lastBrowserSeq, 2);
      } finally {
        controller.clearAll();
      }
    },
  );

  test('empty clipboard text is reported back instead of copied', () async {
    final relay = _FakeRelay(const [
      WebBrowserCommand(
        sequence: 1,
        frameKind: 'clipboard',
        messageId: 'msg-clip-1',
        payload: {'kind': 'clipboard_push', 'text': ''},
      ),
    ]);
    final controller = WebSyncController(relayClient: relay);
    var called = false;
    controller.onClipboardPushReceived = (session, text) async {
      called = true;
    };
    controller.addSession(_session());
    try {
      await controller.pollCommandsNow();
      expect(called, isFalse);
      expect(relay.clipboardAcks.single.ok, isFalse);
      expect(relay.clipboardAcks.single.message, contains('empty'));
    } finally {
      controller.clearAll();
    }
  });
}
