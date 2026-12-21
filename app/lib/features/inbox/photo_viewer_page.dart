import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/local_item_repository.dart';
import '../../settings/appearance_settings.dart';
import '../../settings/pact_achievements.dart';
import 'document_capture_service.dart';
import 'note_organizer_sheet.dart';
import 'note_title.dart';
import 'photo_enhancer.dart';

/// Full-screen photos. Swipe (or use the arrow buttons and keys) to move
/// between [photos]; pinch to zoom. Actions: organize, scan for text, find
/// page, enhance, rotate, crop, export and delete. Picture edits offer Undo.
class PhotoViewerPage extends StatefulWidget {
  const PhotoViewerPage({
    super.key,
    required this.repository,
    required this.photo,
    this.photos,
    this.ocrScript = PactOcrScript.latin,
    this.capture = const DocumentCaptureService(),
    this.sharer = sharePhotoBytes,
  });

  final LocalItemRepository repository;

  /// The photo to open first.
  final LocalPhoto photo;

  /// The photos to swipe through. Defaults to just [photo].
  final List<LocalPhoto>? photos;
  final PactOcrScript ocrScript;
  final DocumentCaptureService capture;

  /// Opens the system share sheet. Replaceable in tests.
  final Future<PhotoShareOutcome> Function(
    Uint8List bytes,
    String fileName,
    String mimeType,
  )
  sharer;

  @override
  State<PhotoViewerPage> createState() => _PhotoViewerPageState();
}

class _PhotoViewerPageState extends State<PhotoViewerPage> {
  late final List<LocalPhoto> _photos = [
    ...((widget.photos ?? const <LocalPhoto>[]).isEmpty
        ? [widget.photo]
        : widget.photos!),
  ];
  late int _index = _initialIndex();

  int _initialIndex() {
    final found = _photos.indexWhere((photo) => photo.id == widget.photo.id);
    if (found >= 0) return found;
    _photos.insert(0, widget.photo);
    return 0;
  }

  late final PageController _pages = PageController(initialPage: _index);
  Map<String, String> _topicNames = const {};
  bool _busy = false;
  String? _busyLabel;

  LocalPhoto get _photo => _photos[_index];

