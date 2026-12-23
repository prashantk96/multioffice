import 'dart:convert';
import 'dart:math' as math;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import '../../../core/constants/office_fonts.dart';
import '../../../core/models/file_item.dart';
import '../../../core/processing/spreadsheet_engine.dart';
import '../../../core/services/ad_service.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/font_picker_sheet.dart';
import '../../../core/widgets/labeled_tool_button.dart';
import '../../file_manager/controllers/file_manager_controller.dart';

class _ClipboardRange {
  final int originRow;
  final int originCol;
  final int height;
  final int width;
  final Map<String, CellData> cells; // keyed by "dr,dc"
  final bool isCut;

  const _ClipboardRange({
    required this.originRow,
    required this.originCol,
    required this.height,
    required this.width,
    required this.cells,
    required this.isCut,
  });
}

/// Google Sheets / Microsoft Excel-style Spreadsheet Editor with:
/// - Synchronized sticky row & column headers (true freeze)
/// - Draggable column width resize handles
/// - Range selection (tap col/row headers, long-press/extend, Select All)
/// - Direct inline cell editing (double-tap or tap active cell)
/// - Tap-to-insert cell references while typing formulas (`=SUM(`)
/// - Copy / Cut / Paste with relative formula shifting (`$` anchors respected)
/// - Merge & Unmerge cells
/// - Live formula preview & error explanations
/// - Built-in Bar & Line Quick Charts
/// - Live row search/filter bar
/// - Keyboard navigation & shortcuts (Arrows, Enter, Tab, Delete, Ctrl+C/X/V/Z/Y)
/// - Fonts, 9 fill highlighters, 8 text colors, B/I/U/S, borders, alignment,
///   number formats, AutoSum, Sort A-Z/Z-A, Autofill Down, Conditional Rules,
///   Dropdown Validation, 7 templates, and XLSX/CSV/TSV/PDF I/O.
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

  // Selection range (anchor -> end)
  int _selRow = 0;
  int _selCol = 0;
  int _endRow = 0;
  int _endCol = 0;

  // Inline editing state
  bool _inlineEditing = false;
  final _formulaCtrl = TextEditingController();
  final _inlineCtrl = TextEditingController();
  final _formulaFocus = FocusNode();
  final _inlineFocus = FocusNode();
  final _gridFocus = FocusNode();

  // Synchronized scroll controllers for sticky headers
  final _hHeaderScroll = ScrollController();
  final _hBodyScroll = ScrollController();
  final _vHeaderScroll = ScrollController();
  final _vBodyScroll = ScrollController();
  bool _syncingH = false;
  bool _syncingV = false;

  // Clipboard, filter & undo/redo
  _ClipboardRange? _clipboard;
  bool _showFilterBar = false;
  String _filterQuery = '';
  final List<WorkbookData> _undoStack = [];
  final List<WorkbookData> _redoStack = [];
  bool _busy = false;

  static const double _rowHeaderW = 46;
  static const double _colHeaderH = 32;
  static const double _defaultColW = 114;
  static const double _defaultRowH = 36;

  SheetData get _sheet => _workbook.sheets[_sheetIndex];

  int get _minR => math.min(_selRow, _endRow);
  int get _maxR => math.max(_selRow, _endRow);
  int get _minC => math.min(_selCol, _endCol);
  int get _maxC => math.max(_selCol, _endCol);
  bool get _hasMultiSelection => _minR != _maxR || _minC != _maxC;

  String get _selectionLabel => _hasMultiSelection
      ? '${SheetData.cellRef(_minR, _minC)}:${SheetData.cellRef(_maxR, _maxC)}'
      : SheetData.cellRef(_selRow, _selCol);

  @override
  void initState() {
    super.initState();
    _workbook = SpreadsheetIO.templates.first.$3();
    _engine = FormulaEngine(_workbook);
    _syncFormulaBar();

    _hBodyScroll.addListener(() {
      if (_syncingH || !_hHeaderScroll.hasClients) return;
      _syncingH = true;
      _hHeaderScroll.jumpTo(_hBodyScroll.offset);
      _syncingH = false;
    });
    _hHeaderScroll.addListener(() {
      if (_syncingH || !_hBodyScroll.hasClients) return;
      _syncingH = true;
      _hBodyScroll.jumpTo(_hHeaderScroll.offset);
      _syncingH = false;
    });
    _vBodyScroll.addListener(() {
      if (_syncingV || !_vHeaderScroll.hasClients) return;
      _syncingV = true;
      _vHeaderScroll.jumpTo(_vBodyScroll.offset);
      _syncingV = false;
    });
    _vHeaderScroll.addListener(() {
      if (_syncingV || !_vBodyScroll.hasClients) return;
      _syncingV = true;
      _vBodyScroll.jumpTo(_vHeaderScroll.offset);
      _syncingV = false;
    });

    final args = Get.arguments;
    if (args is Map && args['file'] is FileItem) {
      _openWorkspaceFile(args['file'] as FileItem);
    }
  }

  @override
  void dispose() {
    _formulaCtrl.dispose();
    _inlineCtrl.dispose();
    _formulaFocus.dispose();
    _inlineFocus.dispose();
    _gridFocus.dispose();
    _hHeaderScroll.dispose();
    _hBodyScroll.dispose();
    _vHeaderScroll.dispose();
    _vBodyScroll.dispose();
    super.dispose();
  }

  void _pushUndo() {
    _undoStack.add(_workbook.deepCopy());
    if (_undoStack.length > 35) _undoStack.removeAt(0);
    _redoStack.clear();
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    _redoStack.add(_workbook.deepCopy());
    setState(() {
      _workbook = _undoStack.removeLast();
      _engine = FormulaEngine(_workbook);
      _sheetIndex = _sheetIndex.clamp(0, _workbook.sheets.length - 1);
      _inlineEditing = false;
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
      _inlineEditing = false;
      _syncFormulaBar();
    });
  }

  void _syncFormulaBar() {
    _formulaCtrl.text = _sheet.getCell(_selRow, _selCol).raw;
  }

  bool _isFormulaEditMode() {
    final activeText = _inlineEditing ? _inlineCtrl.text : _formulaCtrl.text;
    final focused = _inlineEditing || _formulaFocus.hasFocus;
    if (!focused || !activeText.trimLeft().startsWith('=')) return false;
    final trimmed = activeText.trimRight();
    if (trimmed.isEmpty) return false;
    final last = trimmed[trimmed.length - 1];
    return '=(,+-*/^&<>:'.contains(last);
  }

  void _insertRefIntoFormula(int r, int c) {
    final ref = SheetData.cellRef(r, c);
    final ctrl = _inlineEditing ? _inlineCtrl : _formulaCtrl;
    final sel = ctrl.selection;
    final text = ctrl.text;
    final start = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;
    final next = text.replaceRange(start, end, ref);
    setState(() {
      ctrl.text = next;
      ctrl.selection = TextSelection.collapsed(offset: start + ref.length);
      if (_inlineEditing) {
        _formulaCtrl.text = next;
      }
    });
  }

  void _onCellTap(int r, int c) {
    final merge = _sheet.mergeFor(r, c);
    final ar = merge?.startRow ?? r;
    final ac = merge?.startCol ?? c;

    // Google Sheets / Excel tap-to-reference while composing a formula.
    if (_isFormulaEditMode()) {
      _insertRefIntoFormula(ar, ac);
      return;
    }

    if (_inlineEditing) {
      _commitInlineEdit(moveDown: false);
    }

    // Second tap on active cell opens direct inline editor.
    if (ar == _selRow && ac == _selCol && !_hasMultiSelection) {
      _startInlineEdit();
      return;
    }

    setState(() {
      _selRow = ar;
      _selCol = ac;
      _endRow = merge?.endRow ?? ar;
      _endCol = merge?.endCol ?? ac;
      _syncFormulaBar();
    });
    _gridFocus.requestFocus();
  }

  void _extendSelectionTo(int r, int c) {
    setState(() {
      _endRow = r.clamp(0, _sheet.rows - 1);
      _endCol = c.clamp(0, _sheet.cols - 1);
    });
  }

  void _startInlineEdit() {
    final raw = _sheet.getCell(_selRow, _selCol).raw;
    setState(() {
      _inlineEditing = true;
      _inlineCtrl.text = raw;
      _formulaCtrl.text = raw;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_inlineFocus.canRequestFocus) _inlineFocus.requestFocus();
      _inlineCtrl.selection = TextSelection.collapsed(
        offset: _inlineCtrl.text.length,
      );
    });
  }

  void _commitInlineEdit({bool moveDown = true, bool moveRight = false}) {
    if (!_inlineEditing) return;
    final nextVal = _inlineCtrl.text;
    final prevVal = _sheet.getCell(_selRow, _selCol).raw;
    if (nextVal != prevVal) {
      _pushUndo();
      _sheet.setRaw(_selRow, _selCol, nextVal);
      _engine.invalidate();
    }
    setState(() {
      _inlineEditing = false;
      if (moveDown && _selRow + 1 < _sheet.rows) {
        _selRow += 1;
        _endRow = _selRow;
      } else if (moveRight && _selCol + 1 < _sheet.cols) {
        _selCol += 1;
        _endCol = _selCol;
      }
      _syncFormulaBar();
    });
    _gridFocus.requestFocus();
  }

  void _commitFormulaBar({bool moveDown = false}) {
    _pushUndo();
    setState(() {
      _sheet.setRaw(_selRow, _selCol, _formulaCtrl.text);
      _engine.invalidate();
      _inlineEditing = false;
      if (moveDown && _selRow + 1 < _sheet.rows) {
        _selRow += 1;
        _endRow = _selRow;
        _syncFormulaBar();
      }
    });
    _gridFocus.requestFocus();
  }

  void _updateSelectionStyle(CellStyleData Function(CellStyleData s) updater) {
    _pushUndo();
    setState(() {
      for (var r = _minR; r <= _maxR; r++) {
        for (var c = _minC; c <= _maxC; c++) {
          final cur = _sheet.getCell(r, c).style;
          _sheet.setStyle(r, c, updater(cur));
        }
      }
    });
  }

  void _clearSelectionContents() {
    _pushUndo();
    setState(() {
      for (var r = _minR; r <= _maxR; r++) {
        for (var c = _minC; c <= _maxC; c++) {
          _sheet.setRaw(r, c, '');
        }
      }
      _engine.invalidate();
      _syncFormulaBar();
    });
  }

  void _copySelection({bool cut = false}) {
    final map = <String, CellData>{};
    for (var r = _minR; r <= _maxR; r++) {
      for (var c = _minC; c <= _maxC; c++) {
        map['${r - _minR},${c - _minC}'] = _sheet.getCell(r, c);
      }
    }
    setState(() {
      _clipboard = _ClipboardRange(
        originRow: _minR,
        originCol: _minC,
        height: _maxR - _minR + 1,
        width: _maxC - _minC + 1,
        cells: map,
        isCut: cut,
      );
    });
    // Also mirror plain text TSV to system clipboard.
    final lines = <String>[];
    for (var r = _minR; r <= _maxR; r++) {
      final rowVals = <String>[];
      for (var c = _minC; c <= _maxC; c++) {
        rowVals.add(_sheet.getCell(r, c).raw);
      }
      lines.add(rowVals.join('\t'));
    }
    Clipboard.setData(ClipboardData(text: lines.join('\n')));
    Get.snackbar(
      cut ? 'Cut' : 'Copied',
      '$_selectionLabel ready to paste (formulas auto-adjust).',
      duration: const Duration(seconds: 2),
    );
  }

  void _pasteClipboard() {
    final clip = _clipboard;
    if (clip == null) {
      Get.snackbar('Clipboard Empty', 'Copy or cut a cell/range first.');
      return;
    }
    _pushUndo();
    final dRow = _selRow - clip.originRow;
    final dCol = _selCol - clip.originCol;
    setState(() {
      if (clip.isCut) {
        for (var dr = 0; dr < clip.height; dr++) {
          for (var dc = 0; dc < clip.width; dc++) {
            _sheet.setRaw(clip.originRow + dr, clip.originCol + dc, '');
          }
        }
      }
      for (var dr = 0; dr < clip.height; dr++) {
        for (var dc = 0; dc < clip.width; dc++) {
          final src = clip.cells['$dr,$dc'];
          if (src == null) continue;
          final destR = _selRow + dr;
          final destC = _selCol + dc;
          final raw = src.isFormula && !clip.isCut
              ? FormulaEngine.shiftFormulaReferences(src.raw, dRow, dCol)
              : src.raw;
          _sheet.cells[SheetData.key(destR, destC)] = src.copyWith(raw: raw);
          if (destR >= _sheet.rows) _sheet.rows = destR + 5;
          if (destC >= _sheet.cols) _sheet.cols = destC + 2;
        }
      }
      _endRow = _selRow + clip.height - 1;
      _endCol = _selCol + clip.width - 1;
      if (clip.isCut) _clipboard = null;
      _engine.invalidate();
      _syncFormulaBar();
    });
  }

  void _toggleMerge() {
    final existing = _sheet.mergeFor(_selRow, _selCol);
    _pushUndo();
    setState(() {
      if (existing != null) {
        _sheet.unmergeSelection(_minR, _minC, _maxR, _maxC);
      } else if (_hasMultiSelection) {
        _sheet.mergeSelection(_minR, _minC, _maxR, _maxC);
      } else {
        Get.snackbar(
          'Merge Cells',
          'Select 2+ cells (long-press a corner cell or tap a column/row header) to merge.',
        );
      }
    });
  }

  void _autoSum() {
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

  void _sortActiveColumn({required bool ascending}) {
    final startRow = _sheet.freezeHeader ? 1 : 0;
    final usedRows = <int>[];
    for (final k in _sheet.cells.keys) {
      final r = int.parse(k.split(',').first);
      if (r >= startRow && !usedRows.contains(r)) usedRows.add(r);
    }
    if (usedRows.length < 2) return;
    final maxR = usedRows.reduce(math.max);

    final rowSnapshots = <({Object? sortKey, Map<int, CellData> data})>[];
    for (var r = startRow; r <= maxR; r++) {
      final firstLabel = _sheet.getCell(r, 0).raw.trim().toLowerCase();
      // Keep summary rows anchored at bottom.
      if (firstLabel == 'total' || firstLabel == 'status') continue;
      final rowMap = <int, CellData>{};
      for (var c = 0; c < _sheet.cols; c++) {
        final cd = _sheet.cells[SheetData.key(r, c)];
        if (cd != null) rowMap[c] = cd;
      }
      if (rowMap.isEmpty) continue;
      rowSnapshots.add((
        sortKey: _engine.evaluate(_sheet, r, _selCol),
        data: rowMap,
      ));
    }

    rowSnapshots.sort((a, b) {
      final av = a.sortKey;
      final bv = b.sortKey;
      final cmp = (av is num && bv is num)
          ? av.compareTo(bv)
          : av.toString().toLowerCase().compareTo(bv.toString().toLowerCase());
      return ascending ? cmp : -cmp;
    });

    final footerSnapshots = <Map<int, CellData>>[];
    for (var r = startRow; r <= maxR; r++) {
      final firstLabel = _sheet.getCell(r, 0).raw.trim().toLowerCase();
      if (firstLabel == 'total' || firstLabel == 'status') {
        final rowMap = <int, CellData>{};
        for (var c = 0; c < _sheet.cols; c++) {
          final cd = _sheet.cells[SheetData.key(r, c)];
          if (cd != null) rowMap[c] = cd;
        }
        footerSnapshots.add(rowMap);
      }
    }

    _pushUndo();
    setState(() {
      for (var r = startRow; r <= maxR; r++) {
        for (var c = 0; c < _sheet.cols; c++) {
          _sheet.cells.remove(SheetData.key(r, c));
        }
      }
      var cursor = startRow;
      for (final snap in rowSnapshots) {
        for (final entry in snap.data.entries) {
          _sheet.cells[SheetData.key(cursor, entry.key)] = entry.value;
        }
        cursor++;
      }
      for (final snap in footerSnapshots) {
        for (final entry in snap.entries) {
          _sheet.cells[SheetData.key(cursor, entry.key)] = entry.value;
        }
        cursor++;
      }
      _engine.invalidate();
      _syncFormulaBar();
    });
  }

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
                max: 20,
                divisions: 19,
                onChanged: (v) => setDlg(() => count = v.round()),
              ),
              Text(
                srcCell.isFormula
                    ? 'Relative references shift automatically (use \$ to lock).'
                    : 'Copies style; numbers increment by +1.',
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
        final nextRaw = srcCell.isFormula
            ? FormulaEngine.shiftFormulaReferences(srcCell.raw, step, 0)
            : (asNum != null
                ? ((asNum + step) == (asNum + step).roundToDouble()
                    ? '${(asNum + step).toInt()}'
                    : '${asNum + step}')
                : srcCell.raw);
        _sheet.setRaw(destR, _selCol, nextRaw);
        _sheet.setStyle(destR, _selCol, srcCell.style);
      }
      _engine.invalidate();
    });
  }

  Future<void> _showQuickChartDialog() async {
    final startR = _sheet.freezeHeader ? 1 : 0;
    final valCol = _selCol == 0 ? 1 : _selCol;
    final items = <({String label, double value})>[];
    for (var r = startR; r < _sheet.rows; r++) {
      final lbl = _engine.evaluate(_sheet, r, 0).toString().trim();
      final lower = lbl.toLowerCase();
      if (lbl.isEmpty || lower == 'total' || lower == 'status') continue;
      final val = _engine.evaluate(_sheet, r, valCol);
      if (val is num) {
        items.add((label: lbl, value: val.toDouble()));
      }
    }
    if (items.isEmpty) {
      Get.snackbar(
        'Quick Chart',
        'Select a numeric column with row labels in Column A to generate a chart.',
      );
      return;
    }

    var chartKind = 'Bar';
    final colTitle = _sheet.getCell(0, valCol).raw.isEmpty
        ? 'Column ${SheetData.colLabel(valCol)}'
        : _sheet.getCell(0, valCol).raw;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text('Chart — $colTitle'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'Bar', label: Text('Bar')),
                    ButtonSegment(value: 'Line', label: Text('Line')),
                  ],
                  selected: {chartKind},
                  onSelectionChanged: (s) => setDlg(() => chartKind = s.first),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  height: 220,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: _SheetChartPainter(
                      items: items,
                      isLine: chartKind == 'Line',
                      primary: Theme.of(ctx).colorScheme.primary,
                      textColor: Theme.of(ctx).colorScheme.onSurface,
                      gridColor: Theme.of(ctx).colorScheme.outlineVariant,
                    ),
                  ),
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
      ),
    );
  }

  Future<void> _showConditionalFormatDialog() async {
    final valCtrl = TextEditingController(text: '0');
    var mode = 'lt';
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
          final matched = (mode == 'lt' && eval is num && numCond != null && eval < numCond) ||
              (mode == 'gt' && eval is num && numCond != null && eval > numCond) ||
              (mode == 'eq' && eval.toString().toLowerCase() == rawCond.toLowerCase());
          if (matched) {
            _sheet.setStyle(r, _selCol, cell.style.copyWith(bgColorHex: fillHex));
            hits++;
          }
        }
      });
      Get.snackbar('Conditional Rules', 'Highlighted $hits cell(s).');
    }
    valCtrl.dispose();
  }

  Future<void> _showDropdownValidationDialog() async {
    final cur = _sheet.getCell(_selRow, _selCol).dropdownOptions;
    final ctrl = TextEditingController(text: cur.join(', '));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Dropdown Validation ($_selectionLabel)'),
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
        for (var r = _minR; r <= _maxR; r++) {
          for (var c = _minC; c <= _maxC; c++) {
            final existing = _sheet.getCell(r, c);
            _sheet.cells[SheetData.key(r, c)] =
                existing.copyWith(dropdownOptions: opts);
          }
        }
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
                'Cell Fill / Highlighter',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ActionChip(
                    avatar: const Icon(Icons.format_color_reset_rounded, size: 16),
                    label: const Text('Clear Fill'),
                    onPressed: () {
                      Navigator.pop(ctx);
                      _updateSelectionStyle((s) => s.copyWith(clearBg: true));
                    },
                  ),
                  ...CellStyleData.fillPresets.map(
                    (p) => InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        Navigator.pop(ctx);
                        _updateSelectionStyle((s) => s.copyWith(bgColorHex: p.hex));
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
              const Divider(height: 22),
              const Text(
                'Text Color',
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
                      _updateSelectionStyle((s) => s.copyWith(clearText: true));
                    },
                  ),
                  ...CellStyleData.textColorPresets.map(
                    (p) => InkWell(
                      onTap: () {
                        Navigator.pop(ctx);
                        _updateSelectionStyle((s) => s.copyWith(textColorHex: p.hex));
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
        if (r >= _minR && r <= _maxR) continue;
        final offset = r > _maxR ? (_maxR - _minR + 1) : 0;
        shifted[SheetData.key(r - offset, c)] = entry.value;
      }
      _sheet.cells
        ..clear()
        ..addAll(shifted);
      _engine.invalidate();
      _endRow = _selRow;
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

  void _addSheet() {
    _pushUndo();
    setState(() {
      _workbook.sheets.add(SheetData(name: 'Sheet${_workbook.sheets.length + 1}'));
      _sheetIndex = _workbook.sheets.length - 1;
      _selRow = 0;
      _selCol = 0;
      _endRow = 0;
      _endCol = 0;
      _engine.invalidate();
      _syncFormulaBar();
    });
  }

  void _duplicateSheet() {
    _pushUndo();
    setState(() {
      final copy = _sheet.deepCopy();
      copy.name = '${_sheet.name} Copy';
      _workbook.sheets.insert(_sheetIndex + 1, copy);
      _sheetIndex += 1;
      _engine.invalidate();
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
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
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
    if (lower.endsWith('.xlsx') || lower.endsWith('.xlsm')) {
      _workbook = SpreadsheetIO.importXlsx(bytes, title: name.split('.').first);
    } else {
      final delim = lower.endsWith('.tsv') ? '\t' : ',';
      final sheet = SpreadsheetIO.importDelimited(
        utf8.decode(bytes, allowMalformed: true),
        delimiter: delim,
      );
      _workbook = WorkbookData(title: name.split('.').first, sheets: [sheet]);
    }
    _engine = FormulaEngine(_workbook);
    setState(() {
      _sheetIndex = 0;
      _selRow = 0;
      _selCol = 0;
      _endRow = 0;
      _endCol = 0;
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
    final allowed = await AdService.confirmAndRunRewarded(
      context,
      actionLabel: 'Export ${format.toUpperCase()} Sheet',
    );
    if (!allowed || !mounted) return;
    setState(() => _busy = true);
    try {
      final base = Formatters.sanitizeFilename(_workbook.title);
      Uint8List bytes;
      String filename;
      if (format == 'xlsx') {
        bytes = SpreadsheetIO.exportXlsx(_workbook);
        filename = '$base.xlsx';
      } else if (format == 'csv' || format == 'tsv') {
        bytes = Uint8List.fromList(
          utf8.encode(
            SpreadsheetIO.exportDelimited(
              _sheet,
              _engine,
              delimiter: format == 'tsv' ? '\t' : ',',
            ),
          ),
        );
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
      Get.snackbar('Exported', '${saved.name} (${Formatters.fileSize(saved.sizeBytes)})');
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
                    _endRow = 0;
                    _endCol = 0;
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
            TextField(controller: findCtrl, decoration: const InputDecoration(labelText: 'Find')),
            const SizedBox(height: 10),
            TextField(controller: repCtrl, decoration: const InputDecoration(labelText: 'Replace with')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Replace All')),
        ],
      ),
    );
    if (ok == true && findCtrl.text.isNotEmpty) {
      _pushUndo();
      var count = 0;
      setState(() {
        for (final k in _sheet.cells.keys.toList()) {
          final cell = _sheet.cells[k]!;
          if (cell.raw.contains(findCtrl.text)) {
            _sheet.cells[k] = cell.copyWith(raw: cell.raw.replaceAll(findCtrl.text, repCtrl.text));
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
                'Tap any function to start writing. While typing a formula, tap any cell on the grid to insert its reference automatically!',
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
                          _formulaCtrl.selection = TextSelection.collapsed(
                            offset: _formulaCtrl.text.length,
                          );
                          _formulaFocus.requestFocus();
                        },
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
      ),
    );
  }

  String _selectionStatsText() {
    final nums = <double>[];
    var nonEmpty = 0;
    if (_hasMultiSelection) {
      for (var r = _minR; r <= _maxR; r++) {
        for (var c = _minC; c <= _maxC; c++) {
          final v = _engine.evaluate(_sheet, r, c);
          if (v != null && v != '') nonEmpty++;
          if (v is num) nums.add(v.toDouble());
        }
      }
    } else {
      final startR = _sheet.freezeHeader ? 1 : 0;
      for (var r = startR; r < _sheet.rows; r++) {
        final v = _engine.evaluate(_sheet, r, _selCol);
        if (v != null && v != '') nonEmpty++;
        if (v is num) nums.add(v.toDouble());
      }
    }
    final scope = _hasMultiSelection ? _selectionLabel : 'Col ${SheetData.colLabel(_selCol)}';
    if (nums.isEmpty) return '$scope • Count: $nonEmpty';
    final sum = nums.fold<double>(0, (s, n) => s + n);
    final avg = sum / nums.length;
    final mn = nums.reduce(math.min);
    final mx = nums.reduce(math.max);
    return '$scope • SUM: ${sum.toStringAsFixed(0)}  AVG: ${avg.toStringAsFixed(1)}  MIN: ${mn.toStringAsFixed(0)}  MAX: ${mx.toStringAsFixed(0)}  COUNT: ${nums.length}';
  }

  KeyEventResult _handleKeyEvent(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent || _inlineEditing || _formulaFocus.hasFocus) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final ctrl = HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    final shift = HardwareKeyboard.instance.isShiftPressed;

    if (ctrl && key == LogicalKeyboardKey.keyC) {
      _copySelection();
      return KeyEventResult.handled;
    }
    if (ctrl && key == LogicalKeyboardKey.keyX) {
      _copySelection(cut: true);
      return KeyEventResult.handled;
    }
    if (ctrl && key == LogicalKeyboardKey.keyV) {
      _pasteClipboard();
      return KeyEventResult.handled;
    }
    if (ctrl && key == LogicalKeyboardKey.keyZ) {
      _undo();
      return KeyEventResult.handled;
    }
    if (ctrl && key == LogicalKeyboardKey.keyY) {
      _redo();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.delete || key == LogicalKeyboardKey.backspace) {
      _clearSelectionContents();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.f2) {
      _startInlineEdit();
      return KeyEventResult.handled;
    }

    int dr = 0;
    int dc = 0;
    if (key == LogicalKeyboardKey.arrowDown) dr = 1;
    if (key == LogicalKeyboardKey.arrowUp) dr = -1;
    if (key == LogicalKeyboardKey.arrowRight || key == LogicalKeyboardKey.tab) dc = 1;
    if (key == LogicalKeyboardKey.arrowLeft) dc = -1;
    if (dr != 0 || dc != 0) {
      setState(() {
        if (shift) {
          _endRow = (_endRow + dr).clamp(0, _sheet.rows - 1);
          _endCol = (_endCol + dc).clamp(0, _sheet.cols - 1);
        } else {
          _selRow = (_selRow + dr).clamp(0, _sheet.rows - 1);
          _selCol = (_selCol + dc).clamp(0, _sheet.cols - 1);
          _endRow = _selRow;
          _endCol = _selCol;
          _syncFormulaBar();
        }
      });
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  List<int> _visibleRowIndices() {
    final q = _filterQuery.trim().toLowerCase();
    if (q.isEmpty) return List<int>.generate(_sheet.rows, (i) => i);
    final result = <int>[];
    for (var r = 0; r < _sheet.rows; r++) {
      if (_sheet.freezeHeader && r == 0) {
        result.add(r);
        continue;
      }
      var match = false;
      for (var c = 0; c < _sheet.cols; c++) {
        final v = _engine.evaluate(_sheet, r, c);
        if (v.toString().toLowerCase().contains(q)) {
          match = true;
          break;
        }
      }
      if (match) result.add(r);
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final selCell = _sheet.getCell(_selRow, _selCol);
    final selStyle = selCell.style;
    final selEval = _engine.evaluate(_sheet, _selRow, _selCol);
    final selErr = selEval is FormulaError ? selEval : null;
    final scheme = Theme.of(context).colorScheme;
    final visibleRows = _visibleRowIndices();

    return Scaffold(
      appBar: AppBar(
        title: Text(_workbook.title, overflow: TextOverflow.ellipsis),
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
            icon: Icons.bar_chart_rounded,
            label: 'Chart',
            onPressed: _showQuickChartDialog,
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
          ),
          LabeledToolButton(
            icon: _showFilterBar
                ? Icons.filter_alt_rounded
                : Icons.filter_alt_outlined,
            label: 'Filter',
            isSelected: _showFilterBar,
            onPressed: () => setState(() {
              _showFilterBar = !_showFilterBar;
              if (!_showFilterBar) _filterQuery = '';
            }),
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
                  await _importFile();
                case 'find':
                  await _showFindReplaceDialog();
                case 'copy':
                  _copySelection();
                case 'cut':
                  _copySelection(cut: true);
                case 'paste':
                  _pasteClipboard();
                case 'merge':
                  _toggleMerge();
                case 'autosum':
                  _autoSum();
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
                  _updateSelectionStyle((_) => const CellStyleData());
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
              const PopupMenuItem(value: 'copy', child: Text('Copy Range')),
              const PopupMenuItem(value: 'cut', child: Text('Cut Range')),
              const PopupMenuItem(value: 'paste', child: Text('Paste Here')),
              const PopupMenuItem(value: 'merge', child: Text('Merge / Unmerge Cells')),
              const PopupMenuDivider(),
              const PopupMenuItem(value: 'autosum', child: Text('AutoSum (Σ)')),
              const PopupMenuItem(value: 'sort_asc', child: Text('Sort Column A → Z')),
              const PopupMenuItem(value: 'sort_desc', child: Text('Sort Column Z → A')),
              const PopupMenuItem(value: 'fill_down', child: Text('Autofill Down…')),
              const PopupMenuItem(value: 'cond', child: Text('Conditional Highlight…')),
              const PopupMenuItem(value: 'dropdown', child: Text('Dropdown Validation…')),
              const PopupMenuDivider(),
              const PopupMenuItem(value: 'insert_row', child: Text('Insert Row Above')),
              const PopupMenuItem(value: 'delete_row', child: Text('Delete Selected Row(s)')),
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
      body: Focus(
        focusNode: _gridFocus,
        autofocus: true,
        onKeyEvent: _handleKeyEvent,
        child: Column(
          children: [
            if (_busy) const LinearProgressIndicator(),

            if (_showFilterBar)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 4, 10, 2),
                child: TextField(
                  decoration: InputDecoration(
                    hintText: 'Filter rows matching text…',
                    prefixIcon: const Icon(Icons.filter_list_rounded, size: 18),
                    isDense: true,
                    suffixIcon: _filterQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () => setState(() => _filterQuery = ''),
                          )
                        : null,
                  ),
                  onChanged: (v) => setState(() => _filterQuery = v),
                ),
              ),

            // Formula bar with live preview & dropdown picker
            Container(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
              color: Theme.of(context).cardTheme.color,
              child: Row(
                children: [
                  Container(
                    constraints: const BoxConstraints(minWidth: 52),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      _selectionLabel,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: scheme.onPrimaryContainer,
                        fontSize: 11.5,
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
                            hint: const Text('Choose value…'),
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
                            focusNode: _formulaFocus,
                            style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                            decoration: const InputDecoration(
                              hintText: 'Value or =SUM(B2:B6) — tap cells to reference',
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                            ),
                            onSubmitted: (_) => _commitFormulaBar(moveDown: true),
                          ),
                  ),
                  if (selErr != null)
                    Tooltip(
                      message: FormulaEngine.errorExplanation(selErr.code),
                      child: const Padding(
                        padding: EdgeInsets.only(left: 6),
                        child: Icon(Icons.error_outline_rounded, color: Colors.red, size: 20),
                      ),
                    ),
                  const SizedBox(width: 4),
                  IconButton.filledTonal(
                    tooltip: 'Apply',
                    visualDensity: VisualDensity.compact,
                    onPressed: _commitFormulaBar,
                    icon: const Icon(Icons.check_rounded, size: 18),
                  ),
                ],
              ),
            ),

            // Ribbon Row 1: Formatting (all tools clearly labeled)
            SizedBox(
              height: 50,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                children: [
                  Center(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () async {
                        final picked = await FontPickerSheet.show(
                          context,
                          selectedFont: selStyle.fontFamily,
                          title: 'Cell Font (${OfficeFonts.all.length} fonts)',
                        );
                        if (picked != null) {
                          _updateSelectionStyle((s) => s.copyWith(fontFamily: picked));
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                        decoration: BoxDecoration(
                          color: Theme.of(context).cardTheme.color,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: Theme.of(context).colorScheme.outlineVariant,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 108),
                              child: Text(
                                selStyle.fontFamily,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: selStyle.flutterFontFamily,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: 2),
                            const Icon(Icons.arrow_drop_down_rounded, size: 18),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Center(
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<double>(
                        value: [10.0, 11.0, 12.5, 14.0, 16.0, 18.0].contains(selStyle.fontSize)
                            ? selStyle.fontSize
                            : 12.5,
                        isDense: true,
                        items: [10.0, 11.0, 12.5, 14.0, 16.0, 18.0]
                            .map((sz) => DropdownMenuItem(value: sz, child: Text('${sz.round()}pt', style: const TextStyle(fontSize: 12))))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) _updateSelectionStyle((s) => s.copyWith(fontSize: v));
                        },
                      ),
                    ),
                  ),
                  const VerticalDivider(width: 8),
                  LabeledToolButton(
                    icon: Icons.format_bold_rounded,
                    label: 'Bold',
                    isSelected: selStyle.bold,
                    onPressed: () => _updateSelectionStyle((s) => s.copyWith(bold: !s.bold)),
                  ),
                  LabeledToolButton(
                    icon: Icons.format_italic_rounded,
                    label: 'Italic',
                    isSelected: selStyle.italic,
                    onPressed: () => _updateSelectionStyle((s) => s.copyWith(italic: !s.italic)),
                  ),
                  LabeledToolButton(
                    icon: Icons.format_underlined_rounded,
                    label: 'Under',
                    isSelected: selStyle.underline,
                    onPressed: () => _updateSelectionStyle((s) => s.copyWith(underline: !s.underline)),
                  ),
                  LabeledToolButton(
                    icon: Icons.strikethrough_s_rounded,
                    label: 'Strike',
                    isSelected: selStyle.strikethrough,
                    onPressed: () => _updateSelectionStyle((s) => s.copyWith(strikethrough: !s.strikethrough)),
                  ),
                  LabeledToolButton(
                    icon: Icons.format_color_fill_rounded,
                    label: 'Colors',
                    iconColor: const Color(0xFFCA8A04),
                    onPressed: _showCellHighlighterSheet,
                  ),
                  ...CellStyleData.fillPresets.take(4).map(
                        (p) => Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2.5, vertical: 13),
                          child: InkWell(
                            onTap: () => _updateSelectionStyle((s) => s.copyWith(bgColorHex: p.hex)),
                            child: Tooltip(
                              message: 'Fill ${p.name}',
                              child: Container(
                                width: 19,
                                height: 19,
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
                  const VerticalDivider(width: 8),
                  LabeledToolButton(
                    icon: Icons.border_all_rounded,
                    label: 'Border',
                    isSelected: selStyle.hasBorder,
                    iconSize: 18,
                    onPressed: () => _updateSelectionStyle((s) => s.copyWith(hasBorder: !s.hasBorder)),
                  ),
                  LabeledToolButton(
                    icon: Icons.merge_type_rounded,
                    label: 'Merge',
                    isSelected: _sheet.mergeFor(_selRow, _selCol) != null,
                    iconSize: 18,
                    onPressed: _toggleMerge,
                  ),
                  LabeledToolButton(
                    icon: Icons.format_align_left_rounded,
                    label: 'Left',
                    isSelected: selStyle.align == CellAlign.left,
                    iconSize: 18,
                    onPressed: () => _updateSelectionStyle((s) => s.copyWith(align: CellAlign.left)),
                  ),
                  LabeledToolButton(
                    icon: Icons.format_align_center_rounded,
                    label: 'Center',
                    isSelected: selStyle.align == CellAlign.center,
                    iconSize: 18,
                    onPressed: () => _updateSelectionStyle((s) => s.copyWith(align: CellAlign.center)),
                  ),
                  LabeledToolButton(
                    icon: Icons.format_align_right_rounded,
                    label: 'Right',
                    isSelected: selStyle.align == CellAlign.right,
                    iconSize: 18,
                    onPressed: () => _updateSelectionStyle((s) => s.copyWith(align: CellAlign.right)),
                  ),
                ],
              ),
            ),

            // Ribbon Row 2: Formats & Sheets-style quick actions
            SizedBox(
              height: 36,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                children: [
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(Icons.copy_rounded, size: 13),
                    label: const Text('Copy', style: TextStyle(fontSize: 11)),
                    onPressed: _copySelection,
                  ),
                  const SizedBox(width: 4),
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(Icons.paste_rounded, size: 13),
                    label: const Text('Paste', style: TextStyle(fontSize: 11)),
                    onPressed: _clipboard != null ? _pasteClipboard : null,
                  ),
                  const SizedBox(width: 4),
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(Icons.functions_rounded, size: 13),
                    label: const Text('Σ Sum', style: TextStyle(fontSize: 11)),
                    onPressed: _autoSum,
                  ),
                  const SizedBox(width: 4),
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(Icons.sort_by_alpha_rounded, size: 13),
                    label: const Text('Sort', style: TextStyle(fontSize: 11)),
                    onPressed: () => _sortActiveColumn(ascending: true),
                  ),
                  const SizedBox(width: 4),
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(Icons.south_rounded, size: 13),
                    label: const Text('Fill Down', style: TextStyle(fontSize: 11)),
                    onPressed: _showAutofillDialog,
                  ),
                  const SizedBox(width: 6),
                  ...CellFormatType.values.map(
                    (fmt) => Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: ChoiceChip(
                        visualDensity: VisualDensity.compact,
                        label: Text(
                          fmt.name == 'percentage' ? '%' : fmt.label.split(' ').first,
                          style: const TextStyle(fontSize: 11),
                        ),
                        selected: selStyle.format == fmt,
                        onSelected: (_) => _updateSelectionStyle((s) => s.copyWith(format: fmt)),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // TRUE STICKY-HEADER SPREADSHEET GRID
            Expanded(
              child: Column(
                children: [
                  // Top row: Select-All corner + horizontally synced Column Headers (with drag-to-resize!)
                  Row(
                    children: [
                      InkWell(
                        onTap: () => setState(() {
                          _selRow = 0;
                          _selCol = 0;
                          _endRow = _sheet.rows - 1;
                          _endCol = _sheet.cols - 1;
                        }),
                        child: Container(
                          width: _rowHeaderW,
                          height: _colHeaderH,
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHighest,
                            border: Border.all(color: scheme.outlineVariant, width: 0.5),
                          ),
                          child: Icon(
                            Icons.select_all_rounded,
                            size: 14,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      Expanded(
                        child: SingleChildScrollView(
                          controller: _hHeaderScroll,
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: List.generate(_sheet.cols, (c) {
                              final colW = _sheet.colWidths[c] ?? _defaultColW;
                              final active = c >= _minC && c <= _maxC;
                              return SizedBox(
                                width: colW,
                                height: _colHeaderH,
                                child: Stack(
                                  children: [
                                    InkWell(
                                      onTap: () => setState(() {
                                        _selRow = 0;
                                        _endRow = _sheet.rows - 1;
                                        _selCol = c;
                                        _endCol = c;
                                        _syncFormulaBar();
                                      }),
                                      child: Container(
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: active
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
                                            color: active
                                                ? scheme.onPrimaryContainer
                                                : scheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ),
                                    ),
                                    // Drag handle to resize column width like Excel / Sheets
                                    Positioned(
                                      right: 0,
                                      top: 0,
                                      bottom: 0,
                                      width: 10,
                                      child: GestureDetector(
                                        behavior: HitTestBehavior.translucent,
                                        onHorizontalDragUpdate: (d) {
                                          setState(() {
                                            final next = ((_sheet.colWidths[c] ?? _defaultColW) + d.delta.dx)
                                                .clamp(56.0, 280.0);
                                            _sheet.colWidths[c] = next;
                                          });
                                        },
                                        child: const MouseRegion(
                                          cursor: SystemMouseCursors.resizeColumn,
                                          child: SizedBox.expand(),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }),
                          ),
                        ),
                      ),
                    ],
                  ),

                  // Body: vertically synced Row Numbers + bi-directional Data Cells
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Sticky row numbers
                        SizedBox(
                          width: _rowHeaderW,
                          child: SingleChildScrollView(
                            controller: _vHeaderScroll,
                            child: Column(
                              children: visibleRows.map((r) {
                                final h = _sheet.rowHeights[r] ?? _defaultRowH;
                                final active = r >= _minR && r <= _maxR;
                                return InkWell(
                                  onTap: () => setState(() {
                                    _selRow = r;
                                    _endRow = r;
                                    _selCol = 0;
                                    _endCol = _sheet.cols - 1;
                                    _syncFormulaBar();
                                  }),
                                  child: Container(
                                    width: _rowHeaderW,
                                    height: h,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: active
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
                                        color: active
                                            ? scheme.onPrimaryContainer
                                            : scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                        ),

                        // Scrollable grid body
                        Expanded(
                          child: SingleChildScrollView(
                            controller: _vBodyScroll,
                            child: SingleChildScrollView(
                              controller: _hBodyScroll,
                              scrollDirection: Axis.horizontal,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: visibleRows.map((r) {
                                  final rowH = _sheet.rowHeights[r] ?? _defaultRowH;
                                  final isFrozenHdr = _sheet.freezeHeader && r == 0;
                                  return Row(
                                    children: List.generate(_sheet.cols, (c) {
                                      final merge = _sheet.mergeFor(r, c);
                                      if (merge != null && !merge.isAnchor(r, c)) {
                                        return const SizedBox.shrink();
                                      }
                                      var cellW = _sheet.colWidths[c] ?? _defaultColW;
                                      if (merge != null) {
                                        cellW = 0;
                                        for (var mc = merge.startCol; mc <= merge.endCol; mc++) {
                                          cellW += _sheet.colWidths[mc] ?? _defaultColW;
                                        }
                                      }

                                      final isAnchor = r == _selRow && c == _selCol;
                                      final inRange = r >= _minR &&
                                          r <= _maxR &&
                                          c >= _minC &&
                                          c <= _maxC;
                                      final isEditingHere = isAnchor && _inlineEditing;
                                      final cell = _sheet.getCell(r, c);
                                      final eval = _engine.evaluate(_sheet, r, c);
                                      final display = _engine.formatValue(eval, cell.style);
                                      final isErr = eval is FormulaError;
                                      final isNum = eval is num;

                                      final alignment = switch (cell.style.align) {
                                        CellAlign.center => Alignment.center,
                                        CellAlign.right => Alignment.centerRight,
                                        CellAlign.left => isNum
                                            ? Alignment.centerRight
                                            : Alignment.centerLeft,
                                      };

                                      Color? bg = cell.style.bgColorHex != null
                                          ? Color(cell.style.bgColorHex!)
                                          : isFrozenHdr
                                              ? scheme.surfaceContainerLow
                                              : null;
                                      if (inRange && !isAnchor) {
                                        bg = Color.alphaBlend(
                                          scheme.primary.withValues(alpha: 0.14),
                                          bg ?? Colors.transparent,
                                        );
                                      }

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

                                      return GestureDetector(
                                        onTap: () => _onCellTap(r, c),
                                        onDoubleTap: () {
                                          _selRow = r;
                                          _selCol = c;
                                          _endRow = r;
                                          _endCol = c;
                                          _startInlineEdit();
                                        },
                                        onLongPress: () => _extendSelectionTo(r, c),
                                        child: Container(
                                          width: cellW,
                                          height: rowH,
                                          padding: isEditingHere
                                              ? EdgeInsets.zero
                                              : const EdgeInsets.symmetric(horizontal: 6),
                                          alignment: alignment,
                                          decoration: BoxDecoration(
                                            color: bg,
                                            border: Border.all(
                                              color: isAnchor
                                                  ? scheme.primary
                                                  : cell.style.hasBorder
                                                      ? scheme.onSurface
                                                      : scheme.outlineVariant,
                                              width: isAnchor ? 2 : 0.5,
                                            ),
                                          ),
                                          child: isEditingHere
                                              ? TextField(
                                                  controller: _inlineCtrl,
                                                  focusNode: _inlineFocus,
                                                  style: TextStyle(
                                                    fontFamily: cell.style.flutterFontFamily,
                                                    fontSize: cell.style.fontSize,
                                                  ),
                                                  decoration: const InputDecoration(
                                                    border: InputBorder.none,
                                                    enabledBorder: InputBorder.none,
                                                    focusedBorder: InputBorder.none,
                                                    filled: false,
                                                    isDense: true,
                                                    contentPadding: EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 6,
                                                    ),
                                                  ),
                                                  onChanged: (v) => _formulaCtrl.text = v,
                                                  onSubmitted: (_) => _commitInlineEdit(moveDown: true),
                                                )
                                              : Text(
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
                                  );
                                }).toList(),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Live Range / Column Quick Stats bar
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.65),
              child: Text(
                _selectionStatsText(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),

            // Multi-sheet tab bar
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
                                _endRow = 0;
                                _endCol = 0;
                                _inlineEditing = false;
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
                        if (v == 'dup') _duplicateSheet();
                        if (v == 'delete') _deleteCurrentSheet();
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'rename', child: Text('Rename Sheet')),
                        PopupMenuItem(value: 'dup', child: Text('Duplicate Sheet')),
                        PopupMenuItem(value: 'delete', child: Text('Delete Sheet')),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SheetChartPainter extends CustomPainter {
  final List<({String label, double value})> items;
  final bool isLine;
  final Color primary;
  final Color textColor;
  final Color gridColor;

  _SheetChartPainter({
    required this.items,
    required this.isLine,
    required this.primary,
    required this.textColor,
    required this.gridColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (items.isEmpty) return;
    const padL = 12.0;
    const padR = 12.0;
    const padT = 18.0;
    const padB = 34.0;
    final chartW = size.width - padL - padR;
    final chartH = size.height - padT - padB;

    final maxVal = items.map((e) => e.value).reduce(math.max);
    final minVal = math.min(0.0, items.map((e) => e.value).reduce(math.min));
    final span = (maxVal - minVal).abs() < 1e-9 ? 1.0 : (maxVal - minVal);

    // Baseline grid lines
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 0.8;
    for (var i = 0; i <= 4; i++) {
      final y = padT + chartH * (i / 4);
      canvas.drawLine(Offset(padL, y), Offset(size.width - padR, y), gridPaint);
    }

    final slotW = chartW / items.length;
    final zeroY = padT + chartH * ((maxVal - 0.0) / span);

    if (isLine) {
      final path = Path();
      for (var i = 0; i < items.length; i++) {
        final x = padL + slotW * i + slotW / 2;
        final y = padT + chartH * ((maxVal - items[i].value) / span);
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = primary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6,
      );
      for (var i = 0; i < items.length; i++) {
        final x = padL + slotW * i + slotW / 2;
        final y = padT + chartH * ((maxVal - items[i].value) / span);
        canvas.drawCircle(Offset(x, y), 4.5, Paint()..color = primary);
      }
    } else {
      final barW = (slotW * 0.62).clamp(10.0, 48.0);
      for (var i = 0; i < items.length; i++) {
        final x = padL + slotW * i + (slotW - barW) / 2;
        final valY = padT + chartH * ((maxVal - items[i].value) / span);
        final rect = Rect.fromLTRB(
          x,
          math.min(valY, zeroY),
          x + barW,
          math.max(valY, zeroY),
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(5)),
          Paint()..color = items[i].value < 0 ? Colors.red : primary,
        );
      }
    }

    for (var i = 0; i < items.length; i++) {
      final lbl = items[i].label.length > 7
          ? '${items[i].label.substring(0, 6)}…'
          : items[i].label;
      final tp = TextPainter(
        text: TextSpan(
          text: lbl,
          style: TextStyle(color: textColor, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: slotW);
      tp.paint(
        canvas,
        Offset(padL + slotW * i + (slotW - tp.width) / 2, size.height - 22),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SheetChartPainter oldDelegate) => true;
}
