import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pact/sync/web_pairing_challenge.dart';

const origin = 'https://web.pact.test';
final now = DateTime.utc(2026, 12, 5, 12);

String encodedBytes(int count, int byte) =>
    base64UrlEncode(List<int>.filled(count, byte)).replaceAll('=', '');

String request({
  String? host,
  String? sid,
  String? keyDigest,
  String? nonce,
  int? expiry,
}) =>
    '${host ?? origin}/connect/v1?sid=${sid ?? encodedBytes(16, 1)}'
    '&bk=${keyDigest ?? encodedBytes(32, 2)}'
    '&n=${nonce ?? encodedBytes(16, 3)}'
    '&exp=${expiry ?? now.millisecondsSinceEpoch ~/ 1000 + 120}';

void main() {
  test('accepts only the exact pinned origin and canonical request', () {
    final raw = request();
    final parsed = WebPairingChallenge.parse(
      raw,
      trustedOrigin: origin,
      now: now,
    );
    expect(parsed.toUriString(), raw);
    expect(parsed.origin, origin);
    expect(parsed.sessionId, encodedBytes(16, 1));
    expect(parsed.browserKeyDigest, encodedBytes(32, 2));
    expect(parsed.nonce, encodedBytes(16, 3));
  });

  test('rejects lookalike origins and untrusted configuration', () {
    for (final candidate in [
      request(host: 'http://web.pact.test'),
      request(host: 'https://web.pact.test.evil.example'),
      request(host: 'https://evil.example@web.pact.test'),
      request(host: 'https://web.pact.test:444'),
      request(host: 'https://WEB.pact.test'),
    ]) {
      expect(
        () => WebPairingChallenge.parse(
          candidate,
          trustedOrigin: origin,
          now: now,
        ),
        throwsFormatException,
        reason: candidate,
      );
    }
    expect(
      () => WebPairingChallenge.parse(
        request(),
        trustedOrigin: 'https://web.pact.test/other',
        now: now,
      ),
      throwsArgumentError,
    );
  });

  test('rejects duplicate, unknown, encoded, and malformed fields', () {
    final good = request();
    for (final candidate in [
      '$good&sid=${encodedBytes(16, 4)}',
      '$good&scope=all',
      '$good#fragment',
      '$good\n',
      good.replaceFirst('sid=', 'sid=%'),
      good.replaceFirst('sid=', 'sid=short'),
      good.replaceFirst('bk=', 'bk=${encodedBytes(16, 1)}'),
      good.replaceFirst('n=', 'n=${encodedBytes(16, 5)}='),
      good.replaceFirst('sid=', 'SID='),
      good.replaceFirst('/connect/v1', '/connect/v2'),
      ' ' * 513,
    ]) {
      expect(
        () => WebPairingChallenge.parse(
          candidate,
          trustedOrigin: origin,
          now: now,
        ),
        throwsFormatException,
        reason: candidate,
      );
    }
  });

  test('rejects expired and overlong pending leases at the boundary', () {
    final seconds = now.millisecondsSinceEpoch ~/ 1000;
    for (final candidate in [
      request(expiry: seconds),
      request(expiry: seconds - 1),
      request(expiry: seconds + 121),
    ]) {
      expect(
        () => WebPairingChallenge.parse(
          candidate,
          trustedOrigin: origin,
          now: now,
        ),
        throwsFormatException,
      );
    }
    expect(
      WebPairingChallenge.parse(
        request(expiry: seconds + 1),
        trustedOrigin: origin,
        now: now,
      ).expiresAtSeconds,
      seconds + 1,
    );
  });
}
