import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'pdf_engine.dart';

enum PdfNewPageTemplate {
  blank('Blank'),
  lined('Lined'),
  grid('Grid'),
  dotted('Dotted');

  final String label;
  const PdfNewPageTemplate(this.label);
}

enum PdfPageSizePreset {
  a4('A4 Portrait', 595.28, 841.89),
  a4Landscape('A4 Landscape', 841.89, 595.28),
  letter('Letter', 612.0, 792.0),
  legal('Legal', 612.0, 1008.0);

  final String label;
  final double widthPt;
  final double heightPt;
  const PdfPageSizePreset(this.label, this.widthPt, this.heightPt);

  PdfPageFormat get format => PdfPageFormat(widthPt, heightPt);
}

enum PdfShapeKind {
  rect('Rectangle'),
  roundedRect('Rounded Box'),
  filledRect('Highlight Box'),
  circle('Circle'),
  filledCircle('Filled Circle'),
  line('Line'),
  arrow('Arrow'),
  doubleArrow('Double Arrow'),
  check('Checkmark'),
  cross('Cross Mark'),
  star('Star'),
  redact('Redact (Blackout)');

  final String label;
  const PdfShapeKind(this.label);
}

/// Base class for interactive overlays positioned in normalized `[0..1]` page space.
sealed class PdfOverlayElement {
  final String id;
  double x; // left (0..1)
  double y; // top (0..1)
  double w; // width (0..1)
  double h; // height (0..1)

  PdfOverlayElement({
    required this.id,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
  });

  PdfOverlayElement clone();
}

/// Extracted word with normalized `[0..1]` top-left page bounding box.
class PdfWordRun {
  final int pageIndex;
  final String text;
  final double x; // left (0..1)
  final double y; // top (0..1)
  final double w; // width (0..1)
  final double h; // height (0..1)
  final double fontSizePt;
  final int colorHex;
  final bool bold;
  final bool italic;
  final String fontHint; // 'sans' | 'serif' | 'mono'

  const PdfWordRun({
    required this.pageIndex,
    required this.text,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    this.fontSizePt = 12.0,
    this.colorHex = 0xFF0F172A,
    this.bold = false,
    this.italic = false,
    this.fontHint = 'sans',
  });
}

class PdfTextElement extends PdfOverlayElement {
  String text;
  String fontFamily;
  double fontSize; // logical pt on A4-width reference
  int colorHex;
  int? bgColorHex;
  int? borderColorHex;
  bool bold;
  bool italic;
  bool underline;
  String textAlign; // 'left' | 'center' | 'right'
  /// Minimum opaque cover width (normalized 0..1) when replacing an existing PDF word,
  /// so shortening or deleting text via Backspace never exposes leftover original glyphs.
  double? coverW;
  /// Minimum opaque cover height (normalized 0..1) when replacing an existing PDF word.
  double? coverH;
  /// Original PDF word text replaced by this element (non-null for in-place word edits).
  String? originalWord;

  bool get isWordReplacement => originalWord != null;

  PdfTextElement({
    required super.id,
    required super.x,
    required super.y,
    super.w = 0.48,
    super.h = 0.08,
    required this.text,
    this.fontFamily = 'Inter',
    this.fontSize = 16,
    this.colorHex = 0xFF0F172A,
    this.bgColorHex,
    this.borderColorHex,
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.textAlign = 'left',
    this.coverW,
    this.coverH,
    this.originalWord,
  });

  @override
  PdfTextElement clone() => PdfTextElement(
        id: id,
        x: x,
        y: y,
        w: w,
        h: h,
        text: text,
        fontFamily: fontFamily,
        fontSize: fontSize,
        colorHex: colorHex,
        bgColorHex: bgColorHex,
        borderColorHex: borderColorHex,
        bold: bold,
        italic: italic,
        underline: underline,
        textAlign: textAlign,
        coverW: coverW,
        coverH: coverH,
        originalWord: originalWord,
      );
}

class PdfImageElement extends PdfOverlayElement {
  final Uint8List bytes;
  final bool isSignature;
  double opacity;

  PdfImageElement({
    required super.id,
    required super.x,
    required super.y,
    super.w = 0.34,
    super.h = 0.18,
    required this.bytes,
    this.isSignature = false,
    this.opacity = 1.0,
  });

  @override
  PdfImageElement clone() => PdfImageElement(
        id: id,
        x: x,
        y: y,
        w: w,
        h: h,
        bytes: bytes,
        isSignature: isSignature,
        opacity: opacity,
      );
}

class PdfDrawPoint {
  final double nx;
  final double ny;
  const PdfDrawPoint(this.nx, this.ny);
}

class PdfDrawElement extends PdfOverlayElement {
  final List<PdfDrawPoint> points;
  int colorHex;
  double strokeWidth;
  double opacity;
  bool isHighlighter;

  PdfDrawElement({
    required super.id,
    super.x = 0,
    super.y = 0,
    super.w = 1,
    super.h = 1,
    required this.points,
    this.colorHex = 0xFF1D4ED8,
    this.strokeWidth = 3.0,
    this.opacity = 1.0,
    this.isHighlighter = false,
  });

  @override
  PdfDrawElement clone() => PdfDrawElement(
        id: id,
        x: x,
        y: y,
        w: w,
        h: h,
        points: List<PdfDrawPoint>.from(points),
        colorHex: colorHex,
        strokeWidth: strokeWidth,
        opacity: opacity,
        isHighlighter: isHighlighter,
      );
}

class PdfShapeElement extends PdfOverlayElement {
  PdfShapeKind kind;
  int colorHex;
  double strokeWidth;
  double opacity;

  PdfShapeElement({
    required super.id,
    required super.x,
    required super.y,
    super.w = 0.30,
    super.h = 0.12,
    required this.kind,
    this.colorHex = 0xFFDC2626,
    this.strokeWidth = 2.5,
    this.opacity = 1.0,
  });

  @override
  PdfShapeElement clone() => PdfShapeElement(
        id: id,
        x: x,
        y: y,
        w: w,
        h: h,
        kind: kind,
        colorHex: colorHex,
        strokeWidth: strokeWidth,
        opacity: opacity,
      );
}

class PdfStampElement extends PdfOverlayElement {
  String text;
  int colorHex;

  PdfStampElement({
    required super.id,
    required super.x,
    required super.y,
    super.w = 0.34,
    super.h = 0.08,
    required this.text,
    this.colorHex = 0xFFDC2626,
  });

  @override
  PdfStampElement clone() => PdfStampElement(
        id: id,
        x: x,
        y: y,
        w: w,
        h: h,
        text: text,
        colorHex: colorHex,
      );
}

class PdfNoteElement extends PdfOverlayElement {
  String text;
  int colorHex;

  PdfNoteElement({
    required super.id,
    required super.x,
    required super.y,
    super.w = 0.28,
    super.h = 0.09,
    required this.text,
    this.colorHex = 0xFFFEF08A,
  });

  @override
  PdfNoteElement clone() => PdfNoteElement(
        id: id,
        x: x,
        y: y,
        w: w,
        h: h,
        text: text,
        colorHex: colorHex,
      );
}

/// Editable page state inside Office360 PDF Editor Studio.
class PdfEditorPage {
  /// `>= 0` for an original PDF page, `-1` for a newly added blank/template page.
  final int sourceIndex;
  PdfNewPageTemplate template;
  double widthPt;
  double heightPt;
  int rotationQuarterTurns; // 0, 1, 2, 3 (each = 90°)
  final List<PdfOverlayElement> elements;

  PdfEditorPage({
    required this.sourceIndex,
    this.template = PdfNewPageTemplate.blank,
    this.widthPt = 595.28,
    this.heightPt = 841.89,
    this.rotationQuarterTurns = 0,
    List<PdfOverlayElement>? elements,
  }) : elements = elements ?? [];

  bool get isNewPage => sourceIndex < 0;
  bool get hasEdits => elements.isNotEmpty || rotationQuarterTurns != 0;
  bool get hasRedaction => elements.any(
        (e) => e is PdfShapeElement && e.kind == PdfShapeKind.redact,
      );

  PdfEditorPage clone() => PdfEditorPage(
        sourceIndex: sourceIndex,
        template: template,
        widthPt: widthPt,
        heightPt: heightPt,
        rotationQuarterTurns: rotationQuarterTurns,
        elements: elements.map((e) => e.clone()).toList(),
      );
}

class PdfTextReplaceResult {
  final Uint8List bytes;
  final int replacementCount;
  final String? note;

  const PdfTextReplaceResult({
    required this.bytes,
    required this.replacementCount,
    this.note,
  });
}

/// Engine powering Office360's visual PDF Editor Studio:
/// - Real content-stream text extraction & find/replace (for Latin-1/ASCII PDFs)
/// - High-fidelity composited PDF export (text with bundled/custom TTF fonts,
///   images, signatures, freehand ink/highlighter, shapes, stamps, notes,
///   permanent flattened redactions, new blank/lined/grid/dotted pages,
///   per-page rotation, global watermark, and page numbers)
/// - Pure-Dart vector-preserving fast path when no visual overlays exist.
abstract final class PdfEditorEngine {
  /// Extracts readable text strings from PDF content streams (both uncompressed
  /// and FlateDecode-compressed). Returns empty string for image-only scans.
  static String extractAllText(Uint8List pdfBytes) {
    PdfEngine.validatePdf(pdfBytes);
    final raw = latin1.decode(pdfBytes, allowInvalid: true);
    final buffer = StringBuffer();
    final objRe = RegExp(r'(\d+)\s+0\s+obj\b');

    for (final m in objRe.allMatches(raw)) {
      final start = m.end;
      final endObj = raw.indexOf('endobj', start);
      if (endObj == -1) continue;
      final body = raw.substring(start, endObj);
      if (!body.contains('stream') || !body.contains('endstream')) continue;
      if (body.contains('/Subtype /Image') || body.contains('/Subtype/Image')) {
        continue;
      }

      final streamText = _decodeStreamAsLatin1(pdfBytes, raw, start, endObj);
      if (streamText == null || (!streamText.contains('BT') && !streamText.contains('Tj') && !streamText.contains('TJ'))) {
        continue;
      }

      final extracted = _extractTextOperators(streamText);
      if (extracted.isNotEmpty) {
        if (buffer.isNotEmpty) buffer.writeln();
        buffer.write(extracted);
      }
    }
    return buffer.toString().trim();
  }

