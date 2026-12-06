import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../devices/lan_diagnostic_panel.dart';
import '../inbox/inbox_panel.dart';
import '../inbox/note_editor_page.dart';
import '../inbox/recycle_bin_panel.dart';
import '../inbox/txt_file_service.dart';
import '../tasks/tasks_panel.dart';
import '../settings/settings_panel.dart';
import '../../settings/appearance_settings.dart';
import '../../data/local_item_repository.dart';
import '../../sync/noise_lan_node.dart';

enum PactSection { inbox, tasks, bin, devices, settings }

extension on PactSection {
  String get label => switch (this) {
    PactSection.inbox => 'Notes',
    PactSection.tasks => 'Tasks',
    PactSection.bin => 'Bin',
    PactSection.devices => 'Devices',
    PactSection.settings => 'Settings',
  };

  IconData get icon => switch (this) {
    PactSection.inbox => Icons.inbox_outlined,
    PactSection.tasks => Icons.check_circle_outline,
    PactSection.bin => Icons.delete_outline,
    PactSection.devices => Icons.devices_outlined,
    PactSection.settings => Icons.settings_outlined,
  };

  IconData get selectedIcon => switch (this) {
    PactSection.inbox => Icons.inbox,
    PactSection.tasks => Icons.check_circle,
    PactSection.bin => Icons.delete,
    PactSection.devices => Icons.devices,
    PactSection.settings => Icons.settings,
  };
}

class PactShell extends StatefulWidget {
  const PactShell({
    super.key,
    this.openRepository,
    required this.appearance,
    this.txtFiles,
    this.incomingTextFiles,
  });

  final Future<ItemStore> Function()? openRepository;
  final AppearanceController appearance;
  final TxtFileService? txtFiles;
  final IncomingTextFiles? incomingTextFiles;

  @override
  State<PactShell> createState() => _PactShellState();
}

class _PactShellState extends State<PactShell> {
  PactSection selectedSection = PactSection.inbox;
  Future<ItemStore>? _storeFuture;
  Future<NoiseLanNode>? _nodeFuture;
  IncomingTextFiles? _incomingTextFiles;
  bool _openingExternalText = false;
  bool _externalTextArrivedWhileOpening = false;
  int _inboxRevision = 0;

