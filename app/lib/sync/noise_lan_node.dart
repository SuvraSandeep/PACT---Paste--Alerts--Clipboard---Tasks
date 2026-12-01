import 'dart:async';
import 'dart:convert';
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
  const PairCandidate(this.peerId, this.actorId, this.code);
  final String peerId;
  final String actorId;
  final String code;
}

class PeerDisconnectedException implements Exception {
  const PeerDisconnectedException();

  @override
  String toString() => 'The other device disconnected this pairing.';
}

/// Noise encrypts and authenticates the connection. The user must still
/// compare codes and approve the peer before any Inbox data is exposed.
class NoiseLanNode {
  NoiseLanNode._(this.repository, this._seed);

  static const port = 43128;
  static const _pairProtocol = '/pact/pair/1.0.0';
  static const _syncProtocol = '/pact/sync/1.0.0';
  static const _verifyProtocol = '/pact/verify/1.0.0';
  static const _maxFrame = 2200000;
  static const _seedKey = 'pact-noise-seed-v1';

  final LocalItemRepository repository;
  final Uint8List _seed;
  final StreamController<PairCandidate> _pairRequests =
      StreamController.broadcast();
  Host? _host;

  Stream<PairCandidate> get pairRequests => _pairRequests.stream;
  String get peerId => _requireHost().id.toBase58();
  int get listeningPort =>
      int.parse(_requireHost().addrs.first.valueForProtocol('tcp')!);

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
      host.setStreamHandler(_syncProtocol, _handleSync);
      host.setStreamHandler(_verifyProtocol, _handleVerify);
      await host.start();
      _host = host;
    } catch (_) {
      await host.close();
      rethrow;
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
  }) async {
    final peer = PeerId.decode(expectedId);
    final host = _requireHost();
    await host.connect(
      AddrInfo(peer, [MultiAddr('/ip4/$address/tcp/$remotePort')]),
    );
    final stream = await host.newStream(peer, [_pairProtocol], Context());
    try {
      await _write(stream, {
        'version': 1,
        'actor_id': await repository.localDeviceId(),
      });
      final reply = await _read(stream);
      if (reply['peer_id'] != expectedId) {
        throw StateError('Peer changed identity.');
      }
      final actor = reply['actor_id'];
      if (actor is! String || actor.isEmpty || actor.length > 256) {
        throw const FormatException('Missing peer actor.');
      }
      return PairCandidate(expectedId, actor, comparisonCode(expectedId));
    } finally {
      await stream.close();
    }
  }

  Future<void> _handlePair(P2PStream stream, PeerId remote) async {
    try {
      final message = await _read(stream);
      if (message['version'] != 1) throw const FormatException('Pair version.');
      final actor = message['actor_id'];
      if (actor is! String || actor.isEmpty || actor.length > 256) {
        throw const FormatException('Missing peer actor.');
      }
      final id = remote.toBase58();
      _pairRequests.add(PairCandidate(id, actor, comparisonCode(id)));
      await _write(stream, {
        'peer_id': peerId,
        'actor_id': await repository.localDeviceId(),
      });
    } finally {
      await stream.close();
    }
  }

  Future<int> syncOnce(
    String address,
    String expectedId, {
    int remotePort = port,
  }) async {
    final actor = await repository.trustedActorId(expectedId);
    if (actor == null) {
      throw StateError('Confirm pairing on this device first.');
    }
    final peer = PeerId.decode(expectedId);
    final host = _requireHost();
    await host.connect(
      AddrInfo(peer, [MultiAddr('/ip4/$address/tcp/$remotePort')]),
    );
    final stream = await host.newStream(peer, [_syncProtocol], Context());
    try {
      final before = await repository.receivedSequence(actor);
      await _write(stream, {'version': 1, 'received': before});
      final reply = await _read(stream);
      if (reply['error'] == 'peer_disconnected') {
        throw const PeerDisconnectedException();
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
      return received - before;
    } finally {
      await stream.close();
    }
  }

  Future<void> _handleSync(P2PStream stream, PeerId remote) async {
    final id = remote.toBase58();
    try {
      final actor = await repository.trustedActorId(id);
      if (actor == null) {
        await _write(stream, {'error': 'peer_disconnected'});
        return;
      }
      final request = await _read(stream);
      if (request['version'] != 1) throw const FormatException('Sync version.');
      final knownAck = await repository.acknowledgedLocalSequence(actor);
      final outgoing = await repository.localChangesAfter(
        min(knownAck, _sequence(request['received'])),
      );
      await _write(stream, {
        'changes': outgoing.map(_wire).toList(),
        'received': await repository.receivedSequence(actor),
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
    } finally {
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
