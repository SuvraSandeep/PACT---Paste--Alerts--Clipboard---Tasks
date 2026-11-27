import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'lan_diagnostic_service.dart';
import 'lan_discovery_service.dart';

class LanDiagnosticPanel extends StatefulWidget {
  const LanDiagnosticPanel({super.key});

  @override
  State<LanDiagnosticPanel> createState() => _LanDiagnosticPanelState();
}

class _LanDiagnosticPanelState extends State<LanDiagnosticPanel> {
  final _service = LanDiagnosticService();
  late final _discovery = LanDiscoveryService(_service);
  final _addressController = TextEditingController();
  Timer? _stopTimer;
  LanDiagnosticSession? _session;
  List<String> _addresses = const [];
  String? _selectedAddress;
  List<LanNetworkOption> _networks = const [];
  String? _selectedNetworkAddress;
  bool _networkWasChosen = false;
  List<LanDiscoveredPhone> _foundPhones = const [];
  int _scanGeneration = 0;
  int _checked = 0;
  int _total = 0;
  String? _scanNetworkLabel;
  bool _scanning = false;
  String? _message;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (Platform.isAndroid || Platform.isWindows) {
      unawaited(_loadAddresses());
    }
  }

  Future<void> _loadAddresses() async {
    try {
      final networks = await _discovery.localNetworks();
      final addresses = networks.isEmpty
          ? await _service.localIpv4Addresses()
          : networks.map((network) => network.address).toList();
      if (mounted) {
        setState(() {
          _addresses = addresses;
          _selectedAddress = addresses.isEmpty ? null : addresses.first;
          _networks = networks;
          _selectedNetworkAddress = networks.isEmpty
              ? null
              : networks.first.address;
          _networkWasChosen = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() => _message = 'Could not list phone addresses: $error');
      }
    }
  }

  Future<void> _start() async {
    final address = _selectedAddress;
    if (address == null) {
      setState(
        () => _message = 'No phone IPv4 address found. Check Wi-Fi and retry.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final session = await _service.start(address);
      if (!mounted) {
        await _service.stop();
        return;
      }
      _stopTimer?.cancel();
      _stopTimer = Timer(const Duration(minutes: 10), () async {
        await _service.stop();
        if (mounted) {
          setState(() {
            _session = null;
            _message = 'LAN test stopped after 10 minutes.';
          });
        }
      });
      setState(() {
        _session = session;
      });
    } catch (error) {
      await _service.stop();
      if (mounted) {
        setState(() => _message = 'Could not start LAN test: $error');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stop() async {
    _stopTimer?.cancel();
    await _service.stop();
    if (mounted) {
      setState(() {
        _session = null;
        _message = 'LAN test stopped.';
      });
    }
  }

  Future<void> _connect() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final code = await _service.connect(_addressController.text);
      if (mounted) {
        setState(
          () => _message = 'Connected. Compare code $code with the phone.',
        );
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _message =
              'Could not connect. Check the phone IP, same Wi-Fi or hotspot, and whether its test is running. Details: $error',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _findPhone() async {
    final generation = ++_scanGeneration;
    setState(() {
      _scanning = true;
      _checked = 0;
      _total = 0;
      _scanNetworkLabel = null;
      _foundPhones = const [];
      _message = null;
    });
    try {
      final networks = await _discovery.localNetworks();
      if (!mounted || generation != _scanGeneration) return;
      final keepManualSelection =
          _networkWasChosen &&
          networks.any((network) => network.address == _selectedNetworkAddress);
      final address = LanDiscoveryService.chooseNetworkAddress(
        networks,
        selectedAddress: _selectedNetworkAddress,
        preserveSelection: keepManualSelection,
      );
      final networkLabel = address == null
          ? null
          : networks.firstWhere((network) => network.address == address).label;
      setState(() {
        _networks = networks;
        _selectedNetworkAddress = address;
        _networkWasChosen = keepManualSelection;
        _scanNetworkLabel = networkLabel;
        _total = address == null
            ? 0
            : LanDiscoveryService.candidatesFor(address).length;
      });
      if (address == null) {
        setState(
          () => _message = 'Connect this PC to the same Wi-Fi or hotspot as the phone, then try again.',
        );
        return;
      }
      final found = await _discovery.findOnNetwork(
        address,
        isCancelled: () => generation != _scanGeneration,
        onProgress: (checked, total) {
          if (mounted && generation == _scanGeneration) {
            setState(() {
              _checked = checked;
              _total = total;
            });
          }
        },
      );
      if (mounted && generation == _scanGeneration) {
        setState(() {
          _foundPhones = found;
          _message = found.isEmpty
              ? 'No PACT phone found on $networkLabel. Keep the Android test open, check that both devices share Wi-Fi or a hotspot, then retry. You can also enter the phone IP manually below.'
              : null;
        });
      }
    } catch (error) {
      if (mounted && generation == _scanGeneration) {
        setState(() => _message = 'Could not search this network: $error');
      }
    } finally {
      if (mounted && generation == _scanGeneration) {
        setState(() => _scanning = false);
      }
    }
  }

  void _cancelFind() {
    _scanGeneration++;
    setState(() {
      _scanning = false;
      _message = 'Search stopped.';
    });
  }

  @override
  void dispose() {
    _scanGeneration++;
    _stopTimer?.cancel();
    unawaited(_service.stop());
    _addressController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(24),
          children: [
            const Icon(Icons.devices_outlined, size: 48),
            const SizedBox(height: 16),
            Text(
              'Devices',
              style: textTheme.headlineMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            const Text(
              'Check whether your devices can meet on the same Wi-Fi or hotspot. No account or Internet needed.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            if (Platform.isAndroid) ...[
              Text('Connect your computer', style: textTheme.titleLarge),
              const SizedBox(height: 8),
              const Text(
                'Keep PACT open on this phone, then press Find phone in PACT on Windows.',
              ),
              const SizedBox(height: 16),
              if (_session == null)
                FilledButton(
                  onPressed: _busy || _selectedAddress == null ? null : _start,
                  child: const Text('Make phone discoverable for 10 minutes'),
                )
              else ...[
                const Text('Ready for your computer'),
                const SizedBox(height: 8),
                Text(
                  _session!.code,
                  style: textTheme.headlineLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Compare this code with the one Windows finds. This is a connection test, not pairing.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                OutlinedButton(
                  onPressed: _stop,
                  child: const Text('Stop being discoverable'),
                ),
              ],
              if (_addresses.length > 1 && _session == null)
                ExpansionTile(
                  title: const Text('Choose a different network'),
                  children: [
                    DropdownButton<String>(
                      value: _selectedAddress,
                      isExpanded: true,
                      items: [
                        for (final address in _addresses)
                          DropdownMenuItem(
                            value: address,
                            child: Text(address),
                          ),
                      ],
                      onChanged: (value) =>
                          setState(() => _selectedAddress = value),
                    ),
                  ],
                ),
              if (_session != null)
                ExpansionTile(
                  title: const Text('Connection details'),
                  children: [
                    SelectableText('Phone IP: $_selectedAddress'),
                    SelectableText('Port: ${_session!.port}'),
                  ],
                ),
            ] else if (Platform.isWindows) ...[
              Text('Find your phone', style: textTheme.titleLarge),
              const SizedBox(height: 8),
              const Text(
                'In PACT on Android, open Devices and make the phone discoverable. Then search here.',
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _scanning ? null : _findPhone,
                icon: const Icon(Icons.search),
                label: const Text('Find phone automatically'),
              ),
              if (_scanning) ...[
                const SizedBox(height: 12),
                LinearProgressIndicator(
                  value: _total == 0 ? null : _checked / _total,
                ),
                const SizedBox(height: 8),
                Text(
                  _total == 0
                      ? 'Checking this PC’s network…'
                      : 'Searching ${_scanNetworkLabel ?? 'this network'} · $_checked / $_total',
                ),
                TextButton(
                  onPressed: _cancelFind,
                  child: const Text('Stop search'),
                ),
              ],
              if (_foundPhones.isNotEmpty) ...[
                const SizedBox(height: 16),
                for (final phone in _foundPhones)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'PACT phone found',
                            style: textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          Text(phone.code, style: textTheme.headlineMedium),
                          const SizedBox(height: 8),
                          const Text(
                            'Compare this code with the phone. Matching codes confirm the local connection test.',
                          ),
                          Text('Address: ${phone.address}'),
                        ],
                      ),
                    ),
                  ),
              ],
              if (_networks.length > 1)
                ExpansionTile(
                  title: const Text('Search a different network'),
                  children: [
                    DropdownButton<String>(
                      value: _selectedNetworkAddress,
                      isExpanded: true,
                      items: [
                        for (final network in _networks)
                          DropdownMenuItem(
                            value: network.address,
                            child: Text(network.label),
                          ),
                      ],
                      onChanged: _scanning
                          ? null
                          : (value) => setState(() {
                              _selectedNetworkAddress = value;
                              _networkWasChosen = value != null;
                              _foundPhones = const [];
                              _message = null;
                            }),
                    ),
                  ],
                ),
              ExpansionTile(
                title: const Text('Enter IP manually'),
                children: [
                  TextField(
                    controller: _addressController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Phone IPv4 address',
                      hintText: '192.168.1.24',
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (_) {
                      if (!_busy) _connect();
                    },
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: _busy ? null : _connect,
                    child: const Text('Test this address'),
                  ),
                ],
              ),
            ] else
              const Text(
                'The LAN diagnostic is available on Android and Windows.',
              ),
            if (_message != null) ...[
              const SizedBox(height: 16),
              Text(_message!, key: const Key('lan-test-result')),
            ],
            const SizedBox(height: 24),
            const Text(
              'Connection check only · Pairing, saving, and sync are still being built.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
