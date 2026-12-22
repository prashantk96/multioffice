import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/models/file_item.dart';
import '../../../core/processing/spreadsheet_engine.dart';
import '../../../core/utils/formatters.dart';
import '../../file_manager/controllers/file_manager_controller.dart';

/// Enhanced Excel-style Spreadsheet Editor backed by [FormulaEngine] with
/// fonts, font sizes, 9 highlighter fill colors, 8 text colors, underline,
/// strikethrough, alignment, AutoSum, Sort A-Z/Z-A, Autofill Down (with
/// relative formula shifting), Conditional Highlighting, Dropdown Validation,
/// Row/Col Insert & Delete, Column Width resize, Freeze Header, Live Column
/// Stats bar, undo/redo, find & replace, 7 templates, and XLSX/CSV/TSV/PDF export.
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

  void _autoSum() {
    // Find contiguous numeric rows directly above the selected cell.
    var endR = _selRow - 1;
    if (endR < 0) return;
    var startR = endR;
    while (startR >= 0) {
      final val = _engine.evaluate(_sheet, startR, _selCol);
      if (val is num) {
        startR--;
      } else {
        break;
      }
    }
    startR++;
    if (startR > endR) {
      Get.snackbar('AutoSum', 'No contiguous numbers found above this cell.');
      return;
    }
    final col = SheetData.colLabel(_selCol);
    final formula = '=SUM($col${startR + 1}:$col${endR + 1})';
    _pushUndo();
    setState(() {
      _sheet.setRaw(_selRow, _selCol, formula);
      final cur = _sheet.getCell(_selRow, _selCol).style;
      _sheet.setStyle(_selRow, _selCol, cur.copyWith(bold: true));
      _engine.invalidate();
      _syncFormulaBar();
    });
  }

  /// Sorts data rows by the active column (preserves header row if frozen).
  void _sortActiveColumn({required bool ascending}) {
    final startRow = _sheet.freezeHeader ? 1 : 0;
    final usedRows = <int>[];
    for (final k in _sheet.cells.keys) {
      final r = int.parse(k.split(',').first);
      if (r >= startRow && !usedRows.contains(r)) usedRows.add(r);
    }
    if (usedRows.length < 2) return;
    final maxR = usedRows.reduce(math.max);

    final rowSnapshots = <({int origR, Object? sortKey, Map<int, CellData> data})>[];
    for (var r = startRow; r <= maxR; r++) {
      final rowMap = <int, CellData>{};
      for (var c = 0; c < _sheet.cols; c++) {
        final cd = _sheet.cells[SheetData.key(r, c)];
        if (cd != null) rowMap[c] = cd;
      }
      if (rowMap.isEmpty) continue;
      rowSnapshots.add((
        origR: r,
        sortKey: _engine.evaluate(_sheet, r, _selCol),
        data: rowMap,
      ));
    }

    rowSnapshots.sort((a, b) {
      final av = a.sortKey;
      final bv = b.sortKey;
      int cmp;
      if (av is num && bv is num) {
        cmp = av.compareTo(bv);
      } else {
        cmp = av.toString().toLowerCase().compareTo(bv.toString().toLowerCase());
      }
      return ascending ? cmp : -cmp;
    });

    _pushUndo();
    setState(() {
      for (var r = startRow; r <= maxR; r++) {
        for (var c = 0; c < _sheet.cols; c++) {
          _sheet.cells.remove(SheetData.key(r, c));
        }
      }
      for (var i = 0; i < rowSnapshots.length; i++) {
        final destR = startRow + i;
        for (final entry in rowSnapshots[i].data.entries) {
          _sheet.cells[SheetData.key(destR, entry.key)] = entry.value;
        }
      }
      _engine.invalidate();
      _syncFormulaBar();
    });
    Get.snackbar(
      'Sorted',
      'Column ${SheetData.colLabel(_selCol)} sorted ${ascending ? "A → Z" : "Z → A"}.',
    );
  }

  /// Autofills selected cell down N rows, shifting relative row references in formulas.
  Future<void> _showAutofillDialog() async {
    var count = 3;
    final srcCell = _sheet.getCell(_selRow, _selCol);
    if (srcCell.raw.isEmpty) {
      Get.snackbar('Autofill', 'Select a cell with a value or formula first.');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text('Fill Down from ${SheetData.cellRef(_selRow, _selCol)}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Fill down $count row(s)'),
              Slider(
                value: count.toDouble(),
                min: 1,
                max: 15,
                divisions: 14,
                onChanged: (v) => setDlg(() => count = v.round()),
              ),
              Text(
                srcCell.isFormula
                    ? 'Relative row numbers in formula will increment automatically.'
                    : 'Copies value & style (numbers increment by +1).',
                style: const TextStyle(fontSize: 12),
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
              child: const Text('Fill Down'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    _pushUndo();
    setState(() {
      final asNum = double.tryParse(srcCell.raw.trim());
      for (var step = 1; step <= count; step++) {
        final destR = _selRow + step;
        String nextRaw;
        if (srcCell.isFormula) {
          nextRaw = srcCell.raw.replaceAllMapped(
            RegExp(r'([A-Za-z]+)(\d+)'),
            (m) {
              final colPart = m.group(1)!;
              final rowNum = int.parse(m.group(2)!);
              return '$colPart${rowNum + step}';
            },
          );
        } else if (asNum != null) {
          final v = asNum + step;
          nextRaw = v == v.roundToDouble() ? '${v.toInt()}' : '$v';
        } else {
          nextRaw = srcCell.raw;
        }
        _sheet.setRaw(destR, _selCol, nextRaw);
        _sheet.setStyle(destR, _selCol, srcCell.style);
      }
      _engine.invalidate();
    });
  }

  /// Applies conditional highlighter fills across the active column.
  Future<void> _showConditionalFormatDialog() async {
    final valCtrl = TextEditingController(text: '0');
    var mode = 'lt'; // lt, gt, eq
    var fillHex = 0xFFFECACA;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text('Conditional Highlight (Col ${SheetData.colLabel(_selCol)})'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'lt', label: Text('< Val')),
                    ButtonSegment(value: 'gt', label: Text('> Val')),
                    ButtonSegment(value: 'eq', label: Text('= Text')),
                  ],
                  selected: {mode},
                  onSelectionChanged: (s) => setDlg(() => mode = s.first),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: valCtrl,
                  decoration: const InputDecoration(labelText: 'Threshold / Text'),
                ),
                const SizedBox(height: 12),
                const Text('Highlight Color:', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: CellStyleData.fillPresets
                      .take(7)
                      .map(
                        (p) => InkWell(
                          onTap: () => setDlg(() => fillHex = p.hex),
                          child: Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: Color(p.hex),
                              shape: BoxShape.circle,
                              border: fillHex == p.hex
                                  ? Border.all(color: Colors.black, width: 2.5)
                                  : Border.all(color: Colors.black26),
                            ),
                          ),
                        ),
                      )
                      .toList(),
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
      final rawCond = valCtrl.text.trim();
      final numCond = double.tryParse(rawCond);
      final startR = _sheet.freezeHeader ? 1 : 0;
      var hits = 0;
      _pushUndo();
      setState(() {
        for (var r = startR; r < _sheet.rows; r++) {
          final cell = _sheet.cells[SheetData.key(r, _selCol)];
          if (cell == null) continue;
          final eval = _engine.evaluate(_sheet, r, _selCol);
          var matched = false;
          if (mode == 'lt' && eval is num && numCond != null) {
            matched = eval < numCond;
          } else if (mode == 'gt' && eval is num && numCond != null) {
            matched = eval > numCond;
          } else if (mode == 'eq') {
            matched = eval.toString().toLowerCase() == rawCond.toLowerCase();
          }
          if (matched) {
            _sheet.setStyle(r, _selCol, cell.style.copyWith(bgColorHex: fillHex));
            hits++;
          }
        }
      });
      Get.snackbar('Conditional Formatting', 'Highlighted $hits cell(s).');
    }
    valCtrl.dispose();
  }

  Future<void> _showDropdownValidationDialog() async {
    final cur = _sheet.getCell(_selRow, _selCol).dropdownOptions;
    final ctrl = TextEditingController(text: cur.join(', '));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Dropdown Options (${SheetData.cellRef(_selRow, _selCol)})'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: ctrl,
              decoration: const InputDecoration(
                labelText: 'Comma-separated choices',
                hintText: 'Paid, Pending, Overdue',
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              children: [
                ('Payment', 'Paid, Pending, Overdue'),
                ('Attendance', 'P, A, L'),
                ('Priority', 'High, Medium, Low'),
              ]
                  .map(
                    (p) => ActionChip(
                      label: Text(p.$1, style: const TextStyle(fontSize: 11.5)),
                      onPressed: () => ctrl.text = p.$2,
                    ),
                  )
                  .toList(),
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
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (ok == true) {
      final opts = ctrl.text
          .split(',')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      _pushUndo();
      setState(() {
        final existing = _sheet.getCell(_selRow, _selCol);
        _sheet.cells[SheetData.key(_selRow, _selCol)] =
            existing.copyWith(dropdownOptions: opts);
      });
    }
    ctrl.dispose();
  }

  void _showCellHighlighterSheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Cell Highlighter / Fill Color',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  ActionChip(
                    avatar: const Icon(Icons.format_color_reset_rounded, size: 16),
                    label: const Text('Clear Fill'),
                    onPressed: () {
                      Navigator.pop(ctx);
                      _updateCellStyle((s) => s.copyWith(clearBg: true));
                    },
                  ),
                  ...CellStyleData.fillPresets.map(
                    (p) => InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        Navigator.pop(ctx);
                        _updateCellStyle((s) => s.copyWith(bgColorHex: p.hex));
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: Color(p.hex),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.black12),
                        ),
                        child: Text(
                          p.name,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: p.hex == 0xFF3F51B5 ? Colors.white : Colors.black87,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const Divider(height: 24),
              const Text(
                'Cell Text Color',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ActionChip(
                    label: const Text('Auto'),
                    onPressed: () {
                      Navigator.pop(ctx);
                      _updateCellStyle((s) => s.copyWith(clearText: true));
                    },
                  ),
                  ...CellStyleData.textColorPresets.map(
                    (p) => InkWell(
                      onTap: () {
                        Navigator.pop(ctx);
                        _updateCellStyle((s) => s.copyWith(textColorHex: p.hex));
                      },
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: Color(p.hex),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.black26),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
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

  void _deleteRow() {
    _pushUndo();
    setState(() {
      final shifted = <String, CellData>{};
      for (final entry in _sheet.cells.entries) {
        final parts = entry.key.split(',');
        final r = int.parse(parts[0]);
        final c = int.parse(parts[1]);
        if (r == _selRow) continue;
        shifted[SheetData.key(r > _selRow ? r - 1 : r, c)] = entry.value;
      }
      _sheet.cells
        ..clear()
        ..addAll(shifted);
      _engine.invalidate();
      _syncFormulaBar();
    });
  }

  void _insertColumn() {
    _pushUndo();
    setState(() {
      final shifted = <String, CellData>{};
      for (final entry in _sheet.cells.entries) {
        final parts = entry.key.split(',');
        final r = int.parse(parts[0]);
        final c = int.parse(parts[1]);
        shifted[SheetData.key(r, c >= _selCol ? c + 1 : c)] = entry.value;
      }
      _sheet.cells
        ..clear()
        ..addAll(shifted);
      _sheet.cols += 1;
      _engine.invalidate();
    });
  }

  void _resizeCol(double delta) {
    setState(() {
      final cur = _sheet.colWidths[_selCol] ?? 112;
      _sheet.colWidths[_selCol] = (cur + delta).clamp(64.0, 260.0);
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

  String _columnQuickStats() {
    final nums = <double>[];
    final startR = _sheet.freezeHeader ? 1 : 0;
    for (var r = startR; r < _sheet.rows; r++) {
      final v = _engine.evaluate(_sheet, r, _selCol);
      if (v is num) nums.add(v.toDouble());
    }
    if (nums.isEmpty) return 'Col ${SheetData.colLabel(_selCol)}: no numeric values';
    final sum = nums.fold<double>(0, (s, n) => s + n);
    final avg = sum / nums.length;
    final mn = nums.reduce(math.min);
    final mx = nums.reduce(math.max);
    return 'Col ${SheetData.colLabel(_selCol)} • SUM ${sum.toStringAsFixed(0)} • AVG ${avg.toStringAsFixed(1)} • MIN ${mn.toStringAsFixed(0)} • MAX ${mx.toStringAsFixed(0)} • CNT ${nums.length}';
  }

  @override
  Widget build(BuildContext context) {
    final selCell = _sheet.getCell(_selRow, _selCol);
    final selStyle = selCell.style;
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
            tooltip: 'AutoSum (Σ)',
            icon: const Icon(Icons.functions_rounded),
            onPressed: _autoSum,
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
                case 'sort_asc':
                  _sortActiveColumn(ascending: true);
                case 'sort_desc':
                  _sortActiveColumn(ascending: false);
                case 'fill_down':
                  await _showAutofillDialog();
                case 'cond':
                  await _showConditionalFormatDialog();
                case 'dropdown':
                  await _showDropdownValidationDialog();
                case 'insert_row':
                  _insertRow();
                case 'delete_row':
                  _deleteRow();
                case 'insert_col':
                  _insertColumn();
                case 'freeze':
                  setState(() => _sheet.freezeHeader = !_sheet.freezeHeader);
                case 'clear_fmt':
                  _updateCellStyle((_) => const CellStyleData());
                case 'fns':
                  _showFormulaHelp();
                case 'xlsx':
                case 'csv':
                case 'tsv':
                case 'pdf':
                  await _export(v);
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'import', child: Text('Import XLSX/CSV/TSV')),
              const PopupMenuItem(value: 'find', child: Text('Find & Replace')),
              const PopupMenuDivider(),
              const PopupMenuItem(value: 'sort_asc', child: Text('Sort Column A → Z')),
              const PopupMenuItem(value: 'sort_desc', child: Text('Sort Column Z → A')),
              const PopupMenuItem(value: 'fill_down', child: Text('Autofill Down…')),
              const PopupMenuItem(value: 'cond', child: Text('Conditional Highlight…')),
              const PopupMenuItem(value: 'dropdown', child: Text('Dropdown Validation…')),
              const PopupMenuDivider(),
              const PopupMenuItem(value: 'insert_row', child: Text('Insert Row Above')),
              const PopupMenuItem(value: 'delete_row', child: Text('Delete Current Row')),
              const PopupMenuItem(value: 'insert_col', child: Text('Insert Column Left')),
              PopupMenuItem(
                value: 'freeze',
                child: Text(_sheet.freezeHeader ? 'Unfreeze Header Row' : 'Freeze Header Row'),
              ),
              const PopupMenuItem(value: 'clear_fmt', child: Text('Clear Cell Formatting')),
              const PopupMenuItem(value: 'fns', child: Text('Formula Reference')),
              const PopupMenuDivider(),
              const PopupMenuItem(value: 'xlsx', child: Text('Export XLSX')),
              const PopupMenuItem(value: 'csv', child: Text('Export CSV')),
              const PopupMenuItem(value: 'tsv', child: Text('Export TSV')),
              const PopupMenuItem(value: 'pdf', child: Text('Export PDF')),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          if (_busy) const LinearProgressIndicator(),
          // Formula bar (plus optional dropdown picker when cell has validation!)
          Container(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
            color: Theme.of(context).cardTheme.color,
            child: Row(
              children: [
                Container(
                  width: 50,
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
                      fontSize: 12,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton(
                  tooltip: 'Functions',
                  visualDensity: VisualDensity.compact,
                  onPressed: _showFormulaHelp,
                  icon: const Icon(Icons.functions_rounded, size: 19),
                ),
                Expanded(
                  child: selCell.dropdownOptions.isNotEmpty
                      ? DropdownButtonFormField<String>(
                          initialValue: selCell.dropdownOptions.contains(selCell.raw)
                              ? selCell.raw
                              : null,
                          hint: const Text('Choose value...'),
                          isDense: true,
                          items: selCell.dropdownOptions
                              .map((o) => DropdownMenuItem(value: o, child: Text(o)))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) {
                              _formulaCtrl.text = v;
                              _commitFormulaBar();
                            }
                          },
                        )
                      : TextField(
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

          // Row 1 Formatting: Font, Size, B/I/U/S, Fill Highlighters, Text Color, Align
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              children: [
                DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: selStyle.fontFamily,
                    isDense: true,
                    items: CellStyleData.fontFamilies
                        .map((f) => DropdownMenuItem(value: f, child: Text(f, style: const TextStyle(fontSize: 12))))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) _updateCellStyle((s) => s.copyWith(fontFamily: v));
                    },
                  ),
                ),
                const SizedBox(width: 6),
                DropdownButtonHideUnderline(
                  child: DropdownButton<double>(
                    value: [10.0, 11.0, 12.5, 14.0, 16.0, 18.0].contains(selStyle.fontSize)
                        ? selStyle.fontSize
                        : 12.5,
                    isDense: true,
                    items: [10.0, 11.0, 12.5, 14.0, 16.0, 18.0]
                        .map((sz) => DropdownMenuItem(value: sz, child: Text('${sz.round()}pt', style: const TextStyle(fontSize: 12))))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) _updateCellStyle((s) => s.copyWith(fontSize: v));
                    },
                  ),
                ),
                const VerticalDivider(width: 10),
                IconButton(
                  tooltip: 'Bold',
                  isSelected: selStyle.bold,
                  icon: const Icon(Icons.format_bold_rounded, size: 19),
                  onPressed: () => _updateCellStyle((s) => s.copyWith(bold: !s.bold)),
                ),
                IconButton(
                  tooltip: 'Italic',
                  isSelected: selStyle.italic,
                  icon: const Icon(Icons.format_italic_rounded, size: 19),
                  onPressed: () => _updateCellStyle((s) => s.copyWith(italic: !s.italic)),
                ),
                IconButton(
                  tooltip: 'Underline',
                  isSelected: selStyle.underline,
                  icon: const Icon(Icons.format_underlined_rounded, size: 19),
                  onPressed: () => _updateCellStyle((s) => s.copyWith(underline: !s.underline)),
                ),
                IconButton(
                  tooltip: 'Strikethrough',
                  isSelected: selStyle.strikethrough,
                  icon: const Icon(Icons.strikethrough_s_rounded, size: 19),
                  onPressed: () => _updateCellStyle((s) => s.copyWith(strikethrough: !s.strikethrough)),
                ),
                IconButton(
                  tooltip: 'Cell Fill & Text Colors',
                  icon: const Icon(Icons.format_color_fill_rounded, size: 19, color: Color(0xFFCA8A04)),
                  onPressed: _showCellHighlighterSheet,
                ),
                // Quick fill highlighter dots
                ...CellStyleData.fillPresets.take(4).map(
                      (p) => Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 9),
                        child: InkWell(
                          onTap: () => _updateCellStyle((s) => s.copyWith(bgColorHex: p.hex)),
                          child: Tooltip(
                            message: 'Fill ${p.name}',
                            child: Container(
                              width: 18,
                              height: 18,
                              decoration: BoxDecoration(
                                color: Color(p.hex),
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(color: Colors.black26, width: 0.7),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                const VerticalDivider(width: 10),
                IconButton(
                  tooltip: 'Border',
                  isSelected: selStyle.hasBorder,
                  icon: const Icon(Icons.border_all_rounded, size: 18),
                  onPressed: () => _updateCellStyle((s) => s.copyWith(hasBorder: !s.hasBorder)),
                ),
                IconButton(
                  tooltip: 'Align Left',
                  isSelected: selStyle.align == CellAlign.left,
                  icon: const Icon(Icons.format_align_left_rounded, size: 18),
                  onPressed: () => _updateCellStyle((s) => s.copyWith(align: CellAlign.left)),
                ),
                IconButton(
                  tooltip: 'Align Center',
                  isSelected: selStyle.align == CellAlign.center,
                  icon: const Icon(Icons.format_align_center_rounded, size: 18),
                  onPressed: () => _updateCellStyle((s) => s.copyWith(align: CellAlign.center)),
                ),
                IconButton(
                  tooltip: 'Align Right',
                  isSelected: selStyle.align == CellAlign.right,
                  icon: const Icon(Icons.format_align_right_rounded, size: 18),
                  onPressed: () => _updateCellStyle((s) => s.copyWith(align: CellAlign.right)),
                ),
                const VerticalDivider(width: 10),
                IconButton(
                  tooltip: 'Narrow Column',
                  icon: const Icon(Icons.unfold_less_rounded, size: 18),
                  onPressed: () => _resizeCol(-20),
                ),
                IconButton(
                  tooltip: 'Widen Column',
                  icon: const Icon(Icons.unfold_more_rounded, size: 18),
                  onPressed: () => _resizeCol(20),
                ),
              ],
            ),
          ),

          // Row 2: Number formats & quick tools
          SizedBox(
            height: 38,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              children: [
                ...CellFormatType.values.map(
                  (fmt) => Padding(
                    padding: const EdgeInsets.only(right: 5),
                    child: ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(
                        fmt.name == 'percentage' ? '%' : fmt.label.split(' ').first,
                        style: const TextStyle(fontSize: 11),
                      ),
                      selected: selStyle.format == fmt,
                      onSelected: (_) => _updateCellStyle((s) => s.copyWith(format: fmt)),
                    ),
                  ),
                ),
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  avatar: const Icon(Icons.sort_by_alpha_rounded, size: 14),
                  label: const Text('Sort A-Z', style: TextStyle(fontSize: 11)),
                  onPressed: () => _sortActiveColumn(ascending: true),
                ),
                const SizedBox(width: 5),
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  avatar: const Icon(Icons.south_rounded, size: 14),
                  label: const Text('Fill Down', style: TextStyle(fontSize: 11)),
                  onPressed: _showAutofillDialog,
                ),
                const SizedBox(width: 5),
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  avatar: const Icon(Icons.rule_rounded, size: 14),
                  label: const Text('Rules', style: TextStyle(fontSize: 11)),
                  onPressed: _showConditionalFormatDialog,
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
                            width: _sheet.colWidths[c] ?? 112,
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
                      final isFrozenHeader = _sheet.freezeHeader && r == 0;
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

                            final alignment = switch (cell.style.align) {
                              CellAlign.center => Alignment.center,
                              CellAlign.right => Alignment.centerRight,
                              CellAlign.left =>
                                isNum ? Alignment.centerRight : Alignment.centerLeft,
                            };

                            final textColor = isErr
                                ? Colors.red
                                : cell.style.textColorHex != null
                                    ? Color(cell.style.textColorHex!)
                                    : cell.style.bgColorHex == 0xFF3F51B5
                                        ? Colors.white
                                        : cell.style.bgColorHex != null
                                            ? Colors.black87
                                            : null;

                            final deco = TextDecoration.combine([
                              if (cell.style.underline) TextDecoration.underline,
                              if (cell.style.strikethrough) TextDecoration.lineThrough,
                            ]);

                            return InkWell(
                              onTap: () => _selectCell(r, c),
                              child: Container(
                                width: _sheet.colWidths[c] ?? 112,
                                height: 34,
                                padding: const EdgeInsets.symmetric(horizontal: 6),
                                alignment: alignment,
                                decoration: BoxDecoration(
                                  color: cell.style.bgColorHex != null
                                      ? Color(cell.style.bgColorHex!)
                                      : isFrozenHeader
                                          ? scheme.surfaceContainerLow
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
                                  cell.dropdownOptions.isNotEmpty && display.isEmpty
                                      ? '▾'
                                      : display,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: cell.style.flutterFontFamily,
                                    fontSize: cell.style.fontSize,
                                    fontWeight: cell.style.bold
                                        ? FontWeight.w700
                                        : FontWeight.w400,
                                    fontStyle: cell.style.italic
                                        ? FontStyle.italic
                                        : FontStyle.normal,
                                    decoration: deco,
                                    color: textColor,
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

          // Live Column Quick Stats Bar
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
            child: Text(
              _columnQuickStats(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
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
