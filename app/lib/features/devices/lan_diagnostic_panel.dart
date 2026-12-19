import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/local_item_repository.dart';
import '../../sync/noise_lan_node.dart';
import '../../sync/pairing_invitation.dart';
import '../../sync/trusted_peer_store.dart';
import '../../sync/web_relay_client.dart';
import '../../sync/web_relay_scope_loader.dart';
import '../../sync/web_sync_controller.dart';
import '../inbox/system_bridge.dart';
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

class _PersonGrantView {
  const _PersonGrantView(this.grant, this.preview);
  final ViewShareGrant grant;
  final String preview;
}

class DevicesBackController {
  bool Function()? _handler;
  bool handleBack() => _handler?.call() ?? false;
}

class LanDiagnosticPanel extends StatefulWidget {
  const LanDiagnosticPanel({
    super.key,
    this.openNode,
    this.peerStore,
    this.autoCheckNearby = true,
    this.webRelayClient,
    this.backController,
  });

  final Future<NoiseLanNode> Function()? openNode;
  final TrustedPeerStore? peerStore;
  final bool autoCheckNearby;
  final WebRelayClient? webRelayClient;
  final DevicesBackController? backController;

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
  final _webCodeController = TextEditingController();
  final _scrollController = ScrollController();
  late final WebSyncController _webController = widget.webRelayClient != null
      ? WebSyncController(relayClient: widget.webRelayClient)
      : WebSyncController.instance;
  WebRelayClient get _webRelay => _webController.relayClient;
  bool _webBusy = false;
  bool _webUrlCopied = false;
  bool _clipboardSyncEnabled = false;
  bool _clipboardBusy = false;
  String? _lastClipboardHash;
  Timer? _clipboardSyncTimer;
  final PlatformSystemBridge _systemBridge = PlatformSystemBridge();
  String? _webMessage;
  WebSyncScope? _preferredWebScope;

  late final AnimationController _radarController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  NoiseLanNode? _node;
  StreamSubscription<PairCandidate>? _pairSubscription;
  StreamSubscription<IncomingViewOffer>? _viewOfferSubscription;
  StreamSubscription<void>? _viewSavedSubscription;
  Timer? _receivedExpiryTimer;

