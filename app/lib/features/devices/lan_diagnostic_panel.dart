import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/local_item_repository.dart';
import '../../sync/noise_lan_node.dart';
import '../../sync/pairing_invitation.dart';
import '../../sync/trusted_peer_store.dart';
import 'lan_diagnostic_service.dart';
import 'lan_discovery_service.dart';
import 'qr_matrix.dart';
import 'sync_wakelock.dart';

enum _DevicesStage { overview, invite, join }

class _TrustedPeerView {
  const _TrustedPeerView({
    required this.entry,
    this.hint,
    this.snapshot,
    this.nearby = false,
    this.lastFailed = false,
  });

  final TrustedPeerEntry entry;
  final TrustedPeerEndpointHint? hint;
  final PeerNoteSnapshot? snapshot;
  final bool nearby;
  final bool lastFailed;

  String get displayName =>
      hint?.label ??
      'Device ${TrustedPeerStore.shortFingerprint(entry.peerId)}';
}

class LanDiagnosticPanel extends StatefulWidget {
  const LanDiagnosticPanel({
    super.key,
    this.openNode,
    this.peerStore,
    this.autoCheckNearby = true,
  });

  final Future<NoiseLanNode> Function()? openNode;
  final TrustedPeerStore? peerStore;
  final bool autoCheckNearby;

  @override
  State<LanDiagnosticPanel> createState() => _LanDiagnosticPanelState();
}

