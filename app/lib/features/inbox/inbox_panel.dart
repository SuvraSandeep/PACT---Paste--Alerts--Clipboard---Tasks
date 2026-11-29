import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../data/local_item_repository.dart';
import 'note_editor_page.dart';

class InboxPanel extends StatefulWidget {
  const InboxPanel({super.key, this.openRepository});

  final Future<ItemStore> Function()? openRepository;

  @override
  State<InboxPanel> createState() => _InboxPanelState();
}

class _InboxPanelState extends State<InboxPanel> {
  final _search = TextEditingController();
  ItemStore? _repository;
  List<LocalItem> _items = const [];
  Timer? _searchTimer;
  int _loadGeneration = 0;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    try {
      final repository =
          await (widget.openRepository?.call() ??
              LocalItemRepository.openDefault());
      if (!mounted) {
        if (widget.openRepository == null) await repository.close();
        return;
      }
      _repository = repository;
      await _reload();
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error =
              'Could not open local storage. Check available space and retry.';
        });
      }
    }
  }

  Future<void> _reload() async {
    final repository = _repository;
    if (repository == null) return;
    final generation = ++_loadGeneration;
    setState(() => _loading = true);
    try {
      final items = await repository.listItems(query: _search.text);
      if (mounted && generation == _loadGeneration) {
        setState(() {
          _items = items;
          _loading = false;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted && generation == _loadGeneration) {
        setState(() {
          _loading = false;
          _error = 'Could not read your local items. Try again.';
        });
      }
    }
  }

  void _queueSearch(String _) {
    _searchTimer?.cancel();
    _searchTimer = Timer(const Duration(milliseconds: 180), () {
      unawaited(_reload());
    });
  }

  Future<void> _openEditor([LocalItem? item]) async {
    final repository = _repository;
    if (repository == null) return;
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => NoteEditorPage(repository: repository, item: item),
      ),
    );
    if (!mounted || saved != true) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Saved on this device')));
    await _reload();
  }

  Future<void> _pin(LocalItem item) async {
    final repository = _repository;
    if (repository == null) return;
    try {
      await repository.setPinned(item.id, pinned: !item.isPinned);
      if (mounted) await _reload();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not update this item. Try again.');
      }
    }
  }

  Future<void> _delete(LocalItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this note?'),
        content: const Text(
          'It will be removed here now and from the other device after the next sync.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await _repository!.delete(item.id);
      if (mounted) await _reload();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not delete this item. Try again.');
      }
    }
  }

  Widget _notePreview(LocalItem item, TextTheme textTheme) {
    final lineBreak = item.body.indexOf('\n');
    if (lineBreak < 0) {
      return Text(
        item.body,
        maxLines: 7,
        overflow: TextOverflow.ellipsis,
        style: textTheme.bodyLarge,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          item.body.substring(0, lineBreak),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Text(
          item.body.substring(lineBreak + 1),
          maxLines: 6,
          overflow: TextOverflow.ellipsis,
          style: textTheme.bodyMedium,
        ),
      ],
    );
  }

  @override
  void dispose() {
    _loadGeneration++;
    _searchTimer?.cancel();
    _search.dispose();
    final repository = _repository;
    if (repository != null && widget.openRepository == null) {
      unawaited(repository.close());
    }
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
            Text('Your notes', style: theme.textTheme.headlineMedium),
            const SizedBox(height: 4),
            const Text('Keep an idea here. Sync when both devices are ready.'),
            const SizedBox(height: 20),
            Card.outlined(
              child: InkWell(
                key: const Key('new-note'),
                onTap: _repository == null ? null : () => _openEditor(),
                borderRadius: BorderRadius.circular(12),
                child: const Padding(
                  padding: EdgeInsets.all(20),
                  child: Row(
                    children: [
                      Icon(Icons.edit_note),
                      SizedBox(width: 12),
                      Expanded(child: Text('Take a note…')),
                      Icon(Icons.add),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (_error != null) ...[
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
              TextButton(
                onPressed: _repository == null ? _open : _reload,
                child: const Text('Retry storage'),
              ),
            ],
            TextField(
              controller: _search,
              key: const Key('inbox-search'),
              onChanged: _queueSearch,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search notes on this device',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            if (_loading)
              const Center(child: CircularProgressIndicator())
            else if (_items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Text(
                  _search.text.isEmpty
                      ? 'Nothing saved yet. Start with a note above.'
                      : 'No notes match this search.',
                  textAlign: TextAlign.center,
                ),
              )
            else ...[
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = constraints.maxWidth >= 760
                      ? 3
                      : constraints.maxWidth >= 500
                      ? 2
                      : 1;
                  const gap = 12.0;
                  final width =
                      (constraints.maxWidth - (columns - 1) * gap) / columns;
                  return Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [
                      for (final item in _items)
                        SizedBox(
                          width: width,
                          child: Card.outlined(
                            child: InkWell(
                              key: Key('note-${item.id}'),
                              onTap: () => _openEditor(item),
                              borderRadius: BorderRadius.circular(12),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  16,
                                  8,
                                  4,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _notePreview(item, theme.textTheme),
                                    const SizedBox(height: 12),
                                    Row(
                                      children: [
                                        const Expanded(
                                          child: Text('Text note'),
                                        ),
                                        IconButton(
                                          tooltip: item.isPinned
                                              ? 'Unpin note'
                                              : 'Pin note',
                                          onPressed: () => _pin(item),
                                          icon: Icon(
                                            item.isPinned
                                                ? Icons.push_pin
                                                : Icons.push_pin_outlined,
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Delete note',
                                          onPressed: () => _delete(item),
                                          icon: const Icon(
                                            Icons.delete_outline,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
              if (_items.length == 100)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'Showing the newest 100 notes. Search to find older notes.',
                    textAlign: TextAlign.center,
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
