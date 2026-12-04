import 'dart:io';

import 'lan_diagnostic_service.dart';

class LanNetworkOption {
  const LanNetworkOption({required this.name, required this.address});

  final String name;
  final String address;

  String get label => '$name · $address';
}

class LanDiscoveredPhone {
  const LanDiscoveredPhone({
    required this.address,
    required this.code,
    this.peerId,
    this.label,
  });

  final String address;
  final String code;
  final String? peerId;
  final String? label;
}

/// Bounded, user-started discovery for the temporary phone listener.
/// It probes only PACT's test port on a selected private IPv4 /24 network.
class LanDiscoveryService {
  LanDiscoveryService(this._diagnostic);

  final LanDiagnosticService _diagnostic;

  Future<List<LanNetworkOption>> localNetworks() async {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
    );
    final networks = <LanNetworkOption>[
      for (final interface in interfaces)
        for (final address in interface.addresses)
          if (isPrivateIpv4(address.address))
            LanNetworkOption(name: interface.name, address: address.address),
    ];
    networks.sort((a, b) {
      final priority = priorityForInterface(a.name)
          .compareTo(priorityForInterface(b.name));
      return priority != 0 ? priority : a.label.compareTo(b.label);
    });
    return networks;
  }

  static int priorityForInterface(String name) {
    final lower = name.toLowerCase();
    if (lower.contains('wi-fi') ||
        lower.contains('wifi') ||
        lower.contains('wlan') ||
        lower.startsWith('ap') ||
        lower.contains('softap')) {
      return 0;
    }
    if (lower.contains('ethernet')) return 1;
    return 2;
  }

  /// Re-evaluate the network when a search starts. Keep an explicit choice
  /// only while that exact address still exists on this device.
  static String? chooseNetworkAddress(
    List<LanNetworkOption> networks, {
    String? selectedAddress,
    bool preserveSelection = false,
  }) {
    if (preserveSelection &&
        networks.any((network) => network.address == selectedAddress)) {
      return selectedAddress;
    }
    return networks.isEmpty ? null : networks.first.address;
  }

  static bool isPrivateIpv4(String address) {
    final parts = address.split('.').map(int.tryParse).toList();
    if (parts.length != 4 ||
        parts.any((part) => part == null || part < 0 || part > 255)) {
      return false;
    }
    final first = parts[0]!;
    final second = parts[1]!;
    return first == 10 ||
        (first == 172 && second >= 16 && second <= 31) ||
        (first == 192 && second == 168) ||
        (first == 100 && second >= 64 && second <= 127);
  }

  static List<String> candidatesFor(String localAddress) {
    if (!isPrivateIpv4(localAddress)) {
      throw const FormatException('Choose a private Wi-Fi or hotspot address.');
    }
    final parts = localAddress.split('.');
    final prefix = '${parts[0]}.${parts[1]}.${parts[2]}.';
    return [
      for (var host = 1; host <= 254; host++)
        if ('$prefix$host' != localAddress) '$prefix$host',
    ];
  }

  /// Search the local /24 for each connected private interface. A manual
  /// network choice narrows the scan, and the cap keeps VPN-heavy PCs bounded.
  static List<String> candidatesForNetworks(
    List<LanNetworkOption> networks, {
    String? selectedAddress,
  }) {
    final selected = selectedAddress == null
        ? networks.take(4)
        : networks.where((network) => network.address == selectedAddress);
    final candidates = <String>{};
    for (final network in selected) {
      candidates.addAll(candidatesFor(network.address));
    }
    candidates.removeAll(networks.map((network) => network.address));
    return candidates.toList();
  }

  /// Probe again before pairing: an IP can be reused after a network change.
  /// The LAN code is diagnostic only; the public peer identity must still match.
  Future<LanDiscoveredPhone> refreshCandidate(
    LanDiscoveredPhone candidate,
  ) async {
    if (candidate.peerId == null) {
      throw const FormatException('This phone does not offer secure pairing.');
    }
    final fresh = await _diagnostic.probe(candidate.address);
    if (fresh.peerId != candidate.peerId) {
      throw const FormatException(
        'The phone at this address changed. Search again and compare codes.',
      );
    }
    return LanDiscoveredPhone(
      address: candidate.address,
      code: fresh.code,
      peerId: fresh.peerId,
      label: fresh.label ?? candidate.label,
    );
  }

  Future<List<LanDiscoveredPhone>> findOnNetwork(
    String localAddress, {
    bool Function()? isCancelled,
    void Function(int checked, int total)? onProgress,
    int maxConcurrent = 16,
    Duration timeout = const Duration(milliseconds: 800),
  }) async {
    return findCandidates(
      candidatesFor(localAddress),
      isCancelled: isCancelled,
      onProgress: onProgress,
      maxConcurrent: maxConcurrent,
      timeout: timeout,
    );
  }

  Future<List<LanDiscoveredPhone>> findCandidates(
    List<String> candidates, {
    bool Function()? isCancelled,
    void Function(int checked, int total)? onProgress,
    int maxConcurrent = 16,
    Duration timeout = const Duration(milliseconds: 800),
  }) async {
    if (maxConcurrent < 1 || maxConcurrent > 32) {
      throw RangeError.range(maxConcurrent, 1, 32, 'maxConcurrent');
    }
    final found = <LanDiscoveredPhone>[];
    var next = 0;
    var checked = 0;

    Future<void> worker() async {
      while (next < candidates.length && !(isCancelled?.call() ?? false)) {
        final address = candidates[next++];
        try {
          final result = await _diagnostic.probe(address, timeout: timeout);
          found.add(
            LanDiscoveredPhone(
              address: address,
              code: result.code,
              peerId: result.peerId,
              label: result.label,
            ),
          );
        } catch (_) {
          // An absent or incompatible listener is not a match.
        }
        checked++;
        if (checked == candidates.length || checked % 8 == 0) {
          onProgress?.call(checked, candidates.length);
        }
      }
    }

    await Future.wait([
      for (var workerIndex = 0; workerIndex < maxConcurrent; workerIndex++)
        worker(),
    ]);
    found.sort((a, b) => a.address.compareTo(b.address));
    return found;
  }

  /// Automatically relocates an already-trusted peer when DHCP assigns a new
  /// local IP address. Probes TCP reachability first, then calls [verifyIdentity]
  /// (which authenticates via encrypted Noise handshake) only on open listeners.
  Future<String?> relocatePeer({
    required int targetPort,
    required Future<bool> Function(String address, int port) verifyIdentity,
    List<String>? customCandidates,
    bool Function()? isCancelled,
    int maxConcurrent = 32,
    Duration tcpTimeout = const Duration(milliseconds: 450),
  }) async {
    final candidates =
        customCandidates ?? candidatesForNetworks(await localNetworks());
    if (candidates.isEmpty) return null;

    String? matchedAddress;
    var next = 0;

    Future<void> worker() async {
      while (next < candidates.length &&
          matchedAddress == null &&
          !(isCancelled?.call() ?? false)) {
        final address = candidates[next++];
        try {
          final sock = await Socket.connect(
            address,
            targetPort,
            timeout: tcpTimeout,
          );
          sock.destroy();
          if (await verifyIdentity(address, targetPort)) {
            matchedAddress = address;
            return;
          }
        } catch (_) {
          // Closed or non-matching host.
        }
      }
    }

    await Future.wait([
      for (var workerIndex = 0; workerIndex < maxConcurrent; workerIndex++)
        worker(),
    ]);
    return matchedAddress;
  }
}
