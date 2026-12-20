import 'package:material_ui/material_ui.dart';

import '../../data/local_item_repository.dart';
import '../../settings/appearance_settings.dart';
import 'about_realm_page.dart';
import 'notes_backup_panel.dart';

class SettingsPanel extends StatelessWidget {
  const SettingsPanel({
    super.key,
    required this.appearance,
    required this.openDevices,
    required this.openBin,
    required this.openRepository,
    this.loadSampleWorkspace,
  });

  final AppearanceController appearance;
  final VoidCallback openDevices;
  final VoidCallback openBin;
  final Future<ItemStore> Function() openRepository;
  final Future<void> Function()? loadSampleWorkspace;

  Future<void> _change(
    BuildContext context,
    Future<void> Function() action,
  ) async {
    try {
      await action();
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save this setting. Try again.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selected = appearance.settings.theme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 800),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('Settings', style: theme.textTheme.headlineMedium),
            const SizedBox(height: 4),
            const Text('Make PACT comfortable on this device.'),
            const SizedBox(height: 24),
            Text('APPEARANCE', style: theme.textTheme.labelLarge),
            const SizedBox(height: 8),
            const Text('Theme choices stay on this device and do not sync.'),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final columns = constraints.maxWidth >= 600 ? 3 : 2;
                const gap = 10.0;
                final width =
                    (constraints.maxWidth - (columns - 1) * gap) / columns;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final option in PactTheme.values)
                      SizedBox(
                        width: width,
                        child: _ThemeTile(
                          option: option,
                          selected: selected == option,
                          onTap: () => _change(
                            context,
                            () => appearance.setTheme(option),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 28),
            Text('EDITOR', style: theme.textTheme.labelLarge),
            const SizedBox(height: 10),
            Card.outlined(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Default text alignment',
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Changes how notes look here. Plain .txt files do not store alignment.',
                    ),
                    const SizedBox(height: 12),
                    SegmentedButton<PactTextAlignment>(
                      segments: const [
                        ButtonSegment(
                          value: PactTextAlignment.left,
                          icon: Icon(Icons.format_align_left),
                          label: Text('Left'),
                        ),
                        ButtonSegment(
                          value: PactTextAlignment.center,
                          icon: Icon(Icons.format_align_center),
                          label: Text('Center'),
                        ),
                        ButtonSegment(
                          value: PactTextAlignment.right,
                          icon: Icon(Icons.format_align_right),
                          label: Text('Right'),
                        ),
                      ],
                      selected: {appearance.settings.alignment},
                      onSelectionChanged: (value) => _change(
                        context,
                        () => appearance.setAlignment(value.first),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            Text('PHOTOS', style: theme.textTheme.labelLarge),
            const SizedBox(height: 8),
            Card.outlined(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile(
                    key: const Key('settings-auto-scan'),
                    secondary: const Icon(Icons.document_scanner_outlined),
                    title: const Text('Read text from new photos'),
                    subtitle: const Text(
                      'Android only. Runs on this device after you save a photo, so search can find its words. Off by default.',
                    ),
                    value: appearance.settings.autoScanPhotos,
                    onChanged: (value) => _change(
                      context,
                      () => appearance.setAutoScanPhotos(value),
                    ),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Text scanning script',
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Pick the writing system in your photos. Latin covers English and most European languages.',
                        ),
                        const SizedBox(height: 8),
                        DropdownButton<PactOcrScript>(
                          key: const Key('settings-ocr-script'),
                          isExpanded: true,
                          value: appearance.settings.ocrScript,
                          onChanged: (value) {
                            if (value != null) {
                              _change(
                                context,
                                () => appearance.setOcrScript(value),
                              );
                            }
                          },
                          items: const [
                            DropdownMenuItem(
                              value: PactOcrScript.latin,
                              child: Text('Latin (English, Spanish, …)'),
                            ),
                            DropdownMenuItem(
                              value: PactOcrScript.devanagari,
                              child: Text('Devanagari (Hindi, Marathi, …)'),
                            ),
                            DropdownMenuItem(
                              value: PactOcrScript.chinese,
                              child: Text('Chinese'),
                            ),
                            DropdownMenuItem(
                              value: PactOcrScript.japanese,
                              child: Text('Japanese'),
                            ),
                            DropdownMenuItem(
                              value: PactOcrScript.korean,
                              child: Text('Korean'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            Text('DEVICES & RECOVERY', style: theme.textTheme.labelLarge),
            const SizedBox(height: 8),
            Card.outlined(
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.devices_outlined),
                    title: const Text('Devices & manual sync'),
                    subtitle: const Text(
                      'Pair devices, sync notes and photos, and check the result.',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: openDevices,
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.delete_outline),
                    title: const Text('Recycle Bin'),
                    subtitle: Text(
                      'Local only · recovery copies are kept ${LocalItemRepository.binRetentionLabel}.',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: openBin,
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Keep Bin items for'),
                              Text(
                                'A shorter time removes older items at the next check.',
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        DropdownButton<int>(
                          key: const Key('settings-bin-days'),
                          value: appearance.settings.binDays,
                          onChanged: (value) {
                            if (value != null) {
                              _change(
                                context,
                                () => appearance.setBinDays(value),
                              );
                            }
                          },
                          items: const [
                            DropdownMenuItem(value: 7, child: Text('7 days')),
                            DropdownMenuItem(value: 30, child: Text('30 days')),
                            DropdownMenuItem(value: 90, child: Text('90 days')),
                            DropdownMenuItem(value: 365, child: Text('1 year')),
                            DropdownMenuItem(
                              value: 3650,
                              child: Text('Until I empty it'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.backup_outlined),
                    title: const Text('Encrypted backup'),
                    subtitle: const Text(
                      'Save or restore notes and photos (up to 200 MB) with your own passphrase.',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push<void>(
                      context,
                      MaterialPageRoute(
                        builder: (_) =>
                            NotesBackupPanel(openRepository: openRepository),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            if (loadSampleWorkspace != null) ...[
              Text('TRY PACT', style: theme.textTheme.labelLarge),
              const SizedBox(height: 8),
              Card.outlined(
                child: ListTile(
                  key: const Key('settings-load-samples'),
                  leading: const Icon(Icons.auto_awesome_outlined),
                  title: const Text('Load sample workspace'),
                  subtitle: const Text(
                    'Adds three clearly labelled fake notes. Safe to repeat; existing notes stay untouched.',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: loadSampleWorkspace,
                ),
              ),
              const SizedBox(height: 24),
            ],
            Text('ABOUT', style: theme.textTheme.labelLarge),
            const SizedBox(height: 8),
            Card.outlined(
              child: ListTile(
                key: const Key('open-about-realm'),
                leading: const Icon(Icons.terminal_rounded),
                title: const Text('About PACT · Enter the Realm'),
                subtitle: const Text(
                  'Personal Archive & Collaboration Tool · Creator, version history & offline arcade',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => AboutRealmPage(
                      appearance: appearance,
                      openRepository: openRepository,
                    ),
                  ),
                ),
              ),
            ),
            if (appearance.error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(appearance.error!),
              ),
          ],
        ),
      ),
    );
  }
}

class _ThemeTile extends StatelessWidget {
  const _ThemeTile({
    required this.option,
    required this.selected,
    required this.onTap,
  });
  final PactTheme option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (label, background, accent, secondary) = switch (option) {
      PactTheme.system => (
        'System',
        const Color(0xFFCBD5E1),
        const Color(0xFF38BDF8),
        const Color(0xFF38BDF8),
      ),
      PactTheme.light => (
        'Light',
        const Color(0xFFF8FAFC),
        const Color(0xFF0284C7),
        const Color(0xFF0284C7),
      ),
      PactTheme.dark => (
        'Dark',
        const Color(0xFF06090D),
        const Color(0xFF38BDF8),
        const Color(0xFF38BDF8),
      ),
      PactTheme.neon => (
        'Neon',
        const Color(0xFF080511),
        const Color(0xFFDD5CFF),
        const Color(0xFFDD5CFF),
      ),
      PactTheme.forest => (
        'Forest',
        const Color(0xFF08120F),
        const Color(0xFF34D399),
        const Color(0xFF34D399),
      ),
      PactTheme.sunset => (
        'Sunset',
        const Color(0xFF170D0B),
        const Color(0xFFFFA45B),
        const Color(0xFFFFA45B),
      ),
      PactTheme.cyberpunk => (
        'Cyberpunk',
        const Color(0xFF030308),
        const Color(0xFF00F0FF),
        const Color(0xFFD946EF),
      ),
    };
    final theme = Theme.of(context);
    return Card.outlined(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: selected ? accent : theme.colorScheme.outlineVariant,
          width: selected ? 1.8 : 1,
        ),
      ),
      child: Semantics(
        button: true,
        selected: selected,
        label: '$label theme',
        excludeSemantics: true,
        child: InkWell(
          key: Key('theme-${option.name}'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  height: 62,
                  decoration: BoxDecoration(
                    color: background,
                    borderRadius: BorderRadius.circular(9),
                    border: option == PactTheme.cyberpunk
                        ? Border.all(color: secondary.withValues(alpha: 0.45))
                        : null,
                  ),
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 35,
                        height: 7,
                        decoration: BoxDecoration(
                          color: accent,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      const SizedBox(height: 9),
                      Container(
                        width: 75,
                        height: 5,
                        color: secondary.withValues(alpha: 0.65),
                      ),
                      const SizedBox(height: 5),
                      Container(
                        width: 55,
                        height: 5,
                        color: secondary.withValues(alpha: 0.35),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: Text(label)),
                    if (selected) const Icon(Icons.check_circle, size: 18),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
