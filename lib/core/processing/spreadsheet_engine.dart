import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:xml/xml.dart';
import '../errors/app_exceptions.dart';

enum CellFormatType {
  general('General'),
  number('Number'),
  currency('Currency (₹)'),
  percentage('Percent (%)'),
  date('Date');

  final String label;
  const CellFormatType(this.label);
}

enum CellAlign { left, center, right }

class CellStyleData {
  final bool bold;
  final bool italic;
  final bool underline;
  final bool strikethrough;
  final String fontFamily;
  final double fontSize;
  final int? textColorHex;
  final int? bgColorHex;
  final CellAlign align;
  final CellFormatType format;
  final bool hasBorder;

  static const List<String> fontFamilies = [
    'Sans',
    'Serif',
    'Monospace',
    'Times',
    'Courier',
    'Helvetica',
  ];

  static const List<({String name, int hex})> fillPresets = [
    (name: 'Yellow', hex: 0xFFFEF08A),
    (name: 'Mint', hex: 0xFFBBF7D0),
    (name: 'Sky', hex: 0xFFBAE6FD),
    (name: 'Rose', hex: 0xFFFBCFE8),
    (name: 'Lavender', hex: 0xFFDDD6FE),
    (name: 'Peach', hex: 0xFFFED7AA),
    (name: 'Amber', hex: 0xFFFDE68A),
    (name: 'Light Gray', hex: 0xFFE2E8F0),
    (name: 'Indigo', hex: 0xFF3F51B5),
  ];

  static const List<({String name, int hex})> textColorPresets = [
    (name: 'Black', hex: 0xFF0F172A),
    (name: 'Red', hex: 0xFFB91C1C),
    (name: 'Green', hex: 0xFF15803D),
    (name: 'Blue', hex: 0xFF1D4ED8),
    (name: 'Indigo', hex: 0xFF3F51B5),
    (name: 'Purple', hex: 0xFF6D28D9),
    (name: 'Orange', hex: 0xFFC2410C),
    (name: 'White', hex: 0xFFFFFFFF),
  ];

  const CellStyleData({
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.strikethrough = false,
    this.fontFamily = 'Sans',
    this.fontSize = 12.5,
    this.textColorHex,
    this.bgColorHex,
    this.align = CellAlign.left,
    this.format = CellFormatType.general,
    this.hasBorder = false,
  });

  CellStyleData copyWith({
    bool? bold,
    bool? italic,
    bool? underline,
    bool? strikethrough,
    String? fontFamily,
    double? fontSize,
    int? textColorHex,
    int? bgColorHex,
    bool clearBg = false,
    bool clearText = false,
    CellAlign? align,
    CellFormatType? format,
    bool? hasBorder,
  }) {
    return CellStyleData(
      bold: bold ?? this.bold,
      italic: italic ?? this.italic,
      underline: underline ?? this.underline,
      strikethrough: strikethrough ?? this.strikethrough,
      fontFamily: fontFamily ?? this.fontFamily,
      fontSize: fontSize ?? this.fontSize,
      textColorHex: clearText ? null : (textColorHex ?? this.textColorHex),
      bgColorHex: clearBg ? null : (bgColorHex ?? this.bgColorHex),
      align: align ?? this.align,
      format: format ?? this.format,
      hasBorder: hasBorder ?? this.hasBorder,
    );
  }

  String get flutterFontFamily => switch (fontFamily) {
        'Serif' => 'serif',
        'Monospace' => 'monospace',
        'Times' => 'Times New Roman',
        'Courier' => 'Courier',
        'Helvetica' => 'Helvetica',
        _ => 'sans-serif',
      };

  Map<String, dynamic> toMap() => {
        'bold': bold,
        'italic': italic,
        'underline': underline,
        'strikethrough': strikethrough,
        'fontFamily': fontFamily,
        'fontSize': fontSize,
        'textColorHex': textColorHex,
        'bgColorHex': bgColorHex,
        'align': align.name,
        'format': format.name,
        'hasBorder': hasBorder,
      };

  factory CellStyleData.fromMap(Map<String, dynamic> m) => CellStyleData(
        bold: (m['bold'] as bool?) ?? false,
        italic: (m['italic'] as bool?) ?? false,
        underline: (m['underline'] as bool?) ?? false,
        strikethrough: (m['strikethrough'] as bool?) ?? false,
        fontFamily: (m['fontFamily'] as String?) ?? 'Sans',
        fontSize: (m['fontSize'] as num?)?.toDouble() ?? 12.5,
        textColorHex: (m['textColorHex'] as num?)?.toInt(),
        bgColorHex: (m['bgColorHex'] as num?)?.toInt(),
        align: CellAlign.values.firstWhere(
          (e) => e.name == m['align'],
          orElse: () => CellAlign.left,
        ),
        format: CellFormatType.values.firstWhere(
          (e) => e.name == m['format'],
          orElse: () => CellFormatType.general,
        ),
        hasBorder: (m['hasBorder'] as bool?) ?? false,
      );
}

class CellData {
  /// Raw user input (literal text, number string, or formula starting with `=`).
  final String raw;
  final CellStyleData style;
  final List<String> dropdownOptions;

  const CellData({
    this.raw = '',
    this.style = const CellStyleData(),
    this.dropdownOptions = const [],
  });

  bool get isFormula => raw.trimLeft().startsWith('=');

  CellData copyWith({
    String? raw,
    CellStyleData? style,
    List<String>? dropdownOptions,
  }) =>
      CellData(
        raw: raw ?? this.raw,
        style: style ?? this.style,
        dropdownOptions: dropdownOptions ?? this.dropdownOptions,
      );
}

class MergedRange {
  final int startRow;
  final int startCol;
  final int endRow;
  final int endCol;

  const MergedRange({
    required this.startRow,
    required this.startCol,
    required this.endRow,
    required this.endCol,
  });

  bool contains(int r, int c) =>
      r >= startRow && r <= endRow && c >= startCol && c <= endCol;

  bool isAnchor(int r, int c) => r == startRow && c == startCol;

  int get rowSpan => endRow - startRow + 1;
  int get colSpan => endCol - startCol + 1;

  bool overlaps(int r1, int c1, int r2, int c2) =>
      !(endRow < r1 || startRow > r2 || endCol < c1 || startCol > c2);

  String get label =>
      '${SheetData.cellRef(startRow, startCol)}:${SheetData.cellRef(endRow, endCol)}';
}

class SheetData {
  String name;
  int rows;
  int cols;
  final Map<String, CellData> cells; // key: "r,c" (0-based)
  final Map<int, double> colWidths;
  final Map<int, double> rowHeights;
  final List<MergedRange> mergedRanges;
  bool freezeHeader;
  int? tabColorHex;

  SheetData({
    required this.name,
    this.rows = 40,
    this.cols = 14,
    Map<String, CellData>? cells,
    Map<int, double>? colWidths,
    Map<int, double>? rowHeights,
    List<MergedRange>? mergedRanges,
    this.freezeHeader = false,
    this.tabColorHex,
  })  : cells = cells ?? {},
        colWidths = colWidths ?? {},
        rowHeights = rowHeights ?? {},
        mergedRanges = mergedRanges ?? [];

  static String key(int r, int c) => '$r,$c';

  CellData getCell(int r, int c) => cells[key(r, c)] ?? const CellData();

  MergedRange? mergeFor(int r, int c) {
    for (final m in mergedRanges) {
      if (m.contains(r, c)) return m;
    }
    return null;
  }

