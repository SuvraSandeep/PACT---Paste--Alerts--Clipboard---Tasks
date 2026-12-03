import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

class TrustedPeerEndpointHint {
  const TrustedPeerEndpointHint({
    required this.peerId,
    required this.label,
    required this.addresses,
    required this.port,
    required this.updatedAtMs,
  });

  final String peerId;
  final String label;
  final List<String> addresses;
  final int port;
  final int updatedAtMs;

  Map<String, Object?> toJson() => {
    'peerId': peerId,
    'label': label,
    'addresses': addresses,
    'port': port,
    'updatedAtMs': updatedAtMs,
  };

  factory TrustedPeerEndpointHint.fromJson(Map<String, dynamic> json) {
    final rawAddrs = json['addresses'];
    final addrs = rawAddrs is List
        ? rawAddrs.whereType<String>().where((s) => s.isNotEmpty).toList()
        : const <String>[];
    final portRaw = json['port'];
    return TrustedPeerEndpointHint(
      peerId: json['peerId'] as String? ?? '',
      label: sanitizeLabel(json['label'] as String? ?? ''),
      addresses: addrs,
      port: portRaw is int && portRaw > 0 && portRaw <= 65535 ? portRaw : 43128,
      updatedAtMs: json['updatedAtMs'] as int? ?? 0,
    );
  }

  static String sanitizeLabel(String raw, {String fallback = 'PACT Device'}) {
    final collapsed = raw
        .replaceAll(RegExp(r'[\r\n\t]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (collapsed.isEmpty) return fallback;
    return collapsed.length > 24 ? collapsed.substring(0, 24) : collapsed;
  }
}

class TrustedPeerMetadataState {
  const TrustedPeerMetadataState({
    required this.localLabel,
    required this.peers,
  });

  final String localLabel;
  final Map<String, TrustedPeerEndpointHint> peers;

  Map<String, Object?> toJson() => {
    'localLabel': localLabel,
    'peers': {
      for (final entry in peers.entries) entry.key: entry.value.toJson(),
    },
  };

  factory TrustedPeerMetadataState.fromJson(
    Map<String, dynamic> json, {
    required String defaultLocalLabel,
  }) {
    final label = TrustedPeerEndpointHint.sanitizeLabel(
      json['localLabel'] as String? ?? '',
      fallback: defaultLocalLabel,
    );
    final rawPeers = json['peers'];
    final parsed = <String, TrustedPeerEndpointHint>{};
    if (rawPeers is Map) {
      for (final entry in rawPeers.entries) {
        if (entry.key is String && entry.value is Map) {
          final hint = TrustedPeerEndpointHint.fromJson(
            Map<String, dynamic>.from(entry.value as Map),
          );
          if (hint.peerId.isNotEmpty) {
            parsed[entry.key as String] = hint;
          }
        }
      }
    }
    return TrustedPeerMetadataState(localLabel: label, peers: parsed);
  }
}

/// Persists non-sensitive peer display labels and last reachable addresses
/// using atomic replace + backup rotation. Never stores trust or note content.
class TrustedPeerStore {
  const TrustedPeerStore({this.directory});

  final Directory? directory;

  static String get defaultLocalLabel =>
      Platform.isAndroid ? 'Android Phone' : 'Windows PC';

  static String shortFingerprint(String peerId) {
    if (peerId.length <= 10) return peerId.toUpperCase();
    final head = peerId.substring(0, 4).toUpperCase();
    final tail = peerId.substring(peerId.length - 4).toUpperCase();
    return '$head…$tail';
  }

  Future<File> _file() async {
    final target = directory ?? await getApplicationSupportDirectory();
    await target.create(recursive: true);
    return File('${target.path}${Platform.pathSeparator}peer_endpoints.json');
  }

  Future<TrustedPeerMetadataState> load() async {
    final fallback = defaultLocalLabel;
    final file = await _file();
    for (final candidate in [file, File('${file.path}.bak')]) {
      if (!await candidate.exists()) continue;
      try {
        return TrustedPeerMetadataState.fromJson(
          jsonDecode(await candidate.readAsString()) as Map<String, dynamic>,
          defaultLocalLabel: fallback,
        );
      } on FormatException {
        // Recover from incomplete write using backup or defaults.
      } on TypeError {
        // Fall through cleanly.
      }
    }
    return TrustedPeerMetadataState(localLabel: fallback, peers: const {});
  }

  Future<void> save(TrustedPeerMetadataState state) async {
    final file = await _file();
    final temporary = File('${file.path}.tmp');
    final backup = File('${file.path}.bak');
    await temporary.writeAsString(jsonEncode(state.toJson()), flush: true);
    if (await file.exists()) {
      if (await backup.exists()) await backup.delete();
      await file.rename(backup.path);
    }
    await temporary.rename(file.path);
  }

  Future<TrustedPeerMetadataState> setLocalLabel(String label) async {
    final current = await load();
    final cleaned = TrustedPeerEndpointHint.sanitizeLabel(
      label,
      fallback: defaultLocalLabel,
    );
    final updated = TrustedPeerMetadataState(
      localLabel: cleaned,
      peers: current.peers,
    );
    await save(updated);
    return updated;
  }

  Future<TrustedPeerMetadataState> upsertPeerHint({
    required String peerId,
    required String label,
    required List<String> addresses,
    required int port,
  }) async {
    final current = await load();
    final existing = current.peers[peerId];
    final mergedAddrs = <String>{
      ...addresses.where((a) => a.trim().isNotEmpty),
      ...?existing?.addresses,
    }.take(6).toList();
    final updatedPeers = Map<String, TrustedPeerEndpointHint>.from(
      current.peers,
    );
    updatedPeers[peerId] = TrustedPeerEndpointHint(
      peerId: peerId,
      label: TrustedPeerEndpointHint.sanitizeLabel(
        label,
        fallback: existing?.label ?? 'PACT Device',
      ),
      addresses: mergedAddrs,
      port: port > 0 && port <= 65535 ? port : (existing?.port ?? 43128),
      updatedAtMs: DateTime.now().toUtc().millisecondsSinceEpoch,
    );
    final updated = TrustedPeerMetadataState(
      localLabel: current.localLabel,
      peers: updatedPeers,
    );
    await save(updated);
    return updated;
  }

  Future<TrustedPeerMetadataState> removePeerHint(String peerId) async {
    final current = await load();
    if (!current.peers.containsKey(peerId)) return current;
    final updatedPeers = Map<String, TrustedPeerEndpointHint>.from(
      current.peers,
    );
    updatedPeers.remove(peerId);
    final updated = TrustedPeerMetadataState(
      localLabel: current.localLabel,
      peers: updatedPeers,
    );
    await save(updated);
    return updated;
  }
}
