import 'dart:convert';

/// A public lookup hint for a pending PACT Web request. Parsing this value
/// never approves a browser, creates trust, or authorizes note transfer.
///
/// The caller must pass a trusted origin from app configuration. It must never
/// derive [trustedOrigin] from the scanned QR or pasted URL.
class WebPairingChallenge {
  const WebPairingChallenge._({
    required this.origin,
    required this.sessionId,
    required this.browserKeyDigest,
    required this.nonce,
    required this.expiresAtSeconds,
  });

  static const path = '/connect/v1';
  static const maximumUriLength = 512;
  static const pendingLifetime = Duration(minutes: 2);

  final String origin;
  final String sessionId;
  final String browserKeyDigest;
  final String nonce;
  final int expiresAtSeconds;

  String toUriString() =>
      '$origin$path?sid=$sessionId&bk=$browserKeyDigest&n=$nonce&exp=$expiresAtSeconds';

  static WebPairingChallenge parse(
    String raw, {
    required String trustedOrigin,
    DateTime? now,
    Duration clockSkewTolerance = Duration.zero,
  }) {
    if (raw.isEmpty ||
        raw.length > maximumUriLength ||
        raw != raw.trim() ||
        raw.contains(RegExp(r'[\x00-\x1f\x7f]'))) {
      throw const FormatException('Invalid PACT Web request.');
    }

    final expected = Uri.tryParse(trustedOrigin);
    if (expected == null ||
        expected.scheme != 'https' ||
        expected.host.isEmpty ||
        expected.userInfo.isNotEmpty ||
        expected.path.isNotEmpty ||
        expected.hasQuery ||
        expected.hasFragment ||
        expected.origin != trustedOrigin) {
      throw ArgumentError.value(
        trustedOrigin,
        'trustedOrigin',
        'Provide a fixed canonical HTTPS origin from app configuration.',
      );
    }

    final uri = Uri.tryParse(raw);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.origin != trustedOrigin ||
        uri.userInfo.isNotEmpty ||
        uri.path != path ||
        uri.hasFragment) {
      throw const FormatException('Untrusted PACT Web request.');
    }

    final parameters = uri.queryParametersAll;
    if (parameters.length != 4 ||
        parameters.keys.toSet().difference({
          'sid',
          'bk',
          'n',
          'exp',
        }).isNotEmpty ||
        parameters.values.any((values) => values.length != 1)) {
      throw const FormatException('Malformed PACT Web request.');
    }

    final sessionId = parameters['sid']!.single;
    final browserKeyDigest = parameters['bk']!.single;
    final nonce = parameters['n']!.single;
    final expiryText = parameters['exp']!.single;
    if (!_canonicalBase64Url(sessionId, 16) ||
        !_canonicalBase64Url(browserKeyDigest, 32) ||
        !_canonicalBase64Url(nonce, 16) ||
        !RegExp(r'^[1-9][0-9]{9,10}$').hasMatch(expiryText)) {
      throw const FormatException('Malformed PACT Web request.');
    }

    final expiresAtSeconds = int.parse(expiryText);
    final currentSeconds =
        (now ?? DateTime.now().toUtc()).toUtc().millisecondsSinceEpoch ~/ 1000;
    final skew = clockSkewTolerance.inSeconds;
    final maxSeconds = currentSeconds + pendingLifetime.inSeconds + skew;
    if (expiresAtSeconds <= currentSeconds - skew ||
        expiresAtSeconds > maxSeconds) {
      throw const FormatException('PACT Web request expired or is not active.');
    }

    final challenge = WebPairingChallenge._(
      origin: trustedOrigin,
      sessionId: sessionId,
      browserKeyDigest: browserKeyDigest,
      nonce: nonce,
      expiresAtSeconds: expiresAtSeconds,
    );
    if (raw != challenge.toUriString()) {
      throw const FormatException('PACT Web request is not canonical.');
    }
    return challenge;
  }

  static bool _canonicalBase64Url(String value, int expectedBytes) {
    final expectedLength = (expectedBytes * 8 + 5) ~/ 6;
    if (value.length != expectedLength ||
        !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(value)) {
      return false;
    }
    try {
      final decoded = base64Url.decode(base64Url.normalize(value));
      return decoded.length == expectedBytes &&
          base64UrlEncode(decoded).replaceAll('=', '') == value;
    } on FormatException {
      return false;
    }
  }
}