  /// Performs genuine content-stream text replacement inside uncompressed and
  /// FlateDecode-compressed PDF streams for literal ASCII/Latin-1 text strings.
  ///
  /// Subsetted CID/Identity-H fonts or scanned image PDFs cannot be safely
  /// rewritten without glyph-map reconstruction; in that case [replacementCount]
  /// is `0` and [note] explains the limitation transparently.
  static PdfTextReplaceResult replaceTextInPdf(
    Uint8List pdfBytes,
    String findText,
    String replaceText,
  ) {
    PdfEngine.validatePdf(pdfBytes);
    if (findText.isEmpty) {
      return PdfTextReplaceResult(
        bytes: pdfBytes,
        replacementCount: 0,
        note: 'Enter text to find.',
      );
    }

    final raw = latin1.decode(pdfBytes, allowInvalid: true);
    final out = BytesBuilder(copy: false);
    final objRe = RegExp(r'(\d+)\s+0\s+obj\b');
    final matches = objRe.allMatches(raw).toList();
    var cursor = 0;
    var totalReplaced = 0;

    for (final m in matches) {
      final bodyStart = m.end;
      final endObj = raw.indexOf('endobj', bodyStart);
      if (endObj == -1) continue;
      final endWithToken = endObj + 'endobj'.length;

      out.add(pdfBytes.sublist(cursor, bodyStart));
      final body = raw.substring(bodyStart, endObj);

      if (!body.contains('stream') ||
          !body.contains('endstream') ||
          body.contains('/Subtype /Image') ||
          body.contains('/Subtype/Image')) {
        out.add(pdfBytes.sublist(bodyStart, endWithToken));
        cursor = endWithToken;
        continue;
      }

      final streamIdx = body.indexOf('stream');
      final endStreamIdx = body.lastIndexOf('endstream');
      if (streamIdx == -1 || endStreamIdx <= streamIdx) {
        out.add(pdfBytes.sublist(bodyStart, endWithToken));
        cursor = endWithToken;
        continue;
      }

      var dataStart = bodyStart + streamIdx + 'stream'.length;
      if (dataStart < endObj && pdfBytes[dataStart] == 0x0D) dataStart++;
      if (dataStart < endObj && pdfBytes[dataStart] == 0x0A) dataStart++;

      var dataEnd = bodyStart + endStreamIdx;
      while (dataEnd > dataStart &&
          (pdfBytes[dataEnd - 1] == 0x0A || pdfBytes[dataEnd - 1] == 0x0D)) {
        dataEnd--;
      }

      final dictPart = body.substring(0, streamIdx);
      final isFlate = dictPart.contains('/FlateDecode');
      final hasOtherFilter =
          dictPart.contains('/Filter') && !isFlate;

      if (hasOtherFilter) {
        out.add(pdfBytes.sublist(bodyStart, endWithToken));
        cursor = endWithToken;
        continue;
      }

      String? decoded;
      try {
        final rawPayload = pdfBytes.sublist(dataStart, dataEnd);
        final plainBytes = isFlate
            ? Uint8List.fromList(const ZLibDecoder().decodeBytes(rawPayload))
            : rawPayload;
        decoded = latin1.decode(plainBytes, allowInvalid: true);
      } catch (_) {
        out.add(pdfBytes.sublist(bodyStart, endWithToken));
        cursor = endWithToken;
        continue;
      }

      final escFind = _escapePdfLiteral(findText);
      final escRep = _escapePdfLiteral(replaceText);

      var localCount = 0;
      var updated = decoded;
      if (updated.contains(escFind)) {
        final parts = updated.split(escFind);
        localCount = parts.length - 1;
        updated = parts.join(escRep);
      }

      if (localCount == 0) {
        out.add(pdfBytes.sublist(bodyStart, endWithToken));
        cursor = endWithToken;
        continue;
      }

      totalReplaced += localCount;
      final plainOut = Uint8List.fromList(latin1.encode(updated));
      final finalPayload = isFlate
          ? Uint8List.fromList(const ZLibEncoder().encode(plainOut))
          : plainOut;

      var newDict = dictPart.replaceAll(RegExp(r'/Length\s+\d+'), '');
      newDict = newDict.replaceFirst(
        '<<',
        '<< /Length ${finalPayload.length} ',
      );

      out.add(latin1.encode(newDict));
      out.add(latin1.encode('stream\n'));
      out.add(finalPayload);
      out.add(latin1.encode('\nendstream\nendobj'));
      cursor = endWithToken;
    }

    if (cursor < pdfBytes.length) {
      out.add(pdfBytes.sublist(cursor));
    }

    if (totalReplaced == 0) {
      return PdfTextReplaceResult(
        bytes: pdfBytes,
        replacementCount: 0,
        note:
            'No editable literal text match found. Some PDFs use subsetted CID fonts or scanned images — use the Text Overlay tool (with a highlight/white box) instead.',
      );
    }

    // Re-assemble via PdfEngine to rebuild clean byte offsets & xref table.
    final rebuilt = PdfEngine.splitPdf(
      out.toBytes(),
      List<int>.generate(PdfEngine.inspect(pdfBytes).pageCount, (i) => i),
    );
    return PdfTextReplaceResult(
      bytes: rebuilt,
      replacementCount: totalReplaced,
    );
  }

