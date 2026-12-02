import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../data/local_item_repository.dart';

class RecycleBinPanel extends StatefulWidget {
  const RecycleBinPanel({super.key, required this.openRepository});
  final Future<ItemStore> Function() openRepository;

  @override
  State<RecycleBinPanel> createState() => _RecycleBinPanelState();
}

class _RecycleBinPanelState extends State<RecycleBinPanel> {
  final _search = TextEditingController();
  ItemStore? _store;
  List<BinnedItem> _items = const [];
  bool _loading = true;
  String? _error;
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _refreshTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => unawaited(_load()),
    );
  }

  Future<void> _load() async {
    try {
      final store = _store ??= await widget.openRepository();
      final items = await store.listBin(query: _search.text);
      if (mounted) {
        setState(() {
          _items = items;
          _loading = false;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Could not read the Recycle Bin. Try again.';
        });
      }
    }
  }

  Future<bool> _confirm(String title, String detail, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(detail),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _restore(BinnedItem item) async {
    try {
      await _store!.restoreFromBin(item.id);
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Restored to Notes. It will sync as a new note.'),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not restore this note. Try again.');
      }
    }
  }

  Future<void> _deleteForever(BinnedItem item) async {
    if (!await _confirm(
      'Delete forever?',
      'This removes the recovery copy on this device. It cannot be restored from the Bin. Earlier sync history or backups may still contain the note.',
      'Delete forever',
    )) {
      return;
    }
    try {
      await _store!.deleteForever(item.id);
      await _load();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not delete this note. Try again.');
      }
    }
  }

  Future<void> _empty() async {
    if (!await _confirm(
      'Empty Recycle Bin?',
      'This removes all recovery copies on this device. Earlier sync history or backups may still contain these notes.',
      'Empty Bin',
    )) {
      return;
    }
    try {
      await _store!.emptyBin();
      await _load();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not empty the Recycle Bin. Try again.');
      }
    }
  }

  Future<void> _restoreAll() async {
    try {
      final count = await _store!.restoreAllFromBin();
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Restored $count notes. They will sync as new notes.',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not restore all notes. Try again.');
      }
    }
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 980),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Row(
              children: [
                const Icon(Icons.delete_outline, size: 30),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Recycle Bin',
                    style: theme.textTheme.headlineMedium,
                  ),
                ),
                if (_items.isNotEmpty)
                  PopupMenuButton<String>(
                    tooltip: 'Recycle Bin actions',
                    onSelected: (value) =>
                        value == 'restore' ? _restoreAll() : _empty(),
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'restore',
                        child: Text('Restore all'),
                      ),
                      PopupMenuItem(value: 'empty', child: Text('Empty Bin')),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 8),
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'Only notes deleted on this device appear here. Recovery copies are never synced. They are automatically deleted 30 days after deletion. A restored note returns to Notes and can sync as a new note.',
                ),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              key: const Key('bin-search'),
              controller: _search,
              onChanged: (_) => unawaited(_load()),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: 'Search this Recycle Bin',
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          _search.clear();
                          unawaited(_load());
                        },
                      ),
                border: const OutlineInputBorder(),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
              TextButton(onPressed: _load, child: const Text('Retry')),
            ],
            const SizedBox(height: 16),
            if (_loading)
              const Center(child: CircularProgressIndicator())
            else if (_items.isEmpty)
              const Padding(
                padding: EdgeInsets.all(40),
                child: Center(child: Text('Recycle Bin is empty.')),
              )
            else
              for (final item in _items)
                Card.outlined(
                  clipBehavior: Clip.antiAlias,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                      color: theme.colorScheme.error.withValues(alpha: 0.35),
                    ),
                  ),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(width: 4, color: theme.colorScheme.error),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: theme.colorScheme.error
                                            .withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        'DELETED',
                                        style: TextStyle(
                                          fontFamily: 'monospace',
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: theme.colorScheme.error,
                                        ),
                                      ),
                                    ),
                                    const Spacer(),
                                    Text(
                                      '${(30 - DateTime.now().difference(item.deletedAt).inDays).clamp(0, 30)}d remaining',
                                      style: TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 11,
                                        color: theme.colorScheme.error,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  item.body,
                                  maxLines: 5,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyLarge,
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  'Deleted ${item.deletedAt.toLocal().toString().split('.').first}',
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 11,
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 8,
                                  children: [
                                    TextButton.icon(
                                      onPressed: () => _restore(item),
                                      icon: const Icon(Icons.restore),
                                      label: const Text('Restore'),
                                    ),
                                    TextButton.icon(
                                      onPressed: () => _deleteForever(item),
                                      icon: const Icon(
                                        Icons.delete_forever_outlined,
                                      ),
                                      label: const Text('Delete forever'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
