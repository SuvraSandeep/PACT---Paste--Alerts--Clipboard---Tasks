import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dart_libp2p/config/config.dart' as config;
import 'package:dart_libp2p/core/crypto/ed25519.dart' as ed25519;
import 'package:dart_libp2p/dart_libp2p.dart';
import 'package:dart_libp2p/p2p/security/noise/noise_protocol.dart';
import 'package:dart_libp2p/p2p/transport/connection_manager.dart' as manager;
import 'package:dart_libp2p/p2p/transport/tcp_transport.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../data/local_item_repository.dart';

class PairCandidate {
  const PairCandidate(
    this.peerId,
    this.actorId,
    this.code, {
    this.label,
    this.listenAddresses = const [],
    this.listenPort = NoiseLanNode.port,
    this.sessionId,
    this.relationship = PeerRelationship.ownDevice,
  });
  final String peerId;
  final String actorId;
  final String code;
  final String? label;
  final List<String> listenAddresses;
  final int listenPort;
  final String? sessionId;
  final PeerRelationship relationship;
}

class PeerDisconnectedException implements Exception {
  const PeerDisconnectedException();

  @override
  String toString() => 'The other device disconnected this pairing.';
}

class PeerPairingRejectedException implements Exception {
  const PeerPairingRejectedException();

  @override
  String toString() =>
      'Pairing stopped on the other device. No notes were shared.';
}

class SyncTransferDelta {
  const SyncTransferDelta({required this.received, required this.sent});

  final int received;
  final int sent;
}

class IncomingViewOffer {
  const IncomingViewOffer({
    required this.senderPeerId,
    required this.grantId,
    required this.expiresAt,
  });

  final String senderPeerId;
  final String grantId;
  final DateTime expiresAt;
}

/// Noise encrypts and authenticates the connection. The user must still
/// compare codes and approve the peer before any Inbox data is exposed.
class NoiseLanNode {
  NoiseLanNode._(this.repository, this._seed);

  static const port = 43128;
  static const _pairProtocol = '/pact/pair/1.0.0';
  static const _pairCommitProtocol = '/pact/pair-commit/1.0.0';
  static const _syncProtocol = '/pact/sync/3.0.0';
  static const _verifyProtocol = '/pact/verify/3.0.0';
  static const _photoProtocol = '/pact/photos/1.0.0';
  static const _pingProtocol = '/pact/ping/1.0.0';
  static const _personViewProtocol = '/pact/person-view/1.0.0';
  static const _personViewVerifyProtocol = '/pact/person-view-verify/1.0.0';
  static const _clipboardProtocol = '/pact/clipboard/1.0.0';
  static const _maxFrame = 2200000;
  static const _seedKey = 'pact-noise-seed-v1';

  final LocalItemRepository repository;
  final Uint8List _seed;
  final StreamController<PairCandidate> _pairRequests =
      StreamController.broadcast();
  final StreamController<IncomingViewOffer> _viewOffers =
      StreamController.broadcast();
  final StreamController<void> _viewSaved = StreamController.broadcast();
  final Map<String, Completer<bool>> _pendingViewDecisions = {};
  final Map<String, Future<int>> _activeOutboundSyncs = {};
  final Map<String, Completer<void>> _activeInboundSyncs = {};
  final Set<String> _inFlightOutboundPeers = {};
  final Set<String> _inFlightPhotoPeers = {};
  final Map<String, Completer<void>> _activeInboundPhotos = {};
  final Map<String, bool> _localPairDecisions = {};
  final Map<String, PeerRelationship> _pendingPairRelationships = {};
  final Map<String, Completer<bool>> _pendingRemoteCommitWaiters = {};
  final Map<String, Completer<bool>> _pendingLocalDecisionWaiters = {};

  /// Optional invitation validator enforced when incoming pairing arrives.
  bool Function(
    String? sessionId,
    String? pairCode,
    PeerRelationship relationship,
  )?
  invitationValidator;
  String? localLabel;
  List<String> advertisedAddresses = const [];
  SyncTransferDelta lastTransferDelta = const SyncTransferDelta(
    received: 0,
    sent: 0,
  );
  SyncTransferDelta lastPhotoTransferDelta = const SyncTransferDelta(
    received: 0,
    sent: 0,
  );
  int lastVerifiedPhotoCount = 0;
  Future<String> Function()? clipboardReader;
  Future<void> Function(String text)? clipboardWriter;

  Host? _host;
  int _boundPort = port;

  Stream<PairCandidate> get pairRequests => _pairRequests.stream;
  Stream<IncomingViewOffer> get viewOffers => _viewOffers.stream;
  Stream<void> get viewSaved => _viewSaved.stream;
  bool get isListening => _host != null;
  String get peerId => _requireHost().id.toBase58();
  int get listeningPort {
    final host = _requireHost();
    for (final addr in host.addrs) {
      final raw = addr.valueForProtocol('tcp');
      final parsed = raw == null ? null : int.tryParse(raw);
      if (parsed != null && parsed > 0) return parsed;
    }
    return _boundPort;
  }

  static Future<NoiseLanNode> open(
    LocalItemRepository repository, {
    Uint8List? testSeed,
  }) async {
    if (testSeed != null) {
      if (testSeed.length != 32) throw ArgumentError('Seed must be 32 bytes.');
      return NoiseLanNode._(repository, Uint8List.fromList(testSeed));
    }
    const storage = FlutterSecureStorage();
    final saved = await storage.read(key: _seedKey);
    if (saved != null) {
      final seed = base64Decode(saved);
      if (seed.length != 32) throw StateError('Stored device key is invalid.');
      return NoiseLanNode._(repository, Uint8List.fromList(seed));
    }
    final random = Random.secure();
    final seed = Uint8List.fromList(
      List.generate(32, (_) => random.nextInt(256)),
    );
    await storage.write(key: _seedKey, value: base64Encode(seed));
    return NoiseLanNode._(repository, seed);
  }

