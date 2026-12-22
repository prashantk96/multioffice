import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:printing/printing.dart';
import '../../../core/models/file_item.dart';
import '../../../core/processing/document_engine.dart';
import '../../../core/utils/formatters.dart';
import '../../file_manager/controllers/file_manager_controller.dart';

/// Word Document Editor supporting DOCX, TXT, RTF, HTML, Markdown,
/// 7 ready-to-use templates, formatting toolbar, undo/redo, find & replace,
/// page layout settings, print preview, and PDF export.
class WordEditorView extends StatefulWidget {
  const WordEditorView({super.key});

  @override
  State<WordEditorView> createState() => _WordEditorViewState();
}

class _WordEditorViewState extends State<WordEditorView> {
  final _filesCtrl = Get.find<FileManagerController>();
  late OfficeDocument _doc;
  final _titleCtrl = TextEditingController();
  final _bodyCtrl = TextEditingController();

  final List<String> _undoStack = [];
  final List<String> _redoStack = [];
  bool _previewMode = false;
  bool _busy = false;
  String _lastSavedText = '';

  @override
  void initState() {
    super.initState();
    _doc = DocumentEngine.templates.first.$3();
    _syncControllers();

    final args = Get.arguments;
    if (args is Map && args['file'] is FileItem) {
      _openWorkspaceFile(args['file'] as FileItem);
    }
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    super.dispose();
  }

  void _syncControllers() {
    _titleCtrl.text = _doc.title;
    _bodyCtrl.text = _doc.content;
    _lastSavedText = _doc.content;
  }

  void _recordUndo(String prev) {
    if (_undoStack.isEmpty || _undoStack.last != prev) {
      _undoStack.add(prev);
      if (_undoStack.length > 40) _undoStack.removeAt(0);
      _redoStack.clear();
    }
  }

  void _wrapSelection(String prefix, String suffix) {
    final prev = _bodyCtrl.text;
    _recordUndo(prev);
    final sel = _bodyCtrl.selection;
    final start = sel.isValid ? sel.start : prev.length;
    final end = sel.isValid ? sel.end : prev.length;
    final selected = prev.substring(start, end);
    final next = prev.replaceRange(
      start,
      end,
      '$prefix${selected.isEmpty ? 'text' : selected}$suffix',
    );
    setState(() {
      _bodyCtrl.text = next;
      _bodyCtrl.selection = TextSelection.collapsed(
        offset: start + prefix.length + (selected.isEmpty ? 4 : selected.length) + suffix.length,
      );
      _doc.content = next;
    });
  }

  void _insertLinePrefix(String prefix) {
    final prev = _bodyCtrl.text;
    _recordUndo(prev);
    final offset = _bodyCtrl.selection.isValid ? _bodyCtrl.selection.start : prev.length;
    final next = prev.replaceRange(offset, offset, '\n$prefix');
    setState(() {
      _bodyCtrl.text = next;
      _bodyCtrl.selection = TextSelection.collapsed(offset: offset + prefix.length + 1);
      _doc.content = next;
    });
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    _redoStack.add(_bodyCtrl.text);
    final val = _undoStack.removeLast();
    setState(() {
      _bodyCtrl.text = val;
      _doc.content = val;
    });
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    _undoStack.add(_bodyCtrl.text);
    final val = _redoStack.removeLast();
    setState(() {
      _bodyCtrl.text = val;
      _doc.content = val;
    });
  }

  Future<void> _openWorkspaceFile(FileItem item) async {
    try {
      final bytes = await _filesCtrl.readFileBytes(item);
      _importBytes(item.name, bytes);
    } catch (e) {
      Get.snackbar('Open Failed', e.toString());
    }
  }

  void _importBytes(String name, Uint8List bytes) {
    final lower = name.toLowerCase();
    final title = name.split('.').first;
    if (lower.endsWith('.docx')) {
      _doc = DocumentEngine.importDocx(bytes, title: title);
    } else if (lower.endsWith('.html') || lower.endsWith('.htm')) {
      _doc = OfficeDocument(
        title: title,
        content: DocumentEngine.importHtml(utf8.decode(bytes, allowMalformed: true)),
      );
    } else {
      _doc = OfficeDocument(
        title: title,
        content: utf8.decode(bytes, allowMalformed: true),
      );
    }
    setState(_syncControllers);
  }

