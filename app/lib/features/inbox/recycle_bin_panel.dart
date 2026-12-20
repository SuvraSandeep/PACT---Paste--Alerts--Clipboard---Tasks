import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../data/local_item_repository.dart';
import '../../settings/pact_achievements.dart';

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
  List<LocalPhoto> _photos = const [];
  List<PactCollection> _topics = const [];
  bool _loading = true;
  String? _error;
  Timer? _refreshTimer;
  Timer? _searchTimer;

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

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
      final photos = store is LocalItemRepository
          ? await store.listPhotos(query: _search.text, inBin: true)
          : const <LocalPhoto>[];
      final topics = store is LocalItemRepository
          ? await store.listCollections('topic')
          : const <PactCollection>[];
      if (mounted) {
        setState(() {
          _items = items;
          _photos = photos;
          _topics = topics;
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

  String _daysLeft(DateTime deletedAt) {
    final keep = LocalItemRepository.binRetention.inDays;
    if (keep >= 3650) return 'Kept until emptied';
    final left = (keep - DateTime.now().difference(deletedAt).inDays).clamp(
      0,
      keep,
    );
    return '${left}d remaining';
  }

  /// A photo's topic is its name; fall back to the file name.
  String _photoTitle(LocalPhoto photo) {
    for (final topic in _topics) {
      if (photo.topicIds.contains(topic.id)) return topic.name;
    }
    return photo.name;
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

  Future<void> _restorePhoto(LocalPhoto photo) async {
    final store = _store;
    if (store is! LocalItemRepository) return;
    try {
      await store.restorePhotoFromBin(photo.id);
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Restored as a new photo. Tap Sync to send it to your own device.',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not restore this photo.');
    }
  }

  Future<void> _deletePhotoForever(LocalPhoto photo) async {
    final store = _store;
    if (store is! LocalItemRepository) return;
    if (!await _confirm(
      'Delete photo forever?',
      'This removes the local Bin copy. Other backups may still contain it.',
      'Delete forever',
    )) {
      return;
    }
    try {
      await store.deletePhotoForever(photo.id);
      await _load();
      _say('Photo deleted forever.');
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not delete this photo.');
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
      _say('Note deleted forever.');
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not delete this note. Try again.');
      }
    }
  }

  Future<void> _empty() async {
    if (!await _confirm(
      'Empty Recycle Bin?',
      'This removes all recovery copies of notes and photos on this device. Earlier sync history or backups may still contain them.',
      'Empty Bin',
    )) {
      return;
    }
    try {
      await _store!.emptyBin();
      unawaited(PactAchievements.instance.unlock(PactAchievement.emptiedBin));
      await _load();
      _say('Recycle Bin emptied.');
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
      final restored = count == 1
          ? 'Restored 1 item. It will sync as a new item.'
          : 'Restored $count items. They will sync as new items.';
      _say(
        _items.isEmpty && _photos.isEmpty
            ? restored
            : '$restored Items from locked private folders stay here. Unlock the folder, then restore them.',
      );
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not restore everything. Try again.');
      }
    }
  }

  static String _binLabel(BinnedItem item) {
    final first = item.body.trim().split('\n').first.trim();
    return first.length > 40 ? '${first.substring(0, 40)}…' : first;
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _searchTimer?.cancel();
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
                if (_items.isNotEmpty || _photos.isNotEmpty)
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
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Notes and photos deleted here have a local recovery copy ${LocalItemRepository.binRetentionLabel}. Bin copies never sync. A restored item gets a new ID and can sync again.',
                ),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              key: const Key('bin-search'),
              controller: _search,
              onChanged: (_) {
                setState(() {});
                _searchTimer?.cancel();
                _searchTimer = Timer(
                  const Duration(milliseconds: 200),
                  () => unawaited(_load()),
                );
              },
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: 'Search this Recycle Bin',
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          _searchTimer?.cancel();
                          _search.clear();
                          setState(() {});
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
            else if (_items.isEmpty && _photos.isEmpty)
              const Padding(
                padding: EdgeInsets.all(40),
                child: Center(child: Text('Recycle Bin is empty.')),
              )
            else ...[
              for (final photo in _photos)
                Card.outlined(
                  child: ListTile(
                    leading: Image.file(
                      File(photo.filePath),
                      width: 56,
                      height: 56,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) =>
                          const Icon(Icons.broken_image_outlined),
                    ),
                    title: Text(_photoTitle(photo)),
                    subtitle: Text(
                      '${_daysLeft(photo.deletedAt!)} · only on this device',
                    ),
                    trailing: PopupMenuButton<String>(
                      tooltip: 'Photo Bin options',
                      onSelected: (value) => value == 'restore'
                          ? _restorePhoto(photo)
                          : _deletePhotoForever(photo),
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                          value: 'restore',
                          child: Text('Restore as new'),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          child: Text('Delete forever'),
                        ),
                      ],
                    ),
                  ),
                ),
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
                                      _daysLeft(item.deletedAt),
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
                                    Semantics(
                                      label: 'Restore note: ${_binLabel(item)}',
                                      excludeSemantics: true,
                                      button: true,
                                      child: TextButton.icon(
                                        onPressed: () => _restore(item),
                                        icon: const Icon(Icons.restore),
                                        label: const Text('Restore'),
                                      ),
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
          ],
        ),
      ),
    );
  }
}