  Future<void> start(String address, {int listenPort = port}) async {
    if (_host != null) throw StateError('Secure listener already running.');
    final key = await ed25519.generateEd25519KeyPairFromSeed(_seed);
    final connections = manager.ConnectionManager();
    final host = await config.Libp2p.new_(<config.Option>[
      config.Libp2p.identity(key),
      config.Libp2p.connManager(connections),
      config.Libp2p.transport(TCPTransport(connManager: connections)),
      config.Libp2p.security(await NoiseSecurity.create(key)),
      config.Libp2p.listenAddrs([MultiAddr('/ip4/$address/tcp/$listenPort')]),
    ]);
    try {
      host.setStreamHandler(_pairProtocol, _handlePair);
      host.setStreamHandler(_pairCommitProtocol, _handlePairCommit);
      host.setStreamHandler(_syncProtocol, _handleSync);
      host.setStreamHandler(_photoProtocol, _handlePhotoSync);
      host.setStreamHandler(_verifyProtocol, _handleVerify);
      host.setStreamHandler(_pingProtocol, _handlePing);
      host.setStreamHandler(_personViewProtocol, _handlePersonView);
      host.setStreamHandler(_personViewVerifyProtocol, _handlePersonViewVerify);
      host.setStreamHandler(_clipboardProtocol, _handleClipboard);
      await host.start();
      _host = host;
      _boundPort = listenPort > 0 ? listenPort : port;
    } catch (_) {
      await host.close();
      rethrow;
    }
  }

  /// Ensures this node has a live encrypted listener bound so either peer can
  /// initiate pairing or sync. Safe to call repeatedly.
  Future<void> ensureListening({
    String bindAddress = '0.0.0.0',
    int preferredPort = port,
  }) async {
    if (_host != null) return;
    try {
      await start(bindAddress, listenPort: preferredPort);
    } on SocketException {
      if (preferredPort != 0) {
        await start(bindAddress, listenPort: 0);
      } else {
        rethrow;
      }
    }
  }

  String comparisonCode(String remoteId) {
    final ids = [peerId, remoteId]..sort();
    final hash = sha256.convert(utf8.encode(ids.join('|'))).bytes;
    var value = 0;
    for (final byte in hash.take(8)) {
      value = (value << 8) | byte;
    }
    return (value % 1000000000000).toString().padLeft(12, '0');
  }

  Future<PairCandidate> requestPairing(
    String address,
    String expectedId, {
    int remotePort = port,
    String? sessionId,
    String? pairCode,
    String? senderLabel,
    List<String> senderAddresses = const [],
    PeerRelationship relationship = PeerRelationship.ownDevice,
  }) async {
    final peer = PeerId.decode(expectedId);
    final host = _requireHost();
    await host
        .connect(AddrInfo(peer, [MultiAddr('/ip4/$address/tcp/$remotePort')]))
        .timeout(const Duration(seconds: 6));
    final stream = await host.newStream(peer, [_pairProtocol], Context());
    try {
      final chosenLabel = senderLabel ?? localLabel;
      final chosenAddrs = senderAddresses.isNotEmpty
          ? senderAddresses
          : advertisedAddresses;
      await _write(stream, {
        'version': 1,
        'relationship': relationship.storageValue,
        'actor_id': await repository.localDeviceId(),
        'session_id': ?sessionId,
        'pair_code': ?pairCode,
        if (chosenLabel != null && chosenLabel.isNotEmpty) 'label': chosenLabel,
        if (chosenAddrs.isNotEmpty) 'listen_addrs': chosenAddrs,
        'listen_port': listeningPort,
      });
      final reply = await _read(stream);
      final err = reply['error'];
      if (err == 'invitation_expired') {
        throw const FormatException(
          'Pairing code expired or did not match. Show a fresh code on the other phone.',
        );
      }
      if (err == 'not_accepting_pairs') {
        throw const FormatException(
          'The other phone is not showing a pairing code right now.',
        );
      }
      if (reply['peer_id'] != expectedId) {
        throw StateError('Peer changed identity.');
      }
      if (reply['relationship'] != relationship.storageValue) {
        throw StateError('Pairing relationship did not match.');
      }
      _pendingPairRelationships[expectedId] = relationship;
      final actor = reply['actor_id'];
      if (actor is! String || actor.isEmpty || actor.length > 256) {
        throw const FormatException('Missing peer actor.');
      }
      final remoteLabel = reply['label'] is String
          ? reply['label'] as String
          : null;
      final rawAddrs = reply['listen_addrs'];
      final remoteAddrs = <String>{
        address,
        if (rawAddrs is List) ...rawAddrs.whereType<String>(),
      }.toList();
      final remoteListenPort = reply['listen_port'] is int
          ? reply['listen_port'] as int
          : remotePort;
      return PairCandidate(
        expectedId,
        actor,
        comparisonCode(expectedId),
        label: remoteLabel,
        listenAddresses: remoteAddrs,
        listenPort: remoteListenPort,
        sessionId: sessionId,
        relationship: relationship,
      );
    } finally {
      await stream.close();
    }
  }

  Future<void> _handlePair(P2PStream stream, PeerId remote) async {
    try {
      final message = await _read(stream);
      if (message['version'] != 1) throw const FormatException('Pair version.');
      final sessionId = message['session_id'] as String?;
      final pairCode = message['pair_code'] as String?;
      final relationship = switch (message['relationship']) {
        'own_device' || null => PeerRelationship.ownDevice,
        'person' => PeerRelationship.person,
        _ => throw const FormatException('Invalid pairing relationship.'),
      };
      final validator = invitationValidator;
      if (validator != null && !validator(sessionId, pairCode, relationship)) {
        await _write(stream, {'error': 'invitation_expired'});
        return;
      }
      final actor = message['actor_id'];
      if (actor is! String || actor.isEmpty || actor.length > 256) {
        throw const FormatException('Missing peer actor.');
      }
      final id = remote.toBase58();
      _localPairDecisions.remove(id);
      _pendingPairRelationships[id] = relationship;
      final remoteLabel = message['label'] is String
          ? message['label'] as String
          : null;
      final rawAddrs = message['listen_addrs'];
      final remoteAddrs = rawAddrs is List
          ? rawAddrs.whereType<String>().toList()
          : const <String>[];
      final remoteListenPort = message['listen_port'] is int
          ? message['listen_port'] as int
          : port;
      _pairRequests.add(
        PairCandidate(
          id,
          actor,
          comparisonCode(id),
          label: remoteLabel,
          listenAddresses: remoteAddrs,
          listenPort: remoteListenPort,
          sessionId: sessionId,
          relationship: relationship,
        ),
      );
      await _write(stream, {
        'peer_id': peerId,
        'relationship': relationship.storageValue,
        'actor_id': await repository.localDeviceId(),
        if (localLabel != null && localLabel!.isNotEmpty) 'label': localLabel,
        if (advertisedAddresses.isNotEmpty) 'listen_addrs': advertisedAddresses,
        'listen_port': listeningPort,
      });
    } finally {
      await stream.close();
    }
  }