  void mergeSelection(int r1, int c1, int r2, int c2) {
    final sr = math.min(r1, r2);
    final er = math.max(r1, r2);
    final sc = math.min(c1, c2);
    final ec = math.max(c1, c2);
    if (sr == er && sc == ec) return;
    mergedRanges.removeWhere((m) => m.overlaps(sr, sc, er, ec));
    mergedRanges.add(
      MergedRange(startRow: sr, startCol: sc, endRow: er, endCol: ec),
    );
  }

  void unmergeSelection(int r1, int c1, int r2, int c2) {
    final sr = math.min(r1, r2);
    final er = math.max(r1, r2);
    final sc = math.min(c1, c2);
    final ec = math.max(c1, c2);
    mergedRanges.removeWhere((m) => m.overlaps(sr, sc, er, ec));
  }

  void setRaw(int r, int c, String raw) {
    final existing = getCell(r, c);
    if (raw.isEmpty && existing.style == const CellStyleData()) {
      cells.remove(key(r, c));
    } else {
      cells[key(r, c)] = existing.copyWith(raw: raw);
    }
    if (r >= rows) rows = r + 5;
    if (c >= cols) cols = c + 2;
  }

  void setStyle(int r, int c, CellStyleData style) {
    final existing = getCell(r, c);
    cells[key(r, c)] = existing.copyWith(style: style);
  }

  SheetData deepCopy() => SheetData(
        name: name,
        rows: rows,
        cols: cols,
        freezeHeader: freezeHeader,
        tabColorHex: tabColorHex,
        cells: Map<String, CellData>.from(cells),
        colWidths: Map<int, double>.from(colWidths),
        rowHeights: Map<int, double>.from(rowHeights),
        mergedRanges: List<MergedRange>.from(mergedRanges),
      );

  static String colLabel(int col) {
    var n = col;
    var s = '';
    do {
      s = String.fromCharCode(65 + (n % 26)) + s;
      n = (n ~/ 26) - 1;
    } while (n >= 0);
    return s;
  }

  static String cellRef(int r, int c) => '${colLabel(c)}${r + 1}';

  static (int row, int col)? parseCellRef(String ref) {
    final m = RegExp(r'^\$?([A-Za-z]+)\$?(\d+)$').firstMatch(ref.trim());
    if (m == null) return null;
    final colStr = m.group(1)!.toUpperCase();
    final rowNum = int.tryParse(m.group(2)!);
    if (rowNum == null || rowNum <= 0) return null;
    var col = 0;
    for (final code in colStr.codeUnits) {
      col = col * 26 + (code - 64);
    }
    return (rowNum - 1, col - 1);
  }
}

class WorkbookData {
  String title;
  final List<SheetData> sheets;

  WorkbookData({required this.title, required this.sheets});

  SheetData? findSheet(String name) {
    final lower = name.toLowerCase();
    for (final s in sheets) {
      if (s.name.toLowerCase() == lower) return s;
    }
    return null;
  }

  WorkbookData deepCopy() => WorkbookData(
        title: title,
        sheets: sheets.map((s) => s.deepCopy()).toList(),
      );
}

class FormulaError {
  final String code;
  const FormulaError(this.code);
  @override
  String toString() => code;
}

/// Complete formula engine supporting 27+ Excel functions, cross-sheet
/// references, dependency tracking, recalculation, and circular reference detection.
class FormulaEngine {
  final WorkbookData workbook;
  final Map<String, Object?> _cache = {};
  final Set<String> _visiting = {};
  final Map<String, Set<String>> dependencies = {};

  FormulaEngine(this.workbook);

  void invalidate() {
    _cache.clear();
    _visiting.clear();
    dependencies.clear();
  }

  String _cellKey(String sheetName, int r, int c) =>
      '${sheetName.toLowerCase()}!$r,$c';

  static String errorExplanation(String code) => switch (code) {
        '#CYCLE!' => 'Circular reference: cell references itself directly or indirectly.',
        '#DIV/0!' => 'Division by zero.',
        '#REF!' => 'Invalid cell or sheet reference.',
        '#NAME?' => 'Unrecognized function name or identifier.',
        '#N/A' => 'Lookup value not found.',
        _ => 'Formula syntax or value type error.',
      };

  /// Shifts relative cell references inside [formula] by ([dRow], [dCol]),
  /// leaving `$`-anchored column/row parts untouched (just like Excel/Sheets).
  static String shiftFormulaReferences(String formula, int dRow, int dCol) {
    if (!formula.trimLeft().startsWith('=')) return formula;
    final refPattern = RegExp(r'(?<![A-Za-z0-9_])(\$?)([A-Za-z]+)(\$?)(\d+)\b');
    return formula.replaceAllMapped(refPattern, (m) {
      final colAbs = m.group(1) == r'$';
      final colStr = m.group(2)!;
      final rowAbs = m.group(3) == r'$';
      final rowNum = int.parse(m.group(4)!);

      // Avoid shifting function names like LOG10 or ATAN2 if followed by '(' (rare here)
      var colIdx = 0;
      for (final code in colStr.toUpperCase().codeUnits) {
        colIdx = colIdx * 26 + (code - 64);
      }
      colIdx -= 1;

      final nextCol = colAbs ? colIdx : math.max(0, colIdx + dCol);
      final nextRow = rowAbs ? rowNum : math.max(1, rowNum + dRow);
      return '${colAbs ? r'$' : ''}${SheetData.colLabel(nextCol)}${rowAbs ? r'$' : ''}$nextRow';
    });
  }

  /// Evaluates a cell's raw value inside [sheet].
  Object? evaluate(SheetData sheet, int r, int c) {
    final ck = _cellKey(sheet.name, r, c);
    if (_cache.containsKey(ck)) return _cache[ck];
    if (_visiting.contains(ck)) {
      return const FormulaError('#CYCLE!');
    }

    final raw = sheet.getCell(r, c).raw.trim();
    if (raw.isEmpty) {
      _cache[ck] = '';
      return '';
    }
    if (!raw.startsWith('=')) {
      final parsed = _parseLiteral(raw);
      _cache[ck] = parsed;
      return parsed;
    }

    _visiting.add(ck);
    dependencies[ck] = {};
    Object? result;
    try {
      final expr = raw.substring(1).trim();
      final tokens = _tokenize(expr);
      final parser = _FormulaParser(tokens, this, sheet, ck);
      result = parser.parseExpression();
      if (!parser.isAtEnd) {
        result = const FormulaError('#VALUE!');
      }
    } on FormulaError catch (err) {
      result = err;
    } catch (_) {
      result = const FormulaError('#VALUE!');
    } finally {
      _visiting.remove(ck);
    }

    _cache[ck] = result;
    return result;
  }

  /// Formats an evaluated cell value according to [style].
  String formatValue(Object? val, CellStyleData style) {
    if (val == null || val == '') return '';
    if (val is FormulaError) return val.code;
    if (val is bool) return val ? 'TRUE' : 'FALSE';
    if (val is DateTime) {
      return DateFormat('yyyy-MM-dd').format(val);
    }
    if (val is num) {
      switch (style.format) {
        case CellFormatType.currency:
          return NumberFormat.currency(symbol: '₹', decimalDigits: 2)
              .format(val);
        case CellFormatType.percentage:
          return '${(val * 100).toStringAsFixed(1)}%';
        case CellFormatType.number:
          return NumberFormat('#,##0.00').format(val);
        case CellFormatType.date:
          final dt = DateTime(1899, 12, 30).add(Duration(days: val.round()));
          return DateFormat('yyyy-MM-dd').format(dt);
        case CellFormatType.general:
          if (val == val.roundToDouble() && val.abs() < 1e12) {
            return val.toInt().toString();
          }
          return val
              .toStringAsFixed(4)
              .replaceFirst(RegExp(r'0+$'), '')
              .replaceFirst(RegExp(r'\.$'), '');
      }
    }
    return val.toString();
  }