  /// Exports edited [pages] into a valid PDF.
  ///
  /// When pages have NO visual overlay elements and NO per-page rotation,
  /// uses the vector-preserving `PdfEngine` fast path.
  /// Otherwise, composites each page cleanly using `pw.Document` — ensuring
  /// permanent redactions burn out underlying pixels so sensitive info cannot
  /// be uncovered.
  static Future<Uint8List> exportEditedPdf({
    Uint8List? sourcePdfBytes,
    required List<PdfEditorPage> pages,
    Map<int, Uint8List> rasterizedSourcePages = const {},
    Map<String, Uint8List> fontBytesCache = const {},
    String? watermarkText,
    bool addPageNumbers = false,
    String title = 'Edited PDF',
  }) async {
    if (pages.isEmpty) {
      throw const FormatException('Document has no pages to save.');
    }

    final hasVisualEdits = pages.any((p) => p.elements.isNotEmpty) ||
        pages.any((p) => p.template != PdfNewPageTemplate.blank) ||
        pages.any((p) => p.rotationQuarterTurns != 0) ||
        sourcePdfBytes == null;

    // Pure vector-preserving fast path for reorder/delete/blank/watermark/page numbers only.
    if (!hasVisualEdits) {
      Uint8List result;
      if (pages.any((p) => p.isNewPage)) {
        final blankDoc = pw.Document()
          ..addPage(pw.Page(pageFormat: PdfPageFormat.a4, build: (_) => pw.SizedBox()));
        final blankBytes = await blankDoc.save();
        final slices = <Uint8List>[];
        for (final p in pages) {
          slices.add(p.isNewPage ? blankBytes : PdfEngine.splitPdf(sourcePdfBytes, [p.sourceIndex]));
        }
        result = PdfEngine.mergePdfs(slices);
      } else {
        result = PdfEngine.splitPdf(
          sourcePdfBytes,
          pages.map((p) => p.sourceIndex).toList(),
        );
      }
      if ((watermarkText != null && watermarkText.trim().isNotEmpty) || addPageNumbers) {
        result = PdfEngine.stampPdf(
          result,
          watermarkText: watermarkText,
          addPageNumbers: addPageNumbers,
        );
      }
      return result;
    }

    // Build reusable pw.Font map from any provided TTF bytes.
    final loadedFonts = <String, pw.Font>{};
    for (final entry in fontBytesCache.entries) {
      try {
        loadedFonts[entry.key] = pw.Font.ttf(ByteData.sublistView(entry.value));
      } catch (_) {
        // Fall back to default PDF Helvetica cleanly.
      }
    }

    final doc = pw.Document(title: title, creator: 'Office360 PDF Studio');
    final total = pages.length;

    for (var i = 0; i < total; i++) {
      final page = pages[i];
      final rot = ((page.rotationQuarterTurns % 4) + 4) % 4;
      final isSwapped = rot == 1 || rot == 3;
      final pwW = isSwapped ? page.heightPt : page.widthPt;
      final pwH = isSwapped ? page.widthPt : page.heightPt;
      final pageFormat = PdfPageFormat(pwW, pwH);

      Uint8List? bgBytes;
      if (!page.isNewPage) {
        final rawBg = rasterizedSourcePages[page.sourceIndex];
        if (rawBg != null) {
          bgBytes = _prepareBackgroundImage(
            rawBg,
            rotQuarterTurns: rot,
            elements: page.elements,
          );
        }
      }

      final memBg = bgBytes != null ? pw.MemoryImage(bgBytes) : null;

      doc.addPage(
        pw.Page(
          pageFormat: pageFormat,
          margin: pw.EdgeInsets.zero,
          build: (_) {
            final children = <pw.Widget>[];

            // 1. Background (rasterized original PDF page or new page template)
            if (memBg != null) {
              children.add(
                pw.Positioned.fill(
                  child: pw.Image(memBg, fit: pw.BoxFit.fill),
                ),
              );
            } else {
              children.add(
                pw.Positioned.fill(
                  child: _buildTemplateBackground(page.template, pwW, pwH),
                ),
              );
            }

            // 2. Render all overlay elements in layer order
            for (final el in page.elements) {
              switch (el) {
                case PdfTextElement():
                  final font = loadedFonts[el.fontFamily];
                  final align = switch (el.textAlign) {
                    'center' => pw.TextAlign.center,
                    'right' => pw.TextAlign.right,
                    _ => pw.TextAlign.left,
                  };
                  if (el.isWordReplacement || el.coverW != null) {
                    final patchW =
                        math.max(el.w, el.coverW ?? 0) * pwW;
                    final patchH =
                        math.max(el.h, el.coverH ?? 0) * pwH;
                    children.add(
                      pw.Positioned(
                        left: el.x * pwW,
                        top: el.y * pwH,
                        child: pw.Container(
                          width: patchW.clamp(8.0, pwW),
                          height: patchH.clamp(8.0, pwH),
                          color: PdfColor.fromInt(
                            el.bgColorHex ?? 0xFFFFFFFF,
                          ),
                        ),
                      ),
                    );
                    if (el.text.isNotEmpty) {
                      children.add(
                        pw.Positioned(
                          left: el.x * pwW,
                          top: el.y * pwH,
                          child: pw.Container(
                            width: (el.w * pwW).clamp(16.0, pwW),
                            padding: const pw.EdgeInsets.symmetric(
                              horizontal: 1,
                              vertical: 0,
                            ),
                            child: pw.Text(
                              el.text,
                              textAlign: align,
                              style: pw.TextStyle(
                                font: font,
                                fontSize: el.fontSize,
                                color: PdfColor.fromInt(el.colorHex),
                                fontWeight: el.bold
                                    ? pw.FontWeight.bold
                                    : pw.FontWeight.normal,
                                fontStyle: el.italic
                                    ? pw.FontStyle.italic
                                    : pw.FontStyle.normal,
                                decoration: el.underline
                                    ? pw.TextDecoration.underline
                                    : pw.TextDecoration.none,
                              ),
                            ),
                          ),
                        ),
                      );
                    }
                  } else {
                    children.add(
                      pw.Positioned(
                        left: el.x * pwW,
                        top: el.y * pwH,
                        child: pw.Container(
                          width: (el.w * pwW).clamp(24.0, pwW),
                          padding: const pw.EdgeInsets.symmetric(
                            horizontal: 3,
                            vertical: 2,
                          ),
                          decoration: (el.bgColorHex != null ||
                                  el.borderColorHex != null)
                              ? pw.BoxDecoration(
                                  color: el.bgColorHex != null
                                      ? PdfColor.fromInt(el.bgColorHex!)
                                      : null,
                                  border: el.borderColorHex != null
                                      ? pw.Border.all(
                                          color: PdfColor.fromInt(
                                            el.borderColorHex!,
                                          ),
                                          width: 1.0,
                                        )
                                      : null,
                                )
                              : null,
                          child: pw.Text(
                            el.text,
                            textAlign: align,
                            style: pw.TextStyle(
                              font: font,
                              fontSize: el.fontSize,
                              color: PdfColor.fromInt(el.colorHex),
                              fontWeight: el.bold
                                  ? pw.FontWeight.bold
                                  : pw.FontWeight.normal,
                              fontStyle: el.italic
                                  ? pw.FontStyle.italic
                                  : pw.FontStyle.normal,
                              decoration: el.underline
                                  ? pw.TextDecoration.underline
                                  : pw.TextDecoration.none,
                            ),
                          ),
                        ),
                      ),
                    );
                  }
                case PdfImageElement():
                  final mem = pw.MemoryImage(el.bytes);
                  final imgWidget = pw.SizedBox(
                    width: (el.w * pwW).clamp(16.0, pwW),
                    height: (el.h * pwH).clamp(16.0, pwH),
                    child: pw.Image(mem, fit: pw.BoxFit.contain),
                  );
                  children.add(
                    pw.Positioned(
                      left: el.x * pwW,
                      top: el.y * pwH,
                      child: el.opacity < 0.99
                          ? pw.Opacity(
                              opacity: el.opacity.clamp(0.1, 1.0),
                              child: imgWidget,
                            )
                          : imgWidget,
                    ),
                  );
                case PdfDrawElement():
                  if (el.points.length >= 2) {
                    children.add(
                      pw.Positioned.fill(
                        child: pw.CustomPaint(
                          size: PdfPoint(pwW, pwH),
                          painter: (canvas, size) {
                            final c = PdfColor.fromInt(el.colorHex);
                            canvas
                              ..saveContext()
                              ..setGraphicState(
                                PdfGraphicState(
                                  strokeOpacity: el.opacity,
                                  opacity: el.opacity,
                                ),
                              )
                              ..setStrokeColor(c)
                              ..setLineWidth(el.strokeWidth)
                              ..setLineCap(PdfLineCap.round)
                              ..setLineJoin(PdfLineJoin.round)
                              ..moveTo(
                                el.points.first.nx * size.x,
                                size.y - el.points.first.ny * size.y,
                              );
                            for (var k = 1; k < el.points.length; k++) {
                              canvas.lineTo(
                                el.points[k].nx * size.x,
                                size.y - el.points[k].ny * size.y,
                              );
                            }
                            canvas
                              ..strokePath()
                              ..restoreContext();
                          },
                        ),
                      ),
                    );
                  }
                case PdfShapeElement():
                  // Redaction is already permanently burned into the raster background
                  // (and we also draw solid black rectangle on blank pages).
                  children.add(
                    pw.Positioned.fill(
                      child: pw.CustomPaint(
                        size: PdfPoint(pwW, pwH),
                        painter: (canvas, size) {
                          final left = el.x * size.x;
                          final width = el.w * size.x;
                          final height = el.h * size.y;
                          final bottom = size.y - (el.y * size.y) - height;
                          final top = bottom + height;
                          final cx = left + width / 2;
                          final cy = bottom + height / 2;
                          final color = el.kind == PdfShapeKind.redact
                              ? PdfColors.black
                              : PdfColor.fromInt(el.colorHex);
                          canvas.saveContext();
                          switch (el.kind) {
                            case PdfShapeKind.redact:
                              canvas
                                ..setFillColor(PdfColors.black)
                                ..drawRect(left, bottom, width, height)
                                ..fillPath();
                            case PdfShapeKind.filledRect:
                              canvas
                                ..setGraphicState(
                                  PdfGraphicState(fillOpacity: el.opacity * 0.45),
                                )
                                ..setFillColor(color)
                                ..drawRect(left, bottom, width, height)
                                ..fillPath();
                            case PdfShapeKind.rect:
                              canvas
                                ..setStrokeColor(color)
                                ..setLineWidth(el.strokeWidth)
                                ..drawRect(left, bottom, width, height)
                                ..strokePath();
                            case PdfShapeKind.roundedRect:
                              final r = math.min(12.0, math.min(width, height) / 4);
                              canvas
                                ..setStrokeColor(color)
                                ..setLineWidth(el.strokeWidth)
                                ..drawRRect(left, bottom, width, height, r, r)
                                ..strokePath();
                            case PdfShapeKind.circle:
                              canvas
                                ..setStrokeColor(color)
                                ..setLineWidth(el.strokeWidth)
                                ..drawEllipse(cx, cy, width / 2, height / 2)
                                ..strokePath();
                            case PdfShapeKind.filledCircle:
                              canvas
                                ..setGraphicState(
                                  PdfGraphicState(fillOpacity: el.opacity * 0.45),
                                )
                                ..setFillColor(color)
                                ..drawEllipse(cx, cy, width / 2, height / 2)
                                ..fillPath();
                            case PdfShapeKind.line:
                              canvas
                                ..setStrokeColor(color)
                                ..setLineWidth(el.strokeWidth)
                                ..moveTo(left, top)
                                ..lineTo(left + width, bottom)
                                ..strokePath();
                            case PdfShapeKind.arrow:
                              final x1 = left;
                              final y1 = top;
                              final x2 = left + width;
                              final y2 = bottom;
                              final angle = math.atan2(y2 - y1, x2 - x1);
                              const head = 12.0;
                              canvas
                                ..setStrokeColor(color)
                                ..setLineWidth(el.strokeWidth)
                                ..moveTo(x1, y1)
                                ..lineTo(x2, y2)
                                ..moveTo(x2, y2)
                                ..lineTo(
                                  x2 - head * math.cos(angle - math.pi / 6),
                                  y2 - head * math.sin(angle - math.pi / 6),
                                )
                                ..moveTo(x2, y2)
                                ..lineTo(
                                  x2 - head * math.cos(angle + math.pi / 6),
                                  y2 - head * math.sin(angle + math.pi / 6),
                                )
                                ..strokePath();
                            case PdfShapeKind.doubleArrow:
                              final x1 = left;
                              final y1 = top;
                              final x2 = left + width;
                              final y2 = bottom;
                              final angle = math.atan2(y2 - y1, x2 - x1);
                              const head = 11.0;
                              canvas
                                ..setStrokeColor(color)
                                ..setLineWidth(el.strokeWidth)
                                ..moveTo(x1, y1)
                                ..lineTo(x2, y2)
                                ..moveTo(x2, y2)
                                ..lineTo(
                                  x2 - head * math.cos(angle - math.pi / 6),
                                  y2 - head * math.sin(angle - math.pi / 6),
                                )
                                ..moveTo(x2, y2)
                                ..lineTo(
                                  x2 - head * math.cos(angle + math.pi / 6),
                                  y2 - head * math.sin(angle + math.pi / 6),
                                )
                                ..moveTo(x1, y1)
                                ..lineTo(
                                  x1 + head * math.cos(angle - math.pi / 6),
                                  y1 + head * math.sin(angle - math.pi / 6),
                                )
                                ..moveTo(x1, y1)
                                ..lineTo(
                                  x1 + head * math.cos(angle + math.pi / 6),
                                  y1 + head * math.sin(angle + math.pi / 6),
                                )
                                ..strokePath();
                            case PdfShapeKind.check:
                              canvas
                                ..setStrokeColor(color)
                                ..setLineWidth(el.strokeWidth + 1.2)
                                ..setLineCap(PdfLineCap.round)
                                ..setLineJoin(PdfLineJoin.round)
                                ..moveTo(left + width * 0.12, bottom + height * 0.45)
                                ..lineTo(left + width * 0.42, bottom + height * 0.14)
                                ..lineTo(left + width * 0.88, bottom + height * 0.86)
                                ..strokePath();
                            case PdfShapeKind.cross:
                              canvas
                                ..setStrokeColor(color)
                                ..setLineWidth(el.strokeWidth + 0.8)
                                ..setLineCap(PdfLineCap.round)
                                ..moveTo(left + width * 0.15, top - height * 0.15)
                                ..lineTo(left + width * 0.85, bottom + height * 0.15)
                                ..moveTo(left + width * 0.85, top - height * 0.15)
                                ..lineTo(left + width * 0.15, bottom + height * 0.15)
                                ..strokePath();
                            case PdfShapeKind.star:
                              final outerR = math.min(width, height) * 0.48;
                              final innerR = outerR * 0.42;
                              for (var k = 0; k < 10; k++) {
                                final r = k.isEven ? outerR : innerR;
                                final a = math.pi / 2 + k * math.pi / 5;
                                final px = cx + r * math.cos(a);
                                final py = cy + r * math.sin(a);
                                if (k == 0) {
                                  canvas.moveTo(px, py);
                                } else {
                                  canvas.lineTo(px, py);
                                }
                              }
                              canvas
                                ..closePath()
                                ..setStrokeColor(color)
                                ..setLineWidth(el.strokeWidth)
                                ..strokePath();
                          }
                          canvas.restoreContext();
                        },
                      ),
                    ),
                  );
                case PdfStampElement():
                  final c = PdfColor.fromInt(el.colorHex);
                  children.add(
                    pw.Positioned(
                      left: el.x * pwW,
                      top: el.y * pwH,
                      child: pw.Container(
                        padding: const pw.EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: pw.BoxDecoration(
                          border: pw.Border.all(color: c, width: 2.2),
                          borderRadius: pw.BorderRadius.circular(5),
                        ),
                        child: pw.Text(
                          el.text.toUpperCase(),
                          style: pw.TextStyle(
                            color: c,
                            fontSize: 15,
                            fontWeight: pw.FontWeight.bold,
                            letterSpacing: 1.5,
                          ),
                        ),
                      ),
                    ),
                  );
                case PdfNoteElement():
                  children.add(
                    pw.Positioned(
                      left: el.x * pwW,
                      top: el.y * pwH,
                      child: pw.Container(
                        width: (el.w * pwW).clamp(80.0, pwW * 0.65),
                        padding: const pw.EdgeInsets.all(6),
                        decoration: pw.BoxDecoration(
                          color: PdfColor.fromInt(el.colorHex),
                          border: pw.Border.all(color: PdfColors.amber800, width: 0.8),
                          borderRadius: pw.BorderRadius.circular(4),
                        ),
                        child: pw.Text(
                          el.text,
                          style: const pw.TextStyle(
                            fontSize: 9.5,
                            color: PdfColors.black,
                          ),
                        ),
                      ),
                    ),
                  );
              }
            }

            // 3. Global watermark overlay
            if (watermarkText != null && watermarkText.trim().isNotEmpty) {
              children.add(
                pw.Center(
                  child: pw.Transform.rotate(
                    angle: -0.6,
                    child: pw.Opacity(
                      opacity: 0.18,
                      child: pw.Text(
                        watermarkText.trim(),
                        style: pw.TextStyle(
                          fontSize: 44,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColors.grey700,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }

            // 4. Global page number overlay
            if (addPageNumbers) {
              children.add(
                pw.Positioned(
                  right: 18,
                  bottom: 12,
                  child: pw.Text(
                    'Page ${i + 1} / $total',
                    style: const pw.TextStyle(
                      fontSize: 9,
                      color: PdfColors.grey700,
                    ),
                  ),
                ),
              );
            }

            return pw.Stack(children: children);
          },
        ),
      );
    }

    return doc.save();
  }

  static pw.Widget _buildTemplateBackground(
    PdfNewPageTemplate template,
    double w,
    double h,
  ) {
    if (template == PdfNewPageTemplate.blank) {
      return pw.Container(color: PdfColors.white);
    }
    return pw.CustomPaint(
      size: PdfPoint(w, h),
      painter: (canvas, size) {
        canvas
          ..setFillColor(PdfColors.white)
          ..drawRect(0, 0, size.x, size.y)
          ..fillPath()
          ..setStrokeColor(PdfColors.blueGrey100)
          ..setFillColor(PdfColors.blueGrey200)
          ..setLineWidth(0.5);
        switch (template) {
          case PdfNewPageTemplate.lined:
            for (var y = size.y - 48; y >= 32; y -= 24) {
              canvas
                ..moveTo(32, y)
                ..lineTo(size.x - 32, y)
                ..strokePath();
            }
            canvas
              ..setStrokeColor(PdfColors.red100)
              ..moveTo(64, 24)
              ..lineTo(64, size.y - 24)
              ..strokePath();
          case PdfNewPageTemplate.grid:
            for (var x = 24.0; x <= size.x - 24; x += 22) {
              canvas
                ..moveTo(x, 24)
                ..lineTo(x, size.y - 24)
                ..strokePath();
            }
            for (var y = 24.0; y <= size.y - 24; y += 22) {
              canvas
                ..moveTo(24, y)
                ..lineTo(size.x - 24, y)
                ..strokePath();
            }
          case PdfNewPageTemplate.dotted:
            for (var x = 28.0; x <= size.x - 28; x += 22) {
              for (var y = 28.0; y <= size.y - 28; y += 22) {
                canvas
                  ..drawEllipse(x, y, 1.0, 1.0)
                  ..fillPath();
              }
            }
          case PdfNewPageTemplate.blank:
            break;
        }
      },
    );
  }

  /// Applies per-page rotation and permanently **burns out** any redacted regions
  /// directly into the rasterized image pixels so sensitive text/images are
  /// irreversibly removed.
  static Uint8List _prepareBackgroundImage(
    Uint8List rawPngOrJpg, {
    required int rotQuarterTurns,
    required List<PdfOverlayElement> elements,
  }) {
    final redactions = elements
        .whereType<PdfShapeElement>()
        .where((e) => e.kind == PdfShapeKind.redact)
        .toList();
    if (rotQuarterTurns == 0 && redactions.isEmpty) {
      return rawPngOrJpg;
    }
    var decoded = img.decodeImage(rawPngOrJpg);
    if (decoded == null) return rawPngOrJpg;

    if (rotQuarterTurns != 0) {
      decoded = img.copyRotate(decoded, angle: rotQuarterTurns * 90);
    }

    for (final r in redactions) {
      final x1 = (r.x * decoded.width).round().clamp(0, decoded.width - 1);
      final y1 = (r.y * decoded.height).round().clamp(0, decoded.height - 1);
      final x2 = ((r.x + r.w) * decoded.width).round().clamp(0, decoded.width - 1);
      final y2 = ((r.y + r.h) * decoded.height).round().clamp(0, decoded.height - 1);
      img.fillRect(
        decoded,
        x1: math.min(x1, x2),
        y1: math.min(y1, y2),
        x2: math.max(x1, x2),
        y2: math.max(y1, y2),
        color: img.ColorRgb8(0, 0, 0),
      );
    }

    return Uint8List.fromList(img.encodeJpg(decoded, quality: 88));
  }

  static String? _decodeStreamAsLatin1(
    Uint8List pdfBytes,
    String raw,
    int bodyStart,
    int endObj,
  ) {
    final body = raw.substring(bodyStart, endObj);
    final streamIdx = body.indexOf('stream');
    final endStreamIdx = body.lastIndexOf('endstream');
    if (streamIdx == -1 || endStreamIdx <= streamIdx) return null;

    var dataStart = bodyStart + streamIdx + 'stream'.length;
    if (dataStart < endObj && pdfBytes[dataStart] == 0x0D) dataStart++;
    if (dataStart < endObj && pdfBytes[dataStart] == 0x0A) dataStart++;
    var dataEnd = bodyStart + endStreamIdx;
    while (dataEnd > dataStart &&
        (pdfBytes[dataEnd - 1] == 0x0A || pdfBytes[dataEnd - 1] == 0x0D)) {
      dataEnd--;
    }

    final dictPart = body.substring(0, streamIdx);
    final payload = pdfBytes.sublist(dataStart, dataEnd);
    try {
      if (dictPart.contains('/FlateDecode')) {
        return latin1.decode(
          const ZLibDecoder().decodeBytes(payload),
          allowInvalid: true,
        );
      }
      if (!dictPart.contains('/Filter')) {
        return latin1.decode(payload, allowInvalid: true);
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  static String _extractTextOperators(String stream) {
    final lines = <String>[];
    final currentLine = StringBuffer();
    double? prevLineY;
    double curY = 0;

    void flushLine() {
      final t = currentLine.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
      if (t.isNotEmpty) lines.add(t);
      currentLine.clear();
    }

    void appendToken(String text) {
      if (text.isEmpty) return;
      if (prevLineY != null && (curY - prevLineY!).abs() > 2.0) {
        flushLine();
      }
      if (currentLine.isNotEmpty &&
          !currentLine.toString().endsWith(' ') &&
          !text.startsWith(' ')) {
        currentLine.write(' ');
      }
      currentLine.write(text);
      prevLineY = curY;
    }

    // Walk text positioning and text-showing operators in stream order so both
    // paragraph-block PDFs and word-per-BT generators (like dart_pdf) extract
    // clean, readable lines.
    final opRe = RegExp(
      r'\bBT\b'
      r'|(-?\d+(?:\.\d+)?)\s+(-?\d+(?:\.\d+)?)\s+(-?\d+(?:\.\d+)?)\s+(-?\d+(?:\.\d+)?)\s+(-?\d+(?:\.\d+)?)\s+(-?\d+(?:\.\d+)?)\s+Tm'
      r'|(-?\d+(?:\.\d+)?)\s+(-?\d+(?:\.\d+)?)\s+T[dD]'
      r'|\bT\*'
      r'|\(((?:\\.|[^\\()])*)\)\s*Tj'
      r'|\[((?:[^\[\]])*)\]\s*TJ',
    );

    for (final m in opRe.allMatches(stream)) {
      final token = m.group(0)!;
      if (token == 'BT') {
        curY = 0;
      } else if (token.endsWith('Tm')) {
        curY = double.tryParse(m.group(6) ?? '') ?? curY;
      } else if (token.endsWith('Td') || token.endsWith('TD')) {
        final dy = double.tryParse(m.group(8) ?? '') ?? 0;
        curY += dy;
      } else if (token == 'T*') {
        flushLine();
      } else if (m.group(9) != null) {
        appendToken(_unescapePdfLiteral(m.group(9)!));
      } else if (m.group(10) != null) {
        final inner = m.group(10)!;
        final seg = StringBuffer();
        for (final sm in RegExp(r'\(((?:\\.|[^\\()])*)\)').allMatches(inner)) {
          seg.write(_unescapePdfLiteral(sm.group(1)!));
        }
        appendToken(seg.toString());
      }
    }

    flushLine();
    return lines.join('\n');
  }

  static String _escapePdfLiteral(String s) => s
      .replaceAll('\\', '\\\\')
      .replaceAll('(', '\\(')
      .replaceAll(')', '\\)');

  /// Extracts individual positioned words with normalized `[0..1]` top-left
  /// page bounding boxes, font size, bold/italic style, font family hint, and
  /// fill color directly from PDF content streams.
  ///
  /// Supports uncompressed and `FlateDecode` streams, `/Pages` tree traversal
  /// with inherited `/MediaBox`/`/Rotate`/`/Resources`, `/ToUnicode` CMaps for
  /// CID/subsetted fonts, `Tj`/`TJ`/`'`/`"` operators, and kerning word splits.
  static Map<int, List<PdfWordRun>> extractPositionedWords(Uint8List pdfBytes) {
    PdfEngine.validatePdf(pdfBytes);
    final raw = latin1.decode(pdfBytes, allowInvalid: true);
    final objects = _parseIndirectObjects(raw);
    final pages = _collectOrderedPages(raw, objects);
    final result = <int, List<PdfWordRun>>{};

    for (var pageIdx = 0; pageIdx < pages.length; pageIdx++) {
      final pageMeta = pages[pageIdx];
      final fonts = _parsePageFonts(pageMeta.resourcesDict, pdfBytes, raw, objects);
      final combinedStream = StringBuffer();

      for (final refNum in pageMeta.contentObjNums) {
        final obj = objects[refNum];
        if (obj == null) continue;
        final decoded = _decodeStreamAsLatin1(pdfBytes, raw, obj.bodyStart, obj.endObj);
        if (decoded != null && decoded.isNotEmpty) {
          combinedStream.writeln(decoded);
        }
      }

      if (combinedStream.isEmpty) {
        result[pageIdx] = const [];
        continue;
      }

      final words = _interpretStreamForWords(
        pageIndex: pageIdx,
        stream: combinedStream.toString(),
        mediaBox: pageMeta.mediaBox,
        rotateDeg: pageMeta.rotateDeg,
        fonts: fonts,
      );
      result[pageIdx] = _mergeAdjacentWordFragments(words, pageMeta.mediaBox);
    }

    return result;
  }

  static Map<int, _PdfObj> _parseIndirectObjects(String raw) {
    final objects = <int, _PdfObj>{};
    final objRe = RegExp(r'(\d+)\s+(\d+)\s+obj\b');
    for (final m in objRe.allMatches(raw)) {
      final objNum = int.tryParse(m.group(1) ?? '');
      if (objNum == null) continue;
      final start = m.end;
      final endObj = raw.indexOf('endobj', start);
      if (endObj == -1) continue;
      final body = raw.substring(start, endObj);
      final streamIdx = body.indexOf('stream');
      final dictPart = streamIdx >= 0 ? body.substring(0, streamIdx) : body;
      objects[objNum] = _PdfObj(
        objNum: objNum,
        bodyStart: start,
        endObj: endObj,
        dictText: dictPart,
      );
    }
    return objects;
  }

  static List<_PdfPageMeta> _collectOrderedPages(
    String raw,
    Map<int, _PdfObj> objects,
  ) {
    final pages = <_PdfPageMeta>[];
    final visited = <int>{};

    void walkNode(
      int objNum,
      List<double>? inhMediaBox,
      int inhRotate,
      String? inhResources,
    ) {
      if (!visited.add(objNum)) return;
      final obj = objects[objNum];
      if (obj == null) return;
      final d = obj.dictText;

      final mediaBox = _parseRectBox(d, '/MediaBox') ??
          _parseRectBox(d, '/CropBox') ??
          inhMediaBox;
      final rotMatch = RegExp(r'/Rotate\s+(-?\d+)').firstMatch(d);
      final rotate = rotMatch != null ? (int.tryParse(rotMatch.group(1)!) ?? inhRotate) : inhRotate;
      final res = _extractResourcesDict(d, objects) ?? inhResources;

      if (RegExp(r'/Type\s*/Pages\b').hasMatch(d) || d.contains('/Kids')) {
        final kidsArr = _extractArrayBody(d, '/Kids');
        if (kidsArr != null) {
          for (final km in RegExp(r'(\d+)\s+\d+\s+R').allMatches(kidsArr)) {
            final kidNum = int.tryParse(km.group(1) ?? '');
            if (kidNum != null) walkNode(kidNum, mediaBox, rotate, res);
          }
        }
        return;
      }

      if (RegExp(r'/Type\s*/Page(?!s)\b').hasMatch(d)) {
        final contents = _extractContentRefs(d);
        pages.add(
          _PdfPageMeta(
            mediaBox: mediaBox ?? const [0, 0, 595.28, 841.89],
            rotateDeg: ((rotate % 360) + 360) % 360,
            resourcesDict: res ?? '',
            contentObjNums: contents,
          ),
        );
      }
    }

    // Try trailer /Root -> catalog /Pages first.
    final rootMatches = RegExp(r'/Root\s+(\d+)\s+\d+\s+R').allMatches(raw);
    if (rootMatches.isNotEmpty) {
      final rootNum = int.tryParse(rootMatches.last.group(1) ?? '');
      final rootObj = rootNum != null ? objects[rootNum] : null;
      final pagesMatch = rootObj != null
          ? RegExp(r'/Pages\s+(\d+)\s+\d+\s+R').firstMatch(rootObj.dictText)
          : null;
      final pagesNum = pagesMatch != null ? int.tryParse(pagesMatch.group(1)!) : null;
      if (pagesNum != null) {
        walkNode(pagesNum, null, 0, null);
      }
    }

    // Fallback: collect all /Type /Page objects in appearance order (with /Parent inheritance).
    if (pages.isEmpty) {
      for (final obj in objects.values) {
        final d = obj.dictText;
        if (!RegExp(r'/Type\s*/Page(?!s)\b').hasMatch(d)) continue;
        List<double>? mb = _parseRectBox(d, '/MediaBox') ?? _parseRectBox(d, '/CropBox');
        int rot = int.tryParse(RegExp(r'/Rotate\s+(-?\d+)').firstMatch(d)?.group(1) ?? '') ?? 0;
        String? res = _extractResourcesDict(d, objects);
        var curDict = d;
        var guard = 0;
        while ((mb == null || res == null) && guard < 8) {
          guard++;
          final parentMatch = RegExp(r'/Parent\s+(\d+)\s+\d+\s+R').firstMatch(curDict);
          final pNum = parentMatch != null ? int.tryParse(parentMatch.group(1)!) : null;
          final pObj = pNum != null ? objects[pNum] : null;
          if (pObj == null) break;
          curDict = pObj.dictText;
          mb ??= _parseRectBox(curDict, '/MediaBox') ?? _parseRectBox(curDict, '/CropBox');
          res ??= _extractResourcesDict(curDict, objects);
        }
        pages.add(
          _PdfPageMeta(
            mediaBox: mb ?? const [0, 0, 595.28, 841.89],
            rotateDeg: ((rot % 360) + 360) % 360,
            resourcesDict: res ?? '',
            contentObjNums: _extractContentRefs(d),
          ),
        );
      }
    }

    return pages;
  }

  static List<double>? _parseRectBox(String dict, String key) {
    final m = RegExp(
      '$key\\s*\\[\\s*(-?\\d+(?:\\.\\d+)?)\\s+(-?\\d+(?:\\.\\d+)?)\\s+(-?\\d+(?:\\.\\d+)?)\\s+(-?\\d+(?:\\.\\d+)?)\\s*\\]',
    ).firstMatch(dict);
    if (m == null) return null;
    final x0 = double.tryParse(m.group(1)!);
    final y0 = double.tryParse(m.group(2)!);
    final x1 = double.tryParse(m.group(3)!);
    final y1 = double.tryParse(m.group(4)!);
    if (x0 == null || y0 == null || x1 == null || y1 == null) return null;
    if ((x1 - x0).abs() < 1 || (y1 - y0).abs() < 1) return null;
    return [math.min(x0, x1), math.min(y0, y1), math.max(x0, x1), math.max(y0, y1)];
  }

  static String? _extractResourcesDict(String dict, Map<int, _PdfObj> objects) {
    final refM = RegExp(r'/Resources\s+(\d+)\s+\d+\s+R').firstMatch(dict);
    if (refM != null) {
      final num = int.tryParse(refM.group(1)!);
      return num != null ? objects[num]?.dictText : null;
    }
    return _extractNestedDictBody(dict, '/Resources');
  }

  static String? _extractNestedDictBody(String src, String key) {
    final idx = src.indexOf(key);
    if (idx < 0) return null;
    final start = src.indexOf('<<', idx + key.length);
    if (start < 0) return null;
    var depth = 0;
    for (var i = start; i < src.length - 1; i++) {
      final ch = src.codeUnitAt(i);
      final next = src.codeUnitAt(i + 1);
      if (ch == 0x3C && next == 0x3C) {
        depth++;
        i++;
      } else if (ch == 0x3E && next == 0x3E) {
        depth--;
        i++;
        if (depth == 0) {
          return src.substring(start + 2, i - 1);
        }
      }
    }
    return null;
  }

  static String? _extractArrayBody(String src, String key) {
    final idx = src.indexOf(key);
    if (idx < 0) return null;
    final start = src.indexOf('[', idx + key.length);
    if (start < 0) return null;
    final end = src.indexOf(']', start);
    if (end < 0) return null;
    return src.substring(start + 1, end);
  }

  static List<int> _extractContentRefs(String dict) {
    final single = RegExp(r'/Contents\s+(\d+)\s+\d+\s+R').firstMatch(dict);
    if (single != null) {
      final n = int.tryParse(single.group(1)!);
      return n != null ? [n] : const [];
    }
    final arr = _extractArrayBody(dict, '/Contents');
    if (arr != null) {
      final out = <int>[];
      for (final m in RegExp(r'(\d+)\s+\d+\s+R').allMatches(arr)) {
        final n = int.tryParse(m.group(1)!);
        if (n != null) out.add(n);
      }
      return out;
    }
    return const [];
  }

  static Map<String, _PdfFontInfo> _parsePageFonts(
    String resourcesDict,
    Uint8List pdfBytes,
    String raw,
    Map<int, _PdfObj> objects,
  ) {
    final result = <String, _PdfFontInfo>{};
    if (resourcesDict.isEmpty) return result;

    String? fontDictBody;
    final fontRef = RegExp(r'/Font\s+(\d+)\s+\d+\s+R').firstMatch(resourcesDict);
    if (fontRef != null) {
      final n = int.tryParse(fontRef.group(1)!);
      fontDictBody = n != null ? objects[n]?.dictText : null;
    } else {
      fontDictBody = _extractNestedDictBody(resourcesDict, '/Font');
    }
    if (fontDictBody == null || fontDictBody.isEmpty) return result;

    for (final m in RegExp(r'/([^\s/<>\[\]()]+)\s+(\d+)\s+\d+\s+R').allMatches(fontDictBody)) {
      final name = '/${m.group(1)!}';
      final objNum = int.tryParse(m.group(2)!);
      final obj = objNum != null ? objects[objNum] : null;
      if (obj == null) continue;
      final d = obj.dictText;

      final baseFont = RegExp(r'/BaseFont\s*/([^\s/<>\[\]()]+)').firstMatch(d)?.group(1) ?? '';
      final lower = baseFont.toLowerCase();
      final bold = lower.contains('bold') || lower.contains('-bd') || lower.contains('semibold') || lower.contains('heavy') || lower.contains('black');
      final italic = lower.contains('italic') || lower.contains('oblique') || lower.contains('-it');
      final String hint;
      if (lower.contains('courier') || lower.contains('mono') || lower.contains('consolas') || lower.contains('menlo')) {
        hint = 'mono';
      } else if (lower.contains('times') || lower.contains('serif') || lower.contains('georgia') || lower.contains('garamond') || lower.contains('cambria') || lower.contains('palatino') || lower.contains('minion')) {
        hint = 'serif';
      } else {
        hint = 'sans';
      }

      Map<int, String>? toUnicode;
      var cidBytes = 1;
      final tuMatch = RegExp(r'/ToUnicode\s+(\d+)\s+\d+\s+R').firstMatch(d);
      if (tuMatch != null) {
        final tuNum = int.tryParse(tuMatch.group(1)!);
        final tuObj = tuNum != null ? objects[tuNum] : null;
        if (tuObj != null) {
          final cmap = _decodeStreamAsLatin1(pdfBytes, raw, tuObj.bodyStart, tuObj.endObj);
          if (cmap != null) {
            final parsed = _parseToUnicodeCMap(cmap);
            toUnicode = parsed.$1;
            cidBytes = parsed.$2;
          }
        }
      }
      result[name] = _PdfFontInfo(
        bold: bold,
        italic: italic,
        fontHint: hint,
        toUnicode: toUnicode,
        cidByteLen: cidBytes,
      );
    }
    return result;
  }

  static (Map<int, String>, int) _parseToUnicodeCMap(String cmap) {
    final map = <int, String>{};
    var byteLen = 1;

    String hexToUtf16(String hex) {
      final clean = hex.replaceAll(RegExp(r'\s+'), '');
      final codes = <int>[];
      for (var i = 0; i + 3 < clean.length; i += 4) {
        final cp = int.tryParse(clean.substring(i, i + 4), radix: 16);
        if (cp != null) codes.add(cp);
      }
      if (codes.isEmpty && clean.length == 2) {
        final cp = int.tryParse(clean, radix: 16);
        if (cp != null) return String.fromCharCode(cp);
      }
      return String.fromCharCodes(codes);
    }

    for (final sec in RegExp(r'beginbfchar([\s\S]*?)endbfchar').allMatches(cmap)) {
      for (final m in RegExp(r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>').allMatches(sec.group(1)!)) {
        final srcHex = m.group(1)!;
        if (srcHex.length >= 4) byteLen = 2;
        final src = int.tryParse(srcHex, radix: 16);
        if (src != null) map[src] = hexToUtf16(m.group(2)!);
      }
    }

    for (final sec in RegExp(r'beginbfrange([\s\S]*?)endbfrange').allMatches(cmap)) {
      final body = sec.group(1)!;
      for (final m in RegExp(r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>').allMatches(body)) {
        final sHex = m.group(1)!;
        if (sHex.length >= 4) byteLen = 2;
        final start = int.tryParse(sHex, radix: 16);
        final end = int.tryParse(m.group(2)!, radix: 16);
        final dstHex = m.group(3)!;
        if (start == null || end == null || end < start || (end - start) > 1024) continue;
        final dstStart = int.tryParse(dstHex, radix: 16);
        if (dstStart == null) continue;
        for (var code = start; code <= end; code++) {
          map[code] = String.fromCharCode(dstStart + (code - start));
        }
      }
      for (final m in RegExp(r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>\s*\[([^\]]*)\]').allMatches(body)) {
        final sHex = m.group(1)!;
        if (sHex.length >= 4) byteLen = 2;
        final start = int.tryParse(sHex, radix: 16);
        if (start == null) continue;
        var offset = 0;
        for (final dm in RegExp(r'<([0-9A-Fa-f]+)>').allMatches(m.group(3)!)) {
          map[start + offset] = hexToUtf16(dm.group(1)!);
          offset++;
        }
      }
    }
    return (map, byteLen);
  }

  static List<double> _mulMat(List<double> m1, List<double> m2) => [
        m1[0] * m2[0] + m1[1] * m2[2],
        m1[0] * m2[1] + m1[1] * m2[3],
        m1[2] * m2[0] + m1[3] * m2[2],
        m1[2] * m2[1] + m1[3] * m2[3],
        m1[4] * m2[0] + m1[5] * m2[2] + m2[4],
        m1[4] * m2[1] + m1[5] * m2[3] + m2[5],
      ];

  static String _decodePdfStr(_PdfStr s, _PdfFontInfo? font) {
    final bytes = s.bytes;
    if (font?.toUnicode != null && font!.toUnicode!.isNotEmpty) {
      final map = font.toUnicode!;
      final sb = StringBuffer();
      final step = font.cidByteLen;
      for (var i = 0; i < bytes.length; i += step) {
        int code;
        if (step == 2 && i + 1 < bytes.length) {
          code = (bytes[i] << 8) | bytes[i + 1];
        } else {
          code = bytes[i];
        }
        sb.write(map[code] ?? (code >= 32 && code < 127 ? String.fromCharCode(code) : ''));
      }
      return sb.toString();
    }
    if (s.isHex && bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
      final codes = <int>[];
      for (var i = 2; i + 1 < bytes.length; i += 2) {
        codes.add((bytes[i] << 8) | bytes[i + 1]);
      }
      return String.fromCharCodes(codes);
    }
    final sb = StringBuffer();
    for (final b in bytes) {
      sb.writeCharCode(_winAnsiToUnicode(b));
    }
    return sb.toString();
  }

  static int _winAnsiToUnicode(int b) {
    return switch (b) {
      0x80 => 0x20AC, // €
      0x85 => 0x2026, // …
      0x91 => 0x2018, // ‘
      0x92 => 0x2019, // ’
      0x93 => 0x201C, // “
      0x94 => 0x201D, // ”
      0x95 => 0x2022, // •
      0x96 => 0x2013, // –
      0x97 => 0x2014, // —
      _ => b,
    };
  }

  static double _glyphWidthFactor(int codeUnit, String fontHint, bool bold) {
    if (fontHint == 'mono') return 0.60;
    final ch = String.fromCharCode(codeUnit);
    double w;
    if (ch == ' ') {
      w = 0.28;
    } else if ('iljtfrI1!|.,:;\'"`()[]'.contains(ch)) {
      w = 0.29;
    } else if ('mwMW@%'.contains(ch)) {
      w = 0.85;
    } else if (codeUnit >= 0x41 && codeUnit <= 0x5A) {
      w = fontHint == 'serif' ? 0.66 : 0.68;
    } else if (codeUnit >= 0x30 && codeUnit <= 0x39) {
      w = 0.56;
    } else {
      w = fontHint == 'serif' ? 0.49 : 0.52;
    }
    return bold ? w * 1.07 : w;
  }

  static List<PdfWordRun> _interpretStreamForWords({
    required int pageIndex,
    required String stream,
    required List<double> mediaBox,
    required int rotateDeg,
    required Map<String, _PdfFontInfo> fonts,
  }) {
    final mx0 = mediaBox[0];
    final my0 = mediaBox[1];
    final pageW = mediaBox[2] - mx0;
    final pageH = mediaBox[3] - my0;
    if (pageW < 1 || pageH < 1) return const [];

    final tokens = _tokenizePdfStream(stream);
    final words = <PdfWordRun>[];
    final stack = <_PdfGState>[];
    var gs = _PdfGState();
    var tm = <double>[1, 0, 0, 1, 0, 0];
    var lm = <double>[1, 0, 0, 1, 0, 0];
    final operands = <Object>[];

    void addWordRun(String text, double startTx, double endTx, double baselineTy, double txScaleX, double effectiveFontPt, _PdfFontInfo? font) {
      final trimmed = text.trim();
      if (trimmed.isEmpty) return;

      // Map baseline start & end in text space -> user space via CTM.
      final dStart = _mulMat([1, 0, 0, 1, startTx, baselineTy], gs.ctm);
      final dEnd = _mulMat([1, 0, 0, 1, endTx, baselineTy], gs.ctm);

      final xPt = math.min(dStart[4], dEnd[4]);
      final yPt = dStart[5];
      final wPt = (dEnd[4] - dStart[4]).abs();
      final fPt = effectiveFontPt.clamp(3.0, 180.0);
      final hPt = fPt * 1.24;
      final topPt = yPt + fPt * 0.88;

      var nx = (xPt - mx0) / pageW;
      var ny = 1.0 - (topPt - my0) / pageH;
      var nw = math.max(wPt, fPt * 0.35) / pageW;
      var nh = hPt / pageH;

      // Handle page /Rotate for normalized top-left coordinates.
      if (rotateDeg == 90) {
        final rx = 1.0 - ny - nh;
        final ry = nx;
        final rw = nh;
        final rh = nw;
        nx = rx;
        ny = ry;
        nw = rw;
        nh = rh;
      } else if (rotateDeg == 180) {
        nx = 1.0 - nx - nw;
        ny = 1.0 - ny - nh;
      } else if (rotateDeg == 270) {
        final rx = ny;
        final ry = 1.0 - nx - nw;
        final rw = nh;
        final rh = nw;
        nx = rx;
        ny = ry;
        nw = rw;
        nh = rh;
      }

      if (nx > 1.02 || nx + nw < -0.02 || ny > 1.02 || ny + nh < -0.02) return;

      words.add(
        PdfWordRun(
          pageIndex: pageIndex,
          text: trimmed,
          x: nx.clamp(0.0, 0.99),
          y: ny.clamp(0.0, 0.99),
          w: nw.clamp(0.008, 1.0 - nx.clamp(0.0, 0.99)),
          h: nh.clamp(0.01, 1.0 - ny.clamp(0.0, 0.99)),
          fontSizePt: fPt,
          colorHex: gs.fillColorHex,
          bold: font?.bold ?? false,
          italic: font?.italic ?? false,
          fontHint: font?.fontHint ?? 'sans',
        ),
      );
    }

    void emitTextItems(List<Object> items) {
      final font = fonts[gs.fontName];
      final fontHint = font?.fontHint ?? 'sans';
      final isBold = font?.bold ?? false;
      final fs = gs.fontSize;
      final tz = gs.hScale / 100.0;

      // Full transform of text matrix into CTM user space.
      final dev = _mulMat(tm, gs.ctm);
      final scaleX = math.sqrt(dev[0] * dev[0] + dev[1] * dev[1]);
      final scaleY = math.sqrt(dev[2] * dev[2] + dev[3] * dev[3]);
      final effFontPt = (fs * (scaleY > 0.01 ? scaleY : 1.0)).abs();

      final curWord = StringBuffer();
      var wordStartOffset = 0.0;
      var curOffset = 0.0;

      void flushWord() {
        if (curWord.isEmpty) return;
        final txScale = tm[0] == 0 ? 1.0 : tm[0];
        final startX = tm[4] + wordStartOffset * txScale;
        final endX = tm[4] + curOffset * txScale;
        addWordRun(curWord.toString(), startX, endX, tm[5], scaleX, effFontPt, font);
        curWord.clear();
      }

      for (final item in items) {
        if (item is double) {
          final dx = (-item / 1000.0) * fs * tz;
          // Kerning jump larger than ~0.16em acts as a word space.
          if (dx > fs * 0.16 * tz) {
            flushWord();
          }
          curOffset += dx;
        } else if (item is _PdfStr) {
          final text = _decodePdfStr(item, font);
          for (var i = 0; i < text.length; i++) {
            final cu = text.codeUnitAt(i);
            final chAdvance = _glyphWidthFactor(cu, fontHint, isBold) * fs * tz +
                gs.charSpace * tz +
                (cu == 0x20 ? gs.wordSpace * tz : 0.0);
            if (cu == 0x20 || cu == 0x09 || cu == 0x0A || cu == 0x0D || cu == 0xA0) {
              flushWord();
              curOffset += chAdvance;
            } else {
              if (curWord.isEmpty) wordStartOffset = curOffset;
              curWord.writeCharCode(cu);
              curOffset += chAdvance;
            }
          }
        }
      }
      flushWord();
      tm[4] += curOffset * (tm[0] == 0 ? 1.0 : tm[0]);
    }

    double numAt(int idxFromEnd, [double fallback = 0]) {
      final i = operands.length - idxFromEnd;
      if (i < 0 || i >= operands.length) return fallback;
      final v = operands[i];
      return v is double ? v : fallback;
    }

    for (final tok in tokens) {
      if (tok is String && !tok.startsWith('/')) {
        switch (tok) {
          case 'q':
            stack.add(gs.clone());
          case 'Q':
            if (stack.isNotEmpty) gs = stack.removeLast();
          case 'cm':
            if (operands.length >= 6) {
              final m = [
                numAt(6, 1),
                numAt(5),
                numAt(4),
                numAt(3, 1),
                numAt(2),
                numAt(1),
              ];
              gs.ctm = _mulMat(m, gs.ctm);
            }
          case 'rg':
            if (operands.length >= 3) {
              final r = (numAt(3).clamp(0.0, 1.0) * 255).round();
              final g = (numAt(2).clamp(0.0, 1.0) * 255).round();
              final b = (numAt(1).clamp(0.0, 1.0) * 255).round();
              gs.fillColorHex = 0xFF000000 | (r << 16) | (g << 8) | b;
            }
          case 'g':
            if (operands.isNotEmpty) {
              final v = (numAt(1).clamp(0.0, 1.0) * 255).round();
              gs.fillColorHex = 0xFF000000 | (v << 16) | (v << 8) | v;
            }
          case 'k':
            if (operands.length >= 4) {
              final c = numAt(4).clamp(0.0, 1.0);
              final m = numAt(3).clamp(0.0, 1.0);
              final y = numAt(2).clamp(0.0, 1.0);
              final k = numAt(1).clamp(0.0, 1.0);
              final r = (255 * (1 - c) * (1 - k)).round();
              final g = (255 * (1 - m) * (1 - k)).round();
              final b = (255 * (1 - y) * (1 - k)).round();
              gs.fillColorHex = 0xFF000000 | (r << 16) | (g << 8) | b;
            }
          case 'BT':
            tm = [1, 0, 0, 1, 0, 0];
            lm = [1, 0, 0, 1, 0, 0];
          case 'ET':
            break;
          case 'Tf':
            if (operands.length >= 2) {
              final f = operands[operands.length - 2];
              if (f is String) gs.fontName = f;
              final sz = numAt(1, 12);
              if (sz.abs() > 0.1) gs.fontSize = sz.abs();
            }
          case 'TL':
            if (operands.isNotEmpty) gs.leading = numAt(1);
          case 'Tc':
            if (operands.isNotEmpty) gs.charSpace = numAt(1);
          case 'Tw':
            if (operands.isNotEmpty) gs.wordSpace = numAt(1);
          case 'Tz':
            if (operands.isNotEmpty) gs.hScale = numAt(1, 100);
          case 'Tm':
            if (operands.length >= 6) {
              tm = [numAt(6, 1), numAt(5), numAt(4), numAt(3, 1), numAt(2), numAt(1)];
              lm = List<double>.from(tm);
            }
          case 'Td':
            if (operands.length >= 2) {
              final tx = numAt(2);
              final ty = numAt(1);
              lm = _mulMat([1, 0, 0, 1, tx, ty], lm);
              tm = List<double>.from(lm);
            }
          case 'TD':
            if (operands.length >= 2) {
              final tx = numAt(2);
              final ty = numAt(1);
              gs.leading = -ty;
              lm = _mulMat([1, 0, 0, 1, tx, ty], lm);
              tm = List<double>.from(lm);
            }
          case 'T*':
            lm = _mulMat([1, 0, 0, 1, 0, -gs.leading], lm);
            tm = List<double>.from(lm);
          case 'Tj':
            if (operands.isNotEmpty && operands.last is _PdfStr) {
              emitTextItems([operands.last]);
            }
          case 'TJ':
            if (operands.isNotEmpty && operands.last is List<Object>) {
              emitTextItems(operands.last as List<Object>);
            }
          case "'":
            lm = _mulMat([1, 0, 0, 1, 0, -gs.leading], lm);
            tm = List<double>.from(lm);
            if (operands.isNotEmpty && operands.last is _PdfStr) {
              emitTextItems([operands.last]);
            }
          case '"':
            if (operands.length >= 3 && operands.last is _PdfStr) {
              gs.wordSpace = numAt(3);
              gs.charSpace = numAt(2);
              lm = _mulMat([1, 0, 0, 1, 0, -gs.leading], lm);
              tm = List<double>.from(lm);
              emitTextItems([operands.last]);
            }
          default:
            break;
        }
        operands.clear();
      } else {
        operands.add(tok);
      }
    }

    return words;
  }

  /// Merges character-by-character positioned fragments emitted on the exact
  /// same baseline back into whole tappable words.
  static List<PdfWordRun> _mergeAdjacentWordFragments(
    List<PdfWordRun> input,
    List<double> mediaBox,
  ) {
    if (input.length <= 1) return input;
    final pageW = math.max(1.0, mediaBox[2] - mediaBox[0]);
    final out = <PdfWordRun>[input.first];

    for (var i = 1; i < input.length; i++) {
      final prev = out.last;
      final cur = input[i];
      final sameLine = (prev.y - cur.y).abs() < math.min(prev.h, cur.h) * 0.35;
      final gap = cur.x - (prev.x + prev.w);
      final maxJoinGap = (math.min(prev.fontSizePt, cur.fontSizePt) * 0.14) / pageW;
      final sameStyle = prev.bold == cur.bold &&
          prev.italic == cur.italic &&
          prev.colorHex == cur.colorHex &&
          (prev.fontSizePt - cur.fontSizePt).abs() < 1.5;

      if (sameLine && sameStyle && gap >= -0.005 && gap <= maxJoinGap) {
        final minX = math.min(prev.x, cur.x);
        final minY = math.min(prev.y, cur.y);
        final maxX = math.max(prev.x + prev.w, cur.x + cur.w);
        final maxY = math.max(prev.y + prev.h, cur.y + cur.h);
        out[out.length - 1] = PdfWordRun(
          pageIndex: prev.pageIndex,
          text: '${prev.text}${cur.text}',
          x: minX,
          y: minY,
          w: maxX - minX,
          h: maxY - minY,
          fontSizePt: prev.fontSizePt,
          colorHex: prev.colorHex,
          bold: prev.bold,
          italic: prev.italic,
          fontHint: prev.fontHint,
        );
      } else {
        out.add(cur);
      }
    }
    return out;
  }

  static List<Object> _tokenizePdfStream(String s) {
    final len = s.length;
    var i = 0;

    bool isDelim(int c) =>
        c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D || c == 0x0C || c == 0x00 ||
        c == 0x28 || c == 0x29 || c == 0x3C || c == 0x3E || c == 0x5B || c == 0x5D ||
        c == 0x7B || c == 0x7D || c == 0x2F || c == 0x25;

    void skipWs() {
      while (i < len) {
        final c = s.codeUnitAt(i);
        if (c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D || c == 0x0C || c == 0x00) {
          i++;
        } else if (c == 0x25) {
          while (i < len && s.codeUnitAt(i) != 0x0A && s.codeUnitAt(i) != 0x0D) {
            i++;
          }
        } else {
          break;
        }
      }
    }

    _PdfStr readLiteral() {
      i++; // skip '('
      final bytes = <int>[];
      var depth = 1;
      while (i < len && depth > 0) {
        final c = s.codeUnitAt(i);
        if (c == 0x5C && i + 1 < len) {
          i++;
          final esc = s.codeUnitAt(i);
          switch (esc) {
            case 0x6E: bytes.add(0x0A);
            case 0x72: bytes.add(0x0D);
            case 0x74: bytes.add(0x09);
            case 0x62: bytes.add(0x08);
            case 0x66: bytes.add(0x0C);
            case 0x0A: break;
            case 0x0D:
              if (i + 1 < len && s.codeUnitAt(i + 1) == 0x0A) i++;
            default:
              if (esc >= 0x30 && esc <= 0x37) {
                var oct = esc - 0x30;
                for (var k = 0; k < 2 && i + 1 < len; k++) {
                  final next = s.codeUnitAt(i + 1);
                  if (next >= 0x30 && next <= 0x37) {
                    oct = (oct << 3) + (next - 0x30);
                    i++;
                  } else {
                    break;
                  }
                }
                bytes.add(oct & 0xFF);
              } else {
                bytes.add(esc & 0xFF);
              }
          }
          i++;
        } else if (c == 0x28) {
          depth++;
          bytes.add(c);
          i++;
        } else if (c == 0x29) {
          depth--;
          if (depth > 0) bytes.add(c);
          i++;
        } else {
          bytes.add(c & 0xFF);
          i++;
        }
      }
      return _PdfStr(Uint8List.fromList(bytes), isHex: false);
    }

    _PdfStr readHex() {
      i++; // skip '<'
      final hexBuf = StringBuffer();
      while (i < len && s.codeUnitAt(i) != 0x3E) {
        final c = s.codeUnitAt(i);
        if ((c >= 0x30 && c <= 0x39) || (c >= 0x41 && c <= 0x46) || (c >= 0x61 && c <= 0x66)) {
          hexBuf.writeCharCode(c);
        }
        i++;
      }
      if (i < len) i++; // skip '>'
      var hs = hexBuf.toString();
      if (hs.length.isOdd) hs = '${hs}0';
      final bytes = <int>[];
      for (var k = 0; k + 1 < hs.length; k += 2) {
        bytes.add(int.parse(hs.substring(k, k + 2), radix: 16));
      }
      return _PdfStr(Uint8List.fromList(bytes), isHex: true);
    }

    late Object? Function() readToken;

    List<Object> readArray() {
      i++; // skip '['
      final items = <Object>[];
      while (i < len) {
        skipWs();
        if (i >= len || s.codeUnitAt(i) == 0x5D) {
          if (i < len) i++;
          break;
        }
        final tok = readToken();
        if (tok != null) items.add(tok);
      }
      return items;
    }

    void skipDict() {
      i += 2;
      var depth = 1;
      while (i < len - 1 && depth > 0) {
        final c = s.codeUnitAt(i);
        final n = s.codeUnitAt(i + 1);
        if (c == 0x3C && n == 0x3C) {
          depth++;
          i += 2;
        } else if (c == 0x3E && n == 0x3E) {
          depth--;
          i += 2;
        } else {
          i++;
        }
      }
    }

    readToken = () {
      skipWs();
      if (i >= len) return null;
      final c = s.codeUnitAt(i);
      if (c == 0x28) return readLiteral();
      if (c == 0x3C) {
        if (i + 1 < len && s.codeUnitAt(i + 1) == 0x3C) {
          skipDict();
          return null;
        }
        return readHex();
      }
      if (c == 0x5B) return readArray();
      if (c == 0x2F) {
        final start = i;
        i++;
        while (i < len && !isDelim(s.codeUnitAt(i))) {
          i++;
        }
        return s.substring(start, i);
      }
      if (c == 0x5D || c == 0x3E || c == 0x29) {
        i++;
        return null;
      }
      final start = i;
      while (i < len && !isDelim(s.codeUnitAt(i))) {
        i++;
      }
      final word = s.substring(start, i);
      final asNum = double.tryParse(word);
      return asNum ?? word;
    };

    final out = <Object>[];
    while (i < len) {
      final tok = readToken();
      if (tok != null) out.add(tok);
    }
    return out;
  }

  static String _unescapePdfLiteral(String s) => s
      .replaceAll(r'\(', '(')
      .replaceAll(r'\)', ')')
      .replaceAll(r'\\', '\\')
      .replaceAll(r'\n', '\n')
      .replaceAll(r'\r', '\r')
      .replaceAll(r'\t', '\t');
}

class _PdfObj {
  final int objNum;
  final int bodyStart;
  final int endObj;
  final String dictText;
  const _PdfObj({
    required this.objNum,
    required this.bodyStart,
    required this.endObj,
    required this.dictText,
  });
}

class _PdfPageMeta {
  final List<double> mediaBox;
  final int rotateDeg;
  final String resourcesDict;
  final List<int> contentObjNums;
  const _PdfPageMeta({
    required this.mediaBox,
    required this.rotateDeg,
    required this.resourcesDict,
    required this.contentObjNums,
  });
}

class _PdfFontInfo {
  final bool bold;
  final bool italic;
  final String fontHint;
  final Map<int, String>? toUnicode;
  final int cidByteLen;
  const _PdfFontInfo({
    required this.bold,
    required this.italic,
    required this.fontHint,
    this.toUnicode,
    this.cidByteLen = 1,
  });
}

class _PdfGState {
  List<double> ctm;
  String fontName;
  double fontSize;
  double charSpace;
  double wordSpace;
  double hScale;
  double leading;
  int fillColorHex;

  _PdfGState({
    List<double>? ctm,
    this.fontName = '',
    this.fontSize = 12,
    this.charSpace = 0,
    this.wordSpace = 0,
    this.hScale = 100,
    this.leading = 0,
    this.fillColorHex = 0xFF0F172A,
  }) : ctm = ctm ?? [1, 0, 0, 1, 0, 0];

  _PdfGState clone() => _PdfGState(
        ctm: List<double>.from(ctm),
        fontName: fontName,
        fontSize: fontSize,
        charSpace: charSpace,
        wordSpace: wordSpace,
        hScale: hScale,
        leading: leading,
        fillColorHex: fillColorHex,
      );
}

class _PdfStr {
  final Uint8List bytes;
  final bool isHex;
  const _PdfStr(this.bytes, {required this.isHex});
}