  /// Sends our approve/reject decision over an authenticated stream and waits up
  /// to [timeout] for the remote peer to mutually approve. Rejections settle
  /// immediately without storing partial trust.
  Future<bool> confirmMutualPairing(
    String address,
    String expectedId, {
    required bool approved,
    int remotePort = port,
    Duration timeout = const Duration(seconds: 25),
    PeerRelationship relationship = PeerRelationship.ownDevice,
  }) async {
    if (_pendingPairRelationships[expectedId] != relationship) {
      throw StateError('Pairing relationship changed before approval.');
    }
    final peer = PeerId.decode(expectedId);
    final host = _requireHost();
    await host
        .connect(AddrInfo(peer, [MultiAddr('/ip4/$address/tcp/$remotePort')]))
        .timeout(const Duration(seconds: 6));
    final stream = await host.newStream(peer, [_pairCommitProtocol], Context());
    try {
      await _write(stream, {
        'approved': approved,
        'relationship': relationship.storageValue,
      });
      if (!approved) return false;
      final reply = await _read(stream).timeout(timeout);
      return reply['paired'] == true;
    } on TimeoutException {
      return false;
    } finally {
      await stream.close();
    }
  }

  /// Records this device's approval or rejection for an incoming pair request
  /// and waits cleanly for the remote device's mutual commit if not yet seen.
  Future<bool> recordLocalPairDecision(
    String remotePeerId, {
    required bool approved,
    Duration timeout = const Duration(seconds: 25),
    PeerRelationship relationship = PeerRelationship.ownDevice,
  }) async {
    if (_pendingPairRelationships[remotePeerId] != relationship) {
      throw StateError('Pairing relationship changed before approval.');
    }
    _localPairDecisions[remotePeerId] = approved;
    final decisionWaiter = _pendingLocalDecisionWaiters.remove(remotePeerId);
    if (decisionWaiter != null && !decisionWaiter.isCompleted) {
      decisionWaiter.complete(approved);
    }
    if (!approved) {
      final commitWaiter = _pendingRemoteCommitWaiters.remove(remotePeerId);
      if (commitWaiter != null && !commitWaiter.isCompleted) {
        commitWaiter.complete(false);
      }
      return false;
    }
    final existing = _pendingRemoteCommitWaiters[remotePeerId];
    if (existing != null) {
      return existing.future.timeout(timeout, onTimeout: () => false);
    }
    final waiter = Completer<bool>();
    _pendingRemoteCommitWaiters[remotePeerId] = waiter;
    try {
      return await waiter.future.timeout(timeout, onTimeout: () => false);
    } finally {
      if (identical(_pendingRemoteCommitWaiters[remotePeerId], waiter)) {
        _pendingRemoteCommitWaiters.remove(remotePeerId);
      }
    }
  }

  Future<void> _handlePairCommit(P2PStream stream, PeerId remote) async {
    final id = remote.toBase58();
    try {
      final msg = await _read(stream);
      final remoteApproved =
          msg['approved'] == true &&
          msg['relationship'] == _pendingPairRelationships[id]?.storageValue;
      if (!remoteApproved) {
        _localPairDecisions[id] = false;
        final waiter = _pendingRemoteCommitWaiters.remove(id);
        if (waiter != null && !waiter.isCompleted) {
          waiter.complete(false);
        }
        await _write(stream, {'paired': false});
        return;
      }

      var localDecision = _localPairDecisions[id];
      if (localDecision == null) {
        final waiter = Completer<bool>();
        _pendingLocalDecisionWaiters[id] = waiter;
        try {
          localDecision = await waiter.future.timeout(
            const Duration(seconds: 25),
            onTimeout: () => false,
          );
        } finally {
          if (identical(_pendingLocalDecisionWaiters[id], waiter)) {
            _pendingLocalDecisionWaiters.remove(id);
          }
        }
      }

      final paired = localDecision == true;
      final commitWaiter = _pendingRemoteCommitWaiters.remove(id);
      if (commitWaiter != null && !commitWaiter.isCompleted) {
        commitWaiter.complete(paired);
      }
      await _write(stream, {'paired': paired});
    } finally {
      await stream.close();
    }
  }

  /// Offers exactly one grant over an authenticated Noise stream. The note
  /// body is sent only after the recipient explicitly accepts this offer.
  Future<bool> sendViewNote(
    String address,
    String expectedId,
    String grantId, {
    int remotePort = port,
  }) async {
    final grant = await repository.activeViewGrantForPerson(
      grantId: grantId,
      personPeerId: expectedId,
    );
    if (grant == null) throw StateError('This view grant is unavailable.');
    final peer = PeerId.decode(expectedId);
    final host = _requireHost();
    await host
        .connect(AddrInfo(peer, [MultiAddr('/ip4/$address/tcp/$remotePort')]))
        .timeout(const Duration(seconds: 6));
    final stream = await host.newStream(peer, [_personViewProtocol], Context());
    try {
      await _write(stream, {
        'grant_id': grant.id,
        'source_item_id': grant.itemId,
        'expires_at': grant.expiresAt.millisecondsSinceEpoch,
      });
      final response = await _read(stream).timeout(const Duration(seconds: 50));
      if (response['accepted'] != true) return false;
      // Recheck after the human approval: an edit, delete, expiry or revoke
      // while waiting must prevent content from leaving this device.
      final currentGrant = await repository.activeViewGrantForPerson(
        grantId: grantId,
        personPeerId: expectedId,
      );
      final note = await repository.viewableNoteForGrant(
        grantId: grantId,
        personPeerId: expectedId,
      );
      if (currentGrant == null ||
          note == null ||
          currentGrant.expiresAt != grant.expiresAt ||
          currentGrant.itemId != grant.itemId) {
        throw StateError('The note or access changed before delivery.');
      }
      await _write(stream, {'grant_id': grant.id, 'body': note.body});
      final receipt = await _read(stream).timeout(const Duration(seconds: 15));
      return receipt['saved'] == true;
    } finally {
      await stream.close();
    }
  }