  Object? _parseLiteral(String raw) {
    final upper = raw.toUpperCase();
    if (upper == 'TRUE') return true;
    if (upper == 'FALSE') return false;
    final cleanNum = raw.replaceAll(',', '');
    if (cleanNum.endsWith('%')) {
      final n = double.tryParse(cleanNum.substring(0, cleanNum.length - 1));
      if (n != null) return n / 100.0;
    }
    final n = double.tryParse(cleanNum);
    if (n != null) return n;
    return raw;
  }

  Object? _resolveCell(
    SheetData currentSheet,
    String ownerKey,
    String? sheetName,
    int r,
    int c,
  ) {
    final target = sheetName != null ? workbook.findSheet(sheetName) : currentSheet;
    if (target == null) return const FormulaError('#REF!');
    dependencies.putIfAbsent(ownerKey, () => {}).add(_cellKey(target.name, r, c));
    return evaluate(target, r, c);
  }

  List<List<Object?>> _resolveRangeMatrix(
    SheetData currentSheet,
    String ownerKey,
    String? sheetName,
    int r1,
    int c1,
    int r2,
    int c2,
  ) {
    final target = sheetName != null ? workbook.findSheet(sheetName) : currentSheet;
    if (target == null) throw const FormulaError('#REF!');
    final loR = math.min(r1, r2);
    final hiR = math.max(r1, r2);
    final loC = math.min(c1, c2);
    final hiC = math.max(c1, c2);
    final matrix = <List<Object?>>[];
    for (var r = loR; r <= hiR; r++) {
      final row = <Object?>[];
      for (var c = loC; c <= hiC; c++) {
        dependencies
            .putIfAbsent(ownerKey, () => {})
            .add(_cellKey(target.name, r, c));
        row.add(evaluate(target, r, c));
      }
      matrix.add(row);
    }
    return matrix;
  }
}

enum _TokType { number, string, ident, ref, op, lparen, rparen, comma, colon, bang }

class _Tok {
  final _TokType type;
  final String lexeme;
  const _Tok(this.type, this.lexeme);
}

List<_Tok> _tokenize(String input) {
  final tokens = <_Tok>[];
  var i = 0;
  while (i < input.length) {
    final ch = input[i];
    if (ch.trim().isEmpty) {
      i++;
      continue;
    }
    if (ch == '(') {
      tokens.add(const _Tok(_TokType.lparen, '('));
      i++;
      continue;
    }
    if (ch == ')') {
      tokens.add(const _Tok(_TokType.rparen, ')'));
      i++;
      continue;
    }
    if (ch == ',') {
      tokens.add(const _Tok(_TokType.comma, ','));
      i++;
      continue;
    }
    if (ch == ':') {
      tokens.add(const _Tok(_TokType.colon, ':'));
      i++;
      continue;
    }
    if (ch == '!') {
      tokens.add(const _Tok(_TokType.bang, '!'));
      i++;
      continue;
    }
    if (ch == '"') {
      i++;
      final sb = StringBuffer();
      while (i < input.length) {
        if (input[i] == '"') {
          if (i + 1 < input.length && input[i + 1] == '"') {
            sb.write('"');
            i += 2;
          } else {
            i++;
            break;
          }
        } else {
          sb.write(input[i++]);
        }
      }
      tokens.add(_Tok(_TokType.string, sb.toString()));
      continue;
    }
    if (ch == "'") {
      // Quoted sheet name e.g. 'My Sheet'!A1
      i++;
      final sb = StringBuffer();
      while (i < input.length && input[i] != "'") {
        sb.write(input[i++]);
      }
      if (i < input.length) i++;
      tokens.add(_Tok(_TokType.ident, sb.toString()));
      continue;
    }
    if (i + 1 < input.length) {
      final two = input.substring(i, i + 2);
      if (two == '<>' || two == '<=' || two == '>=') {
        tokens.add(_Tok(_TokType.op, two));
        i += 2;
        continue;
      }
    }
    if ('+-*/^&=<%>'.contains(ch)) {
      tokens.add(_Tok(_TokType.op, ch));
      i++;
      continue;
    }
    if (RegExp(r'[0-9]').hasMatch(ch) || (ch == '.' && i + 1 < input.length && RegExp(r'[0-9]').hasMatch(input[i + 1]))) {
      final start = i;
      while (i < input.length && RegExp(r'[0-9.]').hasMatch(input[i])) {
        i++;
      }
      tokens.add(_Tok(_TokType.number, input.substring(start, i)));
      continue;
    }
    if (RegExp(r'[A-Za-z_$]').hasMatch(ch)) {
      final start = i;
      while (i < input.length && RegExp(r'[A-Za-z0-9_.$]').hasMatch(input[i])) {
        i++;
      }
      final word = input.substring(start, i);
      if (SheetData.parseCellRef(word) != null) {
        tokens.add(_Tok(_TokType.ref, word));
      } else {
        tokens.add(_Tok(_TokType.ident, word));
      }
      continue;
    }
    throw const FormulaError('#NAME?');
  }
  return tokens;
}

class _FormulaArg {
  final Object? scalar;
  final List<List<Object?>>? matrix;
  const _FormulaArg.scalar(this.scalar) : matrix = null;
  const _FormulaArg.matrix(this.matrix) : scalar = null;

  List<Object?> flatten() {
    if (matrix != null) {
      return [for (final row in matrix!) ...row];
    }
    return [scalar];
  }
}

class _FormulaParser {
  final List<_Tok> tokens;
  final FormulaEngine engine;
  final SheetData sheet;
  final String ownerKey;
  int pos = 0;

  _FormulaParser(this.tokens, this.engine, this.sheet, this.ownerKey);

  bool get isAtEnd => pos >= tokens.length;
  _Tok get peek => tokens[pos];
  _Tok advance() => tokens[pos++];

  bool matchOp(String op) {
    if (!isAtEnd && peek.type == _TokType.op && peek.lexeme == op) {
      pos++;
      return true;
    }
    return false;
  }

  Object? parseExpression() => parseComparison();

  Object? parseComparison() {
    var left = parseConcat();
    while (!isAtEnd &&
        peek.type == _TokType.op &&
        const {'=', '<>', '<', '<=', '>', '>='}.contains(peek.lexeme)) {
      final op = advance().lexeme;
      final right = parseConcat();
      if (left is FormulaError) return left;
      if (right is FormulaError) return right;
      left = _compare(left, right, op);
    }
    return left;
  }

  Object? parseConcat() {
    var left = parseAdd();
    while (matchOp('&')) {
      final right = parseAdd();
      if (left is FormulaError) return left;
      if (right is FormulaError) return right;
      left = '${_toStr(left)}${_toStr(right)}';
    }
    return left;
  }

  Object? parseAdd() {
    var left = parseMul();
    while (!isAtEnd &&
        peek.type == _TokType.op &&
        (peek.lexeme == '+' || peek.lexeme == '-')) {
      final op = advance().lexeme;
      final right = parseMul();
      if (left is FormulaError) return left;
      if (right is FormulaError) return right;
      final ln = _toNumOrErr(left);
      final rn = _toNumOrErr(right);
      if (ln is FormulaError) return ln;
      if (rn is FormulaError) return rn;
      left = op == '+' ? (ln as num) + (rn as num) : (ln as num) - (rn as num);
    }
    return left;
  }

