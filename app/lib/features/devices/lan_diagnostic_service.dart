import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

class LanDiagnosticSession {
  const LanDiagnosticSession({required this.code, required this.port});

  final String code;
  final int port;
}

/// A temporary, test-only socket exchange. It never reads or sends user data.
class LanDiagnosticService {
  LanDiagnosticService({this.port = 43127});

  final int port;
  ServerSocket? _server;

  Future<LanDiagnosticSession> start(String localAddress) async {
    if (_server != null) {
      throw StateError('The LAN test is already running.');
    }

    final address = InternetAddress.tryParse(localAddress);
    if (address == null || address.type != InternetAddressType.IPv4) {
      throw const FormatException('Choose a local IPv4 address.');
    }
    final server = await ServerSocket.bind(address, port);
    final code = (100000 + Random.secure().nextInt(900000)).toString();
    _server = server;
    server.listen((client) async {
      try {
        client.writeln('PACT LAN OK: $code');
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
  }) async {
    final address = InternetAddress.tryParse(host.trim());
    if (address == null || address.type != InternetAddressType.IPv4) {
      throw const FormatException('Enter the phone’s IPv4 address.');
    }

    final socket = await Socket.connect(
      address,
      portOverride ?? port,
      timeout: timeout,
    );
    try {
      final line = await utf8.decoder
          .bind(socket)
          .transform(const LineSplitter())
          .first
          .timeout(timeout);
      if (!RegExp(r'^PACT LAN OK: [0-9]{6}$').hasMatch(line)) {
        throw const FormatException(
          'The peer did not return a PACT test code.',
        );
      }
      return line.substring('PACT LAN OK: '.length);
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