  void decideIncomingViewOffer(
    IncomingViewOffer offer, {
    required bool accept,
  }) {
    final key = '${offer.senderPeerId}|${offer.grantId}';
    final waiter = _pendingViewDecisions.remove(key);
    if (waiter != null && !waiter.isCompleted) waiter.complete(accept);
  }

  Future<void> _handlePersonView(P2PStream stream, PeerId remote) async {
    final senderId = remote.toBase58();
    String? decisionKey;
    try {
      if (await repository.peerRelationship(senderId) !=
          PeerRelationship.person) {
        await _write(stream, {'accepted': false});
        return;
      }
      final offer = await _read(stream);
      final grantId = offer['grant_id'];
      final sourceItemId = offer['source_item_id'];
      final expiresMs = offer['expires_at'];
      final now = DateTime.now().toUtc();
      if (grantId is! String ||
          grantId.isEmpty ||
          grantId.length > 80 ||
          sourceItemId is! String ||
          sourceItemId.isEmpty ||
          sourceItemId.length > 80 ||
          expiresMs is! int ||
          expiresMs <= now.millisecondsSinceEpoch ||
          expiresMs >
              now
                  .add(LocalItemRepository.maxViewGrantLifetime)
                  .millisecondsSinceEpoch ||
          !_viewOffers.hasListener) {
        await _write(stream, {'accepted': false});
        return;
      }
      decisionKey = '$senderId|$grantId';
      if (_pendingViewDecisions.containsKey(decisionKey)) {
        await _write(stream, {'accepted': false});
        return;
      }
      final offerEvent = IncomingViewOffer(
        senderPeerId: senderId,
        grantId: grantId,
        expiresAt: DateTime.fromMillisecondsSinceEpoch(expiresMs, isUtc: true),
      );
      final waiter = Completer<bool>();
      _pendingViewDecisions[decisionKey] = waiter;
      _viewOffers.add(offerEvent);
      final approved = await waiter.future.timeout(
        const Duration(seconds: 45),
        onTimeout: () => false,
      );
      await _write(stream, {'accepted': approved});
      if (!approved) return;
      final content = await _read(stream).timeout(const Duration(seconds: 15));
      if (content['grant_id'] != grantId || content['body'] is! String) {
        throw const FormatException('Invalid shared note content.');
      }
      await repository.receiveAcceptedViewNote(
        senderPeerId: senderId,
        grantId: grantId,
        sourceItemId: sourceItemId,
        body: content['body'] as String,
        expiresAt: offerEvent.expiresAt,
      );
      _viewSaved.add(null);
      await _write(stream, {'saved': true});
    } catch (_) {
      // Never acknowledge content that was not durably saved.
      try {
        await _write(stream, {'saved': false});
      } catch (_) {}
    } finally {
      if (decisionKey != null) _pendingViewDecisions.remove(decisionKey);
      await stream.close();
    }
  }

  /// A point-in-time check for one accepted copy on an authenticated person
  /// device. A mismatch is not a remote deletion or a permanent guarantee.
  Future<bool> verifyViewNote(
    String address,
    String expectedId,
    String grantId, {
    int remotePort = port,
  }) async {
    final grant = await repository.activeViewGrantForPerson(
      grantId: grantId,
      personPeerId: expectedId,
    );
    final note = await repository.viewableNoteForGrant(
      grantId: grantId,
      personPeerId: expectedId,
    );
    if (grant == null || note == null) {
      throw StateError('This note grant is no longer active.');
    }
    final random = Random.secure();
    final nonce = base64UrlEncode(
      List<int>.generate(24, (_) => random.nextInt(256)),
    );
    final peer = PeerId.decode(expectedId);
    final host = _requireHost();
    await host
        .connect(AddrInfo(peer, [MultiAddr('/ip4/$address/tcp/$remotePort')]))
        .timeout(const Duration(seconds: 6));
    final stream = await host
        .newStream(peer, [_personViewVerifyProtocol], Context())
        .timeout(const Duration(seconds: 6));
    try {
      await _write(stream, {'grant_id': grantId, 'nonce': nonce});
      final answer = await _read(stream).timeout(const Duration(seconds: 15));
      final currentGrant = await repository.activeViewGrantForPerson(
        grantId: grantId,
        personPeerId: expectedId,
      );
      final currentNote = await repository.viewableNoteForGrant(
        grantId: grantId,
        personPeerId: expectedId,
      );
      if (currentGrant == null ||
          currentNote == null ||
          currentNote.body != note.body) {
        throw StateError('The note or access changed during verification.');
      }
      final expected = sha256
          .convert(utf8.encode('$nonce|${note.id}|${note.body}'))
          .toString();
      return answer['present'] == true && answer['digest'] == expected;
    } finally {
      await stream.close();
    }
  }

  Future<void> _handlePersonViewVerify(P2PStream stream, PeerId remote) async {
    try {
      final request = await _read(stream).timeout(const Duration(seconds: 15));
      final grantId = request['grant_id'];
      final nonce = request['nonce'];
      if (grantId is! String ||
          grantId.isEmpty ||
          grantId.length > 80 ||
          nonce is! String ||
          !RegExp(r'^[A-Za-z0-9_-]{32}$').hasMatch(nonce)) {
        await _write(stream, {'present': false});
        return;
      }
      final copy = await repository.receivedViewNoteForSender(
        grantId: grantId,
        senderPeerId: remote.toBase58(),
      );
      if (copy == null) {
        await _write(stream, {'present': false});
        return;
      }
      final digest = sha256
          .convert(utf8.encode('$nonce|${copy.sourceItemId}|${copy.body}'))
          .toString();
      await _write(stream, {'present': true, 'digest': digest});
    } catch (_) {
      try {
        await _write(stream, {'present': false});
      } catch (_) {}
    } finally {
      await stream.close();
    }
  }

