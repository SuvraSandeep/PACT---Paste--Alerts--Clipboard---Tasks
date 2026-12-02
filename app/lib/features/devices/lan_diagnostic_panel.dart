import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'lan_diagnostic_service.dart';
import 'lan_discovery_service.dart';
import '../../sync/noise_lan_node.dart';

class LanDiagnosticPanel extends StatefulWidget {
  const LanDiagnosticPanel({super.key, this.openNode});
  final Future<NoiseLanNode> Function()? openNode;

  @override
  State<LanDiagnosticPanel> createState() => _LanDiagnosticPanelState();
}

class _LanDiagnosticPanelState extends State<LanDiagnosticPanel>
    with SingleTickerProviderStateMixin {
  final _service = LanDiagnosticService();
  late final _discovery = LanDiscoveryService(_service);
  final _addressController = TextEditingController();
  late final AnimationController _radarController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );
  NoiseLanNode? _node;
  StreamSubscription<PairCandidate>? _pairSubscription;
  PairCandidate? _pendingPair;
  String? _approvedPeerId;
  PairCandidate? _pairedPhone;
  String? _pairedAddress;
  Timer? _stopTimer;
  Timer? _networkWatchTimer;
  LanDiagnosticSession? _session;
  String? _sessionAddress;
  int _missingNetworkChecks = 0;
  bool _checkingSessionNetwork = false;
  List<String> _addresses = const [];
  String? _selectedAddress;
  bool _phoneNetworkWasChosen = false;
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
          if (_session == null && !_busy) {
            _selectedAddress = addresses.isEmpty ? null : addresses.first;
            _phoneNetworkWasChosen = false;
          }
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
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final networks = await _discovery.localNetworks();
      final address = LanDiscoveryService.chooseNetworkAddress(
        networks,
        selectedAddress: _selectedAddress,
        preserveSelection: _phoneNetworkWasChosen,
      );
      if (!mounted) return;
      setState(() {
        _addresses = networks.map((network) => network.address).toList();
        _selectedAddress = address;
        _phoneNetworkWasChosen =
            _phoneNetworkWasChosen &&
            networks.any((network) => network.address == address);
      });
      if (address == null) {
        setState(
          () => _message = 'No local phone IP found. Connect to Wi-Fi or turn on the hotspot, then try again.',
        );
        return;
      }
      final node =
          await (widget.openNode?.call() ??
              Future<NoiseLanNode>.error(
                StateError('Secure storage unavailable.'),
              ));
      _node = node;
      await node.start(address);
      await _pairSubscription?.cancel();
      _pairSubscription = node.pairRequests.listen((candidate) {
        if (mounted) setState(() => _pendingPair = candidate);
      });
      final session = await _service.start(address, securePeerId: node.peerId);
      if (!mounted) {
        await _service.stop();
        await node.stopListening();
        return;
      }
      _stopTimer?.cancel();
      _stopTimer = Timer(const Duration(minutes: 10), () async {
        await _service.stop();
        await _node?.stopListening();
        await _pairSubscription?.cancel();
        _pairSubscription = null;
        _networkWatchTimer?.cancel();
        if (mounted) {
          setState(() {
            _session = null;
            _sessionAddress = null;
            _pendingPair = null;
            _approvedPeerId = null;
            _message = 'LAN test stopped after 10 minutes.';
          });
        }
      });
      setState(() {
        _session = session;
        _sessionAddress = address;
        _approvedPeerId = null;
      });
      _missingNetworkChecks = 0;
      _networkWatchTimer?.cancel();
      _networkWatchTimer = Timer.periodic(
        const Duration(seconds: 5),
        (_) => unawaited(_checkSessionNetwork()),
      );
    } catch (error) {
      await _service.stop();
      await _node?.stopListening();
      if (mounted) {
        setState(() => _message = 'Could not start LAN test: $error');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stop() async {
    _stopTimer?.cancel();
    _networkWatchTimer?.cancel();
    await _service.stop();
    await _node?.stopListening();
    await _pairSubscription?.cancel();
    _pairSubscription = null;
    if (mounted) {
      setState(() {
        _session = null;
        _sessionAddress = null;
        _pendingPair = null;
        _approvedPeerId = null;
        _message = 'LAN test stopped.';
      });
    }
  }

  Future<void> _checkSessionNetwork() async {
    if (_checkingSessionNetwork || _sessionAddress == null) return;
    _checkingSessionNetwork = true;
    try {
      final addresses = await _service.localIpv4Addresses();
      if (!mounted || _sessionAddress == null) return;
      if (addresses.contains(_sessionAddress)) {
        _missingNetworkChecks = 0;
      } else if (++_missingNetworkChecks >= 2) {
        await _stop();
        if (mounted) {
          setState(
            () => _message =
                'The phone network changed. Start a fresh connection test.',
          );
        }
      }
    } catch (_) {
      // A transient interface lookup failure must not end an active test.
    } finally {
      _checkingSessionNetwork = false;
    }
  }

  Future<void> _connect() async {
    // A manual probe supersedes any in-flight subnet search and its old result.
    _scanGeneration++;
    setState(() {
      _busy = true;
      _scanning = false;
      _foundPhones = const [];
      _message = null;
    });
    try {
      final result = await _service.probe(_addressController.text);
      if (mounted) {
        setState(() {
          _message = 'Connected. Compare code ${result.code} with the phone.';
          _foundPhones = result.peerId == null
              ? const []
              : [
                  LanDiscoveredPhone(
                    address: _addressController.text.trim(),
                    code: result.code,
                    peerId: result.peerId,
                  ),
                ];
        });
      }
    } catch (error) {
      String networkHint = '';
      try {
        final networks = await _discovery.localNetworks();
        if (networks.isNotEmpty) {
          networkHint =
              ' This PC currently uses ${networks.first.label}. Check the phone’s current IP under Android Devices → Connection details; an address from an earlier hotspot session may be stale.';
        }
      } catch (_) {
        // Connection failure still has a useful retry message without this hint.
      }
      if (mounted) {
        setState(
          () => _message =
              'Could not connect. Make sure the phone shows a live six-digit code and both devices share Wi-Fi or a hotspot.$networkHint Details: $error',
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
          : keepManualSelection
          ? networks.firstWhere((network) => network.address == address).label
          : networks.length > 1
          ? 'connected networks'
          : networks.first.label;
      final candidates = LanDiscoveryService.candidatesForNetworks(
        networks,
        selectedAddress: keepManualSelection ? address : null,
      );
      setState(() {
        _networks = networks;
        _selectedNetworkAddress = address;
        _networkWasChosen = keepManualSelection;
        _scanNetworkLabel = networkLabel;
        _total = candidates.length;
      });
      if (address == null) {
        setState(
          () => _message = 'Connect this PC to the same Wi-Fi or hotspot as the phone, then try again.',
        );
        return;
      }
      final found = await _discovery.findCandidates(
        candidates,
        isCancelled: () => generation != _scanGeneration,
        maxConcurrent: 32,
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

  Future<void> _pairPhone(LanDiscoveredPhone phone) async {
    final id = phone.peerId;
    if (id == null) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final freshPhone = await _discovery.refreshCandidate(phone);
      if (!mounted) return;
      final node = _node ??= await widget.openNode!();
      try {
        node.peerId;
      } on StateError {
        await node.start('127.0.0.1', listenPort: 0);
      }
      final candidate = await node.requestPairing(freshPhone.address, id);
      if (mounted) {
        setState(() {
          _foundPhones = [freshPhone];
          _pairedPhone = candidate;
          _pairedAddress = freshPhone.address;
          _message = 'Compare the 12-digit pairing code on both devices.';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _foundPhones = const [];
          _message = 'Pairing failed: $error';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _approvePair(PairCandidate candidate) async {
    try {
      await _node!.repository.trustVerifiedPeer(
        candidate.peerId,
        actorId: candidate.actorId,
      );
      if (mounted) {
        if (Platform.isAndroid) {
          // Discovery expires before approval; an approved peer can keep
          // syncing until the user stops, changes network, or exits PACT.
          _stopTimer?.cancel();
          _stopTimer = null;
        }
        setState(() {
          _approvedPeerId = candidate.peerId;
          _pendingPair = null;
          _message = 'Device approved here. Approve the same code on the other device, then sync.';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _message = 'Could not save pairing: $error');
    }
  }

  Future<void> _syncPhone() async {
    final node = _node;
    final phone = _pairedPhone;
    final address = _pairedAddress;
    if (node == null || phone == null || address == null) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      var caughtUp = false;
      final timer = Stopwatch()..start();
      var pass = 0;
      while (timer.elapsed < const Duration(minutes: 3)) {
        pass++;
        if (mounted && pass > 1) {
          setState(() => _message = 'Syncing notes… pass $pass');
        }
        final received = await node.syncOnce(address, phone.peerId);
        final ack = await node.repository.acknowledgedLocalSequence(
          phone.actorId,
        );
        final remaining = await node.repository.localChangesAfter(ack);
        if (received == 0 && remaining.isEmpty) {
          caughtUp = true;
          break;
        }
      }
      if (!caughtUp) {
        throw StateError(
          'The sync time limit was reached. Retry to continue from the saved progress.',
        );
      }
      final count = await node.verifyTextInventory(address, phone.peerId);
      if (mounted) {
        setState(
          () => _message =
              'Verified now: the same $count text notes are on both devices. Tasks and files are not supported yet.',
        );
      }
    } on PeerDisconnectedException {
      try {
        await node.repository.revokePeer(phone.peerId);
      } catch (error) {
        if (mounted) {
          setState(
            () => _message =
                'The phone disconnected, but PACT could not clear the old pairing here: $error',
          );
        }
        return;
      }
      if (mounted) {
        setState(() {
          _approvedPeerId = null;
          _pairedPhone = null;
          _pairedAddress = null;
          _foundPhones = const [];
          _message = 'The phone disconnected this pairing. Your local notes are safe. Pair both devices again to sync.';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _message =
              'Sync did not finish. Your saved items remain on this device. Retry while both apps stay open. Details: $error',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _disconnect() async {
    final peerId = _approvedPeerId;
    if (peerId == null || _busy) return;
    setState(() => _busy = true);
    try {
      await _node?.repository.revokePeer(peerId);
      if (Platform.isAndroid) {
        await _stop();
      } else {
        await _node?.stopListening();
      }
      if (mounted) {
        setState(() {
          _approvedPeerId = null;
          _pairedPhone = null;
          _pairedAddress = null;
          _foundPhones = const [];
          _message = 'Disconnected here. Pair again to sync; the other device may show its old status until it retries.';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _message = 'Could not disconnect: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _scanGeneration++;
    _stopTimer?.cancel();
    _networkWatchTimer?.cancel();
    unawaited(_service.stop());
    unawaited(_pairSubscription?.cancel());
    unawaited(_node?.stopListening());
    _radarController.dispose();
    _addressController.dispose();
    super.dispose();
  }

  void _syncRadarAnimation(BuildContext context) {
    final active =
        (_scanning || (_session != null && _approvedPeerId == null)) &&
        !MediaQuery.disableAnimationsOf(context);
    if (active && !_radarController.isAnimating) {
      _radarController.repeat();
    } else if (!active && _radarController.isAnimating) {
      _radarController.stop();
    }
  }

  Widget _buildRadarHub(BuildContext context, ThemeData theme) {
    final isDark = theme.brightness == Brightness.dark;
    final isPaired = _approvedPeerId != null;
    final peerFound = _foundPhones.isNotEmpty || _pairedPhone != null;
    final activePulse = _scanning || (_session != null && !isPaired);
    final localIp =
        _sessionAddress ??
        _selectedAddress ??
        _selectedNetworkAddress ??
        (_addresses.isNotEmpty ? _addresses.first : null);
    final peerIp = _pairedAddress ?? _foundPhones.firstOrNull?.address;

    final statusLabel = isPaired
        ? 'PAIRED'
        : activePulse
        ? 'DISCOVERING'
        : peerFound
        ? 'FOUND'
        : 'STANDBY';
    final statusColor = isPaired
        ? const Color(0xFF34D399)
        : activePulse || peerFound
        ? const Color(0xFF38BDF8)
        : theme.colorScheme.onSurfaceVariant;

    return Container(
      key: const Key('devices-radar-hub'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0A0F1A) : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isPaired
              ? const Color(0xFF34D399).withValues(alpha: 0.45)
              : theme.colorScheme.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Icon(Icons.radar, size: 18, color: Color(0xFF38BDF8)),
              const SizedBox(width: 8),
              Text(
                'Local Mesh Sync Hub',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: statusColor.withValues(alpha: 0.4)),
                ),
                child: Text(
                  statusLabel,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 132,
            width: double.infinity,
            child: AnimatedBuilder(
              animation: _radarController,
              builder: (context, _) {
                return CustomPaint(
                  painter: _MeshRadarPainter(
                    progress: activePulse ? _radarController.value : 0.35,
                    activePulse: activePulse,
                    connected: isPaired || peerFound,
                    accentColor: theme.colorScheme.primary,
                    okColor: const Color(0xFF34D399),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _HardwareNode(
                          icon: Platform.isAndroid
                              ? Icons.smartphone
                              : Icons.laptop_windows,
                          label: Platform.isAndroid ? 'This Phone' : 'This PC',
                          sublabel: localIp ?? 'Wi-Fi / Hotspot',
                          accent: theme.colorScheme.primary,
                          active: true,
                        ),
                        _HardwareNode(
                          icon: Platform.isAndroid
                              ? Icons.laptop_windows
                              : Icons.smartphone,
                          label: Platform.isAndroid ? 'Peer PC' : 'Peer Phone',
                          sublabel: isPaired
                              ? (peerIp ?? 'Verified peer')
                              : peerFound
                              ? (peerIp ?? 'Ready to pair')
                              : 'Waiting',
                          accent: const Color(0xFF34D399),
                          active: isPaired || peerFound,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    _syncRadarAnimation(context);
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(24),
          children: [
            Text(
              'Devices',
              style: textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              _approvedPeerId == null
                  ? 'Zero cloud · Noise Protocol sync over Wi-Fi or hotspot.'
                  : 'Paired on this device. Sync text notes when both apps are open.',
              style: textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 18),
            _buildRadarHub(context, theme),
            const SizedBox(height: 20),
            if (_approvedPeerId != null) ...[
              Text('Device paired', style: textTheme.titleLarge),
              const SizedBox(height: 8),
              const Text(
                'Pairing is saved here. The other device may be offline; Sync verifies its text notes when reachable.',
              ),
              const SizedBox(height: 20),
              if (Platform.isWindows) ...[
                FilledButton.icon(
                  onPressed: _busy ? null : _syncPhone,
                  icon: const Icon(Icons.sync),
                  label: Text(_busy ? 'Syncing…' : 'Sync and verify notes'),
                ),
                const SizedBox(height: 12),
              ],
              OutlinedButton.icon(
                onPressed: _busy ? null : _disconnect,
                icon: const Icon(Icons.link_off),
                label: const Text('Disconnect'),
              ),
            ] else if (Platform.isAndroid) ...[
              Text('Connect your computer', style: textTheme.titleLarge),
              const SizedBox(height: 8),
              const Text(
                'Keep PACT open on this phone, then press Find phone in PACT on Windows.',
              ),
              const SizedBox(height: 16),
              if (_session == null)
                FilledButton(
                  onPressed: _busy ? null : _start,
                  child: const Text('Make phone discoverable for 10 minutes'),
                )
              else ...[
                Text(
                  _approvedPeerId == null
                      ? 'Ready for your computer'
                      : 'Paired and ready while PACT stays open',
                ),
                const SizedBox(height: 8),
                Text(
                  _session!.code,
                  style: textTheme.headlineLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                SelectableText(
                  'Phone IP: $_sessionAddress',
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
                TextButton(
                  onPressed: _busy
                      ? null
                      : () async {
                          await _stop();
                          if (mounted) await _start();
                        },
                  child: const Text('Refresh after changing networks'),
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
                      onChanged: (value) => setState(() {
                        _selectedAddress = value;
                        _phoneNetworkWasChosen = value != null;
                      }),
                    ),
                  ],
                ),
              if (_session != null)
                ExpansionTile(
                  title: const Text('Connection details'),
                  children: [
                    SelectableText('Phone IP: $_sessionAddress'),
                    SelectableText('Port: ${_session!.port}'),
                  ],
                ),
              if (_pendingPair != null) ...[
                const SizedBox(height: 16),
                Text(
                  'Pairing request from Windows',
                  style: textTheme.titleLarge,
                ),
                const Text(
                  'Compare this 12-digit code with Windows before approving.',
                ),
                SelectableText(
                  _pendingPair!.code,
                  style: textTheme.headlineMedium,
                  textAlign: TextAlign.center,
                ),
                FilledButton(
                  onPressed: _busy ? null : () => _approvePair(_pendingPair!),
                  child: const Text('Codes match — approve Windows'),
                ),
              ],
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
                          if (phone.peerId != null) ...[
                            const SizedBox(height: 8),
                            FilledButton(
                              onPressed: _busy ? null : () => _pairPhone(phone),
                              child: const Text('Pair this phone'),
                            ),
                          ],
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
              if (_pairedPhone != null) ...[
                const SizedBox(height: 16),
                Text('Confirm secure pairing', style: textTheme.titleLarge),
                const Text(
                  'Compare this 12-digit code with the phone. Approve on both devices.',
                ),
                SelectableText(
                  _pairedPhone!.code,
                  style: textTheme.headlineMedium,
                  textAlign: TextAlign.center,
                ),
                FilledButton(
                  onPressed: _busy ? null : () => _approvePair(_pairedPhone!),
                  child: const Text('Codes match — approve phone'),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: _busy ? null : _syncPhone,
                  child: const Text('Sync Inbox now'),
                ),
              ],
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
              'Pairing requires matching 12-digit codes on both devices. Inbox sync runs when you tap Sync Inbox now on Windows.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _HardwareNode extends StatelessWidget {
  const _HardwareNode({
    required this.icon,
    required this.label,
    required this.sublabel,
    required this.accent,
    required this.active,
  });

  final IconData icon;
  final String label;
  final String sublabel;
  final Color accent;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final nodeColor = active
        ? accent
        : theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.45);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: nodeColor.withValues(alpha: active ? 0.16 : 0.06),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: nodeColor.withValues(alpha: active ? 0.8 : 0.3),
              width: active ? 1.8 : 1,
            ),
          ),
          child: Icon(icon, size: 26, color: nodeColor),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: active ? null : theme.colorScheme.onSurfaceVariant,
          ),
        ),
        Text(
          sublabel,
          style: TextStyle(
            fontFamily: 'monospace',
            fontSize: 10,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _MeshRadarPainter extends CustomPainter {
  _MeshRadarPainter({
    required this.progress,
    required this.activePulse,
    required this.connected,
    required this.accentColor,
    required this.okColor,
  });

  final double progress;
  final bool activePulse;
  final bool connected;
  final Color accentColor;
  final Color okColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 0.42);
    final maxRadius = size.height * 0.56;

    // Concentric radar wave rings
    final ringCount = activePulse ? 3 : 2;
    for (var i = 0; i < ringCount; i++) {
      final phase = activePulse
          ? ((progress + i / ringCount) % 1.0)
          : (i + 1) / (ringCount + 1);
      final radius = 16 + phase * maxRadius;
      final alpha = activePulse ? (1.0 - phase) * 0.38 : 0.14;
      final paint = Paint()
        ..color = (connected ? okColor : accentColor).withValues(alpha: alpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4;
      canvas.drawCircle(center, radius, paint);
    }

    // Horizontal link beam between phone and PC nodes
    final leftX = 72.0;
    final rightX = size.width - 72.0;
    final y = size.height * 0.42;
    final beamPaint = Paint()
      ..color = (connected ? okColor : accentColor).withValues(
        alpha: connected ? 0.65 : 0.22,
      )
      ..strokeWidth = connected ? 2.2 : 1.2
      ..style = PaintingStyle.stroke;

    const dashWidth = 6.0;
    const dashSpace = 5.0;
    var x = leftX;
    while (x < rightX) {
      final nextX = (x + dashWidth).clamp(leftX, rightX);
      canvas.drawLine(Offset(x, y), Offset(nextX, y), beamPaint);
      x += dashWidth + dashSpace;
    }
  }

  @override
  bool shouldRepaint(covariant _MeshRadarPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.activePulse != activePulse ||
      oldDelegate.connected != connected;
}
