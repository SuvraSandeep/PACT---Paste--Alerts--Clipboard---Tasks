import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../data/local_item_repository.dart';

class TasksPanel extends StatefulWidget {
  const TasksPanel({super.key, required this.openRepository});
  final Future<ItemStore> Function() openRepository;

  @override
  State<TasksPanel> createState() => _TasksPanelState();
}

class _TasksPanelState extends State<TasksPanel> {
  LocalItemRepository? _repository;
  List<LocalTask> _active = const [];
  List<LocalTask> _removed = const [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    try {
      final store = await widget.openRepository();
      if (store is! LocalItemRepository) {
        throw StateError('Tasks need the local PACT database.');
      }
      _repository = store;
      await _load();
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Could not open tasks. Check local storage and retry.';
        });
      }
    }
  }

  Future<void> _load() async {
    final store = _repository;
    if (store == null) return;
    try {
      final active = await store.listTasks();
      final removed = await store.listRemovedTasks();
      if (mounted) {
        setState(() {
          _active = active;
          _removed = removed;
          _loading = false;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Could not read tasks. Try again.';
        });
      }
    }
  }

  Future<void> _edit([LocalTask? task]) async {
    final draft = await showDialog<_TaskDraft>(
      context: context,
      builder: (_) => _TaskEditorDialog(task: task),
    );
    if (draft == null || _repository == null || !mounted) return;
    setState(() => _busy = true);
    try {
      if (task == null) {
        await _repository!.createTask(
          title: draft.title,
          details: draft.details,
          dueAtUtc: draft.dueAt,
        );
      } else {
        await _repository!.updateTask(
          task.id,
          title: draft.title,
          details: draft.details,
          dueAtUtc: draft.dueAt,
        );
      }
      await _load();
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not save task. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggle(LocalTask task) async {
    if (_busy || _repository == null) return;
    setState(() => _busy = true);
    try {
      await _repository!.setTaskDone(task.id, done: !task.isDone);
      await _load();
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not update task. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove(LocalTask task) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove task?'),
        content: const Text(
          'You can restore it from Removed tasks on this device. Tasks are not in the notes Recycle Bin.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove task'),
          ),
        ],
      ),
    );
    if (confirmed != true || _repository == null) return;
    setState(() => _busy = true);
    try {
      await _repository!.deleteTask(task.id);
      await _load();
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not remove task. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore(LocalTask task) async {
    if (_busy || _repository == null) return;
    setState(() => _busy = true);
    try {
      await _repository!.restoreTask(task.id);
      await _load();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not restore task. Try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 760),
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text('Tasks', style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 4),
          const Text(
            'Tasks are saved on this device. Task sync and reminders are still being built.',
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _busy || _loading || _repository == null
                ? null
                : () => _edit(),
            icon: const Icon(Icons.add_task),
            label: const Text('New task'),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_error!, key: const Key('tasks-error')),
            ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.only(top: 24),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (!_loading && _active.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 24),
              child: Text(
                'No active tasks yet. Create one or turn a note into a task.',
              ),
            ),
          for (final task in _active)
            Card.outlined(
              child: ListTile(
                key: Key('task-${task.id}'),
                leading: Checkbox(
                  value: task.isDone,
                  onChanged: _busy ? null : (_) => _toggle(task),
                  semanticLabel: task.isDone
                      ? 'Mark ${task.title} not done'
                      : 'Complete ${task.title}',
                ),
                title: Text(
                  task.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  [
                    if (task.dueAtUtc != null)
                      'Due ${task.dueAtUtc!.toLocal().toString().substring(0, 16)}',
                    if (task.sourceItemId != null) 'From a note',
                    if (task.details.isNotEmpty) task.details,
                  ].join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: PopupMenuButton<String>(
                  tooltip: 'Task actions',
                  enabled: !_busy,
                  onSelected: (value) {
                    if (value == 'edit') _edit(task);
                    if (value == 'remove') _remove(task);
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('Edit')),
                    PopupMenuItem(value: 'remove', child: Text('Remove')),
                  ],
                ),
                onTap: _busy ? null : () => _edit(task),
              ),
            ),
          if (_removed.isNotEmpty)
            ExpansionTile(
              title: Text('Removed tasks (${_removed.length})'),
              subtitle: const Text(
                'Stored locally until restored; no automatic deletion.',
              ),
              children: [
                for (final task in _removed)
                  ListTile(
                    title: Text(task.title),
                    trailing: TextButton(
                      onPressed: _busy ? null : () => _restore(task),
                      child: const Text('Restore'),
                    ),
                  ),
              ],
            ),
        ],
      ),
    ),
  );
}

class _TaskDraft {
  const _TaskDraft(this.title, this.details, this.dueAt);
  final String title;
  final String details;
  final DateTime? dueAt;
}

class _TaskEditorDialog extends StatefulWidget {
  const _TaskEditorDialog({this.task});
  final LocalTask? task;
  @override
  State<_TaskEditorDialog> createState() => _TaskEditorDialogState();
}

class _TaskEditorDialogState extends State<_TaskEditorDialog> {
  late final title = TextEditingController(text: widget.task?.title ?? '');
  late final details = TextEditingController(text: widget.task?.details ?? '');
  DateTime? dueAt;
  String? error;

  @override
  void initState() {
    super.initState();
    dueAt = widget.task?.dueAtUtc?.toLocal();
  }

  @override
  void dispose() {
    title.dispose();
    details.dispose();
    super.dispose();
  }

  Future<void> _chooseDue() async {
    final date = await showDatePicker(
      context: context,
      initialDate: dueAt ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2099, 12, 31),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: dueAt == null
          ? TimeOfDay.now()
          : TimeOfDay.fromDateTime(dueAt!),
    );
    if (time == null || !mounted) return;
    setState(
      () => dueAt = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(widget.task == null ? 'New task' : 'Edit task'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: title,
          maxLength: 200,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'What needs doing?'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: details,
          maxLength: LocalItemRepository.maxBodyLength,
          minLines: 2,
          maxLines: 4,
          decoration: const InputDecoration(labelText: 'Details (optional)'),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                dueAt == null
                    ? 'No due date'
                    : 'Due ${dueAt!.toString().substring(0, 16)}',
              ),
            ),
            TextButton(onPressed: _chooseDue, child: const Text('Choose')),
            if (dueAt != null)
              IconButton(
                tooltip: 'Clear due date',
                onPressed: () => setState(() => dueAt = null),
                icon: const Icon(Icons.close),
              ),
          ],
        ),
        if (error != null) Text(error!, key: const Key('task-form-error')),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (title.text.trim().isEmpty) {
            setState(() => error = 'Write a task title first.');
            return;
          }
          Navigator.pop(
            context,
            _TaskDraft(title.text, details.text, dueAt?.toUtc()),
          );
        },
        child: const Text('Save task'),
      ),
    ],
  );
}