  Future<bool> pingPeer(
    String address,
    String expectedId, {
    int remotePort = port,
    Duration timeout = const Duration(seconds: 3),
    PeerRelationship relationship = PeerRelationship.ownDevice,
  }) async {
    try {
      if (await repository.peerRelationship(expectedId) != relationship) {
        return false;
      }
      final peer = PeerId.decode(expectedId);
      final host = _requireHost();
      await host
          .connect(AddrInfo(peer, [MultiAddr('/ip4/$address/tcp/$remotePort')]))
          .timeout(timeout);
      final stream = await host
          .newStream(peer, [_pingProtocol], Context())
          .timeout(timeout);
      try {
        await _write(stream, {'ping': 1});
        final reply = await _read(stream).timeout(timeout);
        if (reply['error'] == 'peer_disconnected') {
          throw const PeerDisconnectedException();
        }
        return reply['ok'] == true;
      } finally {
        await stream.close();
      }
    } on PeerDisconnectedException {
      rethrow;
    } catch (_) {
      return false;
    }
  }

  Future<void> _handlePing(P2PStream stream, PeerId remote) async {
    try {
      final id = remote.toBase58();
      if (await repository.peerRelationship(id) == null) {
        await _write(stream, {'error': 'peer_disconnected'});
        return;
      }
      await _read(stream);
      await _write(stream, {'ok': true});
    } finally {
      await stream.close();
    }
  }

  Future<int> syncOnce(
    String address,
    String expectedId, {
    int remotePort = port,
  }) {
    final existing = _activeOutboundSyncs[expectedId];
    if (existing != null) return existing;
    late final Future<int> tracked;
    tracked = () async {
      try {
        final received = await _runSyncOnce(
          address,
          expectedId,
          remotePort: remotePort,
        );
        await _runPhotoSyncOnce(address, expectedId, remotePort: remotePort);
        return received;
      } finally {
        if (identical(_activeOutboundSyncs[expectedId], tracked)) {
          _activeOutboundSyncs.remove(expectedId);
        }
      }
    }();
    _activeOutboundSyncs[expectedId] = tracked;
    return tracked;
  }

  Future<int> _runSyncOnce(
    String address,
    String expectedId, {
    int remotePort = port,
  }) async {
    final actor = await repository.personalSyncActorId(expectedId);
    if (actor == null) {
      throw StateError('Confirm pairing on this device first.');
    }
    _inFlightOutboundPeers.add(expectedId);
    try {
      final peer = PeerId.decode(expectedId);
      final host = _requireHost();
      await host
          .connect(AddrInfo(peer, [MultiAddr('/ip4/$address/tcp/$remotePort')]))
          .timeout(const Duration(seconds: 6));
      final stream = await host.newStream(peer, [_syncProtocol], Context());
      try {
        var receivedTotal = 0;
        var sentTotal = 0;
        for (var round = 0; round < 10000; round++) {
          final before = await repository.receivedSequence(actor);
          await _write(stream, {'version': 3, 'received': before});
          final reply = await _read(stream);
          if (reply['error'] == 'peer_disconnected') {
            throw const PeerDisconnectedException();
          }
          if (reply['status'] == 'yield_to_initiator') {
            final inbound = _activeInboundSyncs[expectedId];
            if (inbound != null) {
              await inbound.future.timeout(
                const Duration(seconds: 15),
                onTimeout: () {},
              );
            }
            return receivedTotal;
          }
          final incoming = _changes(reply['changes'], actor);
          final received = await repository.applyAuthenticatedChanges(
            actor,
            incoming,
          );
          final knownAck = await repository.acknowledgedLocalSequence(actor);
          final outgoing = await repository.localChangesAfter(
            min(knownAck, _sequence(reply['received'])),
          );
          await _write(stream, {
            'changes': outgoing.map(_wire).toList(),
            'received': received,
          });
          final ack = await _read(stream);
          final ackSequence = _sequence(ack['received']);
          if (ackSequence >
              (outgoing.isEmpty ? knownAck : outgoing.last.sequence)) {
            throw const FormatException(
              'Peer acknowledged an unsent operation.',
            );
          }
          await repository.recordAuthenticatedAcknowledgment(
            actor,
            ackSequence,
          );
          receivedTotal += received - before;
          sentTotal += outgoing.length;
          if (incoming.isEmpty && outgoing.isEmpty) {
            lastTransferDelta = SyncTransferDelta(
              received: receivedTotal,
              sent: sentTotal,
            );
            return receivedTotal;
          }
        }
        throw StateError(
          'Sync has too many rounds. Retry after reviewing the library.',
        );
      } finally {
        await stream.close();
      }
    } finally {
      _inFlightOutboundPeers.remove(expectedId);
    }
  }

  Future<void> _handleSync(P2PStream stream, PeerId remote) async {
    final id = remote.toBase58();
    Completer<void>? tracker;
    try {
      final actor = await repository.personalSyncActorId(id);
      if (actor == null) {
        await _write(stream, {'error': 'peer_disconnected'});
        return;
      }
      if (_inFlightOutboundPeers.contains(id) && peerId.compareTo(id) < 0) {
        // Deterministic simultaneous-sync arbitration: lower PeerId keeps outbound.
        await _write(stream, {'status': 'yield_to_initiator'});
        return;
      }
      tracker = Completer<void>();
      _activeInboundSyncs[id] = tracker;
      var receivedTotal = 0;
      var sentTotal = 0;
      for (var round = 0; round < 10000; round++) {
        final request = await _read(stream);
        if (request['version'] != 3) {
          throw const FormatException(
            'Update both PACT apps to sync folders and topics.',
          );
        }
        final knownAck = await repository.acknowledgedLocalSequence(actor);
        final before = await repository.receivedSequence(actor);
        final outgoing = await repository.localChangesAfter(
          min(knownAck, _sequence(request['received'])),
        );
        await _write(stream, {
          'changes': outgoing.map(_wire).toList(),
          'received': before,
        });
        final reply = await _read(stream);
        final incoming = _changes(reply['changes'], actor);
        final received = await repository.applyAuthenticatedChanges(
          actor,
          incoming,
        );
        final ackSequence = _sequence(reply['received']);
        if (ackSequence >
            (outgoing.isEmpty ? knownAck : outgoing.last.sequence)) {
          throw const FormatException('Peer acknowledged an unsent operation.');
        }
        await repository.recordAuthenticatedAcknowledgment(actor, ackSequence);
        await _write(stream, {'received': received});
        receivedTotal += received - before;
        sentTotal += outgoing.length;
        if (incoming.isEmpty && outgoing.isEmpty) {
          lastTransferDelta = SyncTransferDelta(
            received: receivedTotal,
            sent: sentTotal,
          );
          return;
        }
      }
      throw StateError(
        'Sync has too many rounds. Retry after reviewing the library.',
      );
    } finally {
      if (tracker != null && !tracker.isCompleted) {
        tracker.complete();
      }
      if (identical(_activeInboundSyncs[id], tracker)) {
        _activeInboundSyncs.remove(id);
      }
      await stream.close();
    }
  }

