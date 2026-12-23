import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import '../../../core/constants/office_fonts.dart';
import '../../../core/models/file_item.dart';
import '../../../core/processing/document_engine.dart';
import '../../../core/services/ad_service.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/font_picker_sheet.dart';
import '../../../core/widgets/labeled_tool_button.dart';
import '../../file_manager/controllers/file_manager_controller.dart';

/// Enhanced Word Document Editor supporting multiple fonts, 7 color
/// highlighters, text colors, paragraph alignment, line spacing, tables,
/// hyperlinks, checklists, numbered lists, dividers, date stamp, case
/// transforms, writing/duplicate check, detailed stats, live rich preview,
/// print preview, and DOCX/PDF/HTML/MD/RTF/TXT export.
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

  static const _textColors = [
    (name: 'Default', hex: null),
    (name: 'Navy', hex: 0xFF1E3A8A),
    (name: 'Indigo', hex: 0xFF3F51B5),
    (name: 'Crimson', hex: 0xFFB91C1C),
    (name: 'Forest', hex: 0xFF166534),
    (name: 'Purple', hex: 0xFF6D28D9),
    (name: 'Amber', hex: 0xFFB45309),
    (name: 'Slate', hex: 0xFF475569),
  ];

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

  void _wrapSelection(String prefix, String suffix, {String fallback = 'text'}) {
    final prev = _bodyCtrl.text;
    _recordUndo(prev);
    final sel = _bodyCtrl.selection;
    final start = sel.isValid ? sel.start : prev.length;
    final end = sel.isValid ? sel.end : prev.length;
    final selected = prev.substring(start, end);
    final body = selected.isEmpty ? fallback : selected;
    final next = prev.replaceRange(start, end, '$prefix$body$suffix');
    setState(() {
      _bodyCtrl.text = next;
      _bodyCtrl.selection = TextSelection.collapsed(
        offset: start + prefix.length + body.length + suffix.length,
      );
      _doc.content = next;
    });
  }

  void _insertLinePrefix(String prefix) {
    final prev = _bodyCtrl.text;
    _recordUndo(prev);
    final offset =
        _bodyCtrl.selection.isValid ? _bodyCtrl.selection.start : prev.length;
    final next = prev.replaceRange(offset, offset, '\n$prefix');
    setState(() {
      _bodyCtrl.text = next;
      _bodyCtrl.selection =
          TextSelection.collapsed(offset: offset + prefix.length + 1);
      _doc.content = next;
    });
  }

  void _transformSelectionOrDoc(String Function(String input) fn, String label) {
    final prev = _bodyCtrl.text;
    _recordUndo(prev);
    final sel = _bodyCtrl.selection;
    String next;
    if (sel.isValid && sel.start != sel.end) {
      next = prev.replaceRange(
        sel.start,
        sel.end,
        fn(prev.substring(sel.start, sel.end)),
      );
    } else {
      next = fn(prev);
    }
    setState(() {
      _bodyCtrl.text = next;
      _doc.content = next;
    });
    Get.snackbar('Text Tool', label);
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
        content: DocumentEngine.importHtml(
          utf8.decode(bytes, allowMalformed: true),
        ),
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
    _doc.title =
        _titleCtrl.text.trim().isEmpty ? 'Document' : _titleCtrl.text.trim();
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

    if (!mounted) return;
    final allowed = await AdService.confirmAndRunRewarded(
      context,
      actionLabel: 'Save ${fmt.toUpperCase()} Document',
    );
    if (!allowed || !mounted) return;

    setState(() => _busy = true);
    try {
      final base = Formatters.sanitizeFilename(_doc.title);
      Uint8List bytes;
      switch (fmt) {
        case 'docx':
          bytes = DocumentEngine.exportDocx(_doc);
        case 'pdf':
          final fontBytes = await OfficeFonts.loadFontBytes(_doc.fontFamily);
          bytes = await DocumentEngine.exportPdf(
            _doc,
            customFontBytes: fontBytes,
          );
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
    final allowed = await AdService.confirmAndRunRewarded(
      context,
      actionLabel: 'Print Document',
    );
    if (!allowed || !mounted) return;
    _doc.title = _titleCtrl.text.trim();
    _doc.content = _bodyCtrl.text;
    final fontBytes = await OfficeFonts.loadFontBytes(_doc.fontFamily);
    final bytes = await DocumentEngine.exportPdf(
      _doc,
      customFontBytes: fontBytes,
    );
    await Printing.layoutPdf(
      name: '${_doc.title}.pdf',
      onLayout: (_) async => bytes,
    );
  }

  void _showHighlighterPicker() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Highlight Markers',
                style: Theme.of(ctx)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              const Text(
                'Select text first, then tap a marker color. Highlights export to Preview, HTML, DOCX & PDF.',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: OfficeDocument.highlightPresets.map((preset) {
                  return InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () {
                      Navigator.pop(ctx);
                      _wrapSelection(
                        '==${preset.tag}:',
                        '==',
                        fallback: 'highlighted',
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: Color(preset.colorHex),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.black12),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.highlight_rounded,
                            size: 16,
                            color: Colors.black87,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            preset.name,
                            style: const TextStyle(
                              color: Colors.black87,
                              fontWeight: FontWeight.w700,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showTextColorPicker() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Document Text Color',
                style: Theme.of(ctx)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: _textColors.map((c) {
                  final selected = _doc.textColorHex == c.hex;
                  return ChoiceChip(
                    avatar: CircleAvatar(
                      radius: 8,
                      backgroundColor:
                          c.hex != null ? Color(c.hex!) : Colors.black87,
                    ),
                    label: Text(c.name),
                    selected: selected,
                    onSelected: (_) {
                      setState(() => _doc.textColorHex = c.hex);
                      Navigator.pop(ctx);
                    },
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showInsertTableDialog() async {
    var rows = 3;
    var cols = 3;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Insert Table'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Rows: $rows'),
              Slider(
                value: rows.toDouble(),
                min: 2,
                max: 8,
                divisions: 6,
                onChanged: (v) => setDlg(() => rows = v.round()),
              ),
              Text('Columns: $cols'),
              Slider(
                value: cols.toDouble(),
                min: 2,
                max: 6,
                divisions: 4,
                onChanged: (v) => setDlg(() => cols = v.round()),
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
              child: const Text('Insert'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      final header = '| ${List.generate(cols, (c) => 'Col ${c + 1}').join(' | ')} |';
      final sep = '| ${List.generate(cols, (_) => '---').join(' | ')} |';
      final body = List.generate(
        rows - 1,
        (r) => '| ${List.generate(cols, (c) => 'R${r + 1}C${c + 1}').join(' | ')} |',
      ).join('\n');
      _insertLinePrefix('$header\n$sep\n$body\n');
    }
  }

  Future<void> _showInsertLinkDialog() async {
    final labelCtrl = TextEditingController();
    final urlCtrl = TextEditingController(text: 'https://');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Insert Hyperlink'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: labelCtrl,
              decoration: const InputDecoration(labelText: 'Link Text'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: urlCtrl,
              decoration: const InputDecoration(labelText: 'URL'),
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
            child: const Text('Insert'),
          ),
        ],
      ),
    );
    if (ok == true && urlCtrl.text.trim().isNotEmpty) {
      final label =
          labelCtrl.text.trim().isEmpty ? urlCtrl.text.trim() : labelCtrl.text.trim();
      _wrapSelection('[', '](${urlCtrl.text.trim()})', fallback: label);
    }
    labelCtrl.dispose();
    urlCtrl.dispose();
  }

  void _showStatsDialog() {
    _doc.content = _bodyCtrl.text;
    final issues = _doc.findWritingIssues();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Document Stats & Quick Check'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _statRow('Words', '${_doc.wordCount}'),
              _statRow('Characters', '${_doc.charCount}'),
              _statRow('Chars (no spaces)', '${_doc.charsNoSpaces}'),
              _statRow('Sentences', '${_doc.sentenceCount}'),
              _statRow('Paragraphs', '${_doc.paragraphCount}'),
              _statRow('Reading Time', '~${_doc.readingMinutes} min'),
              const Divider(height: 20),
              Text(
                issues.isEmpty
                    ? 'No repeated words or extra spaces detected.'
                    : 'Writing Checks (${issues.length}):',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: issues.isEmpty ? Colors.green : Colors.orange,
                ),
              ),
              ...issues.map(
                (i) => Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('• $i', style: const TextStyle(fontSize: 12)),
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (issues.isNotEmpty)
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                _transformSelectionOrDoc(
                  (s) => s.replaceAll(RegExp(r'[^\S\r\n]{2,}'), ' '),
                  'Removed extra spaces',
                );
              },
              child: const Text('Fix Spaces'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _statRow(String label, String val) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label),
            Text(val, style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
      );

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
    var lineSpacing = _doc.lineSpacing;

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
                  max: 26,
                  divisions: 17,
                  onChanged: (v) => setDlg(() => fontSize = v),
                ),
                Text('Line Spacing: ${lineSpacing.toStringAsFixed(2)}×'),
                Slider(
                  value: lineSpacing,
                  min: 1.0,
                  max: 2.2,
                  divisions: 6,
                  onChanged: (v) => setDlg(() => lineSpacing = v),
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
        _doc.lineSpacing = lineSpacing;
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
    final fontInfo = OfficeDocument.fontPresetByLabel(_doc.fontFamily);
    final align = switch (_doc.alignment) {
      DocAlign.center => TextAlign.center,
      DocAlign.right => TextAlign.right,
      DocAlign.justify => TextAlign.justify,
      DocAlign.left => TextAlign.left,
    };

    return Scaffold(
      appBar: AppBar(
        title: const Text('Word Editor'),
        actions: [
          LabeledToolButton(
            icon: Icons.undo_rounded,
            label: 'Undo',
            onPressed: _undoStack.isEmpty ? null : _undo,
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
          ),
          LabeledToolButton(
            icon: Icons.redo_rounded,
            label: 'Redo',
            onPressed: _redoStack.isEmpty ? null : _redo,
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
          ),
          LabeledToolButton(
            icon: _previewMode ? Icons.edit_rounded : Icons.visibility_rounded,
            label: _previewMode ? 'Edit' : 'Preview',
            isSelected: _previewMode,
            onPressed: () => setState(() => _previewMode = !_previewMode),
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
          ),
          LabeledToolButton(
            icon: Icons.analytics_outlined,
            label: 'Stats',
            onPressed: _showStatsDialog,
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
          ),
          LabeledToolButton(
            icon: Icons.dashboard_customize_rounded,
            label: 'Templates',
            onPressed: _showTemplatesSheet,
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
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
                case 'upper':
                  _transformSelectionOrDoc((s) => s.toUpperCase(), 'Converted to UPPERCASE');
                case 'lower':
                  _transformSelectionOrDoc((s) => s.toLowerCase(), 'Converted to lowercase');
                case 'title':
                  _transformSelectionOrDoc(
                    (s) => s
                        .split(' ')
                        .map((w) => w.isEmpty
                            ? w
                            : '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}')
                        .join(' '),
                    'Converted to Title Case',
                  );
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
              PopupMenuItem(value: 'page', child: Text('Page Setup & Spacing')),
              PopupMenuItem(value: 'print', child: Text('Print Preview')),
              PopupMenuDivider(),
              PopupMenuItem(value: 'upper', child: Text('Transform UPPERCASE')),
              PopupMenuItem(value: 'lower', child: Text('Transform lowercase')),
              PopupMenuItem(value: 'title', child: Text('Transform Title Case')),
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

          // Row 1: Font family, Font size, Text color, Alignment
          SizedBox(
            height: 50,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () async {
                    final picked = await FontPickerSheet.show(
                      context,
                      selectedFont: _doc.fontFamily,
                      title: 'Document Font (${OfficeFonts.all.length} fonts)',
                    );
                    if (picked != null) {
                      setState(() => _doc.fontFamily = picked);
                    }
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Theme.of(context).cardTheme.color,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: Theme.of(context).colorScheme.outlineVariant,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.font_download_outlined, size: 16),
                        const SizedBox(width: 5),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 118),
                          child: Text(
                            _doc.fontFamily,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: fontInfo.flutterFamily,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const Icon(Icons.arrow_drop_down_rounded, size: 18),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    color: Theme.of(context).cardTheme.color,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<double>(
                      value: [10.0, 12.0, 14.0, 16.0, 18.0, 20.0, 24.0]
                              .contains(_doc.fontSize)
                          ? _doc.fontSize
                          : 12.0,
                      isDense: true,
                      items: [10.0, 12.0, 14.0, 16.0, 18.0, 20.0, 24.0]
                          .map(
                            (s) => DropdownMenuItem(
                              value: s,
                              child: Text(
                                '${s.toInt()}pt',
                                style: const TextStyle(fontSize: 12.5),
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _doc.fontSize = v);
                      },
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                LabeledToolButton(
                  icon: Icons.format_color_text_rounded,
                  label: 'Color',
                  iconColor: _doc.textColorHex != null
                      ? Color(_doc.textColorHex!)
                      : null,
                  onPressed: _showTextColorPicker,
                ),
                const VerticalDivider(width: 8),
                ...DocAlign.values.map(
                  (a) => LabeledToolButton(
                    icon: switch (a) {
                      DocAlign.left => Icons.format_align_left_rounded,
                      DocAlign.center => Icons.format_align_center_rounded,
                      DocAlign.right => Icons.format_align_right_rounded,
                      DocAlign.justify => Icons.format_align_justify_rounded,
                    },
                    label: a.label,
                    isSelected: _doc.alignment == a,
                    iconSize: 18,
                    onPressed: () => setState(() => _doc.alignment = a),
                  ),
                ),
              ],
            ),
          ),

          // Row 2: Rich formatting, Highlighters, Insert tools (all clearly labeled)
          if (!_previewMode)
            SizedBox(
              height: 50,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                children: [
                  _toolBtn(Icons.format_bold_rounded, 'Bold', () => _wrapSelection('**', '**')),
                  _toolBtn(Icons.format_italic_rounded, 'Italic', () => _wrapSelection('*', '*')),
                  _toolBtn(Icons.format_underlined_rounded, 'Underline', () => _wrapSelection('__', '__')),
                  _toolBtn(Icons.strikethrough_s_rounded, 'Strike', () => _wrapSelection('~~', '~~')),
                  LabeledToolButton(
                    icon: Icons.highlight_rounded,
                    label: 'Highlight',
                    iconColor: const Color(0xFFCA8A04),
                    onPressed: _showHighlighterPicker,
                  ),
                  // Quick inline highlight swatches
                  ...OfficeDocument.highlightPresets.take(4).map(
                        (h) => Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 13),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => _wrapSelection(
                              '==${h.tag}:',
                              '==',
                              fallback: 'highlight',
                            ),
                            child: Tooltip(
                              message: 'Highlight ${h.name}',
                              child: Container(
                                width: 20,
                                height: 20,
                                decoration: BoxDecoration(
                                  color: Color(h.colorHex),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: Colors.black26, width: 0.7),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  const VerticalDivider(width: 10),
                  _toolBtn(Icons.title_rounded, 'H1 Title', () => _insertLinePrefix('# ')),
                  _toolBtn(Icons.text_fields_rounded, 'H2 Sub', () => _insertLinePrefix('## ')),
                  _toolBtn(Icons.format_list_bulleted_rounded, 'Bullets', () => _insertLinePrefix('- ')),
                  _toolBtn(Icons.format_list_numbered_rounded, 'Numbers', () => _insertLinePrefix('1. ')),
                  _toolBtn(Icons.check_box_outlined, 'Checklist', () => _insertLinePrefix('- [ ] ')),
                  _toolBtn(Icons.format_quote_rounded, 'Quote', () => _insertLinePrefix('> ')),
                  _toolBtn(Icons.table_chart_outlined, 'Table', _showInsertTableDialog),
                  _toolBtn(Icons.link_rounded, 'Link', _showInsertLinkDialog),
                  _toolBtn(Icons.calendar_today_rounded, 'Date', () {
                    final stamp = DateFormat('dd MMM yyyy, HH:mm').format(DateTime.now());
                    _wrapSelection('', '', fallback: stamp);
                  }),
                  _toolBtn(Icons.horizontal_rule_rounded, 'Divider', () => _insertLinePrefix('---\n')),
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
                        padding: const EdgeInsets.all(22),
                        child: _buildRichPreviewContent(fontInfo, align),
                      ),
                    )
                  : TextField(
                      controller: _bodyCtrl,
                      maxLines: null,
                      expands: true,
                      textAlign: align,
                      textAlignVertical: TextAlignVertical.top,
                      style: TextStyle(
                        fontFamily: fontInfo.flutterFamily,
                        fontSize: _doc.fontSize + 2,
                        height: _doc.lineSpacing,
                        color: _doc.textColorHex != null
                            ? Color(_doc.textColorHex!)
                            : null,
                      ),
                      decoration: const InputDecoration(
                        hintText: 'Start typing, highlight text, insert tables, or pick a template...',
                        alignLabelWithHint: true,
                      ),
                      onChanged: (v) => setState(() => _doc.content = v),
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
                    '${_doc.wordCount} words • ${_doc.charCount} chars • ~${_doc.readingMinutes}m read',
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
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

  Widget _toolBtn(IconData icon, String label, VoidCallback onTap) =>
      LabeledToolButton(
        icon: icon,
        label: label,
        iconSize: 18,
        onPressed: onTap,
      );

  Widget _buildRichPreviewContent(OfficeFontPreset fontInfo, TextAlign align) {
    final baseStyle = TextStyle(
      fontFamily: fontInfo.flutterFamily,
      fontSize: _doc.fontSize + 1.5,
      height: _doc.lineSpacing,
      color: _doc.textColorHex != null
          ? Color(_doc.textColorHex!)
          : Theme.of(context).colorScheme.onSurface,
    );
    final lines = _bodyCtrl.text.split('\n');
    final widgets = <Widget>[];

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (line.trim() == '---PAGEBREAK---') {
        widgets.add(
          const Padding(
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
          ),
        );
      } else if (line.trim() == '---') {
        widgets.add(const Divider(height: 22));
      } else if (line.trim().startsWith('|') && line.trim().endsWith('|')) {
        final rows = <TableRow>[];
        var rIdx = 0;
        while (i < lines.length && lines[i].trim().startsWith('|')) {
          final rawRow = lines[i].trim();
          i++;
          if (RegExp(r'^\|[\s\-:|]+\|$').hasMatch(rawRow)) continue;
          final cells = rawRow
              .substring(1, rawRow.length - 1)
              .split('|')
              .map((c) => c.trim())
              .toList();
          rows.add(
            TableRow(
              decoration: rIdx == 0
                  ? BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .primaryContainer
                          .withValues(alpha: 0.55),
                    )
                  : null,
              children: cells
                  .map(
                    (c) => Padding(
                      padding: const EdgeInsets.all(8),
                      child: _richInlineText(
                        c,
                        baseStyle.copyWith(
                          fontWeight:
                              rIdx == 0 ? FontWeight.w700 : FontWeight.w400,
                        ),
                        TextAlign.left,
                      ),
                    ),
                  )
                  .toList(),
            ),
          );
          rIdx++;
        }
        i--;
        widgets.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Table(
              border: TableBorder.all(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
              children: rows,
            ),
          ),
        );
      } else if (line.startsWith('# ')) {
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 6),
            child: _richInlineText(
              line.substring(2),
              baseStyle.copyWith(
                fontSize: _doc.fontSize + 10,
                fontWeight: FontWeight.w800,
              ),
              align,
            ),
          ),
        );
      } else if (line.startsWith('## ')) {
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 4),
            child: _richInlineText(
              line.substring(3),
              baseStyle.copyWith(
                fontSize: _doc.fontSize + 5,
                fontWeight: FontWeight.w700,
              ),
              align,
            ),
          ),
        );
      } else if (line.startsWith('- [ ] ') || line.startsWith('- [x] ')) {
        final done = line.startsWith('- [x] ');
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(left: 8, bottom: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  done
                      ? Icons.check_box_rounded
                      : Icons.check_box_outline_blank_rounded,
                  size: 18,
                  color: done ? Colors.green : null,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _richInlineText(
                    line.substring(6),
                    baseStyle.copyWith(
                      decoration: done ? TextDecoration.lineThrough : null,
                    ),
                    TextAlign.left,
                  ),
                ),
              ],
            ),
          ),
        );
      } else if (line.startsWith('- ') || line.startsWith('* ')) {
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(left: 12, bottom: 3),
            child: _richInlineText('•  ${line.substring(2)}', baseStyle, align),
          ),
        );
      } else if (line.startsWith('> ')) {
        widgets.add(
          Container(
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
            child: _richInlineText(
              line.substring(2),
              baseStyle.copyWith(fontStyle: FontStyle.italic),
              align,
            ),
          ),
        );
      } else {
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: _richInlineText(line, baseStyle, align),
          ),
        );
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: widgets,
    );
  }

  Widget _richInlineText(String text, TextStyle base, TextAlign align) {
    final spans = <InlineSpan>[];
    final pattern = RegExp(
      r'==([a-zA-Z]+):(.+?)==|==(.+?)==|\*\*(.+?)\*\*|\*(.+?)\*|__(.+?)__|~~(.+?)~~|\[([^\]]+)\]\(([^)]+)\)',
    );
    var idx = 0;
    for (final m in pattern.allMatches(text)) {
      if (m.start > idx) {
        spans.add(TextSpan(text: text.substring(idx, m.start), style: base));
      }
      if (m.group(1) != null && m.group(2) != null) {
        spans.add(
          TextSpan(
            text: m.group(2),
            style: base.copyWith(
              backgroundColor: Color(OfficeDocument.highlightHexForTag(m.group(1)!)),
              color: Colors.black87,
            ),
          ),
        );
      } else if (m.group(3) != null) {
        spans.add(
          TextSpan(
            text: m.group(3),
            style: base.copyWith(
              backgroundColor: const Color(0xFFFEF08A),
              color: Colors.black87,
            ),
          ),
        );
      } else if (m.group(4) != null) {
        spans.add(
          TextSpan(
            text: m.group(4),
            style: base.copyWith(fontWeight: FontWeight.w800),
          ),
        );
      } else if (m.group(5) != null) {
        spans.add(
          TextSpan(
            text: m.group(5),
            style: base.copyWith(fontStyle: FontStyle.italic),
          ),
        );
      } else if (m.group(6) != null) {
        spans.add(
          TextSpan(
            text: m.group(6),
            style: base.copyWith(decoration: TextDecoration.underline),
          ),
        );
      } else if (m.group(7) != null) {
        spans.add(
          TextSpan(
            text: m.group(7),
            style: base.copyWith(decoration: TextDecoration.lineThrough),
          ),
        );
      } else if (m.group(8) != null) {
        spans.add(
          TextSpan(
            text: m.group(8),
            style: base.copyWith(
              color: Colors.blue,
              decoration: TextDecoration.underline,
            ),
          ),
        );
      }
      idx = m.end;
    }
    if (idx < text.length) {
      spans.add(TextSpan(text: text.substring(idx), style: base));
    }
    return Text.rich(TextSpan(children: spans), textAlign: align);
  }
}
