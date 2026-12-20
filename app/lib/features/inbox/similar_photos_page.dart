import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../data/local_item_repository.dart';
import 'photo_similarity.dart';

/// Finds photos that look almost the same and lets the person move the extra
/// copies to the Recycle Bin. Fingerprints are computed on this device and
/// kept only here.
class SimilarPhotosPage extends StatefulWidget {
  const SimilarPhotosPage({
    super.key,
    required this.repository,
    required this.titleOf,
  });

  final LocalItemRepository repository;
  final String Function(LocalPhoto photo) titleOf;

  @override
  State<SimilarPhotosPage> createState() => _SimilarPhotosPageState();
}

class _SimilarPhotosPageState extends State<SimilarPhotosPage> {
  int _done = 0;
  int _total = 0;
  bool _working = true;
  String? _error;
  List<List<LocalPhoto>> _groups = const [];
  final Set<int> _dismissed = <int>{};

  @override
  void initState() {
    super.initState();
    _scan();
  }

  Future<void> _scan() async {
    try {
      final missing = await widget.repository.photosWithoutHash();
      if (mounted) setState(() => _total = missing.length);
      for (final photo in missing) {
        if (!mounted) return;
        final hash = await photoFingerprint(File(photo.filePath));
        if (hash != null) await widget.repository.setPhotoHash(photo.id, hash);
        if (mounted) setState(() => _done++);
      }
      final groups = await widget.repository.similarPhotoGroups();
      if (mounted) {
        setState(() {
          _groups = groups;
          _working = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _working = false;
          _error = 'Could not compare photos. Nothing was changed.';
        });
      }
    }
  }

  Future<void> _moveExtras(int index) async {
    final group = _groups[index];
    final extras = group.skip(1).toList();
    var moved = 0;
    for (final photo in extras) {
      try {
        await widget.repository.movePhotoToBin(photo.id);
        moved++;
      } catch (_) {
        continue;
      }
    }
    if (!mounted) return;
    setState(() => _dismissed.add(index));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            'Moved $moved ${moved == 1 ? 'copy' : 'copies'} to the Recycle Bin.',
          ),
          duration: const Duration(seconds: 10),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () async {
              for (final photo in extras) {
                try {
                  await widget.repository.restorePhotoFromBin(photo.id);
                } catch (_) {
                  continue;
                }
              }
            },
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final visible = [
      for (var i = 0; i < _groups.length; i++)
        if (!_dismissed.contains(i)) i,
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Similar photos')),
      body: _working
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 12),
                  Text(
                    _total == 0
                        ? 'Comparing photos…'
                        : 'Checking photo $_done of $_total…',
                  ),
                ],
              ),
            )
          : _error != null
          ? Center(child: Text(_error!))
          : visible.isEmpty
          ? const Center(child: Text('No similar photos found.'))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text(
                  'These photos look almost the same. Keep the oldest and move the extra copies to the Recycle Bin, or leave them as they are.',
                ),
                const SizedBox(height: 12),
                for (final index in visible)
                  Card.outlined(
                    key: Key('similar-group-$index'),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final photo in _groups[index])
                                SizedBox(
                                  width: 104,
                                  child: Column(
                                    children: [
                                      SizedBox(
                                        height: 84,
                                        width: 104,
                                        child: Image.file(
                                          File(photo.filePath),
                                          fit: BoxFit.cover,
                                          cacheWidth: 240,
                                          errorBuilder: (_, _, _) => const Icon(
                                            Icons.broken_image_outlined,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        widget.titleOf(photo),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            children: [
                              FilledButton(
                                key: Key('similar-keep-$index'),
                                onPressed: () => _moveExtras(index),
                                child: const Text(
                                  'Keep oldest, move the rest to Bin',
                                ),
                              ),
                              TextButton(
                                key: Key('similar-ignore-$index'),
                                onPressed: () =>
                                    setState(() => _dismissed.add(index)),
                                child: const Text('Not the same'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