  @override
  void initState() {
    super.initState();
    _incomingTextFiles =
        widget.incomingTextFiles ??
        (Platform.isAndroid ? AndroidTextIntentService() : null);
    _incomingTextFiles?.listen(() {
      if (_openingExternalText) {
        _externalTextArrivedWhileOpening = true;
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_drainExternalText());
        });
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_drainExternalText());
    });
  }

  Future<void> _drainExternalText() async {
    final incoming = _incomingTextFiles;
    if (incoming == null || _openingExternalText || !mounted) return;
    _openingExternalText = true;
    try {
      while (mounted) {
        final document = await incoming.takePending();
        if (document == null || !mounted) break;
        final repository = await _openStore();
        if (!mounted) break;
        setState(() => selectedSection = PactSection.inbox);
        final saved = await Navigator.of(context).push<bool>(
          MaterialPageRoute(
            builder: (_) => NoteEditorPage(
              repository: repository,
              appearance: widget.appearance,
              txtFiles: widget.txtFiles ?? const NativeTxtFileService(),
              initialText: document.body,
              fileName: document.name,
            ),
          ),
        );
        if (saved == true && mounted) {
          setState(() => _inboxRevision++);
        }
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open text file: $error')),
        );
      }
    } finally {
      _openingExternalText = false;
      if (_externalTextArrivedWhileOpening && mounted) {
        _externalTextArrivedWhileOpening = false;
        unawaited(_drainExternalText());
      }
    }
  }

  Future<ItemStore> _openStore() async {
    final pending = _storeFuture ??=
        widget.openRepository?.call() ?? LocalItemRepository.openDefault();
    try {
      return await pending;
    } catch (_) {
      if (identical(_storeFuture, pending)) _storeFuture = null;
      rethrow;
    }
  }

  Future<NoiseLanNode> _openNode() async {
    final pending = _nodeFuture ??= () async {
      final store = await _openStore();
      if (store is! LocalItemRepository) {
        throw StateError('Secure sync needs the local PACT database.');
      }
      return NoiseLanNode.open(store);
    }();
    try {
      return await pending;
    } catch (_) {
      if (identical(_nodeFuture, pending)) _nodeFuture = null;
      rethrow;
    }
  }

  @override
  void dispose() {
    _incomingTextFiles?.dispose();
    final node = _nodeFuture;
    if (node != null) {
      unawaited(node.then((value) => value.close()).catchError((_) {}));
    }
    final pending = _storeFuture;
    if (pending != null && widget.openRepository == null) {
      unawaited(pending.then((store) => store.close()).catchError((_) {}));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sections = PactSection.values;
    final selectedIndex = sections.indexOf(selectedSection);

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 720;
        // Keep the Devices state mounted while navigating. Its listener and
        // pairing session belong to the open app, not the visible tab.
        // Recreate Inbox when reopened so it reads items received during sync.
        final content = IndexedStack(
          index: selectedSection == PactSection.devices ? 0 : 1,
          children: [
            LanDiagnosticPanel(openNode: _openNode),
            switch (selectedSection) {
              PactSection.inbox => InboxPanel(
                key: ValueKey('inbox-$_inboxRevision'),
                openRepository: _openStore,
                appearance: widget.appearance,
                txtFiles: widget.txtFiles,
                openDevices: () =>
                    setState(() => selectedSection = PactSection.devices),
                openTasks: () =>
                    setState(() => selectedSection = PactSection.tasks),
              ),
              PactSection.bin => RecycleBinPanel(openRepository: _openStore),
              PactSection.tasks => TasksPanel(openRepository: _openStore),
              PactSection.devices => const SizedBox.shrink(),
              PactSection.settings => SettingsPanel(
                appearance: widget.appearance,
                openRepository: _openStore,
                openDevices: () =>
                    setState(() => selectedSection = PactSection.devices),
                openBin: () =>
                    setState(() => selectedSection = PactSection.bin),
              ),
            },
          ],
        );

        return Scaffold(
          appBar: AppBar(
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const _MonolithAccordMark(size: 26),
                const SizedBox(width: 10),
                const Text(
                  'PACT',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.4,
                  ),
                ),
              ],
            ),
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(1),
              child: Divider(
                height: 1,
                thickness: 1,
                color: Theme.of(context).colorScheme.outlineVariant
                    .withValues(alpha: 0.25),
              ),
            ),
            actions: [
              if (selectedSection != PactSection.devices)
                IconButton(
                  tooltip: 'Open Devices and sync',
                  onPressed: () =>
                      setState(() => selectedSection = PactSection.devices),
                  icon: const Icon(Icons.sync),
                ),
            ],
          ),
          body: wide
              ? Row(
                  children: [
                    SizedBox(
                      width: 250,
                      child: NavigationDrawer(
                        selectedIndex: selectedIndex,
                        onDestinationSelected: (index) =>
                            setState(() => selectedSection = sections[index]),
                        children: [
                          const Padding(
                            padding: EdgeInsets.fromLTRB(24, 24, 16, 12),
                            child: Text(
                              'YOUR SPACE',
                              style: TextStyle(
                                fontSize: 11,
                                letterSpacing: 1.5,
                              ),
                            ),
                          ),
                          for (final section in sections)
                            NavigationDrawerDestination(
                              icon: Icon(section.icon),
                              selectedIcon: Icon(section.selectedIcon),
                              label: Text(
                                section == PactSection.bin
                                    ? 'Recycle Bin'
                                    : section.label,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(child: content),
                  ],
                )
              : content,
          bottomNavigationBar: wide
              ? null
              : NavigationBar(
                  selectedIndex: selectedIndex,
                  onDestinationSelected: (index) {
                    setState(() => selectedSection = sections[index]);
                  },
                  destinations: [
                    for (final section in sections)
                      NavigationDestination(
                        icon: Icon(section.icon),
                        selectedIcon: Icon(section.selectedIcon),
                        label: section.label,
                      ),
                  ],
                ),
        );
      },
    );
  }
}

class _MonolithAccordMark extends StatelessWidget {
  const _MonolithAccordMark({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.14),
      decoration: BoxDecoration(
        color: const Color(0xFF06090D),
        borderRadius: BorderRadius.circular(size * 0.28),
        border: Border.all(
          color: theme.colorScheme.primary.withValues(alpha: 0.45),
        ),
      ),
      child: CustomPaint(painter: _MonolithAccordPainter()),
    );
  }
}

class _MonolithAccordPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final pillar1 = Paint()..color = const Color(0xFF0284C7);
    final pillar2 = Paint()..color = const Color(0xFFD97706);
    final pillar3 = Paint()..color = const Color(0xFF059669);
    final line = Paint()
      ..color = Colors.white
      ..strokeWidth = size.height * 0.08
      ..strokeCap = StrokeCap.round;

    final w = size.width;
    final h = size.height;
    final barW = w * 0.2;
    final radius = Radius.circular(barW / 2);

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.1, h * 0.32, barW, h * 0.58),
        radius,
      ),
      pillar1,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.4, h * 0.1, barW, h * 0.8),
        radius,
      ),
      pillar2,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.7, h * 0.22, barW, h * 0.68),
        radius,
      ),
      pillar3,
    );
    canvas.drawLine(
      Offset(w * 0.04, h * 0.56),
      Offset(w * 0.96, h * 0.56),
      line,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