  /// True after the last photo sync with a peer whose manifest has no photo
  /// versions, meaning that device runs an older PACT build.
  bool lastPeerNeedsUpdate = false;

  static bool _lacksVersions(Object? raw) =>
      raw is List &&
      raw.any((entry) => entry is Map && !entry.containsKey('updated_at'));

  static List<Map<String, Object?>> _photoEntries(Object? raw) {
    if (raw is! List || raw.length > LocalItemRepository.maxPhotoRecords) {
      throw const FormatException('Invalid photo inventory.');
    }
    final entries = raw
        .map(LocalItemRepository.validatePhotoManifestEntry)
        .toList();
    if (entries.map((entry) => entry['id']).toSet().length != entries.length) {
      throw const FormatException('Duplicate photo ID.');
    }
    return entries;
  }

  Future<List<String>> _missingPhotos(List<Map<String, Object?>> remote) async {
    final missing = <String>[];
    for (final entry in remote) {
      final id = entry['id'] as String;
      if (entry['deleted_at'] != null) {
        await repository.applyRemotePhotoTombstone(entry);
      } else if (await repository.isPhotoTombstoned(id)) {
        continue;
      } else if (!await repository.hasVerifiedPhoto(
        id,
        entry['sha256_hex'] as String,
      )) {
        missing.add(id);
      } else {
        // The photo is already here; copy newer folder/topic changes.
        await repository.applyRemotePhotoMetadata(entry);
      }
    }
    return missing;
  }

  static List<String> _photoIds(
    Object? raw,
    List<Map<String, Object?>> available,
  ) {
    if (raw is! List ||
        raw.length > LocalItemRepository.maxPhotoRecords ||
        raw.any((id) => id is! String)) {
      throw const FormatException('Invalid photo request.');
    }
    final ids = List<String>.from(raw);
    final source = {
      for (final entry in available)
        if (entry['deleted_at'] == null) entry['id'] as String,
    };
    if (ids.toSet().length != ids.length ||
        ids.any((id) => !source.contains(id))) {
      throw const FormatException('Unknown photo request.');
    }
    return ids;
  }

  Future<void> _sendPhoto(P2PStream stream, Map<String, Object?> entry) async {
    final id = entry['id'] as String;
    if (!await repository.hasVerifiedPhoto(id, entry['sha256_hex'] as String)) {
      throw StateError('A local photo is missing or damaged.');
    }
    await _write(stream, {'photo': entry});
    await for (final chunk
        in repository.photoFileForSync(id).openRead(0, null)) {
      // Small frames keep a large photo out of memory on both devices.
      for (var offset = 0; offset < chunk.length; offset += 64 * 1024) {
        final end = min(offset + 64 * 1024, chunk.length);
        await _write(stream, {
          'chunk': base64Encode(chunk.sublist(offset, end)),
        });
      }
    }
    await _write(stream, {'end': id});
    final ack = await _read(stream);
    if (ack['saved'] != id) throw StateError('Peer did not save the photo.');
  }

  Future<void> _receivePhoto(
    P2PStream stream,
    Map<String, Object?> expected,
  ) async {
    final start = await _read(stream);
    final entry = LocalItemRepository.validatePhotoManifestEntry(
      start['photo'],
    );
    if (jsonEncode(entry) != jsonEncode(expected)) {
      throw const FormatException('Unexpected photo metadata.');
    }
    Stream<List<int>> chunks() async* {
      var received = 0;
      while (true) {
        final frame = await _read(stream);
        if (frame['end'] == expected['id']) return;
        final encoded = frame['chunk'];
        if (encoded is! String || encoded.length > 90000) {
          throw const FormatException('Invalid photo chunk.');
        }
        final bytes = base64Decode(encoded);
        if (bytes.isEmpty || bytes.length > 64 * 1024) {
          throw const FormatException('Invalid photo chunk.');
        }
        received += bytes.length;
        if (received > LocalItemRepository.maxPhotoBytes) {
          throw const FormatException('Photo exceeds size limit.');
        }
        yield bytes;
      }
    }

    await repository.receivePhoto(expected, chunks());
    await _write(stream, {'saved': expected['id']});
  }

