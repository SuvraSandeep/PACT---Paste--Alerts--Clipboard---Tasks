import 'package:flutter_test/flutter_test.dart';
import 'package:pact/features/devices/lan_diagnostic_service.dart';

void main() {
  test('temporary LAN listener returns the displayed code', () async {
    final service = LanDiagnosticService(port: 0);
    final session = await service.start('127.0.0.1');
    addTearDown(service.stop);

    final received = await service.connect(
      '127.0.0.1',
      portOverride: session.port,
    );

    expect(received, session.code);
  });

  test('rejects a non-IPv4 address before connecting', () async {
    final service = LanDiagnosticService();
    expect(
      () => service.connect('not an address'),
      throwsA(isA<FormatException>()),
    );
  });

  test(
    'discovery advertises secure peer ID after the diagnostic code',
    () async {
      final service = LanDiagnosticService(port: 0);
      final session = await service.start('127.0.0.1', securePeerId: 'A' * 40);
      addTearDown(service.stop);
      final result = await service.probe(
        '127.0.0.1',
        portOverride: session.port,
      );
      expect(result.code, session.code);
      expect(result.peerId, 'A' * 40);
    },
  );
}
