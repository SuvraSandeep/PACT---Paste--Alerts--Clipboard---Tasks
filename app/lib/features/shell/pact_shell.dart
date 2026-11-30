import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../devices/lan_diagnostic_panel.dart';
import '../inbox/inbox_panel.dart';
import '../inbox/recycle_bin_panel.dart';
import '../inbox/txt_file_service.dart';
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

  String get description => switch (this) {
    PactSection.inbox => 'Your local inbox.',
    PactSection.tasks => 'Tasks and reminders will live here.',
    PactSection.bin => 'Deleted notes on this device.',
    PactSection.devices => 'Pairing and local sync will live here.',
    PactSection.settings => 'Privacy and app settings will live here.',
  };
}

class PactShell extends StatefulWidget {
  const PactShell({
    super.key,
    this.openRepository,
    required this.appearance,
    this.txtFiles,
  });

  final Future<ItemStore> Function()? openRepository;
  final AppearanceController appearance;
  final TxtFileService? txtFiles;

  @override
  State<PactShell> createState() => _PactShellState();
}

class _PactShellState extends State<PactShell> {
  PactSection selectedSection = PactSection.inbox;
  Future<ItemStore>? _storeFuture;
  Future<NoiseLanNode>? _nodeFuture;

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
                openRepository: _openStore,
                appearance: widget.appearance,
                txtFiles: widget.txtFiles,
              ),
              PactSection.bin => RecycleBinPanel(openRepository: _openStore),
              PactSection.devices => const SizedBox.shrink(),
              PactSection.settings => SettingsPanel(
                appearance: widget.appearance,
                openDevices: () =>
                    setState(() => selectedSection = PactSection.devices),
                openBin: () =>
                    setState(() => selectedSection = PactSection.bin),
              ),
              _ => _SectionContent(section: selectedSection),
            },
          ],
        );

        return Scaffold(
          appBar: AppBar(
            title: const Text(
              'PACT',
              style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 1.2),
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

class _SectionContent extends StatelessWidget {
  const _SectionContent({required this.section});

  final PactSection section;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(section.selectedIcon, size: 48),
              const SizedBox(height: 16),
              Text(section.label, style: textTheme.headlineMedium),
              const SizedBox(height: 8),
              Text(
                section.description,
                style: textTheme.bodyLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              const Text(
                'This section is still being built · No sync yet',
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
