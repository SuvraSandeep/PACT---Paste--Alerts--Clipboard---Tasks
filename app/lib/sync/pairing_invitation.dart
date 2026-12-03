import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

import 'trusted_peer_store.dart';
import '../data/local_item_repository.dart';

class PairingInvitationExpiredException implements Exception {
  const PairingInvitationExpiredException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Short-lived, non-sensitive local pairing hint encoded inside the pairing QR
/// or invite code. Never carries note contents, long-term secrets, or accounts.
class PairingInvitation {
  const PairingInvitation({
    required this.version,
    required this.sessionId,
    required this.peerId,
    required this.actorId,
    required this.label,
    required this.addresses,
    required this.noisePort,
    required this.diagnosticPort,
    required this.nonce,
    required this.expiresAtMs,
    this.relationship = PeerRelationship.ownDevice,
  });

  static const int currentVersion = 1;
  static const Duration defaultTtl = Duration(minutes: 10);
  static const String _shortAlphabet = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';

  final int version;
  final String sessionId;
  final String peerId;
  final String actorId;
  final String label;
  final List<String> addresses;
  final int noisePort;
  final int diagnosticPort;
  final String nonce;
  final int expiresAtMs;
  final PeerRelationship relationship;

  /// Deterministic 6-character human pairing PIN (e.g. `K7P4M9`) derived from
  /// the ephemeral [sessionId] for quick nearby confirmation without typing URLs.
  String get shortCode {
    final digest = sha256.convert(utf8.encode(sessionId)).bytes;
    final buf = StringBuffer();
    for (var i = 0; i < 6; i++) {
      buf.write(_shortAlphabet[digest[i] % _shortAlphabet.length]);
    }
    return buf.toString();
  }

  String get formattedShortCode {
    final code = shortCode;
    return '${code.substring(0, 3)}-${code.substring(3, 6)}';
  }

  static String normalizeShortCode(String raw) =>
      raw.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

  bool matchesShortCode(String? candidate) {
    if (candidate == null) return false;
    final clean = normalizeShortCode(candidate);
    return clean.length == 6 && clean == shortCode;
  }

  bool isExpiredAt(DateTime now) =>
      now.toUtc().millisecondsSinceEpoch >= expiresAtMs;

  Duration remainingAt(DateTime now) {
    final diff = expiresAtMs - now.toUtc().millisecondsSinceEpoch;
    return diff <= 0 ? Duration.zero : Duration(milliseconds: diff);
  }

  /// Compact URI encoded into QR matrix or copied into clipboard as manual hint.
  String toUriString() {
    return Uri(
      scheme: 'pact',
      host: 'pair',
      path: '/v$version',
      queryParameters: {
        's': sessionId,
        'p': peerId,
        'a': actorId,
        'l': label,
        'ip': addresses.join(','),
        'np': '$noisePort',
        'dp': '$diagnosticPort',
        'n': nonce,
        'e': '$expiresAtMs',
        if (relationship == PeerRelationship.person) 'r': 'person',
      },
    ).toString();
  }