  Object? parseMul() {
    var left = parsePow();
    while (!isAtEnd &&
        peek.type == _TokType.op &&
        (peek.lexeme == '*' || peek.lexeme == '/')) {
      final op = advance().lexeme;
      final right = parsePow();
      if (left is FormulaError) return left;
      if (right is FormulaError) return right;
      final ln = _toNumOrErr(left);
      final rn = _toNumOrErr(right);
      if (ln is FormulaError) return ln;
      if (rn is FormulaError) return rn;
      if (op == '/') {
        if ((rn as num) == 0) return const FormulaError('#DIV/0!');
        left = (ln as num) / rn;
      } else {
        left = (ln as num) * (rn as num);
      }
    }
    return left;
  }

  Object? parsePow() {
    var left = parseUnary();
    while (matchOp('^')) {
      final right = parseUnary();
      if (left is FormulaError) return left;
      if (right is FormulaError) return right;
      final ln = _toNumOrErr(left);
      final rn = _toNumOrErr(right);
      if (ln is FormulaError) return ln;
      if (rn is FormulaError) return rn;
      left = math.pow((ln as num).toDouble(), (rn as num).toDouble());
    }
    return left;
  }

  Object? parseUnary() {
    if (matchOp('-')) {
      final val = parseUnary();
      final n = _toNumOrErr(val);
      return n is FormulaError ? n : -(n as num);
    }
    if (matchOp('+')) {
      return parseUnary();
    }
    var val = parsePrimary();
    while (matchOp('%')) {
      final n = _toNumOrErr(val);
      val = n is FormulaError ? n : (n as num) / 100.0;
    }
    return val;
  }

  _FormulaArg parseArg() {
    // Check if argument is a cell range (with optional SheetName!).
    final saved = pos;
    String? sheetName;
    if (!isAtEnd &&
        (peek.type == _TokType.ident || peek.type == _TokType.ref) &&
        pos + 1 < tokens.length &&
        tokens[pos + 1].type == _TokType.bang) {
      sheetName = advance().lexeme;
      advance(); // consume '!'
    }

    if (!isAtEnd &&
        peek.type == _TokType.ref &&
        pos + 2 < tokens.length &&
        tokens[pos + 1].type == _TokType.colon &&
        tokens[pos + 2].type == _TokType.ref) {
      final start = SheetData.parseCellRef(advance().lexeme)!;
      advance(); // ':'
      final end = SheetData.parseCellRef(advance().lexeme)!;
      final mat = engine._resolveRangeMatrix(
        sheet,
        ownerKey,
        sheetName,
        start.$1,
        start.$2,
        end.$1,
        end.$2,
      );
      return _FormulaArg.matrix(mat);
    }

    pos = saved;
    return _FormulaArg.scalar(parseExpression());
  }

  Object? parsePrimary() {
    if (isAtEnd) return const FormulaError('#VALUE!');
    final tok = advance();

    if (tok.type == _TokType.number) {
      return double.tryParse(tok.lexeme) ?? const FormulaError('#VALUE!');
    }
    if (tok.type == _TokType.string) {
      return tok.lexeme;
    }
    if (tok.type == _TokType.lparen) {
      final v = parseExpression();
      if (!isAtEnd && peek.type == _TokType.rparen) advance();
      return v;
    }

    // Cross-sheet reference: SheetName!A1
    if ((tok.type == _TokType.ident || tok.type == _TokType.ref) &&
        !isAtEnd &&
        peek.type == _TokType.bang) {
      final sheetName = tok.lexeme;
      advance(); // '!'
      if (isAtEnd || peek.type != _TokType.ref) {
        return const FormulaError('#REF!');
      }
      final ref = SheetData.parseCellRef(advance().lexeme);
      if (ref == null) return const FormulaError('#REF!');
      return engine._resolveCell(sheet, ownerKey, sheetName, ref.$1, ref.$2);
    }

    if (tok.type == _TokType.ref) {
      final ref = SheetData.parseCellRef(tok.lexeme);
      if (ref == null) return const FormulaError('#REF!');
      return engine._resolveCell(sheet, ownerKey, null, ref.$1, ref.$2);
    }

    if (tok.type == _TokType.ident) {
      final upper = tok.lexeme.toUpperCase();
      if (upper == 'TRUE') return true;
      if (upper == 'FALSE') return false;

      if (!isAtEnd && peek.type == _TokType.lparen) {
        advance(); // '('
        final args = <_FormulaArg>[];
        if (!isAtEnd && peek.type != _TokType.rparen) {
          args.add(parseArg());
          while (!isAtEnd && peek.type == _TokType.comma) {
            advance();
            args.add(parseArg());
          }
        }
        if (!isAtEnd && peek.type == _TokType.rparen) advance();
        return _callFunction(upper, args);
      }
      return const FormulaError('#NAME?');
    }

    return const FormulaError('#VALUE!');
  }