  Future<void> _runPhotoSyncOnce(
    String address,
    String expectedId, {
    int remotePort = port,
  }) async {
    if (await repository.personalSyncActorId(expectedId) == null) {
      throw StateError('Confirm pairing on this device first.');
    }
    _inFlightPhotoPeers.add(expectedId);
    try {
      final peer = PeerId.decode(expectedId);
      final host = _requireHost();
      await host
          .connect(AddrInfo(peer, [MultiAddr('/ip4/$address/tcp/$remotePort')]))
          .timeout(const Duration(seconds: 6));
      final stream = await host.newStream(peer, [_photoProtocol], Context());
      try {
        final own = await repository.photoManifest();
        await _write(stream, {'version': 1, 'manifest': own});
        final response = await _read(stream);
        if (response['error'] == 'peer_disconnected') {
          throw const PeerDisconnectedException();
        }
        if (response['status'] == 'yield_to_initiator') {
          final inbound = _activeInboundPhotos[expectedId];
          if (inbound != null) {
            await inbound.future.timeout(const Duration(seconds: 60));
          }
          return;
        }
        lastPeerNeedsUpdate = _lacksVersions(response['manifest']);
        final remote = _photoEntries(response['manifest']);
        final need = await _missingPhotos(remote);
        await _write(stream, {'need': need});
        final remoteById = {
          for (final entry in remote) entry['id'] as String: entry,
        };
        for (final id in need) {
          await _receivePhoto(stream, remoteById[id]!);
        }
        final request = await _read(stream);
        final requested = _photoIds(request['need'], own);
        final ownById = {for (final entry in own) entry['id'] as String: entry};
        for (final id in requested) {
          await _sendPhoto(stream, ownById[id]!);
        }
        await _write(stream, {'done': true});
        if ((await _read(stream))['done'] != true) {
          throw const FormatException('Photo sync incomplete.');
        }
        lastPhotoTransferDelta = SyncTransferDelta(
          received: need.length,
          sent: requested.length,
        );
      } finally {
        await stream.close();
      }
    } finally {
      _inFlightPhotoPeers.remove(expectedId);
    }
  }

  Future<void> _handlePhotoSync(P2PStream stream, PeerId remote) async {
    final id = remote.toBase58();
    Completer<void>? tracker;
    try {
      if (await repository.personalSyncActorId(id) == null) {
        await _write(stream, {'error': 'peer_disconnected'});
        return;
      }
      if (_inFlightPhotoPeers.contains(id) && peerId.compareTo(id) < 0) {
        await _write(stream, {'status': 'yield_to_initiator'});
        return;
      }
      tracker = Completer<void>();
      _activeInboundPhotos[id] = tracker;
      final request = await _read(stream);
      if (request['version'] != 1) {
        throw const FormatException('Update both PACT apps to sync photos.');
      }
      lastPeerNeedsUpdate = _lacksVersions(request['manifest']);
      final remote = _photoEntries(request['manifest']);
      final need = await _missingPhotos(remote);
      final own = await repository.photoManifest();
      await _write(stream, {'manifest': own});
      final wanted = await _read(stream);
      final requested = _photoIds(wanted['need'], own);
      final ownById = {for (final entry in own) entry['id'] as String: entry};
      for (final photoId in requested) {
        await _sendPhoto(stream, ownById[photoId]!);
      }
      await _write(stream, {'need': need});
      final remoteById = {
        for (final entry in remote) entry['id'] as String: entry,
      };
      for (final photoId in need) {
        await _receivePhoto(stream, remoteById[photoId]!);
      }
      if ((await _read(stream))['done'] != true) {
        throw const FormatException('Photo sync incomplete.');
      }
      await _write(stream, {'done': true});
      lastPhotoTransferDelta = SyncTransferDelta(
        received: need.length,
        sent: requested.length,
      );
    } finally {
      if (tracker != null && !tracker.isCompleted) tracker.complete();
      if (identical(_activeInboundPhotos[id], tracker)) {
        _activeInboundPhotos.remove(id);
      }
      await stream.close();
    }
  }

  /// Confirms that both peers have the same complete text-note state after
  /// journal exchange. A mismatch is reported, never displayed as success.
  Future<int> verifyTextInventory(
    String address,
    String expectedId, {
    int remotePort = port,
  }) async {
    if (await repository.personalSyncActorId(expectedId) == null) {
      throw StateError('Confirm pairing on this device first.');
    }
    final peer = PeerId.decode(expectedId);
    final host = _requireHost();
    await host.connect(
      AddrInfo(peer, [MultiAddr('/ip4/$address/tcp/$remotePort')]),
    );
    final stream = await host.newStream(peer, [_verifyProtocol], Context());
    try {
      await _write(stream, {'version': 3});
      final remote = await _read(stream);
      final local = await repository.textInventory();
      final localPhotos = await repository.photoInventory();
      if (remote['count'] != local.count ||
          remote['active_count'] != local.activeCount ||
          remote['digest'] != local.digest ||
          remote['photo_count'] != localPhotos.count ||
          remote['photo_digest'] != localPhotos.digest) {
        throw StateError(
          lastPeerNeedsUpdate
              ? 'The other device runs an older PACT version, so photo folder and name changes cannot match yet. Update both devices to the same version, then sync again.'
              : 'Notes or photos differ between devices. Retry sync.',
        );
      }
      await _write(stream, {
        'version': 3,
        'digest': local.digest,
        'photo_digest': localPhotos.digest,
      });
      final confirmation = await _read(stream);
      if (confirmation['verified'] != true) {
        throw StateError('Peer could not confirm inventory. Retry sync.');
      }
      await repository.recordVerifiedPeerSnapshot(expectedId, local.digest);
      lastVerifiedPhotoCount = localPhotos.count;
      return local.activeCount;
    } finally {
      await stream.close();
    }
  }

  Future<String> pullClipboard(
    String address,
    String expectedId, {
    int remotePort = port,
  }) async {
    if (await repository.personalSyncActorId(expectedId) == null) {
      throw StateError('Confirm pairing on this device first.');
    }
    final peer = PeerId.decode(expectedId);
    final host = _requireHost();
    await host
        .connect(AddrInfo(peer, [MultiAddr('/ip4/$address/tcp/$remotePort')]))
        .timeout(const Duration(seconds: 6));
    final stream = await host
        .newStream(peer, [_clipboardProtocol], Context())
        .timeout(const Duration(seconds: 6));
    try {
      await _write(stream, {'action': 'pull'});
      final reply = await _read(stream).timeout(const Duration(seconds: 6));
      if (reply['ok'] != true) {
        throw StateError(
          reply['error'] as String? ??
              'Clipboard sharing is turned off on that device.',
        );
      }
      return reply['text'] as String? ?? '';
    } finally {
      await stream.close();
    }
  }

