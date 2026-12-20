import 'package:material_ui/material_ui.dart';

import '../../data/local_item_repository.dart';

Future<String?> askCollectionName(
  BuildContext context,
  String kind, {
  String? initial,
  String actionLabel = 'Create',
}) => showDialog<String>(
  context: context,
  builder: (_) => _CollectionNameDialog(
    kind: kind,
    initial: initial,
    actionLabel: actionLabel,
  ),
);

class _CollectionNameDialog extends StatefulWidget {
  const _CollectionNameDialog({
    required this.kind,
    required this.initial,
    required this.actionLabel,
  });

  final String kind;
  final String? initial;
  final String actionLabel;

  @override
  State<_CollectionNameDialog> createState() => _CollectionNameDialogState();
}

class _CollectionNameDialogState extends State<_CollectionNameDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initial);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.initial == null ? 'New ${widget.kind}' : '${widget.kind} name',
    ),
    content: TextField(
      controller: _controller,
      autofocus: true,
      maxLength: 60,
      decoration: InputDecoration(hintText: 'Name this ${widget.kind}'),
      onSubmitted: (value) => Navigator.pop(context, value),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _controller.text),
        child: Text(widget.actionLabel),
      ),
    ],
  );
}

/// Returns true only after the note's folder and topics are saved atomically.
Future<bool> showNoteOrganizer(
  BuildContext context,
  LocalItemRepository repository,
  LocalItem item,
) async {
  var folders = await repository.listCollections('folder');
  var folderId = item.folderId;
  var topics = await repository.listCollections(
    'topic',
    parentFolderId: folderId,
  );
  final selectedTopics = (await repository.topicIdsForItem(item.id)).toSet();
  // A topic that names a photo cannot also be used by notes.
  var photoNamed = <String>{};
  try {
    photoNamed = await repository.photoNamedTopicIds();
  } catch (_) {
    photoNamed = <String>{};
  }
  if (!context.mounted) return false;
  return await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        builder: (sheetContext) => StatefulBuilder(
          builder: (sheetContext, update) {
            return SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  16,
                  20,
                  MediaQuery.viewInsetsOf(sheetContext).bottom + 20,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 520),
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      Text(
                        'Organize note',
                        style: Theme.of(sheetContext).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Choose one folder and topics inside that folder.',
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          const Expanded(child: Text('Folder')),
                          TextButton.icon(
                            key: const Key('organizer-new-folder'),
                            onPressed: () async {
                              final name = await askCollectionName(
                                sheetContext,
                                'folder',
                              );
                              if (name == null) return;
                              try {
                                final created = await repository
                                    .createCollection('folder', name);
                                folders = await repository.listCollections(
                                  'folder',
                                );
                                topics = await repository.listCollections(
                                  'topic',
                                  parentFolderId: created.id,
                                );
                                selectedTopics.clear();
                                update(() => folderId = created.id);
                              } catch (error) {
                                if (sheetContext.mounted) {
                                  ScaffoldMessenger.of(
                                    sheetContext,
                                  ).showSnackBar(
                                    SnackBar(content: Text(error.toString())),
                                  );
                                }
                              }
                            },
                            icon: const Icon(Icons.add),
                            label: const Text('New'),
                          ),
                        ],
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final folder in folders)
                            ChoiceChip(
                              key: Key('organizer-folder-${folder.id}'),
                              avatar: folder.isLocked
                                  ? const Icon(Icons.lock_outline, size: 15)
                                  : null,
                              label: Text(folder.name),
                              selected: folderId == folder.id,
                              onSelected: (_) async {
                                final folderTopics = await repository
                                    .listCollections(
                                      'topic',
                                      parentFolderId: folder.id,
                                    );
                                final validIds = folderTopics
                                    .map((t) => t.id)
                                    .toSet();
                                selectedTopics.removeWhere(
                                  (id) => !validIds.contains(id),
                                );
                                topics = folderTopics;
                                update(() => folderId = folder.id);
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Topics in ${folders.where((f) => f.id == folderId).map((f) => f.name).firstOrNull ?? 'Folder'}',
                            ),
                          ),
                          TextButton.icon(
                            key: const Key('organizer-new-topic'),
                            onPressed: () async {
                              final name = await askCollectionName(
                                sheetContext,
                                'topic',
                              );
                              if (name == null) return;
                              try {
                                final created = await repository
                                    .createCollection(
                                      'topic',
                                      name,
                                      parentFolderId: folderId,
                                    );
                                topics = await repository.listCollections(
                                  'topic',
                                  parentFolderId: folderId,
                                );
                                update(() => selectedTopics.add(created.id));
                              } catch (error) {
                                if (sheetContext.mounted) {
                                  ScaffoldMessenger.of(
                                    sheetContext,
                                  ).showSnackBar(
                                    SnackBar(content: Text(error.toString())),
                                  );
                                }
                              }
                            },
                            icon: const Icon(Icons.add),
                            label: const Text('New'),
                          ),
                        ],
                      ),
                      if (topics.isEmpty)
                        const Text(
                          'No topics inside this folder yet. Add one like a sub-section or note title.',
                        )
                      else
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final topic in topics.where(
                              (topic) =>
                                  !photoNamed.contains(topic.id) ||
                                  selectedTopics.contains(topic.id),
                            ))
                              FilterChip(
                                key: Key('organizer-topic-${topic.id}'),
                                label: Text('#${topic.name}'),
                                selected: selectedTopics.contains(topic.id),
                                onSelected: (selected) => update(() {
                                  if (selected) {
                                    selectedTopics.add(topic.id);
                                  } else {
                                    selectedTopics.remove(topic.id);
                                  }
                                }),
                              ),
                          ],
                        ),
                      const SizedBox(height: 20),
                      FilledButton(
                        key: const Key('organizer-save'),
                        onPressed: () async {
                          try {
                            await repository.organizeItem(
                              item.id,
                              folderId: folderId,
                              topicIds: selectedTopics.toList(),
                            );
                            if (sheetContext.mounted) {
                              Navigator.pop(sheetContext, true);
                            }
                          } catch (error) {
                            if (sheetContext.mounted) {
                              ScaffoldMessenger.of(sheetContext).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Could not organize note: $error',
                                  ),
                                ),
                              );
                            }
                          }
                        },
                        child: const Text('Save folder & topics'),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ) ??
      false;
}

