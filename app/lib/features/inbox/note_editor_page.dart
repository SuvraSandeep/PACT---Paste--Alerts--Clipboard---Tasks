import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../data/local_item_repository.dart';
import '../../settings/appearance_settings.dart';
import 'txt_file_service.dart';

/// A full-window editor for the current plain-text note format.
class NoteEditorPage extends StatefulWidget {
  const NoteEditorPage({
    super.key,
    required this.repository,
    required this.appearance,
    required this.txtFiles,
    this.item,
    this.initialText,
    this.fileName,
  });

  final ItemStore repository;
  final LocalItem? item;
  final AppearanceController appearance;
  final TxtFileService txtFiles;
  final String? initialText;
  final String? fileName;

  @override
  State<NoteEditorPage> createState() => _NoteEditorPageState();
}

class _NoteEditorPageState extends State<NoteEditorPage> {
  late final TextEditingController _body = TextEditingController(
    text: widget.item?.body ?? widget.initialText ?? '',
  );
  bool _saving = false;
  bool _exporting = false;
  String? _exportedText;
  bool _allowPop = false;
  String? _error;

  bool get _dirty => widget.item == null
      ? _body.text.isNotEmpty && _body.text != _exportedText
      : _body.text != widget.item!.body;

  void _closeWithResult(bool saved) {
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context, saved);
    });
  }

  Future<void> _requestClose() async {
    if (_saving || _exporting) return;
    if (_dirty) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Discard changes?'),
          content: const Text('This note has not been saved.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep editing'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Discard'),
            ),
          ],
        ),
      );
      if (discard != true || !mounted) return;
    }
    _closeWithResult(false);
  }

  Future<void> _save() async {
    if (_saving || _exporting) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final item = widget.item;
      if (item == null) {
        await widget.repository.createText(_body.text);
      } else if (_dirty) {
        await widget.repository.updateText(item.id, _body.text);
      }
      if (!mounted) return;
      _closeWithResult(true);
    } on ArgumentError catch (error) {
      if (mounted) setState(() => _error = error.message.toString());
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not save. Your changes are still here.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _exportTxt() async {
    if (_exporting || _saving) return;
    setState(() {
      _exporting = true;
      _error = null;
    });
    try {
      final name =
          widget.fileName ??
          (_body.text.split('\n').first.trim().isEmpty
              ? 'PACT-note.txt'
              : _body.text.split('\n').first.trim());
      final exported = await widget.txtFiles.saveAs(name, _body.text);
      if (!mounted) return;
      if (exported) {
        setState(() => _exportedText = _body.text);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Saved a .txt copy. PACT notes are saved separately.',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              _error = 'Could not save the .txt file. Your text is still here.',
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _align(PactTextAlignment value) async {
    try {
      await widget.appearance.setAlignment(value);
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not save alignment. Try again.');
      }
    }
  }

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: _allowPop || (!_dirty && !_saving && !_exporting),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_requestClose());
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Back to notes',
            icon: const Icon(Icons.arrow_back),
            onPressed: _requestClose,
          ),
          title: Text(
            widget.fileName ?? (widget.item == null ? 'New note' : 'Edit note'),
          ),
          actions: [
            IconButton(
              tooltip: 'Save as .txt',
              onPressed: _exporting || _saving ? null : _exportTxt,
              icon: const Icon(Icons.save_alt),
            ),
            TextButton.icon(
              onPressed: _saving || _exporting ? null : _save,
              icon: const Icon(Icons.check),
              label: Text(_saving ? 'Saving…' : 'Save'),
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(
                          _error!,
                          style: TextStyle(color: theme.colorScheme.error),
                        ),
                      ),
                    Row(
                      children: [
                        const Text('Align text'),
                        const SizedBox(width: 12),
                        IconButton(
                          tooltip: 'Align left',
                          onPressed: () => _align(PactTextAlignment.left),
                          icon: Icon(
                            Icons.format_align_left,
                            color:
                                widget.appearance.settings.alignment ==
                                    PactTextAlignment.left
                                ? theme.colorScheme.primary
                                : null,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Align center',
                          onPressed: () => _align(PactTextAlignment.center),
                          icon: Icon(
                            Icons.format_align_center,
                            color:
                                widget.appearance.settings.alignment ==
                                    PactTextAlignment.center
                                ? theme.colorScheme.primary
                                : null,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Align right',
                          onPressed: () => _align(PactTextAlignment.right),
                          icon: Icon(
                            Icons.format_align_right,
                            color:
                                widget.appearance.settings.alignment ==
                                    PactTextAlignment.right
                                ? theme.colorScheme.primary
                                : null,
                          ),
                        ),
                      ],
                    ),
                    Expanded(
                      child: TextField(
                        key: const Key('note-editor-body'),
                        controller: _body,
                        autofocus: widget.item == null,
                        expands: true,
                        minLines: null,
                        maxLines: null,
                        maxLength: LocalItemRepository.maxBodyLength,
                        textAlignVertical: TextAlignVertical.top,
                        textAlign:
                            widget.appearance.settings.alignment.textAlign,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontFamily: 'monospace',
                        ),
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          hintText: 'Write your note…',
                          border: InputBorder.none,
                          counterText: '',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
