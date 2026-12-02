import 'package:flutter_test/flutter_test.dart';
import 'package:pact/features/devices/lan_diagnostic_service.dart';
import 'package:pact/features/devices/lan_discovery_service.dart';

void main() {
  test('prefers Wi-Fi and hotspot interfaces over cellular addresses', () {
    expect(
      LanDiscoveryService.priorityForInterface('wlan0'),
      lessThan(LanDiscoveryService.priorityForInterface('rmnet_data0')),
    );
    expect(
      LanDiscoveryService.priorityForInterface('softap0'),
      lessThan(LanDiscoveryService.priorityForInterface('rmnet_data0')),
    );
  });

  test('refreshes a stale network after Wi-Fi or hotspot changes', () {
    const current = [
      LanNetworkOption(name: 'Wi-Fi', address: '10.85.196.139'),
      LanNetworkOption(name: 'VPN', address: '10.20.1.5'),
    ];
    expect(
      LanDiscoveryService.chooseNetworkAddress(
        current,
        selectedAddress: '10.136.106.139',
        preserveSelection: true,
      ),
      '10.85.196.139',
    );
    expect(
      LanDiscoveryService.chooseNetworkAddress(
        current,
        selectedAddress: '10.20.1.5',
        preserveSelection: true,
      ),
      '10.20.1.5',
    );
    expect(
      LanDiscoveryService.chooseNetworkAddress(
        current,
        selectedAddress: '10.20.1.5',
      ),
      '10.85.196.139',
    );
    expect(LanDiscoveryService.chooseNetworkAddress([]), isNull);
  });

  test('limits automatic candidates to the selected private /24', () {
    final candidates = LanDiscoveryService.candidatesFor('10.85.196.139');
    expect(candidates, hasLength(253));
    expect(candidates, contains('10.85.196.48'));
    expect(candidates, isNot(contains('10.85.196.139')));
    expect(
      candidates.every((address) => address.startsWith('10.85.196.')),
      isTrue,
    );
    expect(
      () => LanDiscoveryService.candidatesFor('8.8.8.8'),
      throwsA(isA<FormatException>()),
    );
  });

  test('scans connected subnets once and honors an explicit choice', () {
    const networks = [
      LanNetworkOption(name: 'Wi-Fi', address: '10.85.196.139'),
      LanNetworkOption(name: 'Ethernet', address: '10.85.196.140'),
      LanNetworkOption(name: 'VPN', address: '10.20.1.5'),
    ];
    final all = LanDiscoveryService.candidatesForNetworks(networks);
    expect(all, contains('10.85.196.48'));
    expect(all, contains('10.20.1.48'));
    expect(all.toSet().length, all.length);
    final selected = LanDiscoveryService.candidatesForNetworks(
      networks,
      selectedAddress: '10.20.1.5',
    );
    expect(selected, contains('10.20.1.48'));
    expect(selected, isNot(contains('10.85.196.48')));
  });

  test('finds only a PACT test listener and returns its code', () async {
    final listener = LanDiagnosticService(port: 0);
    final session = await listener.start('127.0.0.1');
    addTearDown(listener.stop);
    final finder = LanDiscoveryService(
      LanDiagnosticService(port: session.port),
    );

    final found = await finder.findCandidates(['127.0.0.1']);

    expect(found, hasLength(1));
    expect(found.single.address, '127.0.0.1');
    expect(found.single.code, session.code);
  });

  test('refuses a stale phone identity before pairing', () async {
    final listener = LanDiagnosticService(port: 0);
    final session = await listener.start('127.0.0.1', securePeerId: 'a' * 30);
    addTearDown(listener.stop);
    final finder = LanDiscoveryService(
      LanDiagnosticService(port: session.port),
    );

    final fresh = await finder.refreshCandidate(
      LanDiscoveredPhone(
        address: '127.0.0.1',
        code: '000000',
        peerId: 'a' * 30,
      ),
    );
    expect(fresh.peerId, 'a' * 30);
    expect(fresh.code, session.code);
    await expectLater(
      finder.refreshCandidate(
        LanDiscoveredPhone(
          address: '127.0.0.1',
          code: '000000',
          peerId: 'b' * 30,
        ),
      ),
      throwsA(isA<FormatException>()),
    );
  });

  test('stops before probing when search is canceled', () async {
    final finder = LanDiscoveryService(LanDiagnosticService());
    final found = await finder.findCandidates([
      '127.0.0.1',
    ], isCancelled: () => true);
    expect(found, isEmpty);
  });
}
