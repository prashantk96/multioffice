import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/models/file_item.dart';
import '../../../core/processing/spreadsheet_engine.dart';
import '../../../core/utils/formatters.dart';
import '../../file_manager/controllers/file_manager_controller.dart';

/// Excel-style Spreadsheet Editor backed by [FormulaEngine] with multi-sheet
/// support, formula bar, formatting, undo/redo, find & replace, 7 templates,
/// CSV/TSV/XLSX import & export, and PDF export.
class SpreadsheetEditorView extends StatefulWidget {
  const SpreadsheetEditorView({super.key});

  @override
  State<SpreadsheetEditorView> createState() => _SpreadsheetEditorViewState();
}

class _SpreadsheetEditorViewState extends State<SpreadsheetEditorView> {
  final _filesCtrl = Get.find<FileManagerController>();
  late WorkbookData _workbook;
  late FormulaEngine _engine;
  int _sheetIndex = 0;
  int _selRow = 0;
  int _selCol = 0;
  final _formulaCtrl = TextEditingController();

  final List<WorkbookData> _undoStack = [];
  final List<WorkbookData> _redoStack = [];
  bool _busy = false;

  SheetData get _sheet => _workbook.sheets[_sheetIndex];

  @override
  void initState() {
    super.initState();
    _workbook = SpreadsheetIO.templates.first.$3(); // Default: Monthly Budget
    _engine = FormulaEngine(_workbook);
    _syncFormulaBar();

    final args = Get.arguments;
    if (args is Map && args['file'] is FileItem) {
      _openWorkspaceFile(args['file'] as FileItem);
    }
  }

  @override
  void dispose() {
    _formulaCtrl.dispose();
    super.dispose();
  }

  void _pushUndo() {
    _undoStack.add(_workbook.deepCopy());
    if (_undoStack.length > 30) _undoStack.removeAt(0);
    _redoStack.clear();
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    _redoStack.add(_workbook.deepCopy());
    setState(() {
      _workbook = _undoStack.removeLast();
      _engine = FormulaEngine(_workbook);
      _sheetIndex = _sheetIndex.clamp(0, _workbook.sheets.length - 1);
      _syncFormulaBar();
    });
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    _undoStack.add(_workbook.deepCopy());
    setState(() {
      _workbook = _redoStack.removeLast();
      _engine = FormulaEngine(_workbook);
      _sheetIndex = _sheetIndex.clamp(0, _workbook.sheets.length - 1);
      _syncFormulaBar();
    });
  }

  void _syncFormulaBar() {
    _formulaCtrl.text = _sheet.getCell(_selRow, _selCol).raw;
  }

  void _selectCell(int r, int c) {
    setState(() {
      _selRow = r;
      _selCol = c;
      _syncFormulaBar();
    });
  }

  void _commitFormulaBar() {
    _pushUndo();
    setState(() {
      _sheet.setRaw(_selRow, _selCol, _formulaCtrl.text);
      _engine.invalidate();
    });
  }

  void _updateCellStyle(CellStyleData Function(CellStyleData s) updater) {
    _pushUndo();
    setState(() {
      final cur = _sheet.getCell(_selRow, _selCol).style;
      _sheet.setStyle(_selRow, _selCol, updater(cur));
    });
  }

  void _insertRow() {
    _pushUndo();
    setState(() {
      final shifted = <String, CellData>{};
      for (final entry in _sheet.cells.entries) {
        final parts = entry.key.split(',');
        final r = int.parse(parts[0]);
        final c = int.parse(parts[1]);
        shifted[SheetData.key(r >= _selRow ? r + 1 : r, c)] = entry.value;
      }
      _sheet.cells
        ..clear()
        ..addAll(shifted);
      _sheet.rows += 1;
      _engine.invalidate();
    });
  }

  void _addSheet() {
    _pushUndo();
    setState(() {
      final nextNum = _workbook.sheets.length + 1;
      _workbook.sheets.add(SheetData(name: 'Sheet$nextNum'));
      _sheetIndex = _workbook.sheets.length - 1;
      _selRow = 0;
      _selCol = 0;
      _engine.invalidate();
      _syncFormulaBar();
    });
  }

