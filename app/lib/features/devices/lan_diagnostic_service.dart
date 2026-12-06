import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

class LanDiagnosticSession {
  const LanDiagnosticSession({required this.code, required this.port});

  final String code;
  final int port;
}

class LanProbeResult {
  const LanProbeResult(this.code, this.peerId, {this.label});
  final String code;
  final String? peerId;
  final String? label;
}

/// A temporary, test-only socket exchange. It never reads or sends user data.
class LanDiagnosticService {
  LanDiagnosticService({this.port = 43127});

  final int port;
  ServerSocket? _server;

  Future<LanDiagnosticSession> start(
    String localAddress, {
    String? securePeerId,
    String? deviceLabel,
    String? fixedCode,
    bool advertiseLabel = false,
  }) async {
    if (_server != null) {
      throw StateError('The LAN test is already running.');
    }

    final address = InternetAddress.tryParse(localAddress);
    if (address == null || address.type != InternetAddressType.IPv4) {
      throw const FormatException('Choose a local IPv4 address.');
    }
    final server = await ServerSocket.bind(address, port);
    final code =
        (fixedCode != null && RegExp(r'^[0-9]{6}$').hasMatch(fixedCode))
        ? fixedCode
        : (100000 + Random.secure().nextInt(900000)).toString();
    final safeLabel = advertiseLabel
        ? deviceLabel?.replaceAll(RegExp(r'[\r\n\t]'), ' ').trim()
        : null;
    _server = server;
    server.listen((client) async {
      try {
        client.writeln('PACT LAN OK: $code');
        if (securePeerId != null) client.writeln('PACT PEER: $securePeerId');
        if (safeLabel != null && safeLabel.isNotEmpty) {
          final capped = safeLabel.length > 24
              ? safeLabel.substring(0, 24)
              : safeLabel;
          client.writeln('PACT LABEL: $capped');
        }
        await client.flush();
        await client.close();
      } catch (_) {
        // A disconnected peer does not stop the temporary listener.
        client.destroy();
      }
    });
    return LanDiagnosticSession(code: code, port: server.port);
  }

  Future<void> stop() async {
    final server = _server;
    _server = null;
    await server?.close();
  }

  Future<String> connect(
    String host, {
    int? portOverride,
    Duration timeout = const Duration(seconds: 5),
  }) async =>
      (await probe(host, portOverride: portOverride, timeout: timeout)).code;

  Future<LanProbeResult> probe(
    String host, {
    int? portOverride,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final address = InternetAddress.tryParse(host.trim());
    if (address == null || address.type != InternetAddressType.IPv4) {
      throw const FormatException('Enter the device IPv4 address.');
    }

    final socket = await Socket.connect(
      address,
      portOverride ?? port,
      timeout: timeout,
    );
    try {
      final lines = await utf8.decoder
          .bind(socket)
          .transform(const LineSplitter())
          .take(3)
          .toList()
          .timeout(timeout);
      if (lines.isEmpty) throw const FormatException('Empty PACT response.');
      final line = lines.first;
      if (!RegExp(r'^PACT LAN OK: [0-9]{6}$').hasMatch(line)) {
        throw const FormatException(
          'The peer did not return a PACT test code.',
        );
      }
      final peerLine = lines.length > 1 ? lines[1] : null;
      final peerId =
          peerLine != null &&
              RegExp(r'^PACT PEER: [A-Za-z0-9]{30,128}$').hasMatch(peerLine)
          ? peerLine.substring('PACT PEER: '.length)
          : null;
      final labelLine = lines.length > 2 ? lines[2] : null;
      final label = labelLine != null && labelLine.startsWith('PACT LABEL: ')
          ? labelLine.substring('PACT LABEL: '.length).trim()
          : null;
      return LanProbeResult(
        line.substring('PACT LAN OK: '.length),
        peerId,
        label: label != null && label.isNotEmpty ? label : null,
      );
    } finally {
      socket.destroy();
    }
  }

  Future<List<String>> localIpv4Addresses() async {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
    );
    return {
      for (final interface in interfaces)
        for (final address in interface.addresses) address.address,
    }.toList()..sort();
  }
}
