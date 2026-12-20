import 'dart:typed_data';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/local_item_repository.dart';
import '../../data/notes_backup.dart';
import '../../data/photo_backup.dart';

class NotesBackupPanel extends StatefulWidget {
  const NotesBackupPanel({super.key, required this.openRepository});

  final Future<ItemStore> Function() openRepository;

  @override
  State<NotesBackupPanel> createState() => _NotesBackupPanelState();
}

class _NotesBackupPanelState extends State<NotesBackupPanel> {
  bool _busy = false;
  String? _message;

  Future<String?> _askPassphrase({required bool confirm}) => showDialog<String>(
    context: context,
    builder: (_) => _PassphraseDialog(confirm: confirm),
  );

  Future<LocalItemRepository> _repository() async {
    final repository = await widget.openRepository();
    if (repository is! LocalItemRepository) {
      throw StateError('Notes backup needs the local PACT database.');
    }
    return repository;
  }

  Future<void> _export() async {
    final passphrase = await _askPassphrase(confirm: true);
    if (passphrase == null || !mounted) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final repository = await _repository();
      final snapshot = await repository.backupSnapshot();
      final photos = await PhotoBackupService(repository).collect();
      final bytes = await FullBackupCodec.encode(snapshot, photos, passphrase);
      // Open the new file once before saving it, so a broken backup is caught.
      final check = await FullBackupCodec.decode(bytes, passphrase);
      await check.photos().drain<void>();
      final uri = await FilePicker.saveFile(
        dialogTitle: 'Save encrypted PACT notes backup',
        fileName: 'PACT-notes-backup.pact',
        mimeType: 'application/octet-stream',
        bytes: bytes,
      );
      var verifiedOnDisk = false;
      if (uri != null && uri.scheme == 'file') {
        final stored = await File(uri.toFilePath(windows: Platform.isWindows))
            .readAsBytes();
        if (!_sameBytes(stored, bytes)) {
          throw const FormatException(
            'The saved backup did not match the encrypted archive.',
          );
        }
        verifiedOnDisk = true;
      }
      if (mounted) {
        setState(
          () => _message = uri == null
              ? 'Backup canceled. Your notes are unchanged.'
              : verifiedOnDisk
              ? 'Backup with ${snapshot['notes'] is List ? (snapshot['notes'] as List).length : 0} notes and ${photos.length} photos saved and checked. Keep the file and passphrase safely.'
              : 'Backup with ${photos.length} photos saved by the file provider. Reopen the file to check it; keep the file and passphrase safely.',
        );
      }
    } catch (error) {
      if (mounted) setState(() => _message = 'Backup was not saved: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static bool _sameBytes(List<int> left, List<int> right) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (left[index] != right[index]) return false;
    }
    return true;
  }