String _organizerError(Object error) {
  if (error is StateError) return error.message;
  if (error is ArgumentError) return error.message.toString();
  if (error is FormatException) return error.message;
  return 'Something went wrong. Try again.';
}

/// Lets the person change a photo's folder and name. The name is stored as the
/// photo's topic, and one topic can name only one photo or note. Returns the
/// saved photo (its ID changes when it moves), or null when nothing changed.
Future<LocalPhoto?> showPhotoOrganizer(
  BuildContext context,
  LocalItemRepository repository,
  LocalPhoto photo,
) async {
  var folders = await repository.listCollections('folder');
  var folderId = photo.folderId;
  final allTopics = await repository.listCollections('topic');
  final currentName = allTopics
      .where((topic) => photo.topicIds.contains(topic.id))
      .map((topic) => topic.name)
      .firstOrNull;
  final nameController = TextEditingController(text: currentName ?? '');
  String? error;
  var saving = false;
  if (!context.mounted) return null;
  return showModalBottomSheet<LocalPhoto>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) => StatefulBuilder(
      builder: (sheetContext, update) {
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              16,
              20,
              MediaQuery.viewInsetsOf(sheetContext).bottom + 20,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 520),
              child: ListView(
                shrinkWrap: true,
                children: [
                  Text(
                    'Organize photo',
                    style: Theme.of(sheetContext).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Choose a folder and give the photo a name. The name is its topic, so each photo needs its own.',
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      const Expanded(child: Text('Folder')),
                      TextButton.icon(
                        key: const Key('photo-organizer-new-folder'),
                        onPressed: () async {
                          final name = await askCollectionName(
                            sheetContext,
                            'folder',
                          );
                          if (name == null) return;
                          try {
                            final created = await repository.createCollection(
                              'folder',
                              name,
                            );
                            folders = await repository.listCollections(
                              'folder',
                            );
                            update(() {
                              folderId = created.id;
                              error = null;
                            });
                          } catch (e) {
                            update(() => error = _organizerError(e));
                          }
                        },
                        icon: const Icon(Icons.add),
                        label: const Text('New'),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final folder in folders)
                        ChoiceChip(
                          key: Key('photo-organizer-folder-${folder.id}'),
                          avatar: folder.isLocked
                              ? const Icon(Icons.lock_outline, size: 15)
                              : null,
                          label: Text(folder.name),
                          selected: folderId == folder.id,
                          onSelected: (_) => update(() {
                            folderId = folder.id;
                            error = null;
                          }),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    key: const Key('photo-organizer-name'),
                    controller: nameController,
                    maxLength: 60,
                    decoration: const InputDecoration(
                      labelText: 'Photo name (topic)',
                      hintText: 'Leave empty to use the file name',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      error!,
                      key: const Key('photo-organizer-error'),
                      style: TextStyle(
                        color: Theme.of(sheetContext).colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  FilledButton(
                    key: const Key('photo-organizer-save'),
                    onPressed: saving
                        ? null
                        : () async {
                            update(() {
                              saving = true;
                              error = null;
                            });
                            try {
                              final moved = await repository.organizePhotoNamed(
                                photo.id,
                                folderId: folderId,
                                name: nameController.text,
                              );
                              if (sheetContext.mounted) {
                                Navigator.pop(sheetContext, moved);
                              }
                            } catch (e) {
                              if (sheetContext.mounted) {
                                update(() {
                                  saving = false;
                                  error = _organizerError(e);
                                });
                              }
                            }
                          },
                    child: const Text('Save folder & name'),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}