  Object? _callFunction(String name, List<_FormulaArg> args) {
    List<num> numsOf(List<_FormulaArg> list) {
      final res = <num>[];
      for (final a in list) {
        for (final v in a.flatten()) {
          if (v is FormulaError) throw v;
          if (v is num) res.add(v);
          if (v is String) {
            // In range functions Excel ignores text cells, except direct numeric literals.
            if (a.matrix == null && v.trim().isNotEmpty) {
              final d = double.tryParse(v.trim());
              if (d != null) res.add(d);
            }
          }
        }
      }
      return res;
    }

    switch (name) {
      case 'SUM':
        return numsOf(args).fold<double>(0, (s, n) => s + n);
      case 'AVERAGE':
        final ns = numsOf(args);
        if (ns.isEmpty) return const FormulaError('#DIV/0!');
        return ns.fold<double>(0, (s, n) => s + n) / ns.length;
      case 'MIN':
        final ns = numsOf(args);
        return ns.isEmpty ? 0 : ns.reduce((a, b) => a < b ? a : b);
      case 'MAX':
        final ns = numsOf(args);
        return ns.isEmpty ? 0 : ns.reduce((a, b) => a > b ? a : b);
      case 'COUNT':
        return numsOf(args).length.toDouble();
      case 'COUNTA':
        var count = 0;
        for (final a in args) {
          for (final v in a.flatten()) {
            if (v != null && v != '') count++;
          }
        }
        return count.toDouble();
      case 'COUNTIF':
        if (args.length < 2) return const FormulaError('#VALUE!');
        final range = args[0].flatten();
        final criteria = args[1].scalar;
        return range.where((v) => _matchesCriteria(v, criteria)).length.toDouble();
      case 'COUNTIFS':
        if (args.length < 2 || args.length.isOdd) {
          return const FormulaError('#VALUE!');
        }
        final first = args[0].flatten();
        var count = 0;
        for (var i = 0; i < first.length; i++) {
          var ok = true;
          for (var p = 0; p < args.length; p += 2) {
            final vals = args[p].flatten();
            final v = i < vals.length ? vals[i] : '';
            if (!_matchesCriteria(v, args[p + 1].scalar)) {
              ok = false;
              break;
            }
          }
          if (ok) count++;
        }
        return count.toDouble();
      case 'SUMIF':
        if (args.length < 2) return const FormulaError('#VALUE!');
        final criteriaRange = args[0].flatten();
        final criteria = args[1].scalar;
        final sumRange = args.length >= 3 ? args[2].flatten() : criteriaRange;
        var sum = 0.0;
        for (var i = 0; i < criteriaRange.length; i++) {
          if (_matchesCriteria(criteriaRange[i], criteria) && i < sumRange.length) {
            final v = sumRange[i];
            if (v is num) sum += v.toDouble();
          }
        }
        return sum;
      case 'SUMIFS':
        if (args.length < 3 || (args.length - 1).isOdd) {
          return const FormulaError('#VALUE!');
        }
        final sumRange = args[0].flatten();
        var sum = 0.0;
        for (var i = 0; i < sumRange.length; i++) {
          var ok = true;
          for (var p = 1; p < args.length; p += 2) {
            final vals = args[p].flatten();
            final v = i < vals.length ? vals[i] : '';
            if (!_matchesCriteria(v, args[p + 1].scalar)) {
              ok = false;
              break;
            }
          }
          if (ok && sumRange[i] is num) sum += (sumRange[i] as num).toDouble();
        }
        return sum;
      case 'IF':
        if (args.length < 2) return const FormulaError('#VALUE!');
        final cond = _toBool(args[0].scalar);
        if (cond) return args[1].scalar;
        return args.length >= 3 ? args[2].scalar : false;
      case 'IFERROR':
        if (args.length < 2) return const FormulaError('#VALUE!');
        final val = args[0].scalar;
        return val is FormulaError ? args[1].scalar : val;
      case 'AND':
        for (final a in args) {
          for (final v in a.flatten()) {
            if (!_toBool(v)) return false;
          }
        }
        return true;
      case 'OR':
        for (final a in args) {
          for (final v in a.flatten()) {
            if (_toBool(v)) return true;
          }
        }
        return false;
      case 'ROUND':
        if (args.isEmpty) return const FormulaError('#VALUE!');
        final n = _toNumOrErr(args[0].scalar);
        if (n is FormulaError) return n;
        final digits = args.length >= 2
            ? ((_toNumOrErr(args[1].scalar) as num?)?.toInt() ?? 0)
            : 0;
        final factor = math.pow(10, digits).toDouble();
        return ((n as num).toDouble() * factor).round() / factor;
      case 'ABS':
        if (args.isEmpty) return const FormulaError('#VALUE!');
        final n = _toNumOrErr(args[0].scalar);
        return n is FormulaError ? n : (n as num).abs();
      case 'SQRT':
        if (args.isEmpty) return const FormulaError('#VALUE!');
        final n = _toNumOrErr(args[0].scalar);
        if (n is FormulaError) return n;
        if ((n as num) < 0) return const FormulaError('#VALUE!');
        return math.sqrt(n.toDouble());
      case 'PMT':
        if (args.length < 3) return const FormulaError('#VALUE!');
        final rate = (_toNumOrErr(args[0].scalar) as num).toDouble();
        final nper = (_toNumOrErr(args[1].scalar) as num).toDouble();
        final pv = (_toNumOrErr(args[2].scalar) as num).toDouble();
        if (nper <= 0) return const FormulaError('#DIV/0!');
        if (rate == 0) return -pv / nper;
        final f = math.pow(1 + rate, nper);
        return -(pv * rate * f) / (f - 1);
      case 'VLOOKUP':
        if (args.length < 3 || args[1].matrix == null) {
          return const FormulaError('#VALUE!');
        }
        final needle = args[0].scalar;
        final table = args[1].matrix!;
        final colIdx = (_toNumOrErr(args[2].scalar) as num).toInt() - 1;
        if (colIdx < 0) return const FormulaError('#REF!');
        for (final row in table) {
          if (row.isEmpty) continue;
          if (_valuesEqual(row[0], needle)) {
            if (colIdx >= row.length) return const FormulaError('#REF!');
            return row[colIdx];
          }
        }
        return const FormulaError('#N/A');
      case 'HLOOKUP':
        if (args.length < 3 || args[1].matrix == null) {
          return const FormulaError('#VALUE!');
        }
        final needle = args[0].scalar;
        final table = args[1].matrix!;
        final rowIdx = (_toNumOrErr(args[2].scalar) as num).toInt() - 1;
        if (table.isEmpty || rowIdx < 0 || rowIdx >= table.length) {
          return const FormulaError('#REF!');
        }
        final header = table[0];
        for (var c = 0; c < header.length; c++) {
          if (_valuesEqual(header[c], needle)) {
            return c < table[rowIdx].length ? table[rowIdx][c] : '';
          }
        }
        return const FormulaError('#N/A');
      case 'XLOOKUP':
        if (args.length < 3) return const FormulaError('#VALUE!');
        final needle = args[0].scalar;
        final lookup = args[1].flatten();
        final ret = args[2].flatten();
        for (var i = 0; i < lookup.length; i++) {
          if (_valuesEqual(lookup[i], needle)) {
            return i < ret.length ? ret[i] : '';
          }
        }
        return args.length >= 4 ? args[3].scalar : const FormulaError('#N/A');
      case 'CONCAT':
        return args
            .expand((a) => a.flatten())
            .map(_toStr)
            .join();
      case 'LEFT':
        if (args.isEmpty) return const FormulaError('#VALUE!');
        final s = _toStr(args[0].scalar);
        final count = args.length >= 2
            ? (_toNumOrErr(args[1].scalar) as num).toInt().clamp(0, s.length)
            : math.min(1, s.length);
        return s.substring(0, count);
      case 'RIGHT':
        if (args.isEmpty) return const FormulaError('#VALUE!');
        final s = _toStr(args[0].scalar);
        final count = args.length >= 2
            ? (_toNumOrErr(args[1].scalar) as num).toInt().clamp(0, s.length)
            : math.min(1, s.length);
        return s.substring(s.length - count);
      case 'MID':
        if (args.length < 3) return const FormulaError('#VALUE!');
        final s = _toStr(args[0].scalar);
        final start =
            ((_toNumOrErr(args[1].scalar) as num).toInt() - 1).clamp(0, s.length);
        final len = (_toNumOrErr(args[2].scalar) as num)
            .toInt()
            .clamp(0, s.length - start);
        return s.substring(start, start + len);
      case 'LEN':
        if (args.isEmpty) return 0.0;
        return _toStr(args[0].scalar).length.toDouble();
      case 'TRIM':
        if (args.isEmpty) return '';
        return _toStr(args[0].scalar).replaceAll(RegExp(r'\s+'), ' ').trim();
      case 'TODAY':
        final now = DateTime.now();
        return DateTime(now.year, now.month, now.day);
      case 'NOW':
        return DateTime.now();
      case 'DATE':
        if (args.length < 3) return const FormulaError('#VALUE!');
        final y = (_toNumOrErr(args[0].scalar) as num).toInt();
        final m = (_toNumOrErr(args[1].scalar) as num).toInt();
        final d = (_toNumOrErr(args[2].scalar) as num).toInt();
        return DateTime(y, m, d);
      default:
        return const FormulaError('#NAME?');
    }
  }
}

Object _toNumOrErr(Object? v) {
  if (v is FormulaError) return v;
  if (v is num) return v;
  if (v is bool) return v ? 1 : 0;
  if (v == null || v == '') return 0;
  final d = double.tryParse(v.toString().replaceAll(',', '').trim());
  if (d != null) return d;
  return const FormulaError('#VALUE!');
}

bool _toBool(Object? v) {
  if (v is bool) return v;
  if (v is num) return v != 0;
  if (v is String) {
    final u = v.trim().toUpperCase();
    return u == 'TRUE' || (double.tryParse(u) ?? 0) != 0;
  }
  return false;
}

String _toStr(Object? v) {
  if (v == null) return '';
  if (v is FormulaError) return v.code;
  if (v is num && v == v.roundToDouble() && v.abs() < 1e12) {
    return v.toInt().toString();
  }
  if (v is DateTime) return DateFormat('yyyy-MM-dd').format(v);
  return v.toString();
}

bool _valuesEqual(Object? a, Object? b) {
  if (a is num && b is num) return a.toDouble() == b.toDouble();
  return _toStr(a).toLowerCase() == _toStr(b).toLowerCase();
}