  _DevicesStage _stage = _DevicesStage.overview;
  String _localLabel = TrustedPeerStore.defaultLocalLabel;
  List<_TrustedPeerView> _trustedPeers = const [];
  List<_TrustedPeerView> _personPeers = const [];
  Map<String, List<_PersonGrantView>> _personGrants = const {};
  final Map<String, DateTime> _verifiedPersonGrants = {};
  List<ReceivedViewNote> _receivedViewNotes = const [];
  PeerRelationship _pairingRelationship = PeerRelationship.ownDevice;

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
    widget.backController?._handler = _handleBack;
    _webController.addListener(_onWebSessionsChanged);
    unawaited(_bootstrap());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _consumeWebConnectionRequest();
    });
  }

  bool _handleBack() {
    if (_stage == _DevicesStage.invite) {
      unawaited(_cancelInvitation());
      return true;
    }
    if (_stage == _DevicesStage.join) {
      setState(() => _stage = _DevicesStage.overview);
      return true;
    }
    return false;
  }

  void _onWebSessionsChanged() {
    if (mounted) setState(() {});
    if (mounted) _consumeWebConnectionRequest();
  }

  void _consumeWebConnectionRequest() {
    if (_webBusy || !_webController.hasPendingConnection) return;
    final request = _webController.takeConnectionRequest();
    if (request == null) return;
    _webCodeController.text = request.input;
    _preferredWebScope = request.preferredScope;
    unawaited(_connectWebBrowser());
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
      node.clipboardReader ??= () async =>
          (await Clipboard.getData('text/plain'))?.text ?? '';
      node.clipboardWriter ??= (text) =>
          Clipboard.setData(ClipboardData(text: text));
      node.invitationValidator = (sessionId, pairCode, relationship) =>
          _validatePairSession(sessionId, pairCode, relationship);

      await _refreshTrustedPeers(node, meta);
      if (_trustedPeers.isNotEmpty || _personPeers.isNotEmpty) {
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

  bool _validatePairSession(
    String? sessionId,
    String? pairCode,
    PeerRelationship relationship,
  ) {
    return _invitations.active?.relationship == relationship &&
        _invitations.acceptSession(sessionId, shortCode: pairCode);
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
    unawaited(_viewOfferSubscription?.cancel());
    _viewOfferSubscription = node.viewOffers.listen(
      (offer) => unawaited(_confirmIncomingViewOffer(node, offer)),
    );
    unawaited(_viewSavedSubscription?.cancel());
    _viewSavedSubscription = node.viewSaved.listen((_) {
      unawaited(_refreshReceivedViewNotes(node));
    });
  }

  Future<void> _refreshReceivedViewNotes(NoiseLanNode node) async {
    final notes = await node.repository.receivedViewNotes();
    if (mounted) {
      setState(() => _receivedViewNotes = notes);
      _scheduleReceivedExpiry(node);
    }
  }

  void _scheduleReceivedExpiry(NoiseLanNode node) {
    _receivedExpiryTimer?.cancel();
    _clipboardSyncTimer?.cancel();
    final expiries = [
      ..._receivedViewNotes.map((note) => note.expiresAt),
      ..._personGrants.values.expand(
        (grants) => grants.map((entry) => entry.grant.expiresAt),
      ),
    ];
    if (expiries.isEmpty) return;
    final soonest = expiries.reduce((a, b) => a.isBefore(b) ? a : b);
    final remaining = soonest.difference(DateTime.now().toUtc());
    _receivedExpiryTimer = Timer(
      remaining > Duration.zero ? remaining : Duration.zero,
      () => unawaited(_refreshTrustedPeers(node)),
    );
  }

  Future<void> _confirmIncomingViewOffer(
    NoiseLanNode node,
    IncomingViewOffer offer,
  ) async {
    if (!mounted) {
      node.decideIncomingViewOffer(offer, accept: false);
      return;
    }
    final sender = _personPeers
        .where((p) => p.entry.peerId == offer.senderPeerId)
        .firstOrNull;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Receive one shared note?'),
        content: Text(
          '${sender?.displayName ?? 'A verified person'} offers one view-only note. You will see its text after accepting. It expires ${_formatVerifiedTime(offer.expiresAt)}. Keep PACT open until saved.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Decline'),
          ),
          FilledButton(
            key: const Key('person-accept-note-btn'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Accept note'),
          ),
        ],
      ),
    );
    node.decideIncomingViewOffer(offer, accept: accepted == true);
  }

  Future<void> _refreshTrustedPeers(
    NoiseLanNode node, [
    TrustedPeerMetadataState? preloadedMeta,
  ]) async {
    final meta = preloadedMeta ?? await _peerStore.load();
    final entries = await node.repository.listOwnDevices();
    final people = await node.repository.listPeople();
    final received = await node.repository.receivedViewNotes();
    final personGrants = <String, List<_PersonGrantView>>{};
    for (final person in people) {
      final grants = await node.repository.activeViewGrantsForPerson(
        person.peerId,
      );
      personGrants[person.peerId] = [
        for (final grant in grants)
          if (await node.repository.activeTextNote(grant.itemId)
              case final note?)
            _PersonGrantView(grant, note.body.replaceAll('\n', ' ')),
      ];
    }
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
        _personPeers = [
          for (final entry in people)
            _TrustedPeerView(entry: entry, hint: meta.peers[entry.peerId]),
        ];
        _personGrants = personGrants;
        _verifiedPersonGrants.removeWhere(
          (id, _) => !personGrants.values.any(
            (grants) => grants.any((entry) => entry.grant.id == id),
          ),
        );
        _receivedViewNotes = received;
      });
      _scheduleReceivedExpiry(node);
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
  Future<void> _startInvitation([
    PeerRelationship relationship = PeerRelationship.ownDevice,
  ]) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _stage = _DevicesStage.invite;
      _message = null;
      _incomingPair = null;
      _outboundPair = null;
      _pairingRelationship = relationship;
    });
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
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
      node.invitationValidator = (sessionId, pairCode, relation) =>
          _validatePairSession(sessionId, pairCode, relation);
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
        relationship: relationship,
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
    if (_trustedPeers.isEmpty && _personPeers.isEmpty) {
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
  Future<void> _openJoinScreen([
    PeerRelationship relationship = PeerRelationship.ownDevice,
  ]) async {
    setState(() {
      _pairingRelationship = relationship;
      _stage = _DevicesStage.join;
      _foundDevices = const [];
      _showCameraNotice = false;
      _message = null;
    });
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
    await _loadAddresses();
    if (mounted && _stage == _DevicesStage.join) {
      unawaited(_findNearbyDevices());
    }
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
              ? 'No PACT device found on $networkLabel. Keep Show code open on the other device and check both use the same Wi-Fi or hotspot. Guest Wi-Fi may block devices from seeing each other. Try again or use Connection help below.'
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
    _scanGeneration++;
    setState(() {
      _busy = true;
      _scanning = false;
      _message = null;
    });
    try {
      final invitation = PairingInvitation.parse(_inviteCodeController.text);
      if (invitation.relationship != _pairingRelationship) {
        throw const FormatException(
          'This code is for a different kind of pairing. Choose the matching My device or People option first.',
        );
      }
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
            relationship: invitation.relationship,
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
        _pairingRelationship = candidate!.relationship;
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
        relationship: _pairingRelationship,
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
          relationship: candidate.relationship,
        );
      } else {
        mutuallyApproved = await node.recordLocalPairDecision(
          candidate.peerId,
          approved: true,
          relationship: candidate.relationship,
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

      if (candidate.relationship == PeerRelationship.person) {
        await node.repository.trustPerson(
          candidate.peerId,
          actorId: candidate.actorId,
        );
      } else {
        await node.repository.trustOwnDevice(
          candidate.peerId,
          actorId: candidate.actorId,
        );
      }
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
          _message = candidate.relationship == PeerRelationship.person
              ? 'Person paired. Only a note you explicitly choose can be offered; your personal notes stay private.'
              : 'Paired on both devices! Tap Sync and verify anytime both PACT apps are open.';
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
              relationship: pendingOutbound.relationship,
            )
            .catchError((_) => false),
      );
    }
    if (node != null && pendingIncoming != null) {
      unawaited(
        node
            .recordLocalPairDecision(
              pendingIncoming.peerId,
              approved: false,
              relationship: pendingIncoming.relationship,
            )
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
    if (_trustedPeers.isEmpty && _personPeers.isEmpty) {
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
    final node = await open();
    node.clipboardReader ??= () async =>
        (await Clipboard.getData('text/plain'))?.text ?? '';
    node.clipboardWriter ??= (text) =>
        Clipboard.setData(ClipboardData(text: text));
    return node;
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

  Future<String?> _resolvePersonAddress(
    NoiseLanNode node,
    _TrustedPeerView person,
  ) async {
    final port = person.hint?.port ?? NoiseLanNode.port;
    for (final address in person.hint?.addresses ?? const <String>[]) {
      if (await node.pingPeer(
        address,
        person.entry.peerId,
        remotePort: port,
        relationship: PeerRelationship.person,
      )) {
        return address;
      }
    }
    final relocated = await _discovery.relocatePeer(
      targetPort: port,
      verifyIdentity: (address, candidatePort) => node.pingPeer(
        address,
        person.entry.peerId,
        remotePort: candidatePort,
        timeout: const Duration(milliseconds: 900),
        relationship: PeerRelationship.person,
      ),
    );
    if (relocated != null) {
      final meta = await _peerStore.upsertPeerHint(
        peerId: person.entry.peerId,
        label: person.displayName,
        addresses: [relocated],
        port: port,
      );
      await _refreshTrustedPeers(node, meta);
    }
    return relocated;
  }

  Future<void> _shareOneNoteWithPerson(_TrustedPeerView person) async {
    final node = _node ??= await _requireOpenNode();
    if (!mounted) return;
    final search = TextEditingController();
    LocalItem? selected;
    try {
      selected = await showModalBottomSheet<LocalItem>(
        context: context,
        isScrollControlled: true,
        builder: (sheetContext) => StatefulBuilder(
          builder: (sheetContext, refresh) => Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              MediaQuery.viewInsetsOf(sheetContext).bottom + 16,
            ),
            child: SizedBox(
              height: MediaQuery.sizeOf(sheetContext).height * 0.65,
              child: Column(
                children: [
                  const Text('Choose one note to share'),
                  const SizedBox(height: 8),
                  TextField(
                    key: const Key('person-note-search'),
                    controller: search,
                    decoration: const InputDecoration(
                      labelText: 'Find a note',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => refresh(() {}),
                  ),
                  Expanded(
                    child: FutureBuilder<List<LocalItem>>(
                      future: node.repository.listItems(query: search.text),
                      builder: (context, result) {
                        if (!result.hasData) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        final notes = result.data!;
                        if (notes.isEmpty) {
                          return const Center(
                            child: Text('No matching notes.'),
                          );
                        }
                        return ListView.builder(
                          itemCount: notes.length,
                          itemBuilder: (context, index) => ListTile(
                            title: Text(
                              notes[index].body.replaceAll('\n', ' '),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () =>
                                Navigator.pop(sheetContext, notes[index]),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    } finally {
      search.dispose();
    }
    if (selected == null || !mounted) return;
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Share with ${person.displayName}?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 140,
              child: SingleChildScrollView(
                child: SelectableText(selected!.body),
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Only this note will be offered as a view-only copy for 24 hours. The other person must accept it while both apps are open. They may keep a copy after viewing; revoking cannot erase that copy.',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('person-send-note-btn'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Offer this note'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    setState(() {
      _busy = true;
      _message = 'Finding ${person.displayName}…';
    });
    try {
      await node.ensureListening();
      _listenPairRequests(node);
      final current = await node.repository.activeTextNote(selected.id);
      if (current == null || current.body != selected.body) {
        throw StateError(
          'The selected note changed. Review it and share again.',
        );
      }
      final address = await _resolvePersonAddress(node, person);
      if (address == null) {
        throw StateError(
          'The other person is offline. Keep PACT open on both devices and retry on the same Wi-Fi or hotspot.',
        );
      }
      final active = await node.repository.activeViewGrantsForNote(selected.id);
      final prior = active
          .where((g) => g.peerId == person.entry.peerId)
          .firstOrNull;
      final grant =
          prior ??
          await node.repository.grantViewAccess(
            itemId: selected.id,
            personPeerId: person.entry.peerId,
            expiresAt: DateTime.now().toUtc().add(const Duration(hours: 24)),
          );
      final saved = await node.sendViewNote(
        address,
        person.entry.peerId,
        grant.id,
        remotePort: person.hint?.port ?? NoiseLanNode.port,
      );
      if (!saved) await node.repository.revokeViewGrant(grant.id);
      await _refreshTrustedPeers(node);
      if (mounted) {
        setState(
          () => _message = saved
              ? 'Shared note accepted and saved on ${person.displayName}\'s device. It is view-only until ${_formatVerifiedTime(grant.expiresAt)}.'
              : '${person.displayName} declined or did not accept. No note body was delivered.',
        );
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _message =
              'Note was not confirmed as delivered. Keep PACT open on both devices and retry. $error',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _openReceivedViewNote(ReceivedViewNote note) {
    if (!note.expiresAt.isAfter(DateTime.now().toUtc())) {
      if (_node != null) unawaited(_refreshReceivedViewNotes(_node!));
      return;
    }
    Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => _ReceivedViewNotePage(note: note)),
    );
  }

  Future<void> _revokePersonGrant(
    _TrustedPeerView person,
    _PersonGrantView entry,
  ) async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Stop future access?'),
        content: Text(
          'This stops new delivery of this note to ${person.displayName}. A copy already accepted on their device, or saved outside PACT, cannot be erased remotely.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Keep access'),
          ),
          FilledButton(
            key: Key('revoke-grant-${entry.grant.id}'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Stop future access'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    final node = _node;
    if (node == null) return;
    setState(() => _busy = true);
    try {
      await node.repository.revokeViewGrant(entry.grant.id);
      await _refreshTrustedPeers(node);
      if (mounted) {
        setState(
          () => _message =
              'Future access stopped. Already accepted copies may remain.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifyPersonGrant(
    _TrustedPeerView person,
    _PersonGrantView entry,
  ) async {
    final node = _node ??= await _requireOpenNode();
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      await node.ensureListening();
      final address = await _resolvePersonAddress(node, person);
      if (address == null) {
        throw StateError(
          'Recipient is offline. Open PACT on both devices and retry.',
        );
      }
      final matched = await node.verifyViewNote(
        address,
        person.entry.peerId,
        entry.grant.id,
        remotePort: person.hint?.port ?? NoiseLanNode.port,
      );
      if (mounted) {
        setState(() {
          if (matched) {
            _verifiedPersonGrants[entry.grant.id] = DateTime.now().toUtc();
          }
          _message = matched
              ? 'Verified this accepted copy on ${person.displayName}\'s device now. This is a point-in-time check.'
              : 'The accepted copy was missing or different. No match is confirmed.';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() => _message = 'Could not verify this copy. $error');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _disconnectPerson(_TrustedPeerView person) async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Disconnect ${person.displayName}?'),
        content: const Text(
          'This stops new note offers and removes shared copies received from this person on this device. It cannot erase copies already received on their device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Keep connected'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Disconnect'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    final node = _node;
    if (node == null) return;
    await node.repository.revokePeer(person.entry.peerId);
    final meta = await _peerStore.removePeerHint(person.entry.peerId);
    await _refreshTrustedPeers(node, meta);
    if (_trustedPeers.isEmpty &&
        _personPeers.isEmpty &&
        _activeInvite == null) {
      await node.stopListening();
    }
  }

  String _formatSyncSummary(
    int received,
    int sent,
    int totalCount,
    int photos,
  ) {
    final library =
        '$totalCount ${totalCount == 1 ? 'note' : 'notes'} and $photos ${photos == 1 ? 'photo' : 'photos'} match';
    if (received == 0 && sent == 0) {
      return 'Verified · $library. Tasks and Bin recovery copies stay local.';
    }
    return 'Verified · Received $received, sent $sent notes · $library. Tasks and Bin recovery copies stay local.';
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
                ? 'Syncing notes and photos…'
                : 'Syncing notes and photos… pass $pass';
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
        setState(
          () => _syncPhaseText = 'Verifying notes and photos on both devices…',
        );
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
          _message = _formatSyncSummary(
            totalReceived,
            totalSent,
            count,
            node.lastVerifiedPhotoCount,
          );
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
      if (_trustedPeers.isEmpty &&
          _personPeers.isEmpty &&
          _activeInvite == null) {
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
    if (widget.backController?._handler == _handleBack) {
      widget.backController?._handler = null;
    }
    _scanGeneration++;
    _stopInviteTimers();
    if (_inviteHoldsWakelock) {
      _inviteHoldsWakelock = false;
      unawaited(SyncWakelock.release());
    }
    unawaited(_service.stop());
    unawaited(_pairSubscription?.cancel());
    unawaited(_viewOfferSubscription?.cancel());
    unawaited(_viewSavedSubscription?.cancel());
    _receivedExpiryTimer?.cancel();
    _clipboardSyncTimer?.cancel();
    unawaited(_node?.stopListening());
    _radarController.dispose();
    _webController.removeListener(_onWebSessionsChanged);
    _addressController.dispose();
    _inviteCodeController.dispose();
    _webCodeController.dispose();
    _scrollController.dispose();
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
                  'Connection status',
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
              candidate.relationship == PeerRelationship.person
                  ? 'Pairing with $label ($shortId) as a person. Compare this code on both screens. Pairing alone shares no notes. Only a note you later select can be offered.'
                  : 'Pairing with $label ($shortId). Only approve a device you own. Compare this code on both screens. Once paired, either device can sync all your text notes; nothing transfers until you tap Sync.',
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
                    _pairingRelationship == PeerRelationship.person
                        ? 'Invite a person'
                        : 'Step 1 · Show this on your other device',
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
            Text(
              _pairingRelationship == PeerRelationship.person
                  ? 'Keep PACT open here. Ask the other person to open Devices, choose Join person invitation, and compare the safety code with you.'
                  : 'Leave this screen open. On your other phone or PC, open Devices and tap Find my device. Both must use the same Wi-Fi or hotspot.',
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
                    'Nearby code: ${invite.formattedShortCode}',
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.4,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'This short code helps identify this device during nearby search. The full link below is the paste fallback.',
                textAlign: TextAlign.center,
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
                      () => _message = 'Copied full pairing link. Paste it under Optional: paste full pairing link on the other device.',
                    );
                  }
                },
                icon: const Icon(Icons.copy),
                label: const Text('Copy full pairing link'),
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
                              await _startInvitation(_pairingRelationship);
                            },
                          ),
                        ],
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => _startInvitation(_pairingRelationship),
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
                    'Step 2 · Find your other device',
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
              'Leave Show code open on your other device. We search the same Wi-Fi or hotspot automatically. Choose its name, enter its short code, then compare the 12-digit safety code on both screens.',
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
                  label: const Text('Search again'),
                ),
                OutlinedButton.icon(
                  key: const Key('devices-scan-qr-btn'),
                  onPressed: () =>
                      setState(() => _showCameraNotice = !_showCameraNotice),
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('About pairing codes'),
                ),
              ],
            ),
            if (_showCameraNotice)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  'This build does not scan pairing QR codes with its camera. Nearby search is the easy route. If your devices cannot see each other, paste the full pairing link below.',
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
                labelText: 'Optional: paste full pairing link',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.tonalIcon(
              key: const Key('devices-invite-connect-btn'),
              onPressed: _busy ? null : _pairFromInviteText,
              icon: const Icon(Icons.link),
              label: const Text('Use pairing link'),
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
        ? 'Not verified yet — tap Sync and verify when both apps are open.'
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
                    : 'Sync and verify',
              ),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              key: Key('peer-allow-clipboard-${peer.entry.peerId}'),
              contentPadding: EdgeInsets.zero,
              value: peer.entry.allowClipboard,
              onChanged: _clipboardBusy
                  ? null
                  : (v) => _togglePeerClipboard(peer, v),
              title: const Text('Allow Clipboard Get/Push'),
              subtitle: const Text(
                'Off by default · Let this paired device read or set clipboard',
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  key: Key('peer-get-clipboard-${peer.entry.peerId}'),
                  onPressed: _clipboardBusy || _busy
                      ? null
                      : () => _pullClipboardFromPeer(peer),
                  icon: const Icon(Icons.content_paste_go),
                  label: const Text('Get Clipboard'),
                ),
                OutlinedButton.icon(
                  key: Key('peer-send-clipboard-${peer.entry.peerId}'),
                  onPressed: _clipboardBusy || _busy
                      ? null
                      : () => _pushClipboardToPeer(peer),
                  icon: const Icon(Icons.upload_outlined),
                  label: const Text('Send Clipboard'),
                ),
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

  Future<void> _connectWebBrowser() async {
    final input = _webCodeController.text.trim();
    if (input.isEmpty) {
      setState(
        () => _webMessage =
            'Enter the 6-character code or paste the QR URL from PACT Web.',
      );
      return;
    }
    setState(() {
      _webBusy = true;
      _webMessage = 'Checking the browser code…';
    });
    WebPreparedSession? prepared;
    try {
      final node = _node ??= await _requireOpenNode();
      prepared = await _webRelay.startPairing(input);
      if (!mounted) {
        prepared.wipeKeys();
        return;
      }
      await _openWebApprovalDialog(node.repository, prepared);
    } catch (e) {
      prepared?.wipeKeys();
      if (mounted) {
        setState(
          () => _webMessage = 'Could not open browser access choices. $e',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _webBusy = false);
        _consumeWebConnectionRequest();
      }
    }
  }

  Future<void> _openWebApprovalDialog(
    LocalItemRepository repo,
    WebPreparedSession prepared,
  ) async {
    final folders = (await repo.listCollections('folder'))
        .where((f) => !f.isLocked)
        .toList(growable: false);
    final unlockedIds = folders.map((f) => f.id).toSet();
    final topics = (await repo.listCollections('topic'))
        .where(
          (t) => unlockedIds.contains(
            t.parentFolderId ?? LocalItemRepository.inboxFolderId,
          ),
        )
        .toList(growable: false);
    final items = await repo.listCollectionItems();
    if (!mounted) {
      prepared.wipeKeys();
      return;
    }

    final scopes = <String, WebSyncScope>{
      'all_notes': WebSyncScope(
        kind: WebSyncScopeKind.allNotes,
        label: 'All active notes',
      ),
      for (final f in folders)
        'folder:${f.id}': WebSyncScope(
          kind: WebSyncScopeKind.folder,
          targetId: f.id,
          label: 'Folder · ${f.name}',
        ),
      for (final t in topics)
        'topic:${t.id}': WebSyncScope(
          kind: WebSyncScopeKind.topic,
          targetId: t.id,
          label: 'Topic · ${t.name}',
        ),
      for (final item in items.take(20))
        'note:${item.id}': WebSyncScope(
          kind: WebSyncScopeKind.singleNote,
          targetId: item.id,
          label: 'Single note · ${_singleLinePreview(item.body)}',
        ),
      'clipboard_only': const WebSyncScope(
        kind: WebSyncScopeKind.clipboardOnly,
        label: 'Clipboard sync only',
      ),
    };

    final preferred = _preferredWebScope;
    _preferredWebScope = null;
    final preferredKey = switch (preferred?.kind) {
      WebSyncScopeKind.allNotes => 'all_notes',
      WebSyncScopeKind.folder => 'folder:${preferred!.targetId}',
      WebSyncScopeKind.topic => 'topic:${preferred!.targetId}',
      WebSyncScopeKind.singleNote => 'note:${preferred!.targetId}',
      WebSyncScopeKind.clipboardOnly => 'clipboard_only',
      null => null,
    };
    if (preferredKey != null && !scopes.containsKey(preferredKey)) {
      if (preferred?.kind == WebSyncScopeKind.singleNote &&
          await repo.activeTextNote(
                preferred!.targetId!,
                includeLocked: false,
              ) !=
              null) {
        scopes[preferredKey] = preferred;
      } else {
        throw StateError(
          'This note or folder is private or no longer available to share.',
        );
      }
    }
    if (!mounted) {
      prepared.wipeKeys();
      return;
    }
    var selectedKey = preferredKey ?? 'all_notes';
    var allowCopy = false;
    var accessMode = WebAccessMode.viewOnly;
    var allowClipboard = selectedKey == 'clipboard_only';

    final decision = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final theme = Theme.of(context);
          final effectiveClip =
              allowClipboard ||
              accessMode == WebAccessMode.admin ||
              selectedKey == 'clipboard_only';
          return AlertDialog(
            title: const Text('Confirm browser Safety Code'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      children: [
                        Text(
                          '12-DIGIT SAFETY CODE',
                          style: theme.textTheme.labelSmall?.copyWith(
                            letterSpacing: 1.1,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        SelectableText(
                          prepared.safetyCode,
                          key: const Key('web-safety-code-text'),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.2,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Only approve if all 12 digits match the browser screen.',
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    key: const Key('web-scope-dropdown'),
                    initialValue: selectedKey,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'What to share',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final entry in scopes.entries)
                        DropdownMenuItem(
                          value: entry.key,
                          child: Text(
                            entry.value.label,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        setDialogState(() {
                          selectedKey = value;
                          if (value == 'clipboard_only') {
                            allowClipboard = true;
                          }
                        });
                      }
                    },
                  ),
                  if (items.isNotEmpty)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        key: const Key('web-pick-any-note-btn'),
                        onPressed: () async {
                          final picked = await _pickAnyWebNote(repo);
                          if (picked == null || !dialogContext.mounted) return;
                          final key = 'note:${picked.id}';
                          scopes[key] = WebSyncScope(
                            kind: WebSyncScopeKind.singleNote,
                            targetId: picked.id,
                            label:
                                'Single note · ${_singleLinePreview(picked.body)}',
                          );
                          setDialogState(() => selectedKey = key);
                        },
                        icon: const Icon(Icons.search, size: 18),
                        label: const Text('Pick from all notes…'),
                      ),
                    ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<WebAccessMode>(
                    key: const Key('web-access-mode-dropdown'),
                    initialValue: accessMode,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Browser access level',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final mode in WebAccessMode.values)
                        DropdownMenuItem(
                          value: mode,
                          child: Text(switch (mode) {
                            WebAccessMode.viewOnly =>
                              'View only (read + Refresh)',
                            WebAccessMode.reviewWrite =>
                              'Review & save (popup approval on phone)',
                            WebAccessMode.admin =>
                              'Admin (write + refresh + clipboard)',
                          }, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        setDialogState(() {
                          accessMode = value;
                          if (value == WebAccessMode.admin) {
                            allowCopy = true;
                            allowClipboard = true;
                          }
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    key: const Key('web-allow-copy-switch'),
                    contentPadding: EdgeInsets.zero,
                    value: allowCopy,
                    onChanged: (v) => setDialogState(() => allowCopy = v),
                    title: const Text('Allow "Copy text" in browser'),
                  ),
                  SwitchListTile(
                    key: const Key('web-allow-clipboard-switch'),
                    contentPadding: EdgeInsets.zero,
                    value: effectiveClip,
                    onChanged:
                        accessMode == WebAccessMode.admin ||
                            selectedKey == 'clipboard_only'
                        ? null
                        : (v) => setDialogState(() => allowClipboard = v),
                    title: const Text('Allow Shared Clipboard Sync'),
                    subtitle: Text(
                      accessMode == WebAccessMode.admin
                          ? 'Included in Admin access'
                          : 'Let browser pull or push clipboard text',
                    ),
                  ),
                  Text(
                    'Tasks, Recycle Bin, locked private folders, and photo files never leave this device.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                key: const Key('web-deny-btn'),
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Deny'),
              ),
              FilledButton(
                key: const Key('web-approve-btn'),
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text('Approve ${accessMode.label}'),
              ),
            ],
          );
        },
      ),
    );

    if (decision != true) {
      await _webRelay.deny(prepared);
      if (mounted) {
        setState(() => _webMessage = 'Browser request declined.');
      }
      return;
    }

    final scope = scopes[selectedKey]!;
    final notes = await loadScopedWebNotes(repo, scope);
    final effectiveClipboard =
        allowClipboard ||
        accessMode == WebAccessMode.admin ||
        scope.kind == WebSyncScopeKind.clipboardOnly;
    final active = await _webRelay.approveAndSend(
      prepared: prepared,
      scope: scope,
      allowCopy: allowCopy,
      accessMode: accessMode,
      allowClipboard: effectiveClipboard,
      notes: notes,
    );
    if (!mounted) return;
    _webCodeController.clear();
    _webController.addSession(active);
    setState(() {
      _webMessage =
          'Approved ${active.accessMode.label} for ${active.scope.label} (${active.syncedCount} notes).';
    });
  }

  Future<LocalItem?> _pickAnyWebNote(LocalItemRepository repo) async {
    final search = TextEditingController();
    try {
      return await showModalBottomSheet<LocalItem>(
        context: context,
        isScrollControlled: true,
        builder: (sheetCtx) => StatefulBuilder(
          builder: (context, setSheet) => Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: search,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    labelText: 'Search all active notes',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setSheet(() {}),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 300,
                  child: FutureBuilder<List<LocalItem>>(
                    future: repo.listCollectionItems(query: search.text),
                    builder: (context, snap) {
                      final list = snap.data ?? const [];
                      if (list.isEmpty) {
                        return const Center(child: Text('No matching notes.'));
                      }
                      return ListView.builder(
                        itemCount: list.length,
                        itemBuilder: (_, i) {
                          final item = list[i];
                          return ListTile(
                            title: Text(
                              _singleLinePreview(item.body),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () => Navigator.of(sheetCtx).pop(item),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } finally {
      search.dispose();
    }
  }

  static String _singleLinePreview(String body) {
    final flat = body.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (flat.isEmpty) return '(empty)';
    return flat.length <= 36 ? flat : '${flat.substring(0, 36)}…';
  }

  Future<void> _pushLatestToWeb(WebActiveBrowserSession session) async {
    setState(() => _webBusy = true);
    try {
      final node = _node ??= await _requireOpenNode();
      final notes = await loadScopedWebNotes(node.repository, session.scope);
      final updated = await _webRelay.approveAndSend(
        prepared: session.prepared,
        scope: session.scope,
        allowCopy: session.allowCopy,
        accessMode: session.accessMode,
        allowClipboard: session.allowClipboard,
        notes: notes,
        sendApprove: false,
        previouslySentIds: session.lastPushedIds,
      );
      if (!mounted) return;
      session.syncedCount = updated.syncedCount;
      session.digest = updated.digest;
      session.verifiedAt = updated.verifiedAt;
      session.lastPushedIds = updated.lastPushedIds;
      _webController.notifyUpdated();
      setState(() {
        _message =
            'Sent ${updated.syncedCount} selected notes. Check the browser for its verified count.';
      });
    } catch (e) {
      if (mounted) setState(() => _message = '$e');
    } finally {
      if (mounted) setState(() => _webBusy = false);
    }
  }

  Future<void> _disconnectWebSession(WebActiveBrowserSession session) async {
    setState(() => _webBusy = true);
    try {
      await _webController.removeAndRevoke(session);
    } finally {
      if (mounted) {
        setState(() {
          _webBusy = false;
          _message = 'Disconnected browser session and wiped relay.';
        });
      }
    }
  }

  Future<void> _copyWebUrl() async {
    await Clipboard.setData(
      const ClipboardData(text: WebRelayClient.defaultOrigin),
    );
    if (!mounted) return;
    setState(() => _webUrlCopied = true);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Copied PACT Web website URL.')),
    );
  }

  Future<void> _showWebUrlQrDialog() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('pact-web-qr-dialog'),
        title: const Text('Scan PACT Web URL'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const QrCodeView(data: WebRelayClient.defaultOrigin, size: 196),
            const SizedBox(height: 12),
            SelectableText(
              WebRelayClient.defaultOrigin,
              textAlign: TextAlign.center,
              style: Theme.of(dialogContext).textTheme.bodySmall
                  ?.copyWith(fontFamily: 'monospace'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  String _clipboardDigest(String text) =>
      sha256.convert(utf8.encode(text)).toString();

  Future<void> _togglePeerClipboard(_TrustedPeerView peer, bool allowed) async {
    setState(() => _clipboardBusy = true);
    try {
      final node = _node ??= await _requireOpenNode();
      await node.repository.setPeerClipboardAllowed(
        peer.entry.peerId,
        allowed: allowed,
      );
      final meta = await _peerStore.load();
      await _refreshTrustedPeers(node, meta);
      if (mounted) {
        setState(() {
          _message = allowed
              ? 'Clipboard Get/Push enabled for ${peer.displayName}.'
              : 'Clipboard Get/Push turned off for ${peer.displayName}.';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _message = '$e');
    } finally {
      if (mounted) setState(() => _clipboardBusy = false);
    }
  }

  Future<void> _pullClipboardFromPeer(_TrustedPeerView peer) async {
    setState(() => _clipboardBusy = true);
    try {
      final node = _node ??= await _requireOpenNode();
      final addr = await _resolveReachablePeerAddress(node, peer);
      if (addr == null) {
        throw StateError('${peer.displayName} could not be reached on Wi-Fi.');
      }
      final port = peer.hint?.port ?? NoiseLanNode.port;
      final text = await node.pullClipboard(
        addr,
        peer.entry.peerId,
        remotePort: port,
      );
      _lastClipboardHash = _clipboardDigest(text);
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) {
        setState(() {
          _message = text.isEmpty
              ? '${peer.displayName} clipboard is empty.'
              : 'Copied clipboard from ${peer.displayName}.';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _message = '$e');
    } finally {
      if (mounted) setState(() => _clipboardBusy = false);
    }
  }

  Future<void> _pushClipboardToPeer(_TrustedPeerView peer) async {
    setState(() => _clipboardBusy = true);
    try {
      final data = await Clipboard.getData('text/plain');
      final text = data?.text ?? '';
      if (text.isEmpty) {
        throw StateError('Local clipboard has no text to send.');
      }
      final node = _node ??= await _requireOpenNode();
      final addr = await _resolveReachablePeerAddress(node, peer);
      if (addr == null) {
        throw StateError('${peer.displayName} could not be reached on Wi-Fi.');
      }
      final port = peer.hint?.port ?? NoiseLanNode.port;
      await node.pushClipboard(addr, peer.entry.peerId, text, remotePort: port);
      _lastClipboardHash = _clipboardDigest(text);
      if (mounted) {
        setState(() => _message = 'Sent clipboard to ${peer.displayName}.');
      }
    } catch (e) {
      if (mounted) setState(() => _message = '$e');
    } finally {
      if (mounted) setState(() => _clipboardBusy = false);
    }
  }

  Future<void> _pushClipboardNow() async {
    setState(() => _clipboardBusy = true);
    try {
      final data = await Clipboard.getData('text/plain');
      final text = data?.text ?? '';
      if (text.isEmpty) {
        throw StateError('Local clipboard has no text to send.');
      }
      _lastClipboardHash = _clipboardDigest(text);
      var targets = 0;
      if (_webController.sessions.any(
        (s) => s.allowClipboard || s.accessMode == WebAccessMode.admin,
      )) {
        await _webController.sendClipboardToSessions(text);
        targets++;
      }
      final node = _node;
      if (node != null) {
        for (final peer in _trustedPeers) {
          if (!peer.entry.allowClipboard) continue;
          final addr = (peer.hint?.addresses ?? const []).firstOrNull;
          if (addr == null) continue;
          try {
            await node.pushClipboard(
              addr,
              peer.entry.peerId,
              text,
              remotePort: peer.hint?.port ?? NoiseLanNode.port,
            );
            targets++;
          } catch (_) {}
        }
      }
      if (mounted) {
        setState(() {
          _message = targets == 0
              ? 'Enable Clipboard Sync on a PACT Web session or paired device first.'
              : 'Sent clipboard to connected target(s).';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _message = '$e');
    } finally {
      if (mounted) setState(() => _clipboardBusy = false);
    }
  }

  void _toggleClipboardAutoSync(bool enabled) {
    _clipboardSyncTimer?.cancel();
    _clipboardSyncTimer = null;
    setState(() => _clipboardSyncEnabled = enabled);
    if (!enabled) return;
    _clipboardSyncTimer = Timer.periodic(
      const Duration(seconds: 2),
      (_) => unawaited(_pollAndSyncClipboard()),
    );
  }

  Future<void> _pollAndSyncClipboard() async {
    if (!_clipboardSyncEnabled || _clipboardBusy) return;
    try {
      final data = await Clipboard.getData('text/plain');
      final text = data?.text ?? '';
      if (text.isEmpty) return;
      final digest = _clipboardDigest(text);
      if (digest == _lastClipboardHash) return;
      _lastClipboardHash = digest;
      await _webController.sendClipboardToSessions(text);
      final node = _node;
      if (node != null) {
        for (final peer in _trustedPeers) {
          if (!peer.entry.allowClipboard) continue;
          final addr = (peer.hint?.addresses ?? const []).firstOrNull;
          if (addr == null) continue;
          try {
            await node.pushClipboard(
              addr,
              peer.entry.peerId,
              text,
              remotePort: peer.hint?.port ?? NoiseLanNode.port,
            );
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  Widget _buildPactWebCard(ThemeData theme) {
    final activeSessions = _webController.sessions;
    final hasAnyClipboardTarget =
        activeSessions.any(
          (s) => s.allowClipboard || s.accessMode == WebAccessMode.admin,
        ) ||
        _trustedPeers.any((p) => p.entry.allowClipboard);

    return Card.outlined(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Use PACT in a browser', style: theme.textTheme.titleLarge),
            const SizedBox(height: 6),
            const Text(
              'Use on any computer or phone without installing PACT. Open the website below, then enter the 6-character code or paste the QR URL.',
            ),
            const SizedBox(height: 10),
            InkWell(
              key: const Key('pact-web-url-box'),
              borderRadius: BorderRadius.circular(10),
              onTap: _copyWebUrl,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: theme.colorScheme.outlineVariant),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.public,
                      size: 18,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _webUrlCopied
                                ? 'Website URL · Copied ✓'
                                : 'Website URL (tap to copy)',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: _webUrlCopied
                                  ? theme.colorScheme.primary
                                  : theme.colorScheme.onSurfaceVariant,
                              fontWeight: _webUrlCopied
                                  ? FontWeight.w700
                                  : FontWeight.normal,
                            ),
                          ),
                          const SelectableText(
                            WebRelayClient.defaultOrigin,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: const Key('pact-web-copy-url'),
                      tooltip: 'Copy website URL',
                      onPressed: _copyWebUrl,
                      icon: Icon(
                        _webUrlCopied ? Icons.check : Icons.copy,
                        size: 18,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  key: const Key('pact-web-open-url'),
                  onPressed: () => unawaited(
                    _systemBridge.openHttpsUrl(WebRelayClient.defaultOrigin),
                  ),
                  icon: const Icon(Icons.open_in_browser, size: 17),
                  label: const Text('Open'),
                ),
                OutlinedButton.icon(
                  key: const Key('pact-web-share-url'),
                  onPressed: () => unawaited(
                    _systemBridge.shareText(WebRelayClient.defaultOrigin),
                  ),
                  icon: const Icon(Icons.share_outlined, size: 17),
                  label: const Text('Share'),
                ),
                OutlinedButton.icon(
                  key: const Key('pact-web-qr-url'),
                  onPressed: _showWebUrlQrDialog,
                  icon: const Icon(Icons.qr_code, size: 17),
                  label: const Text('QR'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('web-sync-code-field'),
              controller: _webCodeController,
              enabled: !_webBusy,
              decoration: InputDecoration(
                labelText: '6-character code or PACT Web QR URL',
                hintText: 'e.g. K7M9QP or https://.../connect/v1?...',
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  tooltip: 'Paste from clipboard',
                  onPressed: _webBusy
                      ? null
                      : () async {
                          final data = await Clipboard.getData('text/plain');
                          final text = data?.text?.trim() ?? '';
                          if (text.isNotEmpty) {
                            _webCodeController.text = text;
                          }
                        },
                  icon: const Icon(Icons.content_paste),
                ),
              ),
              textCapitalization: TextCapitalization.characters,
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                key: const Key('web-connect-btn'),
                onPressed: _webBusy ? null : _connectWebBrowser,
                icon: const Icon(Icons.qr_code_2),
                label: Text(_webBusy ? 'Connecting…' : 'Connect browser'),
              ),
            ),
            if (hasAnyClipboardTarget || _clipboardSyncEnabled) ...[
              const SizedBox(height: 12),
              SwitchListTile(
                key: const Key('clipboard-autosync-switch'),
                contentPadding: EdgeInsets.zero,
                value: _clipboardSyncEnabled,
                onChanged: _toggleClipboardAutoSync,
                title: const Text('Live Clipboard Sync (while PACT is open)'),
                subtitle: const Text(
                  'Copies made while PACT is open sync across enabled devices and PACT Web. Android 10+ limits silent reads when PACT is in the background.',
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  key: const Key('web-send-clipboard-btn'),
                  onPressed: _clipboardBusy ? null : _pushClipboardNow,
                  icon: const Icon(Icons.content_paste_go, size: 17),
                  label: const Text('Send Clipboard Now'),
                ),
              ),
            ],
            if (_webMessage != null) ...[
              const SizedBox(height: 8),
              Semantics(
                liveRegion: true,
                child: Text(
                  _webMessage!,
                  key: const Key('web-connection-result'),
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ],
            for (final session in activeSessions) ...[
              const SizedBox(height: 12),
              Card.outlined(
                key: Key('web-session-${session.sid}'),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '${session.scope.label} · ${session.syncedCount} notes',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${session.accessMode.label} · '
                        '${session.allowClipboard ? 'Clipboard allowed' : 'Clipboard off'} · '
                        '${session.allowCopy ? 'Copy allowed' : 'Copy blocked'}',
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: _webBusy
                                ? null
                                : () => _pushLatestToWeb(session),
                            icon: const Icon(Icons.sync),
                            label: const Text('Push latest'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _webBusy
                                ? null
                                : () => _disconnectWebSession(session),
                            icon: const Icon(Icons.link_off),
                            label: const Text('Disconnect'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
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
                      ? 'Connect my phone or PC'
                      : 'Connect another device I own',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'On one device, show a code. On the other, find it and enter that short code. Compare the 12-digit safety code on both, then confirm.',
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    FilledButton.icon(
                      key: const Key('devices-show-pairing-btn'),
                      onPressed: _busy ? null : () => _startInvitation(),
                      icon: const Icon(Icons.qr_code_2),
                      label: const Text('Show code on this device'),
                    ),
                    OutlinedButton.icon(
                      key: const Key('devices-join-nearby-btn'),
                      onPressed: _busy ? null : () => _openJoinScreen(),
                      icon: const Icon(Icons.qr_code_scanner),
                      label: const Text('Find my device'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        _buildPactWebCard(theme),
        const SizedBox(height: 12),
        Card.outlined(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Share with a person', style: theme.textTheme.titleLarge),
                const SizedBox(height: 6),
                const Text(
                  'A person never receives your full note sync. Compare the safety code on both devices. You choose each note separately.',
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: _busy || _node == null
                        ? null
                        : () => _refreshTrustedPeers(_node!),
                    icon: const Icon(Icons.refresh),
                    label: const Text('Refresh access'),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonal(
                      key: const Key('people-invite-btn'),
                      onPressed: _busy
                          ? null
                          : () => _startInvitation(PeerRelationship.person),
                      child: const Text('Invite a person'),
                    ),
                    OutlinedButton(
                      key: const Key('people-join-btn'),
                      onPressed: _busy
                          ? null
                          : () => _openJoinScreen(PeerRelationship.person),
                      child: const Text('Join person invitation'),
                    ),
                  ],
                ),
                for (final person in _personPeers)
                  Card.outlined(
                    key: Key('person-${person.entry.peerId}'),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            person.displayName,
                            style: theme.textTheme.titleMedium,
                          ),
                          const Text('Verified person · Selected notes only'),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            children: [
                              FilledButton.tonal(
                                key: Key('person-share-${person.entry.peerId}'),
                                onPressed: _busy
                                    ? null
                                    : () => _shareOneNoteWithPerson(person),
                                child: const Text('Share one note'),
                              ),
                              OutlinedButton(
                                onPressed: _busy
                                    ? null
                                    : () => _disconnectPerson(person),
                                child: const Text('Disconnect'),
                              ),
                            ],
                          ),
                          if ((_personGrants[person.entry.peerId] ?? const [])
                              .isNotEmpty) ...[
                            const SizedBox(height: 12),
                            Text(
                              'Notes allowed for this person',
                              style: theme.textTheme.titleSmall,
                            ),
                            const Text(
                              'A grant allows an offer; it does not prove delivery. Verify an accepted copy while both apps are open.',
                            ),
                            for (final entry
                                in _personGrants[person.entry.peerId] ??
                                    const <_PersonGrantView>[])
                              ListTile(
                                key: Key('person-grant-${entry.grant.id}'),
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  entry.preview,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  _verifiedPersonGrants.containsKey(
                                        entry.grant.id,
                                      )
                                      ? 'Matched at ${_formatVerifiedTime(_verifiedPersonGrants[entry.grant.id]!)} · Expires ${_formatVerifiedTime(entry.grant.expiresAt)}'
                                      : 'Expires ${_formatVerifiedTime(entry.grant.expiresAt)} · Delivery not verified',
                                ),
                                trailing: PopupMenuButton<String>(
                                  enabled: !_busy,
                                  key: Key('grant-options-${entry.grant.id}'),
                                  tooltip: 'Access options for this note',
                                  onSelected: (action) => action == 'verify'
                                      ? _verifyPersonGrant(person, entry)
                                      : _revokePersonGrant(person, entry),
                                  itemBuilder: (_) => [
                                    const PopupMenuItem(
                                      value: 'verify',
                                      child: Text('Verify copy now'),
                                    ),
                                    const PopupMenuItem(
                                      value: 'revoke',
                                      child: Text('Stop future access'),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ],
                      ),
                    ),
                  ),
                if (_receivedViewNotes.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text('Shared with me', style: theme.textTheme.titleMedium),
                  for (final note in _receivedViewNotes)
                    ListTile(
                      key: Key('received-note-${note.grantId}'),
                      title: Text(
                        note.body.replaceAll('\n', ' '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        'View only · Expires ${_formatVerifiedTime(note.expiresAt)}',
                      ),
                      onTap: () => _openReceivedViewNote(note),
                    ),
                ],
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
          controller: _scrollController,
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
                  ? 'Connect your own devices on the same Wi-Fi or hotspot.'
                  : 'Your devices are paired. Tap Sync and verify while both apps are open.',
              style: textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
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
            const SizedBox(height: 18),
            _buildRadarHub(context, theme),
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
              'Notes and photos sync with your own devices. Recycle Bin copies, tasks, and reminders stay on this device.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _ReceivedViewNotePage extends StatefulWidget {
  const _ReceivedViewNotePage({required this.note});

  final ReceivedViewNote note;

  @override
  State<_ReceivedViewNotePage> createState() => _ReceivedViewNotePageState();
}

class _ReceivedViewNotePageState extends State<_ReceivedViewNotePage> {
  Timer? _expiryTimer;

  @override
  void initState() {
    super.initState();
    final remaining = widget.note.expiresAt.difference(DateTime.now().toUtc());
    if (remaining > Duration.zero) {
      _expiryTimer = Timer(remaining, () {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _expiryTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final expired = !widget.note.expiresAt.isAfter(DateTime.now().toUtc());
    return Scaffold(
      appBar: AppBar(title: const Text('Shared note · View only')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: expired
              ? [const Text('This shared note has expired.')]
              : [
                  Text('Available until ${widget.note.expiresAt.toLocal()}'),
                  const SizedBox(height: 16),
                  SelectableText(widget.note.body),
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
