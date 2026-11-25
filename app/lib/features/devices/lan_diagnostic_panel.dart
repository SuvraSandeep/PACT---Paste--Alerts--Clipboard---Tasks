import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'lan_diagnostic_service.dart';

class LanDiagnosticPanel extends StatefulWidget {
  const LanDiagnosticPanel({super.key});

  @override
  State<LanDiagnosticPanel> createState() => _LanDiagnosticPanelState();
}

class _LanDiagnosticPanelState extends State<LanDiagnosticPanel> {
  final _service = LanDiagnosticService();
  final _addressController = TextEditingController();
  Timer? _stopTimer;
  LanDiagnosticSession? _session;
  List<String> _addresses = const [];
  String? _selectedAddress;
  String? _message;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (Platform.isAndroid) unawaited(_loadAddresses());
  }

  Future<void> _loadAddresses() async {
    try {
      final addresses = await _service.localIpv4Addresses();
      if (mounted) {
        setState(() {
          _addresses = addresses;
          _selectedAddress = addresses.isEmpty ? null : addresses.first;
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

  @override
  void dispose() {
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
              'Temporary local connection check. It sends only a random test code, never your data.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            if (Platform.isAndroid) ...[
              Text('On this phone', style: textTheme.titleMedium),
              const SizedBox(height: 8),
              const Text(
                'Connect the phone and PC to the same Wi-Fi or hotspot. Start the test, then enter this phone’s Wi-Fi IPv4 address in PACT on Windows.',
              ),
              const SizedBox(height: 16),
              if (_session == null && _addresses.isNotEmpty) ...[
                const Text(
                  'Choose the address shown in your phone’s Wi-Fi details:',
                ),
                DropdownButton<String>(
                  value: _selectedAddress,
                  isExpanded: true,
                  items: [
                    for (final address in _addresses)
                      DropdownMenuItem(value: address, child: Text(address)),
                  ],
                  onChanged: (value) =>
                      setState(() => _selectedAddress = value),
                ),
                const SizedBox(height: 8),
              ],
              if (_session == null)
                FilledButton(
                  onPressed: _busy || _selectedAddress == null ? null : _start,
                  child: const Text('Start 10-minute LAN test'),
                )
              else ...[
                SelectableText('Phone IPv4: $_selectedAddress'),
                const SizedBox(height: 8),
                SelectableText('Port: ${_session!.port}'),
                const SizedBox(height: 8),
                SelectableText('Compare code: ${_session!.code}'),
                const SizedBox(height: 16),
                OutlinedButton(
                  onPressed: _stop,
                  child: const Text('Stop LAN test'),
                ),
              ],
            ] else if (Platform.isWindows) ...[
              Text('Connect to phone', style: textTheme.titleMedium),
              const SizedBox(height: 8),
              const Text(
                'In PACT on Android, open Devices and start the LAN test. Enter the phone’s Wi-Fi IPv4 address below.',
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _addressController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Phone IPv4 address',
                  hintText: '10.85.196.48',
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (_) {
                  if (!_busy) _connect();
                },
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _busy ? null : _connect,
                child: const Text('Test connection'),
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
              'Connection check only · Pairing, saving, and sync are not available yet.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
