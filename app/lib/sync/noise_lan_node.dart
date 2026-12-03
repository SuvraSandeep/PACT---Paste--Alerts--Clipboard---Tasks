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
  });
  final String peerId;
  final String actorId;
  final String code;
  final String? label;
  final List<String> listenAddresses;
  final int listenPort;
  final String? sessionId;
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

/// Noise encrypts and authenticates the connection. The user must still
/// compare codes and approve the peer before any Inbox data is exposed.
class NoiseLanNode {
  NoiseLanNode._(this.repository, this._seed);

  static const port = 43128;
  static const _pairProtocol = '/pact/pair/1.0.0';
  static const _pairCommitProtocol = '/pact/pair-commit/1.0.0';
  static const _syncProtocol = '/pact/sync/1.0.0';
  static const _verifyProtocol = '/pact/verify/1.0.0';
  static const _pingProtocol = '/pact/ping/1.0.0';
  static const _maxFrame = 2200000;
  static const _seedKey = 'pact-noise-seed-v1';

  final LocalItemRepository repository;
  final Uint8List _seed;
  final StreamController<PairCandidate> _pairRequests =
      StreamController.broadcast();
  final Map<String, Future<int>> _activeOutboundSyncs = {};
  final Map<String, Completer<void>> _activeInboundSyncs = {};
  final Set<String> _inFlightOutboundPeers = {};
  final Map<String, bool> _localPairDecisions = {};
  final Map<String, Completer<bool>> _pendingRemoteCommitWaiters = {};
  final Map<String, Completer<bool>> _pendingLocalDecisionWaiters = {};

  /// Optional invitation validator enforced when incoming pairing arrives.
  bool Function(String? sessionId, String? pairCode)? invitationValidator;
  String? localLabel;
  List<String> advertisedAddresses = const [];
  SyncTransferDelta lastTransferDelta = const SyncTransferDelta(
    received: 0,
    sent: 0,
  );

  Host? _host;
  int _boundPort = port;