bool _compare(Object? a, Object? b, String op) {
  final an = double.tryParse(_toStr(a));
  final bn = double.tryParse(_toStr(b));
  int cmp;
  if (an != null && bn != null) {
    cmp = an.compareTo(bn);
  } else {
    cmp = _toStr(a).toLowerCase().compareTo(_toStr(b).toLowerCase());
  }
  return switch (op) {
    '=' => cmp == 0,
    '<>' => cmp != 0,
    '<' => cmp < 0,
    '<=' => cmp <= 0,
    '>' => cmp > 0,
    '>=' => cmp >= 0,
    _ => false,
  };
}

bool _matchesCriteria(Object? value, Object? criteria) {
  final cs = _toStr(criteria).trim();
  for (final op in ['>=', '<=', '<>', '>', '<', '=']) {
    if (cs.startsWith(op)) {
      return _compare(value, cs.substring(op.length).trim(), op);
    }
  }
  return _valuesEqual(value, criteria);
}

/// Pure-Dart CSV / TSV / XLSX / PDF import-export & ready-to-use templates.
abstract final class SpreadsheetIO {
  static String exportDelimited(
    SheetData sheet,
    FormulaEngine engine, {
    String delimiter = ',',
  }) {
    final maxRow = _lastUsedRow(sheet);
    final maxCol = _lastUsedCol(sheet);
    final sb = StringBuffer();
    for (var r = 0; r <= maxRow; r++) {
      final line = <String>[];
      for (var c = 0; c <= maxCol; c++) {
        final v = _toStr(engine.evaluate(sheet, r, c));
        final needsQuote =
            v.contains(delimiter) || v.contains('"') || v.contains('\n');
        line.add(needsQuote ? '"${v.replaceAll('"', '""')}"' : v);
      }
      sb.writeln(line.join(delimiter));
    }
    return sb.toString();
  }

  static SheetData importDelimited(
    String rawText, {
    String sheetName = 'Sheet1',
    String delimiter = ',',
  }) {
    final rows = _parseCsvRows(rawText, delimiter);
    final sheet = SheetData(
      name: sheetName,
      rows: math.max(30, rows.length + 10),
      cols: math.max(12, rows.fold<int>(0, (m, r) => math.max(m, r.length)) + 4),
    );
    for (var r = 0; r < rows.length; r++) {
      for (var c = 0; c < rows[r].length; c++) {
        if (rows[r][c].isNotEmpty) {
          sheet.setRaw(r, c, rows[r][c]);
        }
      }
    }
    return sheet;
  }

  static List<List<String>> _parseCsvRows(String input, String delimiter) {
    final rows = <List<String>>[];
    var row = <String>[];
    final field = StringBuffer();
    var inQuotes = false;

    for (var i = 0; i < input.length; i++) {
      final ch = input[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < input.length && input[i + 1] == '"') {
            field.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          field.write(ch);
        }
      } else if (ch == '"') {
        inQuotes = true;
      } else if (ch == delimiter) {
        row.add(field.toString());
        field.clear();
      } else if (ch == '\r') {
        continue;
      } else if (ch == '\n') {
        row.add(field.toString());
        field.clear();
        rows.add(row);
        row = <String>[];
      } else {
        field.write(ch);
      }
    }
    if (field.isNotEmpty || row.isNotEmpty) {
      row.add(field.toString());
      rows.add(row);
    }
    return rows;
  }