class _LanDiagnosticPanelState extends State<LanDiagnosticPanel>
    with SingleTickerProviderStateMixin {
  final _service = LanDiagnosticService();
  late final _discovery = LanDiscoveryService(_service);
  late final TrustedPeerStore _peerStore =
      widget.peerStore ?? const TrustedPeerStore();
  final _invitations = PairingInvitationRegistry();

  final _addressController = TextEditingController();
  final _inviteCodeController = TextEditingController();

  late final AnimationController _radarController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  NoiseLanNode? _node;
  StreamSubscription<PairCandidate>? _pairSubscription;

  _DevicesStage _stage = _DevicesStage.overview;
  String _localLabel = TrustedPeerStore.defaultLocalLabel;
  List<_TrustedPeerView> _trustedPeers = const [];

  // Screen 1: Invite state
  PairingInvitation? _activeInvite;
  LanDiagnosticSession? _session;
  String? _sessionAddress;
  Timer? _inviteExpiryTimer;
  Timer? _inviteTickTimer;
  Timer? _networkWatchTimer;
  int _missingNetworkChecks = 0;
  bool _checkingSessionNetwork = false;
  int _inviteSecondsLeft = 0;

  // Screen 2: Join state
  List<String> _addresses = const [];
  String? _selectedAddress;
  bool _phoneNetworkWasChosen = false;
  List<LanNetworkOption> _networks = const [];
  String? _selectedNetworkAddress;
  bool _networkWasChosen = false;
  List<LanDiscoveredPhone> _foundDevices = const [];
  int _scanGeneration = 0;
  int _checked = 0;
  int _total = 0;
  String? _scanNetworkLabel;
  bool _scanning = false;
  bool _showCameraNotice = false;

  // Screen 3: Bilateral confirmation state
  PairCandidate? _incomingPair;
  PairCandidate? _outboundPair;
  String? _outboundAddress;

  // Screen 4: Sync / status feedback
  String? _syncingPeerId;
  String? _syncPhaseText;
  String? _message;
  bool _busy = false;

  bool _inviteHoldsWakelock = false;

  @override
  void initState() {
    super.initState();
    unawaited(_bootstrap());
  }

  Future<void> _bootstrap() async {
    await _loadPeerStoreAndTrust();
    if (Platform.isAndroid || Platform.isWindows) {
      await _loadAddresses();
    }
  }

  Future<void> _loadPeerStoreAndTrust() async {
    try {
      final meta = await _peerStore.load();
      if (!mounted) return;
      setState(() => _localLabel = meta.localLabel);

      if (widget.openNode == null) return;
      final node = _node ??= await widget.openNode!.call();
      node.localLabel = _localLabel;
      node.invitationValidator = (sessionId, pairCode) =>
          _validatePairSession(sessionId, pairCode);

      await _refreshTrustedPeers(node, meta);
      if (_trustedPeers.isNotEmpty) {
        if (!node.isListening) {
          await node.ensureListening();
        }
        _listenPairRequests(node);
        if (widget.autoCheckNearby) {
          unawaited(_autoPingTrustedPeers(node));
        }
      }
    } catch (_) {
      // Passive startup when repository isn't SQLite (or in minimal tests) stays silent.
    }
  }

  Future<void> _autoPingTrustedPeers(NoiseLanNode node) async {
    for (final peer in _trustedPeers.take(2)) {
      if (!mounted) return;
      final addrs = await _candidateAddressesForPeer(peer);
      if (addrs.isEmpty) continue;
      final port = peer.hint?.port ?? NoiseLanNode.port;
      var nearby = false;
      for (final addr in addrs) {
        try {
          if (await node.pingPeer(
            addr,
            peer.entry.peerId,
            remotePort: port,
            timeout: const Duration(milliseconds: 900),
          )) {
            nearby = true;
            break;
          }
        } on PeerDisconnectedException {
          await _handleRemoteDisconnect(peer.entry.peerId);
          return;
        }
      }
      if (!mounted) return;
      if (nearby != peer.nearby) {
        setState(() {
          _trustedPeers = _trustedPeers
              .map(
                (p) => p.entry.peerId == peer.entry.peerId
                    ? _TrustedPeerView(
                        entry: p.entry,
                        hint: p.hint,
                        snapshot: p.snapshot,
                        nearby: nearby,
                        lastFailed: p.lastFailed,
                      )
                    : p,
              )
              .toList();
        });
      }
    }
  }

  bool _validatePairSession(String? sessionId, String? pairCode) {
    return _invitations.acceptSession(sessionId, shortCode: pairCode);
  }

  void _listenPairRequests(NoiseLanNode node) {
    unawaited(_pairSubscription?.cancel());
    _pairSubscription = node.pairRequests.listen((candidate) {
      if (!mounted) return;
      setState(() {
        _incomingPair = candidate;
        _message = 'Pairing request received. Compare the 12-digit code on both devices.';
      });
    });
  }

  Future<void> _refreshTrustedPeers(
    NoiseLanNode node, [
    TrustedPeerMetadataState? preloadedMeta,
  ]) async {
    final meta = preloadedMeta ?? await _peerStore.load();
    final entries = await node.repository.listTrustedPeers();
    final views = <_TrustedPeerView>[];
    final previousNearby = {
      for (final item in _trustedPeers) item.entry.peerId: item.nearby,
    };
    final previousFailed = {
      for (final item in _trustedPeers) item.entry.peerId: item.lastFailed,
    };
    for (final entry in entries) {
      final snap = await node.repository.peerSnapshotFor(entry.peerId);
      views.add(
        _TrustedPeerView(
          entry: entry,
          hint: meta.peers[entry.peerId],
          snapshot: snap,
          nearby: previousNearby[entry.peerId] ?? false,
          lastFailed: previousFailed[entry.peerId] ?? false,
        ),
      );
    }
    if (mounted) {
      setState(() {
        _localLabel = meta.localLabel;
        _trustedPeers = views;
      });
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
        setState(
          () => _message = 'Could not inspect network interfaces: $error',
        );
      }
    }
  }

  Future<void> _editLocalLabel() async {
    final controller = TextEditingController(text: _localLabel);
    final updated = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Device name'),
        content: TextField(
          key: const Key('devices-label-input'),
          controller: controller,
          maxLength: 24,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Shown during pairing',
            hintText: 'e.g. Pixel Pocket, Work Laptop',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (updated == null || !mounted) return;
    final state = await _peerStore.setLocalLabel(updated);
    if (!mounted) return;
    setState(() => _localLabel = state.localLabel);
    if (_node != null) _node!.localLabel = state.localLabel;
  }

  // --- Screen 1: Invite ("Show pairing code") ---
  Future<void> _startInvitation() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _stage = _DevicesStage.invite;
      _message = null;
      _incomingPair = null;
      _outboundPair = null;
    });
    try {
      final networks = await _discovery.localNetworks();
      final chosen = LanDiscoveryService.chooseNetworkAddress(
        networks,
        selectedAddress: _selectedAddress,
        preserveSelection: _phoneNetworkWasChosen,
      );
      final localIps = networks.map((n) => n.address).toList();
      if (!mounted) return;
      setState(() {
        _addresses = localIps;
        _selectedAddress = chosen;
        _phoneNetworkWasChosen =
            _phoneNetworkWasChosen && networks.any((n) => n.address == chosen);
      });
      if (chosen == null) {
        setState(
          () => _message = 'No local Wi-Fi or hotspot IP found. Connect both phones to the same Wi-Fi or hotspot, then retry.',
        );
        return;
      }

      final node = _node ??= await _requireOpenNode();
      node.localLabel = _localLabel;
      node.advertisedAddresses = localIps;
      node.invitationValidator = (sessionId, pairCode) =>
          _validatePairSession(sessionId, pairCode);
      await node.ensureListening();
      _listenPairRequests(node);

      if (!_inviteHoldsWakelock) {
        await SyncWakelock.acquire();
        _inviteHoldsWakelock = true;
      }
      await _service.stop();
      final session = await _service.start(
        '0.0.0.0',
        securePeerId: node.peerId,
        advertiseLabel: false,
      );
      final actorId = await node.repository.localDeviceId();
      final invite = _invitations.issue(
        peerId: node.peerId,
        actorId: actorId,
        label: _localLabel,
        addresses: [chosen, ...localIps.where((ip) => ip != chosen)],
        noisePort: node.listeningPort,
        diagnosticPort: session.port,
        nonce: session.code,
      );

      if (!mounted) {
        await _service.stop();
        if (_inviteHoldsWakelock) {
          _inviteHoldsWakelock = false;
          await SyncWakelock.release();
        }
        return;
      }

      _stopInviteTimers();
      _inviteExpiryTimer = Timer(PairingInvitation.defaultTtl, () async {
        _invitations.cancel();
        await _service.stop();
        if (_inviteHoldsWakelock) {
          _inviteHoldsWakelock = false;
          await SyncWakelock.release();
        }
        if (mounted) {
          setState(() {
            _activeInvite = null;
            _session = null;
            _sessionAddress = null;
            _inviteSecondsLeft = 0;
            _stage = _DevicesStage.overview;
            _message = 'Pairing code expired after 10 minutes.';
          });
        }
      });

      _inviteSecondsLeft = PairingInvitation.defaultTtl.inSeconds;
      _inviteTickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || _activeInvite == null) return;
        final left = _activeInvite!.remainingAt(DateTime.now()).inSeconds;
        if (left != _inviteSecondsLeft) {
          setState(() => _inviteSecondsLeft = left);
        }
      });

      _missingNetworkChecks = 0;
      _networkWatchTimer = Timer.periodic(
        const Duration(seconds: 5),
        (_) => unawaited(_checkSessionNetwork()),
      );

      setState(() {
        _session = session;
        _sessionAddress = chosen;
        _activeInvite = invite;
      });
    } catch (error) {
      await _service.stop();
      if (mounted) {
        setState(() => _message = 'Could not open pairing invitation: $error');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _stopInviteTimers() {
    _inviteExpiryTimer?.cancel();
    _inviteExpiryTimer = null;
    _inviteTickTimer?.cancel();
    _inviteTickTimer = null;
    _networkWatchTimer?.cancel();
    _networkWatchTimer = null;
  }

  Future<void> _cancelInvitation() async {
    _stopInviteTimers();
    _invitations.cancel();
    await _service.stop();
    if (_inviteHoldsWakelock) {
      _inviteHoldsWakelock = false;
      await SyncWakelock.release();
    }
    if (_trustedPeers.isEmpty) {
      await _node?.stopListening();
    }
    if (mounted) {
      setState(() {
        _activeInvite = null;
        _session = null;
        _sessionAddress = null;
        _inviteSecondsLeft = 0;
        _incomingPair = null;
        _stage = _DevicesStage.overview;
        _message = 'Pairing canceled.';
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
        await _cancelInvitation();
        if (mounted) {
          setState(
            () => _message = 'Network changed. Open Show pairing code again to refresh local addresses.',
          );
        }
      }
    } catch (_) {
      // Transient interface lookup error should not kill invitation.
    } finally {
      _checkingSessionNetwork = false;
    }
  }

  // --- Screen 2: Join ("Find nearby" / "Paste invite" / "Enter address") ---
  Future<void> _openJoinScreen() async {
    setState(() {
      _stage = _DevicesStage.join;
      _foundDevices = const [];
      _showCameraNotice = false;
      _message = null;
    });
    await _loadAddresses();
  }

  Future<void> _findNearbyDevices() async {
    final generation = ++_scanGeneration;
    setState(() {
      _scanning = true;
      _checked = 0;
      _total = 0;
      _scanNetworkLabel = null;
      _foundDevices = const [];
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
          () => _message = 'Connect this device to the same Wi-Fi or hotspot as the other phone, then try again.',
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
          _foundDevices = found;
          _message = found.isEmpty
              ? 'No nearby PACT devices responded on $networkLabel. Make sure the other device has Show pairing code open on the same Wi-Fi or hotspot (some guest Wi-Fi networks isolate devices). Try another network or enter its pairing code/IP below.'
              : 'Found ${found.length} PACT ${found.length == 1 ? 'device' : 'devices'}. Choose the matching device to view the 12-digit code.';
        });
      }
    } catch (error) {
      if (mounted && generation == _scanGeneration) {
        setState(() => _message = 'Could not search nearby: $error');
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
      _message = 'Nearby search stopped.';
    });
  }

  Future<void> _connectManualAddress() async {
    _scanGeneration++;
    setState(() {
      _busy = true;
      _scanning = false;
      _foundDevices = const [];
      _message = null;
    });
    try {
      final result = await _service.probe(_addressController.text);
      if (mounted) {
        setState(() {
          _foundDevices = [
            LanDiscoveredPhone(
              address: _addressController.text.trim(),
              code: result.code,
              peerId: result.peerId,
              label: result.label,
            ),
          ];
          _message =
              'Found device (${result.code}). Tap Pair to compare the 12-digit safety code.';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _message =
              'Could not reach that address. Check that both devices share Wi-Fi or a hotspot and the pairing code screen is open. ($error)',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pairFromInviteText() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final invitation = PairingInvitation.parse(_inviteCodeController.text);
      final node = _node ??= await _requireOpenNode();
      node.localLabel = _localLabel;
      final localNetworks = await _discovery.localNetworks();
      final localIps = localNetworks.map((n) => n.address).toList();
      node.advertisedAddresses = localIps;
      await node.ensureListening();
      _listenPairRequests(node);

      PairCandidate? candidate;
      String? workingAddress;
      Object? lastErr;
      for (final addr in invitation.addresses.take(4)) {
        try {
          candidate = await node.requestPairing(
            addr,
            invitation.peerId,
            remotePort: invitation.noisePort,
            sessionId: invitation.sessionId,
            senderLabel: _localLabel,
            senderAddresses: localIps,
          );
          workingAddress = addr;
          break;
        } catch (err) {
          lastErr = err;
          if (err is FormatException &&
              err.message.contains('Pairing code expired')) {
            rethrow;
          }
        }
      }
      if (candidate == null || workingAddress == null) {
        throw StateError(
          'These phones cannot reach each other. Join the same Wi-Fi or one phone\'s hotspot, then try again. ($lastErr)',
        );
      }
      if (!mounted) return;
      setState(() {
        _outboundPair = candidate;
        _outboundAddress = workingAddress;
        _message = 'Compare the 12-digit safety code on both phones.';
      });
    } on PairingInvitationExpiredException catch (expired) {
      if (mounted) setState(() => _message = expired.message);
    } catch (error) {
      if (mounted) setState(() => _message = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _promptShortPairCode(String deviceName) async {
    final controller = TextEditingController();
    final raw = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Enter code for $deviceName'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Enter the 6-character short code (e.g. K7P-4M9) shown under the QR code on the other device.',
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('devices-short-code-dialog-input'),
              controller: controller,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: 'Short pairing code',
                hintText: 'K7P-4M9',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('devices-short-code-submit-btn'),
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const Text('Verify & Connect'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (raw == null) return null;
    return PairingInvitation.normalizeShortCode(raw);
  }

  Future<void> _pairNearbyDevice(LanDiscoveredPhone device) async {
    final id = device.peerId;
    if (id == null) return;
    final enteredCode = await _promptShortPairCode(
      device.label ?? 'Device (${TrustedPeerStore.shortFingerprint(id)})',
    );
    if (!mounted || enteredCode == null || enteredCode.isEmpty) return;

    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final refreshed = await _discovery.refreshCandidate(device);
      if (!mounted) return;
      final node = _node ??= await _requireOpenNode();
      node.localLabel = _localLabel;
      final localNetworks = await _discovery.localNetworks();
      final localIps = localNetworks.map((n) => n.address).toList();
      node.advertisedAddresses = localIps;
      await node.ensureListening();
      _listenPairRequests(node);

      final candidate = await node.requestPairing(
        refreshed.address,
        id,
        pairCode: enteredCode,
        senderLabel: _localLabel,
        senderAddresses: localIps,
      );
      if (!mounted) return;
      setState(() {
        _foundDevices = [refreshed];
        _outboundPair = candidate;
        _outboundAddress = refreshed.address;
        _message = 'Compare the 12-digit code on both devices.';
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _foundDevices = const [];
          _message = 'Pairing could not start: $error';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // --- Screen 3: Mutual Approval / Rejection ---
  Future<void> _confirmPair(PairCandidate candidate, {String? directIp}) async {
    setState(() {
      _busy = true;
      _message = 'Waiting for approval on the other device…';
    });
    try {
      final node = _node ??= await _requireOpenNode();
      final isOutbound =
          _outboundPair != null && _outboundPair!.peerId == candidate.peerId;

      final bool mutuallyApproved;
      if (isOutbound) {
        final targetAddr = directIp ?? candidate.listenAddresses.first;
        mutuallyApproved = await node.confirmMutualPairing(
          targetAddr,
          candidate.peerId,
          approved: true,
          remotePort: candidate.listenPort,
        );
      } else {
        mutuallyApproved = await node.recordLocalPairDecision(
          candidate.peerId,
          approved: true,
        );
      }

      if (!mutuallyApproved) {
        if (!mounted) return;
        _invitations.cancel();
        _stopInviteTimers();
        await _service.stop();
        if (_inviteHoldsWakelock) {
          _inviteHoldsWakelock = false;
          await SyncWakelock.release();
        }
        setState(() {
          _incomingPair = null;
          _outboundPair = null;
          _outboundAddress = null;
          _activeInvite = null;
          _session = null;
          _stage = _DevicesStage.overview;
          _message = 'The other device did not confirm pairing (declined or timed out). No notes were shared.';
        });
        return;
      }

      await node.repository.trustVerifiedPeer(
        candidate.peerId,
        actorId: candidate.actorId,
      );
      final addrs = <String>{
        ?directIp,
        ...candidate.listenAddresses,
      }.where((s) => s.isNotEmpty).toList();
      final meta = await _peerStore.upsertPeerHint(
        peerId: candidate.peerId,
        label: candidate.label ?? 'PACT Device',
        addresses: addrs,
        port: candidate.listenPort,
      );

      _invitations.markConsumed(candidate.sessionId);
      _stopInviteTimers();
      await _service.stop();
      if (_inviteHoldsWakelock) {
        _inviteHoldsWakelock = false;
        await SyncWakelock.release();
      }
      await node.ensureListening();
      _listenPairRequests(node);

      await _refreshTrustedPeers(node, meta);
      if (mounted) {
        setState(() {
          _trustedPeers = _trustedPeers
              .map(
                (p) => p.entry.peerId == candidate.peerId
                    ? _TrustedPeerView(
                        entry: p.entry,
                        hint: p.hint,
                        snapshot: p.snapshot,
                        nearby: true,
                      )
                    : p,
              )
              .toList();
          _activeInvite = null;
          _session = null;
          _sessionAddress = null;
          _inviteSecondsLeft = 0;
          _incomingPair = null;
          _outboundPair = null;
          _outboundAddress = null;
          _stage = _DevicesStage.overview;
          _message = 'Paired on both devices! Tap Sync and verify notes anytime both PACT apps are open.';
        });
      }
    } catch (error) {
      if (mounted) {
        final msg = error.toString();
        setState(
          () => _message = msg.contains('changed its journal identity')
              ? 'This device appears to have been reinstalled or reset. Disconnect older entries on both devices and pair fresh.'
              : 'Could not complete pairing: $error',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _rejectPair() async {
    final pendingOutbound = _outboundPair;
    final pendingIncoming = _incomingPair;
    final outboundAddr = _outboundAddress;
    final node = _node;

    if (node != null && pendingOutbound != null && outboundAddr != null) {
      unawaited(
        node
            .confirmMutualPairing(
              outboundAddr,
              pendingOutbound.peerId,
              approved: false,
              remotePort: pendingOutbound.listenPort,
            )
            .catchError((_) => false),
      );
    }
    if (node != null && pendingIncoming != null) {
      unawaited(
        node
            .recordLocalPairDecision(pendingIncoming.peerId, approved: false)
            .catchError((_) => false),
      );
    }

    _invitations.cancel();
    _stopInviteTimers();
    await _service.stop();
    if (_inviteHoldsWakelock) {
      _inviteHoldsWakelock = false;
      await SyncWakelock.release();
    }
    if (_trustedPeers.isEmpty) {
      await _node?.stopListening();
    }
    if (mounted) {
      setState(() {
        _incomingPair = null;
        _outboundPair = null;
        _outboundAddress = null;
        _activeInvite = null;
        _session = null;
        _stage = _DevicesStage.overview;
        _message = 'Pairing stopped. No notes were shared.';
      });
    }
  }

  // --- Screen 4: Sync & Auto-Relocating Reachability ---
  Future<NoiseLanNode> _requireOpenNode() async {
    final open = widget.openNode;
    if (open == null) {
      throw StateError('Secure storage unavailable.');
    }
    return open();
  }

  Future<List<String>> _candidateAddressesForPeer(_TrustedPeerView peer) async {
    final addrs = <String>{...?peer.hint?.addresses, ?_outboundAddress};
    return addrs.take(4).toList();
  }

  Future<String?> _resolveReachablePeerAddress(
    NoiseLanNode node,
    _TrustedPeerView peer,
  ) async {
    final port = peer.hint?.port ?? NoiseLanNode.port;
    final cached = await _candidateAddressesForPeer(peer);
    for (final addr in cached) {
      if (await node.pingPeer(addr, peer.entry.peerId, remotePort: port)) {
        return addr;
      }
    }
    // Cached IP unreachable (common after DHCP lease renewal): relocate on LAN.
    final relocated = await _discovery.relocatePeer(
      targetPort: port,
      verifyIdentity: (addr, p) => node.pingPeer(
        addr,
        peer.entry.peerId,
        remotePort: p,
        timeout: const Duration(milliseconds: 900),
      ),
    );
    if (relocated != null) {
      final meta = await _peerStore.upsertPeerHint(
        peerId: peer.entry.peerId,
        label: peer.displayName,
        addresses: [relocated],
        port: port,
      );
      await _refreshTrustedPeers(node, meta);
    }
    return relocated;
  }

  Future<void> _checkPeerNearby(_TrustedPeerView peer) async {
    setState(() => _busy = true);
    try {
      final node = _node ??= await _requireOpenNode();
      await node.ensureListening();
      _listenPairRequests(node);
      final foundAddr = await _resolveReachablePeerAddress(node, peer);
      final reachable = foundAddr != null;
      if (!mounted) return;
      setState(() {
        _trustedPeers = _trustedPeers
            .map(
              (p) => p.entry.peerId == peer.entry.peerId
                  ? _TrustedPeerView(
                      entry: p.entry,
                      hint: p.hint,
                      snapshot: p.snapshot,
                      nearby: reachable,
                      lastFailed: p.lastFailed,
                    )
                  : p,
            )
            .toList();
        _message = reachable
            ? '${peer.displayName} is nearby ($foundAddr) and ready to sync.'
            : '${peer.displayName} appears offline. Open PACT on both devices on the same Wi-Fi or hotspot. If Windows Wi-Fi is set to Public, switch to Private or tap Sync from Windows.';
      });
    } on PeerDisconnectedException {
      await _handleRemoteDisconnect(peer.entry.peerId);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _formatSyncSummary(int received, int sent, int totalCount) {
    if (received == 0 && sent == 0) {
      return 'Verified · Already up to date · $totalCount ${totalCount == 1 ? 'note' : 'notes'} match. Bin, tasks & files stay local.';
    }
    return 'Verified · Received $received, sent $sent · $totalCount ${totalCount == 1 ? 'note' : 'notes'} match. Bin, tasks & files stay local.';
  }

  String _friendlySyncError(Object error) {
    final text = error.toString();
    if (text.contains('changed its journal identity')) {
      return 'The other device was reinstalled or reset. Disconnect on both phones and pair again.';
    }
    return 'Sync paused. Open PACT on both devices on the same Wi-Fi or hotspot and tap Retry sync. (On Windows, Public Wi-Fi firewall may block phone checks—try syncing from Windows.) Details: $text';
  }

  Future<void> _syncWithPeer(_TrustedPeerView peer) async {
    final node = _node ??= await _requireOpenNode();
    await node.ensureListening();
    _listenPairRequests(node);

    setState(() {
      _busy = true;
      _syncingPeerId = peer.entry.peerId;
      _syncPhaseText = 'Checking nearby…';
      _message = null;
    });

    final port = peer.hint?.port ?? NoiseLanNode.port;
    await SyncWakelock.acquire();
    try {
      final activeAddress =
          await _resolveReachablePeerAddress(node, peer) ??
          (await _candidateAddressesForPeer(peer)).firstOrNull;
      if (activeAddress == null) {
        throw StateError(
          'No reachable network address found for ${peer.displayName}.',
        );
      }

      var caughtUp = false;
      var totalReceived = 0;
      var totalSent = 0;
      final timer = Stopwatch()..start();
      var pass = 0;
      while (timer.elapsed < const Duration(minutes: 3)) {
        pass++;
        if (mounted) {
          setState(() {
            _syncPhaseText = pass == 1
                ? 'Saving changes…'
                : 'Syncing notes… pass $pass';
          });
        }
        final received = await node.syncOnce(
          activeAddress,
          peer.entry.peerId,
          remotePort: port,
        );
        totalReceived += node.lastTransferDelta.received;
        totalSent += node.lastTransferDelta.sent;
        final ack = await node.repository.acknowledgedLocalSequence(
          peer.entry.actorId,
        );
        final remaining = await node.repository.localChangesAfter(ack);
        if (received == 0 && remaining.isEmpty) {
          caughtUp = true;
          break;
        }
      }
      if (!caughtUp) {
        throw StateError(
          'Sync paused at the time limit. Tap Retry sync to continue from saved progress.',
        );
      }

      if (mounted) {
        setState(() => _syncPhaseText = 'Checking both phones…');
      }
      final count = await node.verifyTextInventory(
        activeAddress,
        peer.entry.peerId,
        remotePort: port,
      );
      final meta = await _peerStore.upsertPeerHint(
        peerId: peer.entry.peerId,
        label: peer.displayName,
        addresses: [activeAddress],
        port: port,
      );
      await _refreshTrustedPeers(node, meta);
      if (mounted) {
        setState(() {
          _trustedPeers = _trustedPeers
              .map(
                (p) => p.entry.peerId == peer.entry.peerId
                    ? _TrustedPeerView(
                        entry: p.entry,
                        hint: p.hint,
                        snapshot: p.snapshot,
                        nearby: true,
                        lastFailed: false,
                      )
                    : p,
              )
              .toList();
          _message = _formatSyncSummary(totalReceived, totalSent, count);
        });
      }
    } on PeerDisconnectedException {
      await _handleRemoteDisconnect(peer.entry.peerId);
    } catch (error) {
      if (mounted) {
        setState(() {
          _trustedPeers = _trustedPeers
              .map(
                (p) => p.entry.peerId == peer.entry.peerId
                    ? _TrustedPeerView(
                        entry: p.entry,
                        hint: p.hint,
                        snapshot: p.snapshot,
                        nearby: false,
                        lastFailed: true,
                      )
                    : p,
              )
              .toList();
          _message = _friendlySyncError(error);
        });
      }
    } finally {
      await SyncWakelock.release();
      if (mounted) {
        setState(() {
          _busy = false;
          _syncingPeerId = null;
          _syncPhaseText = null;
        });
      }
    }
  }

  Future<void> _handleRemoteDisconnect(String peerId) async {
    try {
      await _node?.repository.revokePeer(peerId);
      final meta = await _peerStore.removePeerHint(peerId);
      if (_node != null) {
        await _refreshTrustedPeers(_node!, meta);
      }
      if (mounted) {
        setState(
          () => _message = 'The other device disconnected this pairing. Your local notes remain safe. Pair both devices again to sync.',
        );
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _message =
              'The other device disconnected, but PACT could not clear local trust: $error',
        );
      }
    }
  }

  Future<void> _disconnectPeer(_TrustedPeerView peer) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Disconnect ${peer.displayName}?'),
        content: const Text(
          'Already copied notes stay safely on both devices. Local Recycle Bin snapshots stay untouched.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Keep paired'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Disconnect'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    setState(() => _busy = true);
    try {
      final node = _node;
      await node?.repository.revokePeer(peer.entry.peerId);
      final meta = await _peerStore.removePeerHint(peer.entry.peerId);
      if (node != null) {
        await _refreshTrustedPeers(node, meta);
      }
      if (_trustedPeers.isEmpty && _activeInvite == null) {
        await node?.stopListening();
      }
      if (mounted) {
        setState(() {
          _message =
              'Disconnected ${peer.displayName}. Pair again anytime to sync.';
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
    _stopInviteTimers();
    if (_inviteHoldsWakelock) {
      _inviteHoldsWakelock = false;
      unawaited(SyncWakelock.release());
    }
    unawaited(_service.stop());
    unawaited(_pairSubscription?.cancel());
    unawaited(_node?.stopListening());
    _radarController.dispose();
    _addressController.dispose();
    _inviteCodeController.dispose();
    super.dispose();
  }

  void _syncRadarAnimation(BuildContext context) {
    final active =
        (_scanning || _activeInvite != null || _syncingPeerId != null) &&
        !MediaQuery.disableAnimationsOf(context);
    if (active && !_radarController.isAnimating) {
      _radarController.repeat();
    } else if (!active && _radarController.isAnimating) {
      _radarController.stop();
    }
  }

  String _formatCountdown(int totalSeconds) {
    final m = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final s = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  String _formatTwelveDigits(String raw) {
    if (raw.length != 12) return raw;
    return '${raw.substring(0, 3)} ${raw.substring(3, 6)} ${raw.substring(6, 9)} ${raw.substring(9, 12)}';
  }

  String _formatVerifiedTime(DateTime utc) {
    final local = utc.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  Widget _buildRadarHub(BuildContext context, ThemeData theme) {
    final isDark = theme.brightness == Brightness.dark;
    final hasAnyNearby = _trustedPeers.any((p) => p.nearby);
    final activePulse =
        _scanning || _activeInvite != null || _syncingPeerId != null;
    final hasPendingConfirm = _incomingPair != null || _outboundPair != null;

    final statusLabel = _syncingPeerId != null
        ? 'SYNCING'
        : hasAnyNearby
        ? 'NEARBY'
        : _trustedPeers.isNotEmpty
        ? 'PAIRED'
        : activePulse
        ? (_activeInvite != null ? 'INVITING' : 'SEARCHING')
        : hasPendingConfirm
        ? 'CONFIRM'
        : 'STANDBY';
    final statusColor = hasAnyNearby || _syncingPeerId != null
        ? const Color(0xFF34D399)
        : activePulse || _trustedPeers.isNotEmpty || hasPendingConfirm
        ? const Color(0xFF38BDF8)
        : theme.colorScheme.onSurfaceVariant;

    final firstPeer = _trustedPeers.firstOrNull;
    final peerTitle =
        firstPeer?.displayName ??
        (_incomingPair?.label ?? _outboundPair?.label ?? 'Other Device');
    final peerSub = firstPeer != null
        ? (firstPeer.nearby ? 'Nearby' : 'Offline')
        : hasPendingConfirm
        ? 'Confirm code'
        : 'Waiting';

    return Container(
      key: const Key('devices-radar-hub'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0A0F1A) : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: hasAnyNearby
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
              Expanded(
                child: Text(
                  'Local Mesh Sync Hub',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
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
                    connected: hasAnyNearby || hasPendingConfirm,
                    accentColor: theme.colorScheme.primary,
                    okColor: const Color(0xFF34D399),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: InkWell(
                            onTap: _editLocalLabel,
                            borderRadius: BorderRadius.circular(14),
                            child: _HardwareNode(
                              icon: Platform.isAndroid
                                  ? Icons.smartphone
                                  : Icons.laptop_windows,
                              label: _localLabel,
                              sublabel:
                                  _sessionAddress ??
                                  (_addresses.isNotEmpty
                                      ? _addresses.first
                                      : 'Tap to rename'),
                              accent: theme.colorScheme.primary,
                              active: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: _HardwareNode(
                            icon: Icons.devices_other,
                            label: peerTitle,
                            sublabel: peerSub,
                            accent: const Color(0xFF34D399),
                            active: hasAnyNearby || hasPendingConfirm,
                          ),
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

  Widget _buildConfirmPairScreen(
    ThemeData theme,
    PairCandidate candidate, {
    String? directIp,
  }) {
    final shortId = TrustedPeerStore.shortFingerprint(candidate.peerId);
    final label = candidate.label ?? 'Other PACT Device';
    return Card.outlined(
      key: const Key('devices-confirm-screen'),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Confirm on both devices',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Pairing with $label ($shortId). Compare this safety code on both screens. No notes transfer until both approve.',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest.withValues(
                  alpha: 0.5,
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: SelectableText(
                _formatTwelveDigits(candidate.code),
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.5,
                ),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const Key('devices-confirm-pair-btn'),
              onPressed: _busy
                  ? null
                  : () => _confirmPair(candidate, directIp: directIp),
              icon: const Icon(Icons.verified_user_outlined),
              label: const Text('Codes match — Pair'),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              key: const Key('devices-reject-pair-btn'),
              onPressed: _busy ? null : _rejectPair,
              icon: const Icon(Icons.close),
              label: const Text('Codes do not match'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInviteScreen(ThemeData theme) {
    final invite = _activeInvite;
    final session = _session;
    return Card.outlined(
      key: const Key('devices-invite-screen'),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Show pairing code',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (invite != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      _formatCountdown(_inviteSecondsLeft),
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Keep PACT open here. On the other phone or PC, open Devices and choose Scan / Enter pairing code or Find nearby.',
            ),
            const SizedBox(height: 16),
            if (invite != null) ...[
              Center(
                child: QrCodeView(
                  key: const Key('devices-pairing-qr'),
                  data: invite.toUriString(),
                ),
              ),
              const SizedBox(height: 12),
              Center(
                child: Container(
                  key: const Key('devices-short-code-pill'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest.withValues(
                      alpha: 0.65,
                    ),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: SelectableText(
                    'Short code: ${invite.formattedShortCode}',
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.4,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              FilledButton.tonalIcon(
                key: const Key('devices-copy-invite-btn'),
                onPressed: () async {
                  await Clipboard.setData(
                    ClipboardData(text: invite.toUriString()),
                  );
                  if (mounted) {
                    setState(
                      () => _message = 'Copied pairing code. Paste it on the other device under Enter pairing code.',
                    );
                  }
                },
                icon: const Icon(Icons.copy),
                label: const Text('Copy pairing code'),
              ),
            ],
            if (session != null) ...[
              const SizedBox(height: 8),
              ExpansionTile(
                title: const Text('Connection help'),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('Device name: $_localLabel'),
                        const SizedBox(height: 4),
                        SelectableText('6-digit nearby code: ${session.code}'),
                        SelectableText('Local IP: $_sessionAddress'),
                        if (_addresses.length > 1) ...[
                          const SizedBox(height: 8),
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
                            onChanged: (value) async {
                              setState(() {
                                _selectedAddress = value;
                                _phoneNetworkWasChosen = value != null;
                              });
                              await _startInvitation();
                            },
                          ),
                        ],
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: _busy ? null : _startInvitation,
                          child: const Text('Refresh network'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            OutlinedButton.icon(
              key: const Key('devices-cancel-invite-btn'),
              onPressed: _busy ? null : _cancelInvitation,
              icon: const Icon(Icons.close),
              label: const Text('Cancel pairing'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildJoinScreen(ThemeData theme) {
    return Card.outlined(
      key: const Key('devices-join-screen'),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Join nearby device',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () {
                    _scanGeneration++;
                    setState(() {
                      _scanning = false;
                      _stage = _DevicesStage.overview;
                    });
                  },
                  child: const Text('Back'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              'Make sure the other phone has Show pairing code open on the same Wi-Fi or hotspot.',
            ),
            const SizedBox(height: 14),
            if (_networks.isEmpty) ...[
              Container(
                key: const Key('devices-hotspot-guide'),
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.45,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'No Wi-Fi or Hotspot detected',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      '1. Turn on Mobile Hotspot on one phone.\n2. Connect the other phone or PC to that hotspot Wi-Fi.\n3. Tap Refresh networks below.',
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: _loadAddresses,
                        icon: const Icon(Icons.refresh, size: 18),
                        label: const Text('Refresh networks'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                FilledButton.icon(
                  key: const Key('devices-scan-nearby-btn'),
                  onPressed: _scanning ? null : _findNearbyDevices,
                  icon: const Icon(Icons.wifi_find),
                  label: const Text('Find nearby'),
                ),
                OutlinedButton.icon(
                  key: const Key('devices-scan-qr-btn'),
                  onPressed: () =>
                      setState(() => _showCameraNotice = !_showCameraNotice),
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('Scan / Paste code'),
                ),
              ],
            ),
            if (_showCameraNotice)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  'Camera QR capture is not bundled in this build—paste the pairing code copied from the other phone below, or tap Find nearby.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            const SizedBox(height: 14),
            TextField(
              key: const Key('devices-invite-input'),
              controller: _inviteCodeController,
              decoration: const InputDecoration(
                labelText: 'Paste pairing code (pact://pair/v1…)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.tonalIcon(
              key: const Key('devices-invite-connect-btn'),
              onPressed: _busy ? null : _pairFromInviteText,
              icon: const Icon(Icons.link),
              label: const Text('Connect with pairing code'),
            ),
            if (_scanning) ...[
              const SizedBox(height: 14),
              LinearProgressIndicator(
                value: _total == 0 ? null : _checked / _total,
              ),
              const SizedBox(height: 6),
              Text(
                _total == 0
                    ? 'Checking local networks…'
                    : 'Searching ${_scanNetworkLabel ?? 'local Wi-Fi'} · $_checked / $_total',
              ),
              TextButton(
                onPressed: _cancelFind,
                child: const Text('Stop search'),
              ),
            ],
            if (_foundDevices.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text('Nearby PACT devices', style: theme.textTheme.titleMedium),
              const SizedBox(height: 6),
              for (final device in _foundDevices)
                Card.outlined(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    title: Text(
                      device.label ??
                          (device.peerId != null
                              ? 'Device (${TrustedPeerStore.shortFingerprint(device.peerId!)})'
                              : 'PACT Device'),
                    ),
                    subtitle: Text(
                      'Code: ${device.code} · ${device.address}${device.peerId != null ? ' · ID ${TrustedPeerStore.shortFingerprint(device.peerId!)}' : ''}',
                    ),
                    trailing: device.peerId == null
                        ? null
                        : FilledButton(
                            onPressed: _busy
                                ? null
                                : () => _pairNearbyDevice(device),
                            child: const Text('Pair'),
                          ),
                  ),
                ),
            ],
            if (_networks.length > 1)
              ExpansionTile(
                title: const Text('Try another network'),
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
                            _foundDevices = const [];
                            _message = null;
                          }),
                  ),
                ],
              ),
            ExpansionTile(
              key: const Key('devices-manual-ip-expansion'),
              title: const Text('Connection help · Enter address'),
              children: [
                TextField(
                  controller: _addressController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Other device IPv4 address',
                    hintText: '192.168.1.24',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) {
                    if (!_busy) _connectManualAddress();
                  },
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: _busy ? null : _connectManualAddress,
                  child: const Text('Check this address'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTrustedCard(ThemeData theme, _TrustedPeerView peer) {
    final isSyncing = _syncingPeerId == peer.entry.peerId;
    final snap = peer.snapshot;
    final chipColor = isSyncing || peer.nearby
        ? const Color(0xFF34D399)
        : theme.colorScheme.onSurfaceVariant;
    final chipLabel = isSyncing
        ? (_syncPhaseText ?? 'Syncing…')
        : peer.nearby
        ? 'Paired · Nearby'
        : 'Paired · Offline';

    final lastVerifiedLine = snap == null
        ? 'Not verified yet — tap Sync and verify notes when both apps are open.'
        : 'Last verified at ${_formatVerifiedTime(snap.verifiedAt)} · ${snap.notes.length} ${snap.notes.length == 1 ? 'note' : 'notes'}';

    return Card.outlined(
      key: const Key('devices-trusted-card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        peer.displayName,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'ID ${TrustedPeerStore.shortFingerprint(peer.entry.peerId)}',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  key: const Key('devices-peer-status-chip'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: chipColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: chipColor.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Text(
                    chipLabel,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: chipColor,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              lastVerifiedLine,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              key: const Key('devices-sync-verify-btn'),
              onPressed: _busy ? null : () => _syncWithPeer(peer),
              icon: const Icon(Icons.sync),
              label: Text(
                isSyncing
                    ? (_syncPhaseText ?? 'Syncing…')
                    : peer.lastFailed
                    ? 'Retry sync'
                    : 'Sync and verify notes',
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  key: const Key('devices-check-nearby-btn'),
                  onPressed: _busy ? null : () => _checkPeerNearby(peer),
                  icon: const Icon(Icons.sensors),
                  label: const Text('Check nearby'),
                ),
                OutlinedButton.icon(
                  key: const Key('devices-disconnect-btn'),
                  onPressed: _busy ? null : () => _disconnectPeer(peer),
                  icon: const Icon(Icons.link_off),
                  label: const Text('Disconnect'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOverviewScreen(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_trustedPeers.isNotEmpty) ...[
          for (final peer in _trustedPeers) ...[
            _buildTrustedCard(theme, peer),
            const SizedBox(height: 12),
          ],
        ],
        Card.outlined(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _trustedPeers.isEmpty
                      ? 'Add a phone or PC'
                      : 'Add another device',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Either device can show a pairing code, and the other can scan, enter the code, or find it on nearby Wi-Fi/hotspot.',
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    FilledButton.icon(
                      key: const Key('devices-show-pairing-btn'),
                      onPressed: _busy ? null : _startInvitation,
                      icon: const Icon(Icons.qr_code_2),
                      label: const Text('Show pairing code'),
                    ),
                    OutlinedButton.icon(
                      key: const Key('devices-join-nearby-btn'),
                      onPressed: _busy ? null : _openJoinScreen,
                      icon: const Icon(Icons.qr_code_scanner),
                      label: const Text('Scan code / Find nearby'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    _syncRadarAnimation(context);
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final pendingConfirm = _incomingPair ?? _outboundPair;
    final directIp = _incomingPair != null ? null : _outboundAddress;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 580),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(20),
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
              _trustedPeers.isEmpty
                  ? 'Direct Wi-Fi & hotspot sync · Zero accounts or servers.'
                  : 'Sync supported text notes manually whenever both PACT apps are open.',
              style: textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            _buildRadarHub(context, theme),
            const SizedBox(height: 18),
            if (!(Platform.isAndroid ||
                Platform.isWindows ||
                widget.openNode != null))
              const Text(
                'Local device sync is available on Android and Windows.',
                textAlign: TextAlign.center,
              )
            else if (pendingConfirm != null)
              _buildConfirmPairScreen(theme, pendingConfirm, directIp: directIp)
            else
              switch (_stage) {
                _DevicesStage.overview => _buildOverviewScreen(theme),
                _DevicesStage.invite => _buildInviteScreen(theme),
                _DevicesStage.join => _buildJoinScreen(theme),
              },
            if (_message != null) ...[
              const SizedBox(height: 14),
              Card.outlined(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(_message!, key: const Key('lan-test-result')),
                ),
              ),
            ],
            const SizedBox(height: 18),
            const Text(
              'Recycle Bin copies remain private on each device. Tasks, reminders, and files stay local.',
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
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: active ? null : theme.colorScheme.onSurfaceVariant,
          ),
        ),
        Text(
          sublabel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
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