  Stream<PairCandidate> get pairRequests => _pairRequests.stream;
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
      host.setStreamHandler(_verifyProtocol, _handleVerify);
      host.setStreamHandler(_pingProtocol, _handlePing);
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
      final validator = invitationValidator;
      if (validator != null && !validator(sessionId, pairCode)) {
        await _write(stream, {'error': 'invitation_expired'});
        return;
      }
      final actor = message['actor_id'];
      if (actor is! String || actor.isEmpty || actor.length > 256) {
        throw const FormatException('Missing peer actor.');
      }
      final id = remote.toBase58();
      _localPairDecisions.remove(id);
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
        ),
      );
      await _write(stream, {
        'peer_id': peerId,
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
  }) async {
    final peer = PeerId.decode(expectedId);
    final host = _requireHost();
    await host
        .connect(AddrInfo(peer, [MultiAddr('/ip4/$address/tcp/$remotePort')]))
        .timeout(const Duration(seconds: 6));
    final stream = await host.newStream(peer, [_pairCommitProtocol], Context());
    try {
      await _write(stream, {'approved': approved});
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
  }) async {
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
      final remoteApproved = msg['approved'] == true;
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

  Future<bool> pingPeer(
    String address,
    String expectedId, {
    int remotePort = port,
    Duration timeout = const Duration(seconds: 3),
  }) async {
    try {
      if (await repository.trustedActorId(expectedId) == null) return false;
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
      if (await repository.trustedActorId(id) == null) {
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
        return await _runSyncOnce(address, expectedId, remotePort: remotePort);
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
    final actor = await repository.trustedActorId(expectedId);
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
        final before = await repository.receivedSequence(actor);
        await _write(stream, {'version': 1, 'received': before});
        final reply = await _read(stream);
        if (reply['error'] == 'peer_disconnected') {
          throw const PeerDisconnectedException();
        }
        if (reply['status'] == 'yield_to_initiator') {
          // The peer holds deterministic tie-break priority for simultaneous sync.
          // Wait for its inbound sync on this node to complete cleanly.
          final inbound = _activeInboundSyncs[expectedId];
          if (inbound != null) {
            await inbound.future.timeout(
              const Duration(seconds: 15),
              onTimeout: () {},
            );
          }
          return 0;
        }
        final received = await repository.applyAuthenticatedChanges(
          actor,
          _changes(reply['changes'], actor),
        );
        final knownAck = await repository.acknowledgedLocalSequence(actor);
        final claimedCursor = _sequence(reply['received']);
        final outgoing = await repository.localChangesAfter(
          min(knownAck, claimedCursor),
        );
        await _write(stream, {
          'changes': outgoing.map(_wire).toList(),
          'received': received,
        });
        final ack = await _read(stream);
        final ackSequence = _sequence(ack['received']);
        if (ackSequence >
            (outgoing.isEmpty ? knownAck : outgoing.last.sequence)) {
          throw const FormatException('Peer acknowledged an unsent operation.');
        }
        await repository.recordAuthenticatedAcknowledgment(actor, ackSequence);
        final delta = received - before;
        lastTransferDelta = SyncTransferDelta(
          received: delta,
          sent: outgoing.length,
        );
        return delta;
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
      final actor = await repository.trustedActorId(id);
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
      final request = await _read(stream);
      if (request['version'] != 1) throw const FormatException('Sync version.');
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
      final received = await repository.applyAuthenticatedChanges(
        actor,
        _changes(reply['changes'], actor),
      );
      final ackSequence = _sequence(reply['received']);
      if (ackSequence >
          (outgoing.isEmpty ? knownAck : outgoing.last.sequence)) {
        throw const FormatException('Peer acknowledged an unsent operation.');
      }
      await repository.recordAuthenticatedAcknowledgment(actor, ackSequence);
      await _write(stream, {'received': received});
      lastTransferDelta = SyncTransferDelta(
        received: received - before,
        sent: outgoing.length,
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

  /// Confirms that both peers have the same complete text-note state after
  /// journal exchange. A mismatch is reported, never displayed as success.
  Future<int> verifyTextInventory(
    String address,
    String expectedId, {
    int remotePort = port,
  }) async {
    if (await repository.trustedActorId(expectedId) == null) {
      throw StateError('Confirm pairing on this device first.');
    }
    final peer = PeerId.decode(expectedId);
    final host = _requireHost();
    await host.connect(
      AddrInfo(peer, [MultiAddr('/ip4/$address/tcp/$remotePort')]),
    );
    final stream = await host.newStream(peer, [_verifyProtocol], Context());
    try {
      await _write(stream, {'version': 2});
      final remote = await _read(stream);
      final local = await repository.textInventory();
      if (remote['count'] != local.count ||
          remote['active_count'] != local.activeCount ||
          remote['digest'] != local.digest) {
        throw StateError('Text notes differ between devices. Retry sync.');
      }
      await _write(stream, {'version': 2, 'digest': local.digest});
      final confirmation = await _read(stream);
      if (confirmation['verified'] != true) {
        throw StateError('Peer could not confirm inventory. Retry sync.');
      }
      await repository.recordVerifiedPeerSnapshot(expectedId, local.digest);
      return local.activeCount;
    } finally {
      await stream.close();
    }
  }

  Future<void> _handleVerify(P2PStream stream, PeerId remote) async {
    try {
      if (await repository.trustedActorId(remote.toBase58()) == null) {
        throw StateError('Untrusted peer.');
      }
      final request = await _read(stream);
      if (request['version'] != 2) {
        throw const FormatException(
          'Update both PACT apps to view peer notes.',
        );
      }
      final inventory = await repository.textInventory();
      await _write(stream, {
        'count': inventory.count,
        'active_count': inventory.activeCount,
        'digest': inventory.digest,
      });
      final confirmation = await _read(stream);
      if (confirmation['version'] != 2 ||
          confirmation['digest'] != inventory.digest) {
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
  }

  Future<void> stopListening() async {
    final host = _host;
    _host = null;
    await host?.close();
  }
}