  Future<void> _importFromDevice() async {
    final pf = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['docx', 'md', 'txt', 'html', 'htm', 'rtf'],
      dialogTitle: 'Open Document',
    );
    if (pf == null) return;
    try {
      _importBytes(pf.name, await pf.readAsBytes());
    } catch (e) {
      Get.snackbar('Import Error', e.toString());
    }
  }

  Future<void> _export(String fmt) async {
    _doc.title = _titleCtrl.text.trim().isEmpty ? 'Document' : _titleCtrl.text.trim();
    _doc.content = _bodyCtrl.text;

    if (fmt == 'docx' && _doc.importWarnings.isNotEmpty) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Formatting Notice'),
          content: Text(
            '${_doc.importWarnings.join('\n')}\n\nSave a new DOCX copy anyway? Original file will not be overwritten.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save Copy'),
            ),
          ],
        ),
      );
      if (proceed != true) return;
    }

    setState(() => _busy = true);
    try {
      final base = Formatters.sanitizeFilename(_doc.title);
      Uint8List bytes;
      switch (fmt) {
        case 'docx':
          bytes = DocumentEngine.exportDocx(_doc);
        case 'pdf':
          bytes = await DocumentEngine.exportPdf(_doc);
        case 'html':
          bytes = Uint8List.fromList(utf8.encode(DocumentEngine.exportHtml(_doc)));
        case 'rtf':
          bytes = Uint8List.fromList(utf8.encode(DocumentEngine.exportRtf(_doc)));
        case 'md':
        case 'txt':
        default:
          bytes = Uint8List.fromList(utf8.encode(_doc.content));
      }
      final saved = await _filesCtrl.saveGeneratedFile(
        bytes: bytes,
        filename: '$base.$fmt',
        folder: 'Documents',
        tags: ['document', fmt],
      );
      setState(() => _lastSavedText = _doc.content);
      Get.snackbar(
        'Saved',
        '${saved.name} (${Formatters.fileSize(saved.sizeBytes)})',
      );
    } catch (e) {
      Get.snackbar('Export Failed', e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _printPreview() async {
    _doc.title = _titleCtrl.text.trim();
    _doc.content = _bodyCtrl.text;
    final bytes = await DocumentEngine.exportPdf(_doc);
    await Printing.layoutPdf(name: '${_doc.title}.pdf', onLayout: (_) async => bytes);
  }

  void _showTemplatesSheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(
              title: Text(
                'Document Templates',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            ...DocumentEngine.templates.map(
              (t) => ListTile(
                leading: const Icon(Icons.description_rounded, color: Colors.blue),
                title: Text(t.$2),
                onTap: () {
                  Navigator.pop(ctx);
                  _recordUndo(_bodyCtrl.text);
                  setState(() {
                    _doc = t.$3();
                    _syncControllers();
                  });
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showPageSetupDialog() async {
    final headerCtrl = TextEditingController(text: _doc.headerText);
    final footerCtrl = TextEditingController(text: _doc.footerText);
    var landscape = _doc.isLandscape;
    var pageNums = _doc.showPageNumbers;
    var fontSize = _doc.fontSize;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Page Setup'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: headerCtrl,
                  decoration: const InputDecoration(labelText: 'Header Text'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: footerCtrl,
                  decoration: const InputDecoration(labelText: 'Footer Text'),
                ),
                SwitchListTile(
                  title: const Text('Landscape Orientation'),
                  value: landscape,
                  onChanged: (v) => setDlg(() => landscape = v),
                ),
                SwitchListTile(
                  title: const Text('Show Page Numbers'),
                  value: pageNums,
                  onChanged: (v) => setDlg(() => pageNums = v),
                ),
                Text('Font Size: ${fontSize.round()} pt'),
                Slider(
                  value: fontSize,
                  min: 9,
                  max: 20,
                  divisions: 11,
                  onChanged: (v) => setDlg(() => fontSize = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      setState(() {
        _doc.headerText = headerCtrl.text;
        _doc.footerText = footerCtrl.text;
        _doc.isLandscape = landscape;
        _doc.showPageNumbers = pageNums;
        _doc.fontSize = fontSize;
      });
    }
    headerCtrl.dispose();
    footerCtrl.dispose();
  }

  Future<void> _showFindReplace() async {
    final findCtrl = TextEditingController();
    final repCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Find & Replace'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: findCtrl,
              decoration: const InputDecoration(labelText: 'Find'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: repCtrl,
              decoration: const InputDecoration(labelText: 'Replace with'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Replace All'),
          ),
        ],
      ),
    );
    if (ok == true && findCtrl.text.isNotEmpty) {
      _recordUndo(_bodyCtrl.text);
      final updated = _bodyCtrl.text.replaceAll(findCtrl.text, repCtrl.text);
      setState(() {
        _bodyCtrl.text = updated;
        _doc.content = updated;
      });
    }
    findCtrl.dispose();
    repCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dirty = _bodyCtrl.text != _lastSavedText;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Word Editor'),
        actions: [
          IconButton(
            tooltip: 'Undo',
            icon: const Icon(Icons.undo_rounded),
            onPressed: _undoStack.isEmpty ? null : _undo,
          ),
          IconButton(
            tooltip: 'Redo',
            icon: const Icon(Icons.redo_rounded),
            onPressed: _redoStack.isEmpty ? null : _redo,
          ),
          IconButton(
            tooltip: _previewMode ? 'Edit Mode' : 'Preview Mode',
            icon: Icon(
              _previewMode ? Icons.edit_rounded : Icons.visibility_rounded,
            ),
            onPressed: () => setState(() => _previewMode = !_previewMode),
          ),
          IconButton(
            tooltip: 'Templates',
            icon: const Icon(Icons.dashboard_customize_rounded),
            onPressed: _showTemplatesSheet,
          ),
          PopupMenuButton<String>(
            onSelected: (v) async {
              switch (v) {
                case 'import':
                  await _importFromDevice();
                case 'find':
                  await _showFindReplace();
                case 'page':
                  await _showPageSetupDialog();
                case 'print':
                  await _printPreview();
                case 'docx':
                case 'pdf':
                case 'html':
                case 'md':
                case 'rtf':
                case 'txt':
                  await _export(v);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'import', child: Text('Open DOCX/MD/TXT/HTML')),
              PopupMenuItem(value: 'find', child: Text('Find & Replace')),
              PopupMenuItem(value: 'page', child: Text('Page Setup & Headers')),
              PopupMenuItem(value: 'print', child: Text('Print Preview')),
              PopupMenuDivider(),
              PopupMenuItem(value: 'docx', child: Text('Save as DOCX')),
              PopupMenuItem(value: 'pdf', child: Text('Export PDF')),
              PopupMenuItem(value: 'html', child: Text('Export HTML')),
              PopupMenuItem(value: 'md', child: Text('Export Markdown')),
              PopupMenuItem(value: 'rtf', child: Text('Export RTF')),
              PopupMenuItem(value: 'txt', child: Text('Export TXT')),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          if (_busy) const LinearProgressIndicator(),
          if (_doc.importWarnings.isNotEmpty)
            MaterialBanner(
              content: Text(
                _doc.importWarnings.join(' '),
                style: const TextStyle(fontSize: 12),
              ),
              actions: [
                TextButton(
                  onPressed: () => setState(() => _doc.importWarnings.clear()),
                  child: const Text('Dismiss'),
                ),
              ],
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
            child: TextField(
              controller: _titleCtrl,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
              decoration: const InputDecoration(
                labelText: 'Document Title',
                isDense: true,
              ),
              onChanged: (v) => _doc.title = v,
            ),
          ),
          // Rich formatting toolbar
          if (!_previewMode)
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  _toolBtn(Icons.format_bold_rounded, 'Bold', () => _wrapSelection('**', '**')),
                  _toolBtn(Icons.format_italic_rounded, 'Italic', () => _wrapSelection('*', '*')),
                  _toolBtn(Icons.format_underlined_rounded, 'Underline', () => _wrapSelection('__', '__')),
                  _toolBtn(Icons.strikethrough_s_rounded, 'Strike', () => _wrapSelection('~~', '~~')),
                  _toolBtn(Icons.title_rounded, 'H1', () => _insertLinePrefix('# ')),
                  _toolBtn(Icons.text_fields_rounded, 'H2', () => _insertLinePrefix('## ')),
                  _toolBtn(Icons.format_list_bulleted_rounded, 'Bullet', () => _insertLinePrefix('- ')),
                  _toolBtn(Icons.format_quote_rounded, 'Quote', () => _insertLinePrefix('> ')),
                  _toolBtn(Icons.insert_page_break_rounded, 'Page Break', () => _insertLinePrefix('---PAGEBREAK---\n')),
                ],
              ),
            ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
              child: _previewMode
                  ? Card(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(20),
                        child: _buildPreviewContent(),
                      ),
                    )
                  : TextField(
                      controller: _bodyCtrl,
                      maxLines: null,
                      expands: true,
                      textAlignVertical: TextAlignVertical.top,
                      style: TextStyle(fontSize: _doc.fontSize + 2, height: 1.5),
                      decoration: const InputDecoration(
                        hintText: 'Start typing or pick a template...',
                        alignLabelWithHint: true,
                      ),
                      onChanged: (v) {
                        setState(() => _doc.content = v);
                      },
                    ),
            ),
          ),
          // Status bar
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              color: Theme.of(context).cardTheme.color,
              child: Row(
                children: [
                  Text(
                    '${_doc.wordCount} words  •  ${_doc.charCount} chars',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  const Spacer(),
                  if (dirty)
                    const Text(
                      'Unsaved',
                      style: TextStyle(fontSize: 11.5, color: Colors.orange),
                    )
                  else
                    const Text(
                      'Saved',
                      style: TextStyle(fontSize: 11.5, color: Colors.green),
                    ),
                  const SizedBox(width: 10),
                  FilledButton.tonalIcon(
                    onPressed: _busy ? null : () => _export('pdf'),
                    icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
                    label: const Text('PDF'),
                  ),
                  const SizedBox(width: 6),
                  FilledButton.icon(
                    onPressed: _busy ? null : () => _export('docx'),
                    icon: const Icon(Icons.save_rounded, size: 16),
                    label: const Text('DOCX'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _toolBtn(IconData icon, String tip, VoidCallback onTap) => IconButton(
        tooltip: tip,
        icon: Icon(icon, size: 20),
        onPressed: onTap,
      );

  Widget _buildPreviewContent() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: _bodyCtrl.text.split('\n').map((line) {
        if (line.trim() == '---PAGEBREAK---') {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Row(
              children: [
                Expanded(child: Divider()),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: Text('PAGE BREAK', style: TextStyle(fontSize: 10)),
                ),
                Expanded(child: Divider()),
              ],
            ),
          );
        }
        if (line.startsWith('# ')) {
          return Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 6),
            child: Text(
              line.substring(2),
              style: Theme.of(context)
                  .textTheme
                  .headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
          );
        }
        if (line.startsWith('## ')) {
          return Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 4),
            child: Text(
              line.substring(3),
              style: Theme.of(context)
                  .textTheme
                  .titleLarge
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          );
        }
        if (line.startsWith('- ') || line.startsWith('* ')) {
          return Padding(
            padding: const EdgeInsets.only(left: 12, bottom: 3),
            child: Text('•  ${line.substring(2).replaceAll('**', '')}'),
          );
        }
        if (line.startsWith('> ')) {
          return Container(
            margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.only(left: 10),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  color: Theme.of(context).colorScheme.primary,
                  width: 3,
                ),
              ),
            ),
            child: Text(
              line.substring(2),
              style: const TextStyle(fontStyle: FontStyle.italic),
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(
            line.replaceAll('**', '').replaceAll('__', '').replaceAll('~~', ''),
            style: TextStyle(fontSize: _doc.fontSize + 1, height: 1.45),
          ),
        );
      }).toList(),
    );
  }
}