  Future<void> _renameSheet() async {
    final tc = TextEditingController(text: _sheet.name);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename Sheet'),
        content: TextField(controller: tc, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, tc.text.trim()),
            child: const Text('Rename'),
          ),
        ],
      ),
    );
    tc.dispose();
    if (name != null && name.isNotEmpty) {
      _pushUndo();
      setState(() {
        _sheet.name = name;
        _engine.invalidate();
      });
    }
  }

  void _deleteCurrentSheet() {
    if (_workbook.sheets.length <= 1) {
      Get.snackbar('Cannot Delete', 'A workbook must have at least one sheet.');
      return;
    }
    _pushUndo();
    setState(() {
      _workbook.sheets.removeAt(_sheetIndex);
      _sheetIndex = _sheetIndex.clamp(0, _workbook.sheets.length - 1);
      _engine.invalidate();
      _syncFormulaBar();
    });
  }

  Future<void> _openWorkspaceFile(FileItem item) async {
    try {
      final bytes = await _filesCtrl.readFileBytes(item);
      _loadBytes(item.name, bytes);
    } catch (e) {
      Get.snackbar('Open Failed', e.toString());
    }
  }

  void _loadBytes(String name, Uint8List bytes) {
    final lower = name.toLowerCase();
    if (lower.endsWith('.xlsx')) {
      _workbook = SpreadsheetIO.importXlsx(bytes, title: name.split('.').first);
    } else {
      final delim = lower.endsWith('.tsv') ? '\t' : ',';
      final raw = utf8.decode(bytes, allowMalformed: true);
      final sheet = SpreadsheetIO.importDelimited(raw, delimiter: delim);
      _workbook = WorkbookData(title: name.split('.').first, sheets: [sheet]);
    }
    _engine = FormulaEngine(_workbook);
    setState(() {
      _sheetIndex = 0;
      _selRow = 0;
      _selCol = 0;
      _syncFormulaBar();
    });
  }

  Future<void> _importFile() async {
    final pf = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['xlsx', 'csv', 'tsv'],
      dialogTitle: 'Import Spreadsheet',
    );
    if (pf == null) return;
    try {
      _loadBytes(pf.name, await pf.readAsBytes());
    } catch (e) {
      Get.snackbar('Import Failed', e.toString());
    }
  }

  Future<void> _export(String format) async {
    setState(() => _busy = true);
    try {
      final base = Formatters.sanitizeFilename(_workbook.title);
      Uint8List bytes;
      String filename;
      if (format == 'xlsx') {
        bytes = SpreadsheetIO.exportXlsx(_workbook);
        filename = '$base.xlsx';
      } else if (format == 'csv' || format == 'tsv') {
        final delim = format == 'tsv' ? '\t' : ',';
        final text = SpreadsheetIO.exportDelimited(
          _sheet,
          _engine,
          delimiter: delim,
        );
        bytes = Uint8List.fromList(utf8.encode(text));
        filename = '${base}_${_sheet.name}.$format';
      } else {
        bytes = await SpreadsheetIO.exportPdf(_sheet, _engine);
        filename = '${base}_${_sheet.name}.pdf';
      }
      final saved = await _filesCtrl.saveGeneratedFile(
        bytes: bytes,
        filename: filename,
        folder: 'Spreadsheets',
        tags: ['spreadsheet', format],
      );
      Get.snackbar(
        'Exported',
        '${saved.name} (${Formatters.fileSize(saved.sizeBytes)})',
      );
    } catch (e) {
      Get.snackbar('Export Failed', e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
                'Spreadsheet Templates',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            ...SpreadsheetIO.templates.map(
              (t) => ListTile(
                leading: const Icon(Icons.table_chart_rounded, color: Colors.green),
                title: Text(t.$2),
                onTap: () {
                  Navigator.pop(ctx);
                  _pushUndo();
                  setState(() {
                    _workbook = t.$3();
                    _engine = FormulaEngine(_workbook);
                    _sheetIndex = 0;
                    _selRow = 0;
                    _selCol = 0;
                    _syncFormulaBar();
                  });
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showFindReplaceDialog() async {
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
              decoration: const InputDecoration(labelText: 'Find text'),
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
      _pushUndo();
      var count = 0;
      setState(() {
        final keys = _sheet.cells.keys.toList();
        for (final k in keys) {
          final cell = _sheet.cells[k]!;
          if (cell.raw.contains(findCtrl.text)) {
            _sheet.cells[k] = cell.copyWith(
              raw: cell.raw.replaceAll(findCtrl.text, repCtrl.text),
            );
            count++;
          }
        }
        _engine.invalidate();
        _syncFormulaBar();
      });
      Get.snackbar('Find & Replace', 'Replaced in $count cell(s).');
    }
    findCtrl.dispose();
    repCtrl.dispose();
  }

  void _showFormulaHelp() {
    const fns = [
      'SUM', 'AVERAGE', 'MIN', 'MAX', 'COUNT', 'COUNTA',
      'COUNTIF', 'COUNTIFS', 'SUMIF', 'SUMIFS',
      'IF', 'IFERROR', 'AND', 'OR', 'ROUND', 'ABS', 'SQRT', 'PMT',
      'VLOOKUP', 'HLOOKUP', 'XLOOKUP',
      'CONCAT', 'LEFT', 'RIGHT', 'MID', 'LEN', 'TRIM',
      'TODAY', 'NOW', 'DATE',
    ];
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Supported Formulas'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Supports ranges (A1:B10), cross-sheet refs (Sales!D5), operators (+ - * / ^ &), and circular reference detection (#CYCLE!).',
                style: TextStyle(fontSize: 12.5),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: fns
                    .map(
                      (f) => ActionChip(
                        label: Text(f, style: const TextStyle(fontSize: 11.5)),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _formulaCtrl.text = '=$f(';
                        },
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selStyle = _sheet.getCell(_selRow, _selCol).style;
    final refLabel = SheetData.cellRef(_selRow, _selCol);
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(_workbook.title, overflow: TextOverflow.ellipsis),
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
            tooltip: 'Templates',
            icon: const Icon(Icons.dashboard_customize_rounded),
            onPressed: _showTemplatesSheet,
          ),
          PopupMenuButton<String>(
            onSelected: (v) async {
              switch (v) {
                case 'import':
                  await _importFile();
                case 'find':
                  await _showFindReplaceDialog();
                case 'insert_row':
                  _insertRow();
                case 'fns':
                  _showFormulaHelp();
                case 'xlsx':
                case 'csv':
                case 'tsv':
                case 'pdf':
                  await _export(v);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'import', child: Text('Import XLSX/CSV/TSV')),
              PopupMenuItem(value: 'find', child: Text('Find & Replace')),
              PopupMenuItem(value: 'insert_row', child: Text('Insert Row Above')),
              PopupMenuItem(value: 'fns', child: Text('Formula Reference')),
              PopupMenuDivider(),
              PopupMenuItem(value: 'xlsx', child: Text('Export XLSX')),
              PopupMenuItem(value: 'csv', child: Text('Export CSV')),
              PopupMenuItem(value: 'tsv', child: Text('Export TSV')),
              PopupMenuItem(value: 'pdf', child: Text('Export PDF')),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          if (_busy) const LinearProgressIndicator(),
          // Formula bar
          Container(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
            color: Theme.of(context).cardTheme.color,
            child: Row(
              children: [
                Container(
                  width: 54,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    refLabel,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: scheme.onPrimaryContainer,
                      fontSize: 12.5,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Functions',
                  visualDensity: VisualDensity.compact,
                  onPressed: _showFormulaHelp,
                  icon: const Icon(Icons.functions_rounded, size: 20),
                ),
                Expanded(
                  child: TextField(
                    controller: _formulaCtrl,
                    decoration: const InputDecoration(
                      hintText: 'Value or =SUM(A1:A5)',
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 9,
                      ),
                    ),
                    onSubmitted: (_) => _commitFormulaBar(),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton.filledTonal(
                  tooltip: 'Apply cell value',
                  onPressed: _commitFormulaBar,
                  icon: const Icon(Icons.check_rounded, size: 18),
                ),
              ],
            ),
          ),

          // Formatting toolbar
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              children: [
                IconButton(
                  tooltip: 'Bold',
                  isSelected: selStyle.bold,
                  icon: const Icon(Icons.format_bold_rounded, size: 20),
                  onPressed: () =>
                      _updateCellStyle((s) => s.copyWith(bold: !s.bold)),
                ),
                IconButton(
                  tooltip: 'Italic',
                  isSelected: selStyle.italic,
                  icon: const Icon(Icons.format_italic_rounded, size: 20),
                  onPressed: () =>
                      _updateCellStyle((s) => s.copyWith(italic: !s.italic)),
                ),
                IconButton(
                  tooltip: 'Border',
                  isSelected: selStyle.hasBorder,
                  icon: const Icon(Icons.border_all_rounded, size: 19),
                  onPressed: () => _updateCellStyle(
                    (s) => s.copyWith(hasBorder: !s.hasBorder),
                  ),
                ),
                const VerticalDivider(width: 12),
                ...CellFormatType.values.map(
                  (fmt) => Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(
                        fmt.name == 'percentage' ? '%' : fmt.label.split(' ').first,
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      selected: selStyle.format == fmt,
                      onSelected: (_) =>
                          _updateCellStyle((s) => s.copyWith(format: fmt)),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Spreadsheet grid
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.vertical,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Column headers
                    Row(
                      children: [
                        Container(
                          width: 44,
                          height: 30,
                          color: scheme.surfaceContainerHighest,
                          alignment: Alignment.center,
                        ),
                        ...List.generate(_sheet.cols, (c) {
                          final activeCol = c == _selCol;
                          return Container(
                            width: _sheet.colWidths[c] ?? 108,
                            height: 30,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: activeCol
                                  ? scheme.primaryContainer
                                  : scheme.surfaceContainerHighest,
                              border: Border.all(
                                color: scheme.outlineVariant,
                                width: 0.5,
                              ),
                            ),
                            child: Text(
                              SheetData.colLabel(c),
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                                color: activeCol
                                    ? scheme.onPrimaryContainer
                                    : scheme.onSurfaceVariant,
                              ),
                            ),
                          );
                        }),
                      ],
                    ),
                    // Data rows
                    ...List.generate(_sheet.rows, (r) {
                      final activeRow = r == _selRow;
                      return Row(
                        children: [
                          Container(
                            width: 44,
                            height: 34,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: activeRow
                                  ? scheme.primaryContainer
                                  : scheme.surfaceContainerHighest,
                              border: Border.all(
                                color: scheme.outlineVariant,
                                width: 0.5,
                              ),
                            ),
                            child: Text(
                              '${r + 1}',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 11.5,
                                color: activeRow
                                    ? scheme.onPrimaryContainer
                                    : scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          ...List.generate(_sheet.cols, (c) {
                            final isSelected = r == _selRow && c == _selCol;
                            final cell = _sheet.getCell(r, c);
                            final eval = _engine.evaluate(_sheet, r, c);
                            final display = _engine.formatValue(eval, cell.style);
                            final isErr = eval is FormulaError;
                            final isNum = eval is num;

                            return InkWell(
                              onTap: () => _selectCell(r, c),
                              child: Container(
                                width: _sheet.colWidths[c] ?? 108,
                                height: 34,
                                padding: const EdgeInsets.symmetric(horizontal: 6),
                                alignment: isNum
                                    ? Alignment.centerRight
                                    : Alignment.centerLeft,
                                decoration: BoxDecoration(
                                  color: cell.style.bgColorHex != null
                                      ? Color(cell.style.bgColorHex!)
                                      : null,
                                  border: Border.all(
                                    color: isSelected
                                        ? scheme.primary
                                        : cell.style.hasBorder
                                            ? scheme.onSurface
                                            : scheme.outlineVariant,
                                    width: isSelected ? 2 : 0.5,
                                  ),
                                ),
                                child: Text(
                                  display,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: cell.style.bold
                                        ? FontWeight.w700
                                        : FontWeight.w400,
                                    fontStyle: cell.style.italic
                                        ? FontStyle.italic
                                        : FontStyle.normal,
                                    color: isErr
                                        ? Colors.red
                                        : cell.style.bgColorHex != null
                                            ? Colors.black87
                                            : null,
                                  ),
                                ),
                              ),
                            );
                          }),
                        ],
                      );
                    }),
                  ],
                ),
              ),
            ),
          ),

          // Sheet tab bar
          SafeArea(
            top: false,
            child: Container(
              height: 44,
              color: Theme.of(context).cardTheme.color,
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Add Sheet',
                    icon: const Icon(Icons.add_rounded, size: 20),
                    onPressed: _addSheet,
                  ),
                  Expanded(
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      itemCount: _workbook.sheets.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 6),
                      itemBuilder: (_, i) {
                        final selected = i == _sheetIndex;
                        return ChoiceChip(
                          label: Text(_workbook.sheets[i].name),
                          selected: selected,
                          onSelected: (_) {
                            setState(() {
                              _sheetIndex = i;
                              _selRow = 0;
                              _selCol = 0;
                              _syncFormulaBar();
                            });
                          },
                        );
                      },
                    ),
                  ),
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.more_horiz_rounded),
                    onSelected: (v) {
                      if (v == 'rename') _renameSheet();
                      if (v == 'delete') _deleteCurrentSheet();
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'rename', child: Text('Rename Sheet')),
                      PopupMenuItem(value: 'delete', child: Text('Delete Sheet')),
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
