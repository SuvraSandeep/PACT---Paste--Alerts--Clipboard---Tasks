import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../data/local_item_repository.dart';
import 'note_editor_page.dart';
import 'txt_file_service.dart';
import '../../settings/appearance_settings.dart';

class InboxPanel extends StatefulWidget {
  const InboxPanel({
    super.key,
    this.openRepository,
    required this.appearance,
    this.txtFiles,
  });

  final Future<ItemStore> Function()? openRepository;
  final AppearanceController appearance;
  final TxtFileService? txtFiles;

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
  bool _grid = false;
  bool _pinnedOnly = false;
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

  Future<void> _openEditor([LocalItem? item, TxtDocument? document]) async {
    final repository = _repository;
    if (repository == null) return;
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => NoteEditorPage(
          repository: repository,
          appearance: widget.appearance,
          txtFiles: widget.txtFiles ?? const NativeTxtFileService(),
          item: item,
          initialText: document?.body,
          fileName: document?.name,
        ),
      ),
    );
    if (!mounted || saved != true) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Saved on this device')));
    await _reload();
  }

  Future<void> _openTxt() async {
    if (_repository == null) return;
    try {
      final document = await (widget.txtFiles ?? const NativeTxtFileService())
          .open();
      if (document != null && mounted) await _openEditor(null, document);
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message.toString());
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Could not open this .txt file. Your notes are unchanged.',
        );
      }
    }
  }

  Future<void> _copy(LocalItem item) async {
    await Clipboard.setData(ClipboardData(text: item.body));
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Copied note text')));
    }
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
        title: const Text('Move note to Recycle Bin?'),
        content: const Text(
          'The note will be removed from paired devices after sync. A recovery copy stays only on this device for 30 days.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Move to Bin'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await _repository!.delete(item.id);
      if (mounted) {
        await _reload();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text('Moved to Recycle Bin on this device.'),
              action: SnackBarAction(
                label: 'Undo',
                onPressed: () async {
                  try {
                    await _repository!.restoreFromBin(item.id);
                    if (mounted) await _reload();
                  } catch (_) {
                    if (mounted) {
                      setState(
                        () => _error = 'Could not restore this note. Open Recycle Bin to retry.',
                      );
                    }
                  }
                },
              ),
            ),
          );
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not delete this item. Try again.');
      }
    }
  }

  Future<void> _quickPaste() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final body = data?.text?.trim() ?? '';
      if (body.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('No text is available to paste.')),
          );
        }
        return;
      }
      await _repository!.createText(body);
      if (mounted) await _reload();
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Could not paste the clipboard text. Try again.',
        );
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
        textAlign: widget.appearance.settings.alignment.textAlign,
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
          textAlign: widget.appearance.settings.alignment.textAlign,
        ),
        const SizedBox(height: 8),
        Text(
          item.body.substring(lineBreak + 1),
          maxLines: 6,
          overflow: TextOverflow.ellipsis,
          style: textTheme.bodyMedium,
          textAlign: widget.appearance.settings.alignment.textAlign,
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
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Your notes',
                    style: theme.textTheme.headlineMedium,
                  ),
                ),
                IconButton(
                  tooltip: _grid ? 'Show list' : 'Show grid',
                  onPressed: () => setState(() => _grid = !_grid),
                  icon: Icon(
                    _grid
                        ? Icons.view_agenda_outlined
                        : Icons.grid_view_outlined,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Capture here. Sync your notes when both devices are ready.',
            ),
            const SizedBox(height: 20),
            Card.filled(
              child: InkWell(
                onTap: _repository == null ? null : _quickPaste,
                borderRadius: BorderRadius.circular(16),
                child: const Padding(
                  padding: EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Icon(Icons.content_paste),
                      SizedBox(width: 12),
                      Expanded(child: Text('Paste clipboard text as a note')),
                      Icon(Icons.arrow_forward),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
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
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('open-txt'),
                onPressed: _repository == null ? null : _openTxt,
                icon: const Icon(Icons.file_open_outlined),
                label: const Text('Open .txt file'),
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: FilterChip(
                label: const Text('Pinned'),
                avatar: const Icon(Icons.push_pin_outlined, size: 18),
                selected: _pinnedOnly,
                onSelected: (value) => setState(() => _pinnedOnly = value),
              ),
            ),
            const SizedBox(height: 12),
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
              if (_items.any((item) => item.isPinned))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    _pinnedOnly ? 'PINNED' : 'PINNED & RECENT NOTES',
                    style: theme.textTheme.labelMedium,
                  ),
                ),
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = _grid
                      ? (constraints.maxWidth >= 760 ? 3 : 2)
                      : (constraints.maxWidth >= 760 ? 2 : 1);
                  const gap = 12.0;
                  final width =
                      (constraints.maxWidth - (columns - 1) * gap) / columns;
                  return Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [
                      for (final item in _items.where(
                        (item) => !_pinnedOnly || item.isPinned,
                      ))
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
                                    if (width < 230)
                                      Align(
                                        alignment: Alignment.centerRight,
                                        child: PopupMenuButton<String>(
                                          tooltip: 'Note actions',
                                          onSelected: (action) {
                                            if (action == 'copy') _copy(item);
                                            if (action == 'pin') _pin(item);
                                            if (action == 'bin') _delete(item);
                                          },
                                          itemBuilder: (_) => [
                                            const PopupMenuItem(
                                              value: 'copy',
                                              child: Text('Copy'),
                                            ),
                                            PopupMenuItem(
                                              value: 'pin',
                                              child: Text(
                                                item.isPinned ? 'Unpin' : 'Pin',
                                              ),
                                            ),
                                            const PopupMenuItem(
                                              value: 'bin',
                                              child: Text('Move to Bin'),
                                            ),
                                          ],
                                        ),
                                      )
                                    else
                                      Row(
                                        children: [
                                          const Expanded(
                                            child: Text('Text note'),
                                          ),
                                          IconButton(
                                            tooltip: 'Copy note',
                                            onPressed: () => _copy(item),
                                            icon: const Icon(
                                              Icons.copy_outlined,
                                            ),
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
                                            tooltip: 'Move note to Recycle Bin',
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