  Future<void> pushClipboard(
    String address,
    String expectedId,
    String text, {
    int remotePort = port,
  }) async {
    if (await repository.personalSyncActorId(expectedId) == null) {
      throw StateError('Confirm pairing on this device first.');
    }
    final peer = PeerId.decode(expectedId);
    final host = _requireHost();
    await host
        .connect(AddrInfo(peer, [MultiAddr('/ip4/$address/tcp/$remotePort')]))
        .timeout(const Duration(seconds: 6));
    final stream = await host
        .newStream(peer, [_clipboardProtocol], Context())
        .timeout(const Duration(seconds: 6));
    try {
      await _write(stream, {'action': 'push', 'text': text});
      final reply = await _read(stream).timeout(const Duration(seconds: 6));
      if (reply['ok'] != true) {
        throw StateError(
          reply['error'] as String? ??
              'Clipboard sharing is turned off on that device.',
        );
      }
    } finally {
      await stream.close();
    }
  }

  Future<void> _handleClipboard(P2PStream stream, PeerId remote) async {
    try {
      final id = remote.toBase58();
      if (await repository.personalSyncActorId(id) == null) {
        await _write(stream, {'ok': false, 'error': 'Untrusted peer.'});
        return;
      }
      if (!await repository.isPeerClipboardAllowed(id)) {
        await _write(stream, {
          'ok': false,
          'allowed': false,
          'error': 'Clipboard sharing is turned off on this device.',
        });
        return;
      }
      final request = await _read(stream);
      final action = request['action'];
      if (action == 'pull') {
        final text = clipboardReader != null ? await clipboardReader!() : '';
        await _write(stream, {'ok': true, 'allowed': true, 'text': text});
      } else if (action == 'push') {
        final text = request['text'] as String? ?? '';
        if (clipboardWriter != null) {
          await clipboardWriter!(text);
        }
        await _write(stream, {'ok': true, 'allowed': true});
      } else {
        await _write(stream, {'ok': false, 'error': 'Unknown action.'});
      }
    } finally {
      await stream.close();
    }
  }

  Future<void> _handleVerify(P2PStream stream, PeerId remote) async {
    try {
      if (await repository.personalSyncActorId(remote.toBase58()) == null) {
        throw StateError('Untrusted peer.');
      }
      final request = await _read(stream);
      if (request['version'] != 3) {
        throw const FormatException(
          'Update both PACT apps to view peer notes.',
        );
      }
      final inventory = await repository.textInventory();
      final photos = await repository.photoInventory();
      await _write(stream, {
        'count': inventory.count,
        'active_count': inventory.activeCount,
        'digest': inventory.digest,
        'photo_count': photos.count,
        'photo_digest': photos.digest,
      });
      final confirmation = await _read(stream);
      if (confirmation['version'] != 3 ||
          confirmation['digest'] != inventory.digest ||
          confirmation['photo_digest'] != photos.digest) {
        throw const FormatException('Inventory confirmation mismatch.');
      }
      await repository.recordVerifiedPeerSnapshot(
        remote.toBase58(),
        inventory.digest,
      );
      await _write(stream, {'verified': true});
    } finally {
      await stream.close();
    }
  }

  static int _sequence(Object? value) {
    if (value is! int || value < 0) {
      throw const FormatException('Invalid cursor.');
    }
    return value;
  }

  static Map<String, Object?> _wire(LocalChange change) => {
    'actor_id': change.actorId,
    'actor_seq': change.sequence,
    'entity_id': change.itemId,
    'action': change.action,
    // Older v3 journals retained note text in deletion snapshots. Never send
    // that text: the recovery copy is local-only, including after upgrade.
    'snapshot': change.action == 'delete'
        ? <String, Object?>{...change.snapshot, 'body': ''}
        : change.snapshot,
  };

  static List<LocalChange> _changes(Object? value, String actor) {
    if (value is! List || value.length > 100) {
      throw const FormatException('Invalid change batch.');
    }
    return [for (final entry in value) _change(entry, actor)];
  }

  static LocalChange _change(Object? entry, String actor) {
    if (entry is! Map<String, dynamic> ||
        entry['actor_id'] != actor ||
        entry['actor_seq'] is! int ||
        entry['entity_id'] is! String ||
        entry['action'] is! String ||
        entry['snapshot'] is! Map<String, dynamic>) {
      throw const FormatException('Invalid change.');
    }
    return LocalChange(
      actorId: actor,
      sequence: entry['actor_seq'] as int,
      itemId: entry['entity_id'] as String,
      action: entry['action'] as String,
      snapshot: Map<String, Object?>.from(entry['snapshot'] as Map),
    );
  }

  static Future<void> _write(
    P2PStream stream,
    Map<String, Object?> body,
  ) async {
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode(body)));
    if (bytes.length > _maxFrame) {
      throw const FormatException('Frame too large.');
    }
    final header = ByteData(4)..setUint32(0, bytes.length);
    await stream.write(
      Uint8List.fromList([...header.buffer.asUint8List(), ...bytes]),
    );
  }

  static Future<Map<String, dynamic>> _read(P2PStream stream) async {
    final header = await _exact(stream, 4);
    final length = ByteData.sublistView(header).getUint32(0);
    if (length == 0 || length > _maxFrame) {
      throw const FormatException('Frame length.');
    }
    final value = jsonDecode(utf8.decode(await _exact(stream, length)));
    if (value is! Map<String, dynamic>) {
      throw const FormatException('Frame body.');
    }
    return value;
  }

  static Future<Uint8List> _exact(P2PStream stream, int count) async {
    final result = BytesBuilder(copy: false);
    while (result.length < count) {
      final part = await stream
          .read(count - result.length)
          .timeout(const Duration(seconds: 10));
      if (part.isEmpty) throw const FormatException('Truncated frame.');
      result.add(part);
    }
    return result.takeBytes();
  }

  Host _requireHost() {
    final host = _host;
    if (host == null) throw StateError('Secure listener has not started.');
    return host;
  }

  Future<void> close() async {
    await stopListening();
    await _pairRequests.close();
    await _viewOffers.close();
    await _viewSaved.close();
  }

  Future<void> stopListening() async {
    final host = _host;
    _host = null;
    await host?.close();
    _pendingPairRelationships.clear();
    _localPairDecisions.clear();
    for (final waiter in _pendingViewDecisions.values) {
      if (!waiter.isCompleted) waiter.complete(false);
    }
    _pendingViewDecisions.clear();
  }
}