  static String generateSessionId() {
    final rng = Random.secure();
    final bytes = List<int>.generate(12, (_) => rng.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  static PairingInvitation parse(String raw, {DateTime? now}) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw const FormatException(
        'Paste the pairing code from the other phone.',
      );
    }
    final Uri uri;
    try {
      uri = Uri.parse(trimmed);
    } on FormatException {
      throw const FormatException(
        'That does not look like a PACT pairing code.',
      );
    }
    if (uri.scheme != 'pact' || uri.host != 'pair') {
      throw const FormatException('That is not a PACT pairing code.');
    }
    if (uri.path != '/v1' && uri.path != '/v2') {
      throw const FormatException(
        'Update both PACT apps so pairing versions match.',
      );
    }
    final q = uri.queryParameters;
    final relationship = uri.path == '/v2'
        ? (q['r'] == 'person'
              ? PeerRelationship.person
              : throw const FormatException('Invalid person invitation.'))
        : PeerRelationship.ownDevice;
    final sessionId = q['s'] ?? '';
    final peerId = q['p'] ?? '';
    final actorId = q['a'] ?? '';
    final label = TrustedPeerEndpointHint.sanitizeLabel(q['l'] ?? '');
    final rawIps = (q['ip'] ?? '')
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final noisePort = int.tryParse(q['np'] ?? '') ?? 0;
    final diagPort = int.tryParse(q['dp'] ?? '') ?? 0;
    final nonce = q['n'] ?? '';
    final expiresAtMs = int.tryParse(q['e'] ?? '') ?? 0;

    if (!RegExp(r'^[A-Za-z0-9_-]{8,64}$').hasMatch(sessionId) ||
        !RegExp(r'^[A-Za-z0-9]{30,128}$').hasMatch(peerId) ||
        actorId.isEmpty ||
        actorId.length > 256) {
      throw const FormatException('The pairing code is incomplete or invalid.');
    }
    if (rawIps.isEmpty || rawIps.length > 6) {
      throw const FormatException(
        'No reachable Wi-Fi addresses found inside the pairing code.',
      );
    }
    for (final ip in rawIps) {
      final parsed = InternetAddress.tryParse(ip);
      if (parsed == null || parsed.type != InternetAddressType.IPv4) {
        throw const FormatException('Invalid network address in pairing code.');
      }
    }
    if (noisePort < 1 ||
        noisePort > 65535 ||
        diagPort < 1 ||
        diagPort > 65535 ||
        !RegExp(r'^[0-9]{6}$').hasMatch(nonce) ||
        expiresAtMs <= 0) {
      throw const FormatException('Malformed pairing metadata.');
    }

    final invitation = PairingInvitation(
      version: uri.path == '/v2' ? 2 : currentVersion,
      sessionId: sessionId,
      peerId: peerId,
      actorId: actorId,
      label: label,
      addresses: rawIps,
      noisePort: noisePort,
      diagnosticPort: diagPort,
      nonce: nonce,
      expiresAtMs: expiresAtMs,
      relationship: relationship,
    );
    if (invitation.isExpiredAt(now ?? DateTime.now())) {
      throw const PairingInvitationExpiredException(
        'Pairing code expired. Show a new code on the other phone.',
      );
    }
    return invitation;
  }
}

/// Tracks at most one active pairing invitation on this device and prevents
/// replay after expiration, cancellation, or successful bilateral approval.
class PairingInvitationRegistry {
  PairingInvitation? _active;
  bool _consumed = false;
  final Set<String> _retiredSessions = <String>{};

  PairingInvitation? get active => _consumed ? null : _active;

  PairingInvitation issue({
    required String peerId,
    required String actorId,
    required String label,
    required List<String> addresses,
    required int noisePort,
    required int diagnosticPort,
    required String nonce,
    DateTime? now,
    Duration ttl = PairingInvitation.defaultTtl,
    PeerRelationship relationship = PeerRelationship.ownDevice,
  }) {
    final prev = _active;
    if (prev != null) {
      _retiredSessions.add(prev.sessionId);
    }
    final clock = (now ?? DateTime.now()).toUtc();
    final created = PairingInvitation(
      version: relationship == PeerRelationship.person
          ? 2
          : PairingInvitation.currentVersion,
      sessionId: PairingInvitation.generateSessionId(),
      peerId: peerId,
      actorId: actorId,
      label: TrustedPeerEndpointHint.sanitizeLabel(label),
      addresses: addresses.take(6).toList(growable: false),
      noisePort: noisePort,
      diagnosticPort: diagnosticPort,
      nonce: nonce,
      expiresAtMs: clock.add(ttl).millisecondsSinceEpoch,
      relationship: relationship,
    );
    _active = created;
    _consumed = false;
    return created;
  }

  /// Checks whether an incoming pairing attempt supplies either a matching
  /// active [sessionId] OR the matching 6-character [shortCode] displayed
  /// alongside the QR invitation. Prevents unsolicited LAN pairing popups.
  bool acceptSession(String? sessionId, {String? shortCode, DateTime? now}) {
    final current = _active;
    if (current == null || _consumed) return false;
    if (current.isExpiredAt(now ?? DateTime.now())) {
      cancel();
      return false;
    }
    if (sessionId != null && sessionId.isNotEmpty) {
      if (_retiredSessions.contains(sessionId)) return false;
      return current.sessionId == sessionId;
    }
    if (shortCode != null && shortCode.isNotEmpty) {
      return current.matchesShortCode(shortCode) || current.nonce == shortCode;
    }
    return false;
  }

  /// Consumes the invitation cleanly when bilateral pairing finishes so QR
  /// replay is rejected.
  void markConsumed(String? sessionId) {
    final current = _active;
    if (current == null) return;
    if (sessionId == null || sessionId == current.sessionId) {
      _retiredSessions.add(current.sessionId);
      _consumed = true;
      _active = null;
    }
  }

  void cancel() {
    final current = _active;
    if (current != null) {
      _retiredSessions.add(current.sessionId);
    }
    _active = null;
    _consumed = false;
  }
}