  /// Exports a multi-sheet workbook as a valid OOXML `.xlsx` archive preserving
  /// both formulas (`<f>`) and computed values (`<v>`).
  static Uint8List exportXlsx(WorkbookData wb) {
    final engine = FormulaEngine(wb);
    final archive = Archive();

    final sheetCount = wb.sheets.length;
    final sheetOverrides = List.generate(
      sheetCount,
      (i) =>
          '<Override PartName="/xl/worksheets/sheet${i + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>',
    ).join();
    archive.addFile(
      ArchiveFile.bytes(
        '[Content_Types].xml',
        utf8.encode(
          '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
          '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
          '<Default Extension="xml" ContentType="application/xml"/>'
          '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
          '$sheetOverrides</Types>',
        ),
      ),
    );
    archive.addFile(
      ArchiveFile.bytes(
        '_rels/.rels',
        utf8.encode(
          '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
          '</Relationships>',
        ),
      ),
    );

    final wbSheets = List.generate(
      sheetCount,
      (i) =>
          '<sheet name="${_xmlEsc(wb.sheets[i].name)}" sheetId="${i + 1}" r:id="rId${i + 1}"/>',
    ).join();
    archive.addFile(
      ArchiveFile.bytes(
        'xl/workbook.xml',
        utf8.encode(
          '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
          'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
          '<sheets>$wbSheets</sheets></workbook>',
        ),
      ),
    );

    final wbRels = List.generate(
      sheetCount,
      (i) =>
          '<Relationship Id="rId${i + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet${i + 1}.xml"/>',
    ).join();
    archive.addFile(
      ArchiveFile.bytes(
        'xl/_rels/workbook.xml.rels',
        utf8.encode(
          '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '$wbRels</Relationships>',
        ),
      ),
    );

    for (var s = 0; s < sheetCount; s++) {
      final sheet = wb.sheets[s];
      final maxRow = _lastUsedRow(sheet);
      final rowsXml = StringBuffer();
      for (var r = 0; r <= maxRow; r++) {
        final cellsXml = StringBuffer();
        for (var c = 0; c <= _lastUsedCol(sheet); c++) {
          final cell = sheet.getCell(r, c);
          if (cell.raw.isEmpty) continue;
          final ref = SheetData.cellRef(r, c);
          if (cell.isFormula) {
            final evaluated = engine.evaluate(sheet, r, c);
            final formulaBody = _xmlEsc(cell.raw.trim().substring(1));
            if (evaluated is num) {
              cellsXml.write('<c r="$ref"><f>$formulaBody</f><v>$evaluated</v></c>');
            } else {
              cellsXml.write(
                '<c r="$ref" t="str"><f>$formulaBody</f><v>${_xmlEsc(_toStr(evaluated))}</v></c>',
              );
            }
          } else {
            final n = double.tryParse(cell.raw.trim());
            if (n != null) {
              cellsXml.write('<c r="$ref"><v>$n</v></c>');
            } else {
              cellsXml.write(
                '<c r="$ref" t="inlineStr"><is><t>${_xmlEsc(cell.raw)}</t></is></c>',
              );
            }
          }
        }
        if (cellsXml.isNotEmpty) {
          rowsXml.write('<row r="${r + 1}">$cellsXml</row>');
        }
      }
      archive.addFile(
        ArchiveFile.bytes(
          'xl/worksheets/sheet${s + 1}.xml',
          utf8.encode(
            '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
            '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
            '<sheetData>$rowsXml</sheetData></worksheet>',
          ),
        ),
      );
    }

    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  /// Reads an OOXML `.xlsx` archive into a [WorkbookData], preserving formulas
  /// and resolving sharedStrings.
  static WorkbookData importXlsx(Uint8List bytes, {String title = 'Workbook'}) {
    Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (e) {
      throw InvalidFileException('Invalid XLSX archive.', cause: e);
    }

    String? readEntry(String path) {
      final f = archive.findFile(path);
      if (f == null) return null;
      return utf8.decode(f.content, allowMalformed: true);
    }

    final sharedStrings = <String>[];
    final ssXml = readEntry('xl/sharedStrings.xml');
    if (ssXml != null) {
      final doc = XmlDocument.parse(ssXml);
      for (final si in doc.findAllElements('si')) {
        sharedStrings.add(si.findAllElements('t').map((e) => e.innerText).join());
      }
    }

    final sheetNames = <String>[];
    final wbXml = readEntry('xl/workbook.xml');
    if (wbXml != null) {
      final doc = XmlDocument.parse(wbXml);
      for (final sh in doc.findAllElements('sheet')) {
        sheetNames.add(sh.getAttribute('name') ?? 'Sheet${sheetNames.length + 1}');
      }
    }
    if (sheetNames.isEmpty) sheetNames.add('Sheet1');

    final sheets = <SheetData>[];
    for (var i = 0; i < sheetNames.length; i++) {
      final xmlStr = readEntry('xl/worksheets/sheet${i + 1}.xml');
      final sheet = SheetData(name: sheetNames[i]);
      if (xmlStr != null) {
        final doc = XmlDocument.parse(xmlStr);
        for (final c in doc.findAllElements('c')) {
          final ref = c.getAttribute('r');
          if (ref == null) continue;
          final coords = SheetData.parseCellRef(ref);
          if (coords == null) continue;
          final type = c.getAttribute('t');
          final fEl = c.getElement('f');
          final vEl = c.getElement('v');
          final isEl = c.getElement('is');

          String value = '';
          if (fEl != null && fEl.innerText.isNotEmpty) {
            value = '=${fEl.innerText}';
          } else if (type == 's' && vEl != null) {
            final idx = int.tryParse(vEl.innerText) ?? -1;
            if (idx >= 0 && idx < sharedStrings.length) {
              value = sharedStrings[idx];
            }
          } else if (type == 'inlineStr' && isEl != null) {
            value = isEl.findAllElements('t').map((e) => e.innerText).join();
          } else if (vEl != null) {
            value = vEl.innerText;
          }
          if (value.isNotEmpty) {
            sheet.setRaw(coords.$1, coords.$2, value);
          }
        }
      }
      sheets.add(sheet);
    }

    return WorkbookData(title: title, sheets: sheets);
  }

  /// Exports the active worksheet to a paginated PDF table.
  static Future<Uint8List> exportPdf(SheetData sheet, FormulaEngine engine) async {
    final maxRow = _lastUsedRow(sheet);
    final maxCol = math.min(_lastUsedCol(sheet), 10);
    final data = <List<String>>[];
    for (var r = 0; r <= maxRow; r++) {
      data.add(
        List.generate(
          maxCol + 1,
          (c) => engine
              .formatValue(
                engine.evaluate(sheet, r, c),
                sheet.getCell(r, c).style,
              )
              .replaceAll('₹', 'INR '),
        ),
      );
    }

    final doc = pw.Document(title: sheet.name, creator: 'Office360');
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(24),
        build: (_) => [
          pw.Text(
            sheet.name,
            style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 12),
          pw.TableHelper.fromTextArray(
            data: data,
            cellStyle: const pw.TextStyle(fontSize: 8.5),
            headerStyle: pw.TextStyle(
              fontSize: 9,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
            ),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.green800),
          ),
        ],
      ),
    );
    return doc.save();
  }

  static int _lastUsedRow(SheetData sheet) {
    var maxR = 0;
    for (final k in sheet.cells.keys) {
      final r = int.tryParse(k.split(',').first) ?? 0;
      if (r > maxR) maxR = r;
    }
    return maxR;
  }

  static int _lastUsedCol(SheetData sheet) {
    var maxC = 0;
    for (final k in sheet.cells.keys) {
      final c = int.tryParse(k.split(',').last) ?? 0;
      if (c > maxC) maxC = c;
    }
    return maxC;
  }

  static String _xmlEsc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');

  /// Ready-to-use spreadsheet templates.
  static List<(String id, String name, WorkbookData Function() build)>
      get templates => [
            ('budget', 'Monthly Budget', _budgetTemplate),
            ('expenses', 'Expense Tracker', _expenseTemplate),
            ('attendance', 'Attendance Sheet', _attendanceTemplate),
            ('stock', 'Stock Management', _stockTemplate),
            ('sales', 'Sales Report', _salesTemplate),
            ('emi', 'EMI Calculator', _emiTemplate),
            ('accounting', 'Business Accounting', _accountingTemplate),
          ];

  static WorkbookData _budgetTemplate() {
    final s = SheetData(name: 'Budget', freezeHeader: true);
    void row(int r, List<String> vals, {bool bold = false, CellFormatType fmt = CellFormatType.general}) {
      for (var c = 0; c < vals.length; c++) {
        s.setRaw(r, c, vals[c]);
        if (bold || (c >= 1 && fmt != CellFormatType.general)) {
          s.setStyle(
            r,
            c,
            CellStyleData(
              bold: bold,
              bgColorHex: r == 0 ? 0xFFE8F5E9 : null,
              format: c >= 1 ? fmt : CellFormatType.general,
            ),
          );
        }
      }
    }

    row(0, ['Category', 'Planned', 'Actual', 'Variance'], bold: true);
    row(1, ['Housing / Rent', '18000', '18000', '=B2-C2'], fmt: CellFormatType.currency);
    row(2, ['Groceries', '8000', '7450', '=B3-C3'], fmt: CellFormatType.currency);
    row(3, ['Utilities', '3500', '3900', '=B4-C4'], fmt: CellFormatType.currency);
    row(4, ['Transport', '3000', '2600', '=B5-C5'], fmt: CellFormatType.currency);
    row(5, ['Savings', '15000', '15000', '=B6-C6'], fmt: CellFormatType.currency);
    row(6, ['Total', '=SUM(B2:B6)', '=SUM(C2:C6)', '=SUM(D2:D6)'], bold: true, fmt: CellFormatType.currency);
    row(7, ['Status', '', '', '=IF(D7>=0,"Under Budget","Over Budget")'], bold: true);
    return WorkbookData(title: 'Monthly_Budget', sheets: [s]);
  }

  static WorkbookData _expenseTemplate() {
    final s = SheetData(name: 'Expenses', freezeHeader: true);
    final headers = ['Date', 'Category', 'Description', 'Amount'];
    for (var c = 0; c < headers.length; c++) {
      s.setRaw(0, c, headers[c]);
      s.setStyle(0, c, const CellStyleData(bold: true, bgColorHex: 0xFFE8F5E9));
    }
    final data = [
      ['2026-12-01', 'Travel', 'Metro Card', '500'],
      ['2026-12-03', 'Food', 'Team Lunch', '1250'],
      ['2026-12-05', 'Office', 'Stationery', '420'],
      ['2026-12-09', 'Travel', 'Cab Fare', '680'],
    ];
    for (var r = 0; r < data.length; r++) {
      for (var c = 0; c < data[r].length; c++) {
        s.setRaw(r + 1, c, data[r][c]);
      }
      s.setStyle(r + 1, 3, const CellStyleData(format: CellFormatType.currency));
    }
    s.setRaw(6, 2, 'Total');
    s.setRaw(6, 3, '=SUM(D2:D5)');
    s.setStyle(6, 2, const CellStyleData(bold: true));
    s.setStyle(6, 3, const CellStyleData(bold: true, format: CellFormatType.currency));
    s.setRaw(7, 2, 'Travel Total');
    s.setRaw(7, 3, '=SUMIF(B2:B5,"Travel",D2:D5)');
    s.setStyle(7, 3, const CellStyleData(format: CellFormatType.currency));
    return WorkbookData(title: 'Expense_Tracker', sheets: [s]);
  }

  static WorkbookData _attendanceTemplate() {
    final s = SheetData(name: 'Attendance', freezeHeader: true);
    final hdr = ['Employee', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Present'];
    for (var c = 0; c < hdr.length; c++) {
      s.setRaw(0, c, hdr[c]);
      s.setStyle(0, c, const CellStyleData(bold: true, bgColorHex: 0xFFE8F5E9));
    }
    final rows = [
      ['Aarav', 'P', 'P', 'P', 'A', 'P'],
      ['Meera', 'P', 'P', 'P', 'P', 'P'],
      ['Rohan', 'P', 'A', 'P', 'P', 'P'],
    ];
    for (var r = 0; r < rows.length; r++) {
      for (var c = 0; c < rows[r].length; c++) {
        s.setRaw(r + 1, c, rows[r][c]);
      }
      s.setRaw(r + 1, 6, '=COUNTIF(B${r + 2}:F${r + 2},"P")');
    }
    return WorkbookData(title: 'Attendance_Sheet', sheets: [s]);
  }

  static WorkbookData _stockTemplate() {
    final s = SheetData(name: 'Inventory', freezeHeader: true);
    final hdr = ['SKU', 'Item', 'Qty', 'Unit Price', 'Stock Value', 'Alert'];
    for (var c = 0; c < hdr.length; c++) {
      s.setRaw(0, c, hdr[c]);
      s.setStyle(0, c, const CellStyleData(bold: true, bgColorHex: 0xFFE8F5E9));
    }
    final rows = [
      ['SKU-01', 'A4 Paper Ream', '45', '280'],
      ['SKU-02', 'Toner Cartridge', '6', '1850'],
      ['SKU-03', 'Stapler Box', '18', '120'],
    ];
    for (var r = 0; r < rows.length; r++) {
      for (var c = 0; c < 4; c++) {
        s.setRaw(r + 1, c, rows[r][c]);
      }
      s.setRaw(r + 1, 4, '=C${r + 2}*D${r + 2}');
      s.setRaw(r + 1, 5, '=IF(C${r + 2}<10,"LOW STOCK","OK")');
      s.setStyle(r + 1, 3, const CellStyleData(format: CellFormatType.currency));
      s.setStyle(r + 1, 4, const CellStyleData(format: CellFormatType.currency));
    }
    s.setRaw(5, 3, 'Total Value');
    s.setRaw(5, 4, '=SUM(E2:E4)');
    s.setStyle(5, 4, const CellStyleData(bold: true, format: CellFormatType.currency));
    return WorkbookData(title: 'Stock_Management', sheets: [s]);
  }

  static WorkbookData _salesTemplate() {
    final s1 = SheetData(name: 'Sales', freezeHeader: true);
    final hdr = ['Region', 'Units', 'Price', 'Revenue'];
    for (var c = 0; c < hdr.length; c++) {
      s1.setRaw(0, c, hdr[c]);
      s1.setStyle(0, c, const CellStyleData(bold: true, bgColorHex: 0xFFE8F5E9));
    }
    s1.setRaw(1, 0, 'North'); s1.setRaw(1, 1, '120'); s1.setRaw(1, 2, '450'); s1.setRaw(1, 3, '=B2*C2');
    s1.setRaw(2, 0, 'West');  s1.setRaw(2, 1, '185'); s1.setRaw(2, 2, '450'); s1.setRaw(2, 3, '=B3*C3');
    s1.setRaw(3, 0, 'South'); s1.setRaw(3, 1, '150'); s1.setRaw(3, 2, '450'); s1.setRaw(3, 3, '=B4*C4');
    s1.setRaw(4, 0, 'Total'); s1.setRaw(4, 1, '=SUM(B2:B4)'); s1.setRaw(4, 3, '=SUM(D2:D4)');
    s1.setStyle(4, 0, const CellStyleData(bold: true));
    s1.setStyle(4, 3, const CellStyleData(bold: true, format: CellFormatType.currency));

    final s2 = SheetData(name: 'Summary');
    s2.setRaw(0, 0, 'Metric'); s2.setRaw(0, 1, 'Value');
    s2.setRaw(1, 0, 'Total Revenue'); s2.setRaw(1, 1, '=Sales!D5');
    s2.setRaw(2, 0, 'Avg Region Revenue'); s2.setRaw(2, 1, '=AVERAGE(Sales!D2:D4)');
    s2.setRaw(3, 0, 'Top Region'); s2.setRaw(3, 1, '=XLOOKUP(MAX(Sales!D2:D4),Sales!D2:D4,Sales!A2:A4)');
    s2.setStyle(1, 1, const CellStyleData(format: CellFormatType.currency, bold: true));
    s2.setStyle(2, 1, const CellStyleData(format: CellFormatType.currency));
    return WorkbookData(title: 'Sales_Report', sheets: [s1, s2]);
  }

  static WorkbookData _emiTemplate() {
    final s = SheetData(name: 'EMI');
    s.setRaw(0, 0, 'Parameter'); s.setRaw(0, 1, 'Value');
    s.setStyle(0, 0, const CellStyleData(bold: true, bgColorHex: 0xFFE8F5E9));
    s.setStyle(0, 1, const CellStyleData(bold: true, bgColorHex: 0xFFE8F5E9));
    s.setRaw(1, 0, 'Loan Amount'); s.setRaw(1, 1, '500000');
    s.setRaw(2, 0, 'Annual Rate (%)'); s.setRaw(2, 1, '8.5');
    s.setRaw(3, 0, 'Tenure (Years)'); s.setRaw(3, 1, '5');
    s.setRaw(4, 0, 'Monthly EMI'); s.setRaw(4, 1, '=ROUND(ABS(PMT(B3/1200,B4*12,B2)),2)');
    s.setRaw(5, 0, 'Total Payment'); s.setRaw(5, 1, '=B5*B4*12');
    s.setRaw(6, 0, 'Total Interest'); s.setRaw(6, 1, '=B6-B2');
    for (final r in [1, 4, 5, 6]) {
      s.setStyle(r, 1, CellStyleData(format: CellFormatType.currency, bold: r == 4));
    }
    return WorkbookData(title: 'EMI_Calculator', sheets: [s]);
  }

  static WorkbookData _accountingTemplate() {
    final s = SheetData(name: 'Ledger', freezeHeader: true);
    final hdr = ['Particulars', 'Income', 'Expense', 'Balance'];
    for (var c = 0; c < hdr.length; c++) {
      s.setRaw(0, c, hdr[c]);
      s.setStyle(0, c, const CellStyleData(bold: true, bgColorHex: 0xFFE8F5E9));
    }
    s.setRaw(1, 0, 'Opening Balance'); s.setRaw(1, 1, '50000'); s.setRaw(1, 2, '0'); s.setRaw(1, 3, '=B2-C2');
    s.setRaw(2, 0, 'Client Invoice #101'); s.setRaw(2, 1, '35000'); s.setRaw(2, 2, '0'); s.setRaw(2, 3, '=D2+B3-C3');
    s.setRaw(3, 0, 'Office Rent'); s.setRaw(3, 1, '0'); s.setRaw(3, 2, '18000'); s.setRaw(3, 3, '=D3+B4-C4');
    s.setRaw(4, 0, 'Totals / Closing'); s.setRaw(4, 1, '=SUM(B2:B4)'); s.setRaw(4, 2, '=SUM(C2:C4)'); s.setRaw(4, 3, '=B5-C5');
    s.setStyle(4, 0, const CellStyleData(bold: true));
    for (var c = 1; c <= 3; c++) {
      s.setStyle(4, c, const CellStyleData(bold: true, format: CellFormatType.currency));
    }
    return WorkbookData(title: 'Business_Accounting', sheets: [s]);
  }
}
