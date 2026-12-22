import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:office360/core/constants/office_fonts.dart';
import 'package:office360/core/processing/document_engine.dart';
import 'package:office360/core/processing/pdf_engine.dart';
import 'package:office360/core/processing/spreadsheet_engine.dart';

void main() {
  group('FormulaEngine', () {
    late WorkbookData wb;
    late SheetData s1;
    late SheetData s2;
    late FormulaEngine engine;

    setUp(() {
      s1 = SheetData(name: 'Data');
      s2 = SheetData(name: 'Summary');
      wb = WorkbookData(title: 'Test', sheets: [s1, s2]);
      engine = FormulaEngine(wb);

      // Populate A1:C5 table
      final rows = [
        ['Item', 'Cat', 'Amount'],
        ['Pen', 'Office', '10'],
        ['Paper', 'Office', '20'],
        ['Tea', 'Food', '30'],
        ['Cake', 'Food', '40'],
      ];
      for (var r = 0; r < rows.length; r++) {
        for (var c = 0; c < rows[r].length; c++) {
          s1.setRaw(r, c, rows[r][c]);
        }
      }
    });

    Object? evalFormula(String f, {SheetData? sheet}) {
      final target = sheet ?? s2;
      target.setRaw(20, 0, f);
      engine.invalidate();
      return engine.evaluate(target, 20, 0);
    }

    test('evaluates aggregate math functions', () {
      expect(evalFormula('=SUM(C2:C5)', sheet: s1), 100);
      expect(evalFormula('=AVERAGE(C2:C5)', sheet: s1), 25);
      expect(evalFormula('=MIN(C2:C5)', sheet: s1), 10);
      expect(evalFormula('=MAX(C2:C5)', sheet: s1), 40);
      expect(evalFormula('=COUNT(C2:C5)', sheet: s1), 4);
      expect(evalFormula('=COUNTA(A1:A5)', sheet: s1), 5);
      expect(evalFormula('=ROUND(10/3, 2)', sheet: s1), 3.33);
    });

    test('evaluates conditional aggregates COUNTIF/COUNTIFS/SUMIF/SUMIFS', () {
      expect(evalFormula('=COUNTIF(B2:B5,"Office")', sheet: s1), 2);
      expect(evalFormula('=SUMIF(B2:B5,"Food",C2:C5)', sheet: s1), 70);
      expect(evalFormula('=COUNTIFS(B2:B5,"Food",C2:C5,">35")', sheet: s1), 1);
      expect(evalFormula('=SUMIFS(C2:C5,B2:B5,"Office",C2:C5,">=15")', sheet: s1), 20);
    });

    test('evaluates logical and error-handling functions', () {
      expect(evalFormula('=IF(10>5,"Yes","No")'), 'Yes');
      expect(evalFormula('=AND(TRUE, 5>3, 2=2)'), isTrue);
      expect(evalFormula('=OR(FALSE, 1>2, 3=3)'), isTrue);
      expect(evalFormula('=IFERROR(10/0,"Fallback")'), 'Fallback');
      final divErr = evalFormula('=10/0');
      expect(divErr, isA<FormulaError>());
      expect((divErr as FormulaError).code, '#DIV/0!');
    });

    test('evaluates lookup functions VLOOKUP, HLOOKUP, XLOOKUP', () {
      expect(evalFormula('=VLOOKUP("Tea",A2:C5,3)', sheet: s1), 30);
      expect(evalFormula('=HLOOKUP("Cat",A1:C5,2)', sheet: s1), 'Office');
      expect(evalFormula('=XLOOKUP("Cake",A2:A5,C2:C5)', sheet: s1), 40);
      expect(evalFormula('=XLOOKUP("Missing",A2:A5,C2:C5,"NotFound")', sheet: s1), 'NotFound');
    });

    test('evaluates text and date functions', () {
      expect(evalFormula('=CONCAT("Office","360")'), 'Office360');
      expect(evalFormula('=LEFT("Office360",6)'), 'Office');
      expect(evalFormula('=RIGHT("Office360",3)'), '360');
      expect(evalFormula('=MID("Office360",4,3)'), 'ice');
      expect(evalFormula('=LEN("Office360")'), 9);
      expect(evalFormula('=TRIM("  hi   there  ")'), 'hi there');
      expect(evalFormula('=DATE(2026,12,22)'), DateTime(2026, 12, 22));
      expect(evalFormula('=TODAY()'), isA<DateTime>());
      expect(evalFormula('=NOW()'), isA<DateTime>());
    });

    test('supports cross-sheet references and detects circular references', () {
      expect(evalFormula('=SUM(Data!C2:C5)', sheet: s2), 100);
      expect(evalFormula('=Data!C4*2', sheet: s2), 60);

      // Introduce circular reference A10 -> B10 -> A10
      s2.setRaw(9, 0, '=B10');
      s2.setRaw(9, 1, '=A10');
      engine.invalidate();
      final res = engine.evaluate(s2, 9, 0);
      expect(res, isA<FormulaError>());
      expect((res as FormulaError).code, '#CYCLE!');
    });
  });

  group('SpreadsheetIO', () {
    test('round-trips CSV with quoted commas', () {
      final s = SheetData(name: 'S1');
      s.setRaw(0, 0, 'City, State');
      s.setRaw(0, 1, '125');
      final eng = FormulaEngine(WorkbookData(title: 'CSV', sheets: [s]));
      final csv = SpreadsheetIO.exportDelimited(s, eng);
      expect(csv, contains('"City, State",125'));

      final parsed = SpreadsheetIO.importDelimited(csv);
      expect(parsed.getCell(0, 0).raw, 'City, State');
      expect(parsed.getCell(0, 1).raw, '125');
    });

    test('round-trips XLSX archive preserving formulas across sheets', () {
      final salesWb = SpreadsheetIO.templates.firstWhere((t) => t.$1 == 'sales').$3();
      final bytes = SpreadsheetIO.exportXlsx(salesWb);
      final reimported = SpreadsheetIO.importXlsx(bytes, title: 'Reimported');
      expect(reimported.sheets.length, 2);
      expect(reimported.sheets[0].getCell(4, 3).raw, '=SUM(D2:D4)');

      final eng = FormulaEngine(reimported);
      expect(eng.evaluate(reimported.sheets[1], 1, 1), 204750);
    });

    test('all 7 spreadsheet templates evaluate without formula errors and export PDF', () async {
      for (final tpl in SpreadsheetIO.templates) {
        final wb = tpl.$3();
        final eng = FormulaEngine(wb);
        for (final sheet in wb.sheets) {
          for (final entry in sheet.cells.entries) {
            final rc = entry.key.split(',');
            final val = eng.evaluate(sheet, int.parse(rc[0]), int.parse(rc[1]));
            expect(val is FormulaError, isFalse, reason: 'Template ${tpl.$1} cell ${entry.key} errored: $val');
          }
        }
      }
      final pdf = await SpreadsheetIO.exportPdf(
        SpreadsheetIO.templates.first.$3().sheets.first,
        FormulaEngine(SpreadsheetIO.templates.first.$3()),
      );
      expect(PdfEngine.inspect(pdf).pageCount, greaterThanOrEqualTo(1));
    });
  });

  group('DocumentEngine', () {
    test('round-trips DOCX preserving headings, bold, italic, and page breaks', () {
      final doc = OfficeDocument(
        title: 'Spec',
        content: '# Heading One\nHello **bold** and *italic* world.\n---PAGEBREAK---\nPage 2 text',
      );
      final bytes = DocumentEngine.exportDocx(doc);
      final restored = DocumentEngine.importDocx(bytes, title: 'Spec');
      expect(restored.content, contains('# Heading One'));
      expect(restored.content, contains('**bold**'));
      expect(restored.content, contains('*italic*'));
      expect(restored.content, contains('---PAGEBREAK---'));
    });

    test('exports HTML, RTF, and paginated PDF cleanly', () async {
      final doc = DocumentEngine.templates.firstWhere((t) => t.$1 == 'report').$3();
      final html = DocumentEngine.exportHtml(doc);
      expect(html, contains('<h1>Quarterly Project Report</h1>'));
      final plain = DocumentEngine.importHtml(html);
      expect(plain, contains('Quarterly Project Report'));

      final rtf = DocumentEngine.exportRtf(doc);
      expect(rtf, startsWith(r'{\rtf1'));

      final pdfBytes = await DocumentEngine.exportPdf(doc);
      expect(PdfEngine.inspect(pdfBytes).pageCount, 2); // contains 1 page break
    });

    test('rejects invalid DOCX bytes cleanly', () {
      expect(
        () => DocumentEngine.importDocx(Uint8List.fromList(utf8.encode('bad'))),
        throwsException,
      );
    });

    test('exports fonts, highlighter colors, tables, checklists, and flags repeated words', () async {
      final doc = OfficeDocument(
        title: 'Styled',
        fontFamily: 'Georgia',
        alignment: DocAlign.center,
        lineSpacing: 1.6,
        content:
            '# Title\nThis is ==green:important== and the the test.\n- [x] Done\n| A | B |\n| --- | --- |\n| 1 | 2 |',
      );
      expect(doc.findWritingIssues().any((i) => i.contains('the the')), isTrue);

      final html = DocumentEngine.exportHtml(doc);
      expect(html, contains('Georgia'));
      expect(html, contains('<mark style="background:#bbf7d0">important</mark>'));
      expect(html, contains('<table>'));
      expect(html, contains('text-align:center'));

      final docx = DocumentEngine.exportDocx(doc);
      expect(docx.length, greaterThan(200));

      final pdf = await DocumentEngine.exportPdf(doc);
      expect(PdfEngine.inspect(pdf).pageCount, 1);
    });

    test('CellStyleData round-trips fonts, fills, underline, and strikethrough', () {
      const style = CellStyleData(
        bold: true,
        underline: true,
        strikethrough: true,
        fontFamily: 'Times',
        fontSize: 16,
        bgColorHex: 0xFFFEF08A,
        textColorHex: 0xFF1D4ED8,
        align: CellAlign.center,
      );
      final restored = CellStyleData.fromMap(style.toMap());
      expect(restored.fontFamily, 'Times');
      expect(restored.fontSize, 16);
      expect(restored.underline, isTrue);
      expect(restored.strikethrough, isTrue);
      expect(restored.bgColorHex, 0xFFFEF08A);
      expect(restored.textColorHex, 0xFF1D4ED8);
      expect(restored.align, CellAlign.center);
    });

    test('FormulaEngine.shiftFormulaReferences respects absolute \$ anchors', () {
      expect(
        FormulaEngine.shiftFormulaReferences('=B2-C2', 2, 1),
        '=C4-D4',
      );
      expect(
        FormulaEngine.shiftFormulaReferences(r'=$B$2+C$3-$D4', 2, 1),
        r'=$B$2+D$3-$D6',
      );
      expect(
        FormulaEngine.shiftFormulaReferences('=SUM(B2:B6)', 1, 0),
        '=SUM(B3:B7)',
      );
    });

    test('SheetData merges and unmerges ranges cleanly', () {
      final sheet = SheetData(name: 'S1');
      sheet.mergeSelection(0, 0, 0, 2);
      final m = sheet.mergeFor(0, 1);
      expect(m, isNotNull);
      expect(m!.colSpan, 3);
      expect(m.isAnchor(0, 0), isTrue);
      expect(m.isAnchor(0, 1), isFalse);
      sheet.unmergeSelection(0, 0, 0, 2);
      expect(sheet.mergeFor(0, 1), isNull);
    });
  });

  group('OfficeFonts', () {
    test('includes all 30 bundled fonts across every category and aliases', () {
      expect(OfficeFonts.all.length, greaterThanOrEqualTo(34));
      for (final cat in OfficeFontCategory.values) {
        if (cat == OfficeFontCategory.custom) continue;
        expect(
          OfficeFonts.builtIn.any((f) => f.category == cat),
          isTrue,
          reason: 'Expected at least one built-in font in category ${cat.label}',
        );
      }
      expect(OfficeFonts.byLabel('Times').flutterFamily, 'EB Garamond');
      expect(OfficeFonts.byLabel('Poppins').flutterFamily, 'Poppins');
      expect(OfficeFonts.signatureFonts.length, greaterThanOrEqualTo(5));
      expect(CellStyleData.fontFamilies, OfficeFonts.labels);
      expect(
        const CellStyleData(fontFamily: 'Playfair Display').flutterFontFamily,
        'Playfair Display',
      );
      expect(OfficeDocument.fontPresets.length, OfficeFonts.all.length);
    });

    test('every bundled font asset exists on disk', () {
      for (final f in OfficeFonts.all) {
        final path = f.assetPath;
        if (path != null) {
          expect(
            File(path).existsSync(),
            isTrue,
            reason: 'Missing font asset $path for ${f.label}',
          );
        }
      }
    });

    test('DocumentEngine.exportPdf embeds bundled font bytes cleanly', () async {
      final bytes = File('assets/fonts/Poppins-Regular.ttf').readAsBytesSync();
      final doc = OfficeDocument(
        title: 'Font Test',
        content: '# Hello Fonts\n\nRendered with ==yellow:Poppins==.',
        fontFamily: 'Poppins',
      );
      final pdf = await DocumentEngine.exportPdf(doc, customFontBytes: bytes);
      expect(pdf.length, greaterThan(500));
      expect(String.fromCharCodes(pdf.take(4)), '%PDF');
    });
  });
}
