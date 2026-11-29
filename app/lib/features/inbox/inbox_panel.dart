import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../data/local_item_repository.dart';

class InboxPanel extends StatefulWidget {
  const InboxPanel({super.key, this.openRepository});

  final Future<ItemStore> Function()? openRepository;

  @override
  State<InboxPanel> createState() => _InboxPanelState();
}

class _InboxPanelState extends State<InboxPanel> {
  final _draft = TextEditingController();
  final _search = TextEditingController();
  ItemStore? _repository;
  List<LocalItem> _items = const [];
  Timer? _searchTimer;
  int _loadGeneration = 0;
  bool _loading = true;
  bool _saving = false;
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

  Future<void> _save() async {
    final repository = _repository;
    if (repository == null || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await repository.createText(_draft.text);
      if (!mounted) return;
      _draft.clear();
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Saved on this device')));
      await _reload();
    } on ArgumentError catch (error) {
      if (mounted) setState(() => _error = error.message.toString());
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Could not save. Your draft is still here. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pin(LocalItem item) async {
    final repository = _repository;
    if (repository == null || _saving) return;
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
        title: const Text('Delete this item?'),
        content: const Text(
          'It will be removed from your inbox on this device.',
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

  @override
  void dispose() {
    _loadGeneration++;
    _searchTimer?.cancel();
    _draft.dispose();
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
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('Inbox', style: theme.textTheme.headlineMedium),
            const SizedBox(height: 4),
            const Text('Capture something now. It stays on this device.'),
            const SizedBox(height: 20),
            TextField(
              controller: _draft,
              key: const Key('inbox-draft'),
              minLines: 2,
              maxLines: 5,
              maxLength: LocalItemRepository.maxBodyLength,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                hintText: 'Write a thought, link, or anything to keep…',
                labelText: 'New item',
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: _repository == null || _saving ? null : _save,
                icon: const Icon(Icons.add),
                label: Text(_saving ? 'Saving…' : 'Save locally'),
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
                hintText: 'Search this device',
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
                      ? 'Nothing saved yet. Add your first item above.'
                      : 'No items match this search.',
                  textAlign: TextAlign.center,
                ),
              )
            else ...[
              for (final item in _items)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item.body, style: theme.textTheme.bodyLarge),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            const Expanded(child: Text('Saved locally')),
                            IconButton(
                              tooltip: item.isPinned
                                  ? 'Unpin item'
                                  : 'Pin item',
                              onPressed: () => _pin(item),
                              icon: Icon(
                                item.isPinned
                                    ? Icons.push_pin
                                    : Icons.push_pin_outlined,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Delete item',
                              onPressed: () => _delete(item),
                              icon: const Icon(Icons.delete_outline),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              if (_items.length == 100)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'Showing the newest 100 items. Search to find older items.',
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
