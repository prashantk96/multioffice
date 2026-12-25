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

  static String _unescapePdfLiteral(String s) => s
      .replaceAll(r'\(', '(')
      .replaceAll(r'\)', ')')
      .replaceAll(r'\\', '\\')
      .replaceAll(r'\n', '\n')
      .replaceAll(r'\r', '\r')
      .replaceAll(r'\t', '\t');
}