  Future<void> _import() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: 'Open encrypted PACT notes backup',
        type: FileType.custom,
        allowedExtensions: ['pact', 'pactphotos'],
      );
      if (file == null) {
        if (mounted) setState(() => _message = 'Restore canceled.');
        return;
      }
      final size = file.lengthSync() ?? await file.length();
      if (size != null && size > NotesBackupCodec.maxArchiveBytes) {
        throw const FormatException('This backup is too large.');
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in file.readAsByteStream()) {
        builder.add(chunk);
        if (builder.length > NotesBackupCodec.maxArchiveBytes) {
          throw const FormatException('This backup is too large.');
        }
      }
      if (!mounted) return;
      final passphrase = await _askPassphrase(confirm: false);
      if (passphrase == null || !mounted) return;
      final bytes = builder.takeBytes();
      if (PhotoBackupCodec.matches(bytes)) {
        // A photo-only file from the earlier v16.3 candidate.
        final summary = await PhotoBackupService(await _repository())
            .restore(bytes, passphrase);
        if (mounted) setState(() => _message = _photoSummary(summary));
        return;
      }
      FullBackupContents? full;
      NotesBackup backup;
      if (FullBackupCodec.matches(bytes)) {
        full = await FullBackupCodec.decode(bytes, passphrase);
        backup = full.notes;
      } else {
        backup = await NotesBackupCodec.decode(bytes, passphrase);
      }
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Restore notes as copies?'),
          content: Text(
            'This backup has ${backup.noteCount} notes, ${backup.binCount} local Bin copies and ${full?.photoEntries.length ?? 0} photos. Existing notes and photos stay here. Restored notes get new IDs and can sync after pairing. Pairing keys and prior sync history are not restored. Importing this same backup twice on this device adds nothing.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Restore'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
      final repository = await _repository();
      final result = await repository.restoreBackupSnapshotMapped(
        backup.archiveId,
        backup.notes,
        backup.bin,
        collections: backup.collections,
      );
      final count = result.count;
      PhotoRestoreSummary? photos;
      if (full != null && full.photoEntries.isNotEmpty) {
        photos = await PhotoBackupService(repository)
            .restoreItems(full.photos(), noteIds: result.noteIds);
      }
      if (mounted) {
        final notesText = count == 0
            ? 'No new notes (this backup was already restored, or its notes expired).'
            : 'Restored $count notes and Bin copies.';
        final restoredPhotos = photos;
        final text = restoredPhotos == null
            ? '$notesText Open Notes or Recycle Bin to review them.'
            : '$notesText ${_photoSummary(restoredPhotos)}';
        setState(() => _message = text);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _message = 'Restore failed. Check the backup file and passphrase. Existing notes were not changed.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static String _photoSummary(PhotoRestoreSummary summary) =>
      'Restored ${summary.restored} photos; ${summary.alreadyHere} were already here.'
      '${summary.skipped > 0 ? ' ${summary.skipped} could not be restored (storage limit or damaged).' : ''}'
      '${summary.unnamed > 0 ? ' ${summary.unnamed} lost their name because it is already used.' : ''}';

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Notes and photos backup')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Text(
              'Save your notes and photos in one encrypted file you control, up to 200 MB. The backup includes active notes, local Recycle Bin copies, folders, topics and every photo (including photos attached to notes and in private folders). It does not include pairing keys, trusted devices, or sync history. Older notes-only and photo-only backup files can still be restored.',
            ),
            const SizedBox(height: 12),
            const Text(
              'Store the file separately from this device. If you lose the passphrase, PACT cannot recover the backup.',
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _busy ? null : _export,
              icon: const Icon(Icons.backup_outlined),
              label: const Text('Create encrypted backup'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _busy ? null : _import,
              icon: const Icon(Icons.restore_outlined),
              label: const Text('Restore from backup'),
            ),
            if (_busy)
              const Padding(
                padding: EdgeInsets.only(top: 16),
                child: LinearProgressIndicator(),
              ),
            if (_message != null)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(_message!, key: const Key('backup-result')),
              ),
          ],
        ),
      ),
    ),
  );
}

class _PassphraseDialog extends StatefulWidget {
  const _PassphraseDialog({required this.confirm});
  final bool confirm;

  @override
  State<_PassphraseDialog> createState() => _PassphraseDialogState();
}

class _PassphraseDialogState extends State<_PassphraseDialog> {
  final first = TextEditingController();
  final second = TextEditingController();
  String? error;

  @override
  void dispose() {
    first.dispose();
    second.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(widget.confirm ? 'Protect notes backup' : 'Open notes backup'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          widget.confirm
              ? 'Choose at least 12 characters. PACT cannot recover a lost passphrase.'
              : 'Enter the passphrase used when this backup was created.',
        ),
        const SizedBox(height: 12),
        TextField(
          controller: first,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          decoration: const InputDecoration(labelText: 'Passphrase'),
        ),
        if (widget.confirm) ...[
          const SizedBox(height: 10),
          TextField(
            controller: second,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(labelText: 'Repeat passphrase'),
          ),
        ],
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(error!, key: const Key('backup-passphrase-error')),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (first.text.isEmpty ||
              (widget.confirm &&
                  (first.text.length < 12 || first.text != second.text))) {
            setState(() => error = 'Use at least 12 matching characters.');
            return;
          }
          Navigator.pop(context, first.text);
        },
        child: Text(widget.confirm ? 'Create backup' : 'Open backup'),
      ),
    ],
  );
}