  @override
  void initState() {
    super.initState();
    _loadTopicNames();
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _loadTopicNames() async {
    try {
      final topics = await widget.repository.listCollections('topic');
      if (mounted) {
        setState(
          () =>
              _topicNames = {for (final topic in topics) topic.id: topic.name},
        );
      }
    } catch (_) {
      // Titles fall back to file names.
    }
  }

  String _titleOf(LocalPhoto photo) {
    for (final id in photo.topicIds) {
      final name = _topicNames[id];
      if (name != null) return name;
    }
    return photo.name;
  }

  void _replaceCurrent(LocalPhoto photo) {
    setState(() => _photos[_index] = photo);
  }

  /// Replaces the photo with [id] wherever it is in the list, so an Undo
  /// tapped after swiping still changes the photo that was edited.
  void _replaceById(String id, LocalPhoto photo) {
    final at = _photos.indexWhere((p) => p.id == id);
    if (at < 0) return;
    setState(() => _photos[at] = photo);
  }

  void _say(String message, {VoidCallback? undo}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: Duration(seconds: undo == null ? 4 : 10),
          action: undo == null
              ? null
              : SnackBarAction(
                  key: const Key('photo-undo'),
                  label: 'Undo',
                  onPressed: undo,
                ),
        ),
      );
  }

  void _setBusy(String? label) {
    if (!mounted) return;
    setState(() {
      _busy = label != null;
      _busyLabel = label;
    });
  }

  void _go(int delta) {
    final next = _index + delta;
    if (_busy || next < 0 || next >= _photos.length) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(next);
    } else {
      _pages.animateToPage(
        next,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    }
  }

  Future<void> _organize() async {
    final moved = await showPhotoOrganizer(context, widget.repository, _photo);
    if (moved == null || !mounted) return;
    _replaceCurrent(moved);
    await _loadTopicNames();
    if (moved.topicIds.isNotEmpty) {
      unawaited(PactAchievements.instance.unlock(PactAchievement.namedPhoto));
    }
    _say('Folder and name saved.');
  }

  Future<void> _rename(String name) async {
    try {
      final moved = await widget.repository.organizePhotoNamed(
        _photo.id,
        folderId: _photo.folderId,
        name: name,
      );
      if (!mounted) return;
      _replaceCurrent(moved);
      await _loadTopicNames();
      unawaited(PactAchievements.instance.unlock(PactAchievement.namedPhoto));
      _say('Named "$name".');
    } on StateError catch (error) {
      _say(error.message);
    } on ArgumentError catch (error) {
      _say('${error.message}');
    } catch (_) {
      _say('Could not save the name. Try again.');
    }
  }

  Future<void> _scanText() async {
    if (_busy) return;
    if (!DocumentCaptureService.supportsTextScan) {
      _say('Scan for text works on Android. Open this photo on your phone.');
      return;
    }
    _setBusy('Reading text…');
    String text;
    try {
      text = await widget.capture.readText(
        File(_photo.filePath),
        script: widget.ocrScript,
      );
    } on TextScanException catch (error) {
      _setBusy(null);
      _say(error.userMessage);
      return;
    } catch (_) {
      _setBusy(null);
      _say('Text reading failed. Your photo is unchanged.');
      return;
    }
    _setBusy(null);
    if (!mounted) return;
    if (text.trim().isEmpty) {
      _say(
        'No readable text found. Try a sharper photo, Enhance, or another script in Settings.',
      );
      return;
    }
    unawaited(PactAchievements.instance.unlock(PactAchievement.scannedText));
    final photoId = _photo.id;
    final folderId = _photo.folderId;
    final nameChoice = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => _TextResultSheet(
        initialText: text,
        suggestions: suggestPhotoNames(text),
        onSave: (edited) async {
          // Notes always have a name; this one comes from the scanned text.
          final name = await widget.repository.availableTopicName(
            defaultNoteTitle(edited),
          );
          final topic = await widget.repository.createCollection(
            'topic',
            name,
            parentFolderId: folderId,
          );
          final note = await widget.repository.createTextInFolder(
            edited,
            folderId,
            topicIds: [topic.id],
          );
          return note.id;
        },
        onKeepForSearch: (edited) =>
            widget.repository.setPhotoText(photoId, edited),
      ),
    );
    if (nameChoice != null && mounted) await _rename(nameChoice);
  }

  /// Saves edited pixels as this photo and offers Undo.
  Future<void> _applyEdit(
    Uint8List original,
    Uint8List edited,
    String doneMessage,
  ) async {
    final result = await widget.repository.replacePhotoContent(
      _photo.id,
      Stream.value(edited),
    );
    if (!mounted) return;
    if (result.alreadyPresent) {
      _say('Nothing changed.');
      return;
    }
    _replaceCurrent(result.photo);
    unawaited(PactAchievements.instance.unlock(PactAchievement.enhancedPhoto));
    final editedId = result.photo.id;
    _say(doneMessage, undo: () => _undo(editedId, original));
  }

  Future<void> _undo(String photoId, Uint8List original) async {
    if (_busy || !mounted) return;
    _setBusy('Restoring…');
    try {
      final result = await widget.repository.replacePhotoContent(
        photoId,
        Stream.value(original),
      );
      if (!mounted) return;
      if (!result.alreadyPresent) _replaceById(photoId, result.photo);
      _say('Restored the previous picture.');
    } catch (_) {
      _say('Could not undo. The earlier picture is in the Recycle Bin.');
    } finally {
      _setBusy(null);
    }
  }

  Future<void> _runEdit(
    Future<Uint8List?> Function(Uint8List original) edit,
    String doneMessage, {
    required String busyLabel,
    Future<bool> Function(Uint8List original, Uint8List edited)? confirm,
  }) async {
    if (_busy) return;
    _setBusy(busyLabel);
    try {
      final original = await File(_photo.filePath).readAsBytes();
      final edited = await edit(original);
      if (!mounted) return;
      if (edited == null) {
        _say('This photo could not be read, so it was not changed.');
        return;
      }
      if (confirm != null) {
        _setBusy(null);
        if (!await confirm(original, edited) || !mounted) return;
        _setBusy(busyLabel);
      }
      await _applyEdit(original, edited, doneMessage);
    } on FormatException catch (error) {
      _say(error.message);
    } on StateError catch (error) {
      _say(error.message);
    } catch (_) {
      _say('Could not change this photo. It was not changed.');
    } finally {
      _setBusy(null);
    }
  }

  Future<bool> _compare(
    String title,
    Uint8List before,
    Uint8List after,
    String keepLabel,
  ) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _ComparePane(label: 'Before', bytes: before),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _ComparePane(label: 'After', bytes: after),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'You can undo this afterwards. The earlier picture also stays in this device’s Recycle Bin.',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              key: const Key('photo-compare-cancel'),
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const Key('photo-compare-keep'),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(keepLabel),
            ),
          ],
        ),
      ) ==
      true;

  Future<void> _enhance() => _runEdit(
    enhancePhotoBytes,
    'Photo enhanced.',
    busyLabel: 'Enhancing…',
    confirm: (before, after) =>
        _compare('Keep the enhanced photo?', before, after, 'Keep enhanced'),
  );

  Future<void> _findPage() async {
    if (_busy) return;
    Uint8List original;
    try {
      original = await File(_photo.filePath).readAsBytes();
    } catch (_) {
      _say('This photo could not be read, so it was not changed.');
      return;
    }
    _setBusy('Looking for the page…');
    PageGuess guess;
    try {
      guess = await detectPageCorners(original);
    } catch (_) {
      guess = PageGuess.frame;
    } finally {
      _setBusy(null);
    }
    if (!mounted) return;
    final corners = await showDialog<List<(double, double)>>(
      context: context,
      builder: (_) => PageCornerDialog(bytes: original, guess: guess),
    );
    if (corners == null || !mounted) return;
    await _runEdit(
      (bytes) => rectifyPageBytes(bytes, corners),
      'Page straightened.',
      busyLabel: 'Straightening…',
      confirm: (before, after) =>
          _compare('Use the straightened page?', before, after, 'Use page'),
    );
  }

  Future<void> _rotate() => _runEdit(
    (original) => transformPhotoBytes(original, quarterTurns: 1),
    'Photo rotated.',
    busyLabel: 'Rotating…',
  );

  Future<void> _crop() async {
    if (_busy) return;
    Uint8List original;
    try {
      original = await File(_photo.filePath).readAsBytes();
    } catch (_) {
      _say('This photo could not be read, so it was not changed.');
      return;
    }
    if (!mounted) return;
    final area = await showDialog<CropArea>(
      context: context,
      builder: (_) => CropDialog(bytes: original),
    );
    if (area == null || !mounted) return;
    await _runEdit(
      (bytes) => transformPhotoBytes(
        bytes,
        left: area.left,
        top: area.top,
        right: area.right,
        bottom: area.bottom,
      ),
      'Photo cropped.',
      busyLabel: 'Cropping…',
    );
  }

  Future<void> _export() async {
    if (_busy) return;
    final choice = await showDialog<({bool share, bool strip})>(
      context: context,
      builder: (_) => const _ShareDialog(),
    );
    if (choice == null || !mounted) return;
    _setBusy(choice.share ? 'Preparing to share…' : 'Preparing the copy…');
    try {
      final original = await File(_photo.filePath).readAsBytes();
      final bytes = choice.strip
          ? await transformPhotoBytes(original)
          : original;
      if (bytes == null) {
        _say('This photo could not be read, so nothing was shared or saved.');
        return;
      }
      final base = _titleOf(_photo).replaceAll(RegExp(r'[^\w .-]'), '_');
      final extension = choice.strip
          ? 'jpg'
          : switch (_photo.mimeType) {
              'image/png' => 'png',
              'image/webp' => 'webp',
              _ => 'jpg',
            };
      final stem = base.contains('.')
          ? base.substring(0, base.lastIndexOf('.'))
          : base;
      final fileName = '${stem.isEmpty ? 'PACT photo' : stem}.$extension';
      if (choice.share) {
        final shared = await widget.sharer(bytes, fileName, _photo.mimeType);
        _say(switch (shared) {
          PhotoShareOutcome.shared =>
            choice.strip
                ? 'Shared without location or camera details.'
                : 'Shared.',
          PhotoShareOutcome.dismissed => 'Not shared.',
          PhotoShareOutcome.unavailable =>
            'Sharing is not available here. Use Save a copy instead.',
        });
        return;
      }
      final saved = await FilePicker.saveFile(
        dialogTitle: 'Save a copy of this photo',
        fileName: fileName,
        bytes: bytes,
      );
      _say(
        saved == null
            ? 'Not saved.'
            : choice.strip
            ? 'Copy saved without location or camera details.'
            : 'Copy saved.',
      );
    } catch (_) {
      _say('Could not share or save the copy. Your photo is unchanged.');
    } finally {
      _setBusy(null);
    }
  }

  Future<void> _delete() async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Move photo to Recycle Bin?'),
        content: Text(
          'The photo will be removed from paired devices after sync. A recovery copy stays only on this device ${LocalItemRepository.binRetentionLabel}.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('photo-delete-confirm'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Move to Bin'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final deletedId = _photo.id;
      await widget.repository.movePhotoToBin(deletedId);
      if (!mounted) return;
      if (_photos.length == 1) {
        // The list page shows the message and Undo after the viewer closes.
        Navigator.pop(context, deletedId);
        return;
      }
      setState(() {
        _photos.removeAt(_index);
        if (_index >= _photos.length) _index = _photos.length - 1;
      });
      _pages.jumpToPage(_index);
      _say(
        'Photo moved to the Recycle Bin.',
        undo: () => unawaited(_undoDelete(deletedId)),
      );
    } catch (_) {
      _say('Could not move this photo to the Recycle Bin. Try again.');
    }
  }

  Future<void> _undoDelete(String photoId) async {
    try {
      await widget.repository.restorePhotoFromBin(photoId);
      _say('Photo restored. Reopen the list to see it.');
    } catch (_) {
      _say('Could not restore the photo. Open the Recycle Bin to retry.');
    }
  }

  Widget _action(
    String key,
    IconData icon,
    String label,
    VoidCallback onPressed,
  ) => OutlinedButton.icon(
    key: Key(key),
    onPressed: _busy ? null : onPressed,
    icon: Icon(icon),
    label: Text(label),
  );

  @override
  Widget build(BuildContext context) {
    final many = _photos.length > 1;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _go(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _go(1),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            title: Text(
              many
                  ? '${_titleOf(_photo)} (${_index + 1} of ${_photos.length})'
                  : _titleOf(_photo),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          body: Column(
            children: [
              if (_busy)
                Semantics(
                  label: _busyLabel,
                  liveRegion: true,
                  child: const LinearProgressIndicator(),
                ),
              Expanded(
                child: Stack(
                  children: [
                    PageView.builder(
                      controller: _pages,
                      physics: _busy
                          ? const NeverScrollableScrollPhysics()
                          : null,
                      itemCount: _photos.length,
                      onPageChanged: (value) => setState(() => _index = value),
                      itemBuilder: (context, index) {
                        final photo = _photos[index];
                        return Semantics(
                          image: true,
                          label: 'Photo ${_titleOf(photo)}',
                          child: InteractiveViewer(
                            maxScale: 6,
                            child: Center(
                              child: Image.file(
                                File(photo.filePath),
                                key: ValueKey(photo.id),
                                errorBuilder: (_, _, _) => const Text(
                                  'Photo file is missing or damaged.',
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                    if (many && _index > 0)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: IconButton.filledTonal(
                          key: const Key('photo-previous'),
                          tooltip: 'Previous photo',
                          onPressed: () => _go(-1),
                          icon: const Icon(Icons.chevron_left),
                        ),
                      ),
                    if (many && _index < _photos.length - 1)
                      Align(
                        alignment: Alignment.centerRight,
                        child: IconButton.filledTonal(
                          key: const Key('photo-next'),
                          tooltip: 'Next photo',
                          onPressed: () => _go(1),
                          icon: const Icon(Icons.chevron_right),
                        ),
                      ),
                  ],
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _action(
                        'photo-organize',
                        Icons.folder_open_outlined,
                        'Organize',
                        _organize,
                      ),
                      _action(
                        'photo-scan-text',
                        Icons.document_scanner_outlined,
                        'Scan for text',
                        _scanText,
                      ),
                      _action(
                        'photo-find-page',
                        Icons.crop_free,
                        'Find page',
                        _findPage,
                      ),
                      _action(
                        'photo-enhance',
                        Icons.auto_fix_high_outlined,
                        'Enhance',
                        _enhance,
                      ),
                      _action(
                        'photo-rotate',
                        Icons.rotate_right,
                        'Rotate',
                        _rotate,
                      ),
                      _action('photo-crop', Icons.crop, 'Crop', _crop),
                      _action(
                        'photo-export',
                        Icons.ios_share,
                        'Share or save',
                        _export,
                      ),
                      _action(
                        'photo-delete',
                        Icons.delete_outline,
                        'Delete',
                        _delete,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum PhotoShareOutcome { shared, dismissed, unavailable }

/// Writes the bytes to a temporary file and opens the system share sheet
/// (Android and Windows). The temporary copy is deleted afterwards.
Future<PhotoShareOutcome> sharePhotoBytes(
  Uint8List bytes,
  String fileName,
  String mimeType,
) async {
  File? temporary;
  try {
    final directory = await getTemporaryDirectory();
    temporary = File(
      '${directory.path}${Platform.pathSeparator}pact-share-${DateTime.now().microsecondsSinceEpoch}-$fileName',
    );
    await temporary.writeAsBytes(bytes, flush: true);
    final result = await SharePlus.instance.share(
      ShareParams(
        files: [XFile(temporary.path, mimeType: mimeType, name: fileName)],
        fileNameOverrides: [fileName],
        title: fileName,
      ),
    );
    return switch (result.status) {
      ShareResultStatus.dismissed => PhotoShareOutcome.dismissed,
      _ => PhotoShareOutcome.shared,
    };
  } catch (_) {
    return PhotoShareOutcome.unavailable;
  } finally {
    // The receiving app has its own copy once the share sheet returns.
    try {
      await temporary?.delete();
    } catch (_) {
      // A leftover temporary file is cleared by the system later.
    }
  }
}

class _ShareDialog extends StatefulWidget {
  const _ShareDialog();

  @override
  State<_ShareDialog> createState() => _ShareDialogState();
}

class _ShareDialogState extends State<_ShareDialog> {
  bool _strip = true;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Share or save this photo'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'A photo can carry where and when it was taken. PACT can remove those details from the copy it shares or saves.',
        ),
        CheckboxListTile(
          key: const Key('photo-export-strip'),
          contentPadding: EdgeInsets.zero,
          value: _strip,
          onChanged: (value) => setState(() => _strip = value ?? true),
          title: const Text('Remove location and camera details'),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      OutlinedButton(
        key: const Key('photo-export-save'),
        onPressed: () => Navigator.pop(context, (share: false, strip: _strip)),
        child: const Text('Save a copy'),
      ),
      FilledButton(
        key: const Key('photo-export-share'),
        onPressed: () => Navigator.pop(context, (share: true, strip: _strip)),
        child: const Text('Share'),
      ),
    ],
  );
}

/// Shows the found page corners on the picture. Each corner can be dragged
/// or moved with its arrow buttons, so a missed page can still be fixed.
class PageCornerDialog extends StatefulWidget {
  const PageCornerDialog({super.key, required this.bytes, required this.guess});

  final Uint8List bytes;
  final PageGuess guess;

  @override
  State<PageCornerDialog> createState() => _PageCornerDialogState();
}

class _PageCornerDialogState extends State<PageCornerDialog> {
  static const _names = [
    'Top left',
    'Top right',
    'Bottom right',
    'Bottom left',
  ];
  late final List<(double, double)> _corners = [...widget.guess.corners];
  double? _aspect;
  int? _dragging;

  @override
  void initState() {
    super.initState();
    _readAspect();
  }

  Future<void> _readAspect() async {
    try {
      final codec = await ui.instantiateImageCodec(widget.bytes);
      final frame = await codec.getNextFrame();
      final aspect = frame.image.width / frame.image.height;
      frame.image.dispose();
      codec.dispose();
      if (mounted) setState(() => _aspect = aspect);
    } catch (_) {
      if (mounted) setState(() => _aspect = 1);
    }
  }

  void _move(int index, double dx, double dy) {
    setState(() {
      final (x, y) = _corners[index];
      _corners[index] = ((x + dx).clamp(0.0, 1.0), (y + dy).clamp(0.0, 1.0));
    });
  }

  int _nearest(Offset point, Size box) {
    var best = 0;
    var bestDistance = double.infinity;
    for (var i = 0; i < 4; i++) {
      final corner = Offset(
        _corners[i].$1 * box.width,
        _corners[i].$2 * box.height,
      );
      final distance = (corner - point).distance;
      if (distance < bestDistance) {
        bestDistance = distance;
        best = i;
      }
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    final aspect = _aspect;
    return AlertDialog(
      title: const Text('Adjust the page corners'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.guess.hint ??
                  (widget.guess.found
                      ? 'Page found. Drag a corner if it is off.'
                      : 'Drag the corners to the page edges.'),
            ),
            const SizedBox(height: 8),
            if (aspect == null)
              const SizedBox(
                height: 260,
                child: Center(child: CircularProgressIndicator()),
              )
            else
              SizedBox(
                height: 300,
                child: Center(
                  child: AspectRatio(
                    aspectRatio: aspect,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final box = constraints.biggest;
                        final points = [
                          for (final corner in _corners)
                            Offset(
                              corner.$1 * box.width,
                              corner.$2 * box.height,
                            ),
                        ];
                        return ExcludeSemantics(
                          child: GestureDetector(
                            key: const Key('page-corner-area'),
                            behavior: HitTestBehavior.opaque,
                            onPanStart: (details) => _dragging = _nearest(
                              details.localPosition,
                              box,
                            ),
                            onPanUpdate: (details) {
                              final index = _dragging;
                              if (index == null) return;
                              _move(
                                index,
                                details.delta.dx / box.width,
                                details.delta.dy / box.height,
                              );
                            },
                            onPanEnd: (_) => _dragging = null,
                            child: Stack(
                              children: [
                                Positioned.fill(
                                  child: Image.memory(
                                    widget.bytes,
                                    fit: BoxFit.fill,
                                    cacheWidth: 900,
                                    errorBuilder: (_, _, _) => const Center(
                                      child: Text('Preview unavailable'),
                                    ),
                                  ),
                                ),
                                Positioned.fill(
                                  child: CustomPaint(
                                    painter: _PageOutline(points),
                                  ),
                                ),
                                for (final point in points)
                                  Positioned(
                                    left: point.dx - 11,
                                    top: point.dy - 11,
                                    child: const IgnorePointer(
                                      child: _CropHandle(),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 8),
            // Keyboard and screen-reader users move each corner in steps.
            for (var i = 0; i < 4; i++)
              Row(
                children: [
                  Expanded(child: Text(_names[i])),
                  for (final (label, icon, dx, dy) in const [
                    ('left', Icons.arrow_back, -0.02, 0.0),
                    ('up', Icons.arrow_upward, 0.0, -0.02),
                    ('down', Icons.arrow_downward, 0.0, 0.02),
                    ('right', Icons.arrow_forward, 0.02, 0.0),
                  ])
                    IconButton(
                      key: Key('page-corner-$i-$label'),
                      tooltip: 'Move ${_names[i].toLowerCase()} corner $label',
                      onPressed: () => _move(i, dx, dy),
                      icon: Icon(icon, size: 18),
                    ),
                ],
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('page-corner-cancel'),
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('page-corner-apply'),
          onPressed: () => Navigator.pop(context, [..._corners]),
          child: const Text('Straighten'),
        ),
      ],
    );
  }
}

class _PageOutline extends CustomPainter {
  const _PageOutline(this.points);

  final List<Offset> points;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..addPolygon(points, true);
    final shade = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addPath(path, Offset.zero);
    canvas.drawPath(shade, Paint()..color = const Color(0x88000000));
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..color = Colors.black,
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(_PageOutline oldDelegate) => true;
}

/// Short name ideas taken from scanned text: the first lines that look like a
/// title, trimmed to fit a topic name.
List<String> suggestPhotoNames(String text) {
  final ideas = <String>[];
  for (final raw in text.split('\n')) {
    final line = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (line.length < 3) continue;
    if (RegExp(r'^[\d\W_]+$').hasMatch(line)) continue;
    var idea = line.length > 40 ? line.substring(0, 40).trim() : line;
    idea = idea.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '');
    if (idea.isEmpty) continue;
    if (ideas.any((existing) => existing.toLowerCase() == idea.toLowerCase())) {
      continue;
    }
    ideas.add(idea);
    if (ideas.length == 3) break;
  }
  return ideas;
}

class _ComparePane extends StatelessWidget {
  const _ComparePane({required this.label, required this.bytes});

  final String label;
  final Uint8List bytes;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text(label, style: Theme.of(context).textTheme.labelLarge),
      const SizedBox(height: 4),
      SizedBox(
        height: 220,
        child: Semantics(
          image: true,
          label: '$label picture',
          child: Image.memory(
            bytes,
            fit: BoxFit.contain,
            cacheWidth: 600,
            errorBuilder: (_, _, _) => const Text('Preview unavailable'),
          ),
        ),
      ),
    ],
  );
}

/// Fractions (0 to 1) of the picture to keep.
class CropArea {
  const CropArea(this.left, this.top, this.right, this.bottom);

  final double left;
  final double top;
  final double right;
  final double bottom;
}

/// Crop by dragging the box or its corners on the picture. Two sliders do the
/// same for keyboard and screen-reader users.
class CropDialog extends StatefulWidget {
  const CropDialog({super.key, required this.bytes});

  final Uint8List bytes;

  @override
  State<CropDialog> createState() => _CropDialogState();
}

enum _Grip { topLeft, topRight, bottomLeft, bottomRight, body }

class _CropDialogState extends State<CropDialog> {
  static const _minSpan = 0.1;
  static const _handle = 44.0;
  double _left = 0;
  double _top = 0;
  double _right = 1;
  double _bottom = 1;
  double? _aspect;
  _Grip? _grip;

  @override
  void initState() {
    super.initState();
    _readAspect();
  }

  Future<void> _readAspect() async {
    try {
      final codec = await ui.instantiateImageCodec(widget.bytes);
      final frame = await codec.getNextFrame();
      final aspect = frame.image.width / frame.image.height;
      frame.image.dispose();
      codec.dispose();
      if (mounted) setState(() => _aspect = aspect);
    } catch (_) {
      if (mounted) setState(() => _aspect = 1);
    }
  }

  void _drag(_Grip grip, Offset delta, Size box) {
    final dx = delta.dx / box.width;
    final dy = delta.dy / box.height;
    setState(() {
      switch (grip) {
        case _Grip.topLeft:
          _left = (_left + dx).clamp(0.0, _right - _minSpan);
          _top = (_top + dy).clamp(0.0, _bottom - _minSpan);
        case _Grip.topRight:
          _right = (_right + dx).clamp(_left + _minSpan, 1.0);
          _top = (_top + dy).clamp(0.0, _bottom - _minSpan);
        case _Grip.bottomLeft:
          _left = (_left + dx).clamp(0.0, _right - _minSpan);
          _bottom = (_bottom + dy).clamp(_top + _minSpan, 1.0);
        case _Grip.bottomRight:
          _right = (_right + dx).clamp(_left + _minSpan, 1.0);
          _bottom = (_bottom + dy).clamp(_top + _minSpan, 1.0);
        case _Grip.body:
          final w = _right - _left;
          final h = _bottom - _top;
          _left = (_left + dx).clamp(0.0, 1.0 - w);
          _top = (_top + dy).clamp(0.0, 1.0 - h);
          _right = _left + w;
          _bottom = _top + h;
      }
    });
  }

  _Grip _gripAt(Offset point, Size box) {
    final corners = {
      _Grip.topLeft: Offset(_left * box.width, _top * box.height),
      _Grip.topRight: Offset(_right * box.width, _top * box.height),
      _Grip.bottomLeft: Offset(_left * box.width, _bottom * box.height),
      _Grip.bottomRight: Offset(_right * box.width, _bottom * box.height),
    };
    for (final entry in corners.entries) {
      if ((entry.value - point).distance <= _handle) return entry.key;
    }
    return _Grip.body;
  }

  Widget _picture(BuildContext context) {
    final aspect = _aspect;
    if (aspect == null) {
      return const SizedBox(
        height: 260,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return SizedBox(
      height: 300,
      child: Center(
        child: AspectRatio(
          aspectRatio: aspect,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final box = constraints.biggest;
              final rect = Rect.fromLTRB(
                _left * box.width,
                _top * box.height,
                _right * box.width,
                _bottom * box.height,
              );
              return GestureDetector(
                key: const Key('crop-drag-area'),
                behavior: HitTestBehavior.opaque,
                onPanStart: (details) =>
                    _grip = _gripAt(details.localPosition, box),
                onPanUpdate: (details) =>
                    _drag(_grip ?? _Grip.body, details.delta, box),
                onPanEnd: (_) => _grip = null,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: Image.memory(
                        widget.bytes,
                        fit: BoxFit.fill,
                        cacheWidth: 900,
                        errorBuilder: (_, _, _) =>
                            const Center(child: Text('Preview unavailable')),
                      ),
                    ),
                    Positioned.fill(
                      child: CustomPaint(painter: _CropShade(rect)),
                    ),
                    for (final corner in [
                      rect.topLeft,
                      rect.topRight,
                      rect.bottomLeft,
                      rect.bottomRight,
                    ])
                      Positioned(
                        left: corner.dx - 11,
                        top: corner.dy - 11,
                        child: const IgnorePointer(child: _CropHandle()),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Crop photo'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExcludeSemantics(child: _picture(context)),
          const SizedBox(height: 8),
          const Text('Drag the box or its corners, or use the sliders.'),
          Semantics(
            label: 'Left and right edges',
            child: RangeSlider(
              key: const Key('crop-horizontal'),
              values: RangeValues(_left, _right),
              labels: RangeLabels(
                '${(_left * 100).round()}%',
                '${(_right * 100).round()}%',
              ),
              onChanged: (values) {
                if (values.end - values.start >= _minSpan) {
                  setState(() {
                    _left = values.start;
                    _right = values.end;
                  });
                }
              },
            ),
          ),
          Semantics(
            label: 'Top and bottom edges',
            child: RangeSlider(
              key: const Key('crop-vertical'),
              values: RangeValues(_top, _bottom),
              labels: RangeLabels(
                '${(_top * 100).round()}%',
                '${(_bottom * 100).round()}%',
              ),
              onChanged: (values) {
                if (values.end - values.start >= _minSpan) {
                  setState(() {
                    _top = values.start;
                    _bottom = values.end;
                  });
                }
              },
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        key: const Key('crop-cancel'),
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        key: const Key('crop-apply'),
        onPressed: () =>
            Navigator.pop(context, CropArea(_left, _top, _right, _bottom)),
        child: const Text('Crop'),
      ),
    ],
  );
}

/// White square with a black outline so it stands out on any picture.
class _CropHandle extends StatelessWidget {
  const _CropHandle();

  @override
  Widget build(BuildContext context) => Container(
    width: 22,
    height: 22,
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: Colors.black, width: 3),
      borderRadius: BorderRadius.circular(4),
    ),
  );
}

class _CropShade extends CustomPainter {
  const _CropShade(this.keep);

  final Rect keep;

  @override
  void paint(Canvas canvas, Size size) {
    final outside = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRect(keep);
    canvas.drawPath(outside, Paint()..color = const Color(0x99000000));
    canvas.drawRect(
      keep,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..color = Colors.black,
    );
    canvas.drawRect(
      keep,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(_CropShade oldDelegate) => oldDelegate.keep != keep;
}

class _TextResultSheet extends StatefulWidget {
  const _TextResultSheet({
    required this.initialText,
    required this.suggestions,
    required this.onSave,
    required this.onKeepForSearch,
  });

  final String initialText;
  final List<String> suggestions;
  final Future<String> Function(String text) onSave;
  final Future<void> Function(String text) onKeepForSearch;

  @override
  State<_TextResultSheet> createState() => _TextResultSheetState();
}

class _TextResultSheetState extends State<_TextResultSheet> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialText,
  );
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _controller.text));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Copied text')));
  }

  Future<void> _run(
    Future<void> Function() action,
    String done,
    String failure,
  ) async {
    if (_controller.text.trim().isEmpty) {
      setState(() => _error = 'Write or keep some text first.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await action();
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = failure;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        12,
        16,
        MediaQuery.viewInsetsOf(context).bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Text found in this photo',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            const Text(
              'Check and edit before saving. Scanning can misread characters or line breaks.',
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('photo-text-result'),
              controller: _controller,
              maxLines: 9,
              minLines: 4,
              decoration: const InputDecoration(
                labelText: 'Extracted text (editable)',
                border: OutlineInputBorder(),
              ),
            ),
            if (widget.suggestions.isNotEmpty) ...[
              const SizedBox(height: 10),
              const Text('Name this photo:'),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (var i = 0; i < widget.suggestions.length; i++)
                    ActionChip(
                      key: Key('photo-name-suggestion-$i'),
                      avatar: const Icon(Icons.label_outline, size: 18),
                      label: Text(widget.suggestions[i]),
                      onPressed: _saving
                          ? null
                          : () => Navigator.pop(context, widget.suggestions[i]),
                    ),
                ],
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 6),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 12),
            FilledButton(
              key: const Key('photo-text-save'),
              onPressed: _saving
                  ? null
                  : () => _run(
                      () => widget.onSave(_controller.text),
                      'Text saved as a note in this folder.',
                      'Could not save the text. Try again.',
                    ),
              child: const Text('Save as note'),
            ),
            OutlinedButton(
              key: const Key('photo-text-search'),
              onPressed: _saving
                  ? null
                  : () => _run(
                      () => widget.onKeepForSearch(_controller.text),
                      'Text kept with the photo. Search will now find it.',
                      'Could not keep the text. Try again.',
                    ),
              child: const Text('Keep text for search'),
            ),
            OutlinedButton(
              key: const Key('photo-text-copy'),
              onPressed: _saving ? null : _copy,
              child: const Text('Copy text'),
            ),
            TextButton(
              onPressed: _saving ? null : () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    ),
  );
}
