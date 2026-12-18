import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'private_vault.dart';

class VaultPanel extends StatefulWidget {
  const VaultPanel({super.key, this.store = const AndroidPrivateVaultStore()});

  final PrivateVaultStore store;

  @override
  State<VaultPanel> createState() => _VaultPanelState();
}

class _VaultPanelState extends State<VaultPanel> with WidgetsBindingObserver {
  List<VaultItem>? _items;
  bool _available = false;
  bool _busy = true;
  String? _error;
  Timer? _lockTimer;
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_checkAvailability());
  }

  Future<void> _checkAvailability() async {
    try {
      await widget.store.secureScreen(true);
      final available = await widget.store.available();
      if (mounted) {
        setState(() {
          _available = available;
          _busy = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Could not protect this screen. Vault remains locked.';
          _busy = false;
        });
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      if (_editing && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
      _lock();
    }
  }

  void _lock() {
    _lockTimer?.cancel();
    if (mounted) setState(() => _items = null);
    unawaited(widget.store.lock());
  }

  @override
  void dispose() {
    _lockTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    unawaited(widget.store.lock());
    unawaited(widget.store.secureScreen(false));
    super.dispose();
  }

  Future<void> _unlock() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final items = await widget.store.unlock();
      if (!mounted) return;
      setState(() => _items = items);
      _lockTimer?.cancel();
      _lockTimer = Timer(const Duration(minutes: 2), _lock);
    } catch (_) {
      if (mounted) setState(() => _error = 'Vault stayed locked. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit([VaultItem? existing]) async {
    _editing = true;
    final draft = await showDialog<VaultItem>(
      context: context,
      builder: (_) => _VaultItemDialog(existing: existing),
    );
    _editing = false;
    if (draft == null || !mounted || _items == null) return;
    final updated = [..._items!.where((item) => item.id != draft.id), draft];
    await _save(updated);
  }

  Future<void> _save(List<VaultItem> updated) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.store.save(updated);
      if (mounted) setState(() => _items = updated);
    } catch (_) {
      if (mounted) {
        _lock();
        setState(
          () => _error = 'Could not save. Unlock again; your previous items were not changed.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(VaultItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete private item?'),
        content: Text(
          'Delete “${item.title}” from this phone? There is no Bin or backup for private items.',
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
    if (confirmed == true && mounted && _items != null) {
      await _save(_items!.where((value) => value.id != item.id).toList());
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          'Private vault',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 8),
        const Text(
          'Passwords and private details stay separate from Notes, search, sync and backup.',
        ),
        const SizedBox(height: 16),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (_busy) const Center(child: CircularProgressIndicator()),
        if (!_busy && !_available && _error == null)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Private vault needs Android 11 or newer and a phone screen lock. Set a PIN, password or pattern in Android Settings first.',
              ),
            ),
          ),
        if (!_busy && _available && items == null) ...[
          const Icon(Icons.lock_outline, size: 56),
          const SizedBox(height: 12),
          const Center(
            child: Text(
              'Locked. Use your fingerprint or phone screen lock to open.',
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _unlock,
            icon: const Icon(Icons.lock_open),
            label: const Text('Unlock vault'),
          ),
          const SizedBox(height: 12),
          const Text(
            'Phone only · no sync or backup · locks when you leave or after 2 minutes.',
          ),
        ],
        if (!_busy && items != null) ...[
          Row(
            children: [
              Expanded(child: Text('${items.length} private items')),
              TextButton.icon(
                onPressed: _lock,
                icon: const Icon(Icons.lock),
                label: const Text('Lock'),
              ),
            ],
          ),
          FilledButton.icon(
            onPressed: () => _edit(),
            icon: const Icon(Icons.add),
            label: const Text('Add private item'),
          ),
          const SizedBox(height: 12),
          for (final item in items)
            Card.outlined(
              child: ListTile(
                leading: Icon(
                  item.isLogin ? Icons.key : Icons.note_alt_outlined,
                ),
                title: Text(item.title),
                subtitle: Text(
                  item.username.isEmpty ? 'Private details' : item.username,
                ),
                trailing: PopupMenuButton<String>(
                  tooltip: 'Options for ${item.title}',
                  onSelected: (action) =>
                      action == 'edit' ? _edit(item) : _delete(item),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('View / edit')),
                    PopupMenuItem(value: 'delete', child: Text('Delete')),
                  ],
                ),
                onTap: () => _edit(item),
              ),
            ),
        ],
      ],
    );
  }
}

class _VaultItemDialog extends StatefulWidget {
  const _VaultItemDialog({this.existing});
  final VaultItem? existing;

  @override
  State<_VaultItemDialog> createState() => _VaultItemDialogState();
}

class _VaultItemDialogState extends State<_VaultItemDialog> {
  late final title = TextEditingController(text: widget.existing?.title ?? '');
  late final username = TextEditingController(
    text: widget.existing?.username ?? '',
  );
  late final password = TextEditingController(
    text: widget.existing?.password ?? '',
  );
  late final website = TextEditingController(
    text: widget.existing?.website ?? '',
  );
  late final details = TextEditingController(
    text: widget.existing?.details ?? '',
  );
  bool showPassword = false;

  @override
  void dispose() {
    title.dispose();
    username.dispose();
    password.dispose();
    website.dispose();
    details.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.existing == null ? 'Add private item' : 'Edit private item',
    ),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: title,
              maxLength: 100,
              decoration: const InputDecoration(labelText: 'Title *'),
            ),
            TextField(
              controller: username,
              maxLength: 200,
              enableSuggestions: false,
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'Username or email'),
            ),
            TextField(
              controller: password,
              maxLength: 500,
              obscureText: !showPassword,
              enableSuggestions: false,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: 'Password',
                suffixIcon: IconButton(
                  tooltip: showPassword ? 'Hide password' : 'Show password',
                  onPressed: () => setState(() => showPassword = !showPassword),
                  icon: Icon(
                    showPassword ? Icons.visibility_off : Icons.visibility,
                  ),
                ),
              ),
            ),
            TextField(
              controller: website,
              maxLength: 300,
              decoration: const InputDecoration(
                labelText: 'Website (optional)',
              ),
            ),
            TextField(
              controller: details,
              maxLength: 4000,
              minLines: 2,
              maxLines: 5,
              enableSuggestions: false,
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'Private details'),
            ),
            const SizedBox(height: 8),
            const Text(
              'Stored on this phone only. No sync or backup. Do not add full card numbers, CVV or PIN.',
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (title.text.trim().isEmpty) return;
          Navigator.pop(
            context,
            VaultItem(
              id: widget.existing?.id ?? VaultItem.newId(),
              title: title.text.trim(),
              username: username.text.trim(),
              password: password.text,
              website: website.text.trim(),
              details: details.text,
            ),
          );
        },
        child: const Text('Save'),
      ),
    ],
  );
}
