import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../errors/app_exceptions.dart';

class PdfInfo {
  final int pageCount;
  final bool isEncrypted;
  final String? title;
  final String? author;
  final int sizeBytes;

  const PdfInfo({
    required this.pageCount,
    required this.isEncrypted,
    this.title,
    this.author,
    required this.sizeBytes,
  });
}

enum PdfCompressionLevel {
  low('Low (Maximum Quality)', 90, 150),
  medium('Medium (Balanced)', 70, 115),
  high('High (Minimum Size)', 42, 85);

  final String label;
  final int jpegQuality;
  final double dpi;
  const PdfCompressionLevel(this.label, this.jpegQuality, this.dpi);
}

/// Pure-Dart PDF generation, inspection, validation, merge, split, rotate,
/// watermark, page numbering, and stream recompression engine.
abstract final class PdfEngine {
  /// Verifies `%PDF-` magic header and throws [InvalidFileException] if invalid.
  static void validatePdf(Uint8List bytes) {
    if (bytes.length < 8) {
      throw const InvalidFileException('File is too small to be a valid PDF.');
    }
    final header = latin1.decode(bytes.sublist(0, math.min(1024, bytes.length)));
    if (!header.contains('%PDF-')) {
      throw const InvalidFileException('Invalid PDF header (%PDF- not found).');
    }
  }

  /// Inspects page count, encryption state, and basic info dictionary fields.
  static PdfInfo inspect(Uint8List bytes) {
    validatePdf(bytes);
    final raw = latin1.decode(bytes, allowInvalid: true);
    final isEncrypted = RegExp(r'/Encrypt\s+(\d+\s+\d+\s+R|<<)').hasMatch(raw);

    final pages = RegExp(r'/Type\s*/Page(?!s)\b').allMatches(raw).length;
    final countMatch = RegExp(r'/Type\s*/Pages\b[^>]*?/Count\s+(\d+)')
        .firstMatch(raw);
    final pageCount = pages > 0
        ? pages
        : int.tryParse(countMatch?.group(1) ?? '') ?? 0;

    final titleMatch = RegExp(r'/Title\s*\(([^)]*)\)').firstMatch(raw);
    final authorMatch = RegExp(r'/Author\s*\(([^)]*)\)').firstMatch(raw);

    return PdfInfo(
      pageCount: pageCount,
      isEncrypted: isEncrypted,
      title: titleMatch?.group(1),
      author: authorMatch?.group(1),
      sizeBytes: bytes.length,
    );
  }

  /// Converts one or more image byte arrays into a multi-page PDF.
  static Future<Uint8List> imagesToPdf(
    List<Uint8List> images, {
    PdfPageFormat pageFormat = PdfPageFormat.a4,
    bool fitImageToPage = false,
    double margin = 16,
    bool addPageNumbers = false,
    String? title,
  }) async {
    if (images.isEmpty) {
      throw const InvalidFileException('Select at least one image.');
    }
    final doc = pw.Document(
      title: title ?? 'Office360 Image PDF',
      creator: 'Office360',
    );

    for (var i = 0; i < images.length; i++) {
      final imgBytes = images[i];
      final memoryImg = pw.MemoryImage(imgBytes);
      doc.addPage(
        pw.Page(
          pageFormat: pageFormat,
          margin: fitImageToPage ? pw.EdgeInsets.zero : pw.EdgeInsets.all(margin),
          build: (ctx) => pw.Stack(
            children: [
              pw.Center(
                child: pw.Image(memoryImg, fit: pw.BoxFit.contain),
              ),
              if (addPageNumbers)
                pw.Positioned(
                  right: 12,
                  bottom: 8,
                  child: pw.Text(
                    'Page ${i + 1} / ${images.length}',
                    style: const pw.TextStyle(
                      fontSize: 9,
                      color: PdfColors.grey700,
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    return doc.save();
  }

  /// Converts plain text / notes into a clean paginated PDF.
  static Future<Uint8List> textToPdf({
    required String title,
    required String body,
    String? subtitle,
    String? footerText,
  }) async {
    final doc = pw.Document(title: title, creator: 'Office360');
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(40),
        header: (ctx) => pw.Container(
          margin: const pw.EdgeInsets.only(bottom: 12),
          padding: const pw.EdgeInsets.only(bottom: 6),
          decoration: const pw.BoxDecoration(
            border: pw.Border(
              bottom: pw.BorderSide(color: PdfColors.grey300, width: 0.7),
            ),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                title,
                style: pw.TextStyle(
                  fontSize: 13,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColors.indigo800,
                ),
              ),
              if (subtitle != null && subtitle.isNotEmpty)
                pw.Text(
                  subtitle,
                  style: const pw.TextStyle(
                    fontSize: 9,
                    color: PdfColors.grey600,
                  ),
                ),
            ],
          ),
        ),
        footer: (ctx) => pw.Container(
          alignment: pw.Alignment.centerRight,
          margin: const pw.EdgeInsets.only(top: 10),
          child: pw.Text(
            '${footerText ?? 'Office360'}  |  Page ${ctx.pageNumber} of ${ctx.pagesCount}',
            style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600),
          ),
        ),
        build: (ctx) {
          final paragraphs = body.split('\n');
          return paragraphs
              .map(
                (line) => pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 6),
                  child: pw.Text(
                    line.isEmpty ? ' ' : line,
                    style: const pw.TextStyle(fontSize: 11, lineSpacing: 3),
                  ),
                ),
              )
              .toList();
        },
      ),
    );
    return doc.save();
  }

  /// Generates a polished welcome/sample PDF so users can immediately test
  /// reading, merging, splitting, rotating, and watermarking offline.
  static Future<Uint8List> createWelcomePdf() async {
    final doc = pw.Document(
      title: 'Welcome to Office360',
      author: 'Office360',
      creator: 'Office360 Offline Suite',
    );

    void addFeaturePage(int index, String heading, List<String> bullets) {
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(42),
          build: (ctx) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                decoration: pw.BoxDecoration(
                  color: PdfColors.indigo,
                  borderRadius: pw.BorderRadius.circular(8),
                ),
                child: pw.Text(
                  'OFFICE360  |  OFFLINE GUIDE',
                  style: pw.TextStyle(
                    color: PdfColors.white,
                    fontSize: 10,
                    fontWeight: pw.FontWeight.bold,
                    letterSpacing: 1.2,
                  ),
                ),
              ),
              pw.SizedBox(height: 28),
              pw.Text(
                heading,
                style: pw.TextStyle(
                  fontSize: 26,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColors.indigo900,
                ),
              ),
              pw.SizedBox(height: 16),
              ...bullets.map(
                (b) => pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 10),
                  child: pw.Row(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Container(
                        width: 7,
                        height: 7,
                        margin: const pw.EdgeInsets.only(top: 5, right: 10),
                        decoration: const pw.BoxDecoration(
                          color: PdfColors.indigo,
                          shape: pw.BoxShape.circle,
                        ),
                      ),
                      pw.Expanded(
                        child: pw.Text(
                          b,
                          style: const pw.TextStyle(fontSize: 13, lineSpacing: 4),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              pw.Spacer(),
              pw.Divider(color: PdfColors.grey300),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    '100% On-Device & Privacy-First',
                    style: const pw.TextStyle(
                      fontSize: 10,
                      color: PdfColors.grey600,
                    ),
                  ),
                  pw.Text(
                    'Page $index of 3',
                    style: const pw.TextStyle(
                      fontSize: 10,
                      color: PdfColors.grey600,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    addFeaturePage(1, 'All-in-One Office & Productivity', [
      'Read, merge, split, compress, rotate, watermark, and number PDFs offline.',
      'Manage local files with folders, favorites, tags, Recycle Bin, and SHA-256 duplicate detection.',
      'Scan documents with 4-corner perspective cropping and image enhancement filters.',
      'Compress images to exact targets like 20 KB, 50 KB, 100 KB, or custom KB sizes.',
    ]);
    addFeaturePage(2, 'Everyday Utilities Included', [
      'Generate QR codes for URLs, Wi-Fi, UPI payments, contacts, email, and WhatsApp.',
      'Create and safely extract ZIP archives with Zip-Slip and zip-bomb protection.',
      'Use offline notes with color labels, rich PDF export, and pin-to-top support.',
      'Built-in calculators for Basic Math, GST, EMI, SIP, Age, and Unit conversion.',
    ]);
    addFeaturePage(3, 'Try PDF Tools Right Away', [
      'Use Split PDF to extract page 1 or pages 2-3 from this guide.',
      'Use Merge PDF to combine this document with another PDF in your workspace.',
      'Use Watermark & Pages to stamp CONFIDENTIAL or rotate pages by 90 degrees.',
      'Bookmark pages and toggle dark reading mode inside the PDF Reader.',
    ]);

    return doc.save();
  }

  /// Parses a human page-range expression like `"1, 3-5"` into 0-based indices.
  static List<int> parsePageRanges(String expression, int totalPages) {
    if (totalPages <= 0) return const [];
    final trimmed = expression.trim();
    if (trimmed.isEmpty) {
      return List<int>.generate(totalPages, (i) => i);
    }
    final result = <int>[];
    final seen = <int>{};
    for (final part in trimmed.split(',')) {
      final token = part.trim();
      if (token.isEmpty) continue;
      if (token.contains('-')) {
        final bounds = token.split('-');
        if (bounds.length != 2) continue;
        final start = int.tryParse(bounds[0].trim());
        final end = int.tryParse(bounds[1].trim());
        if (start == null || end == null) continue;
        final lo = math.min(start, end).clamp(1, totalPages);
        final hi = math.max(start, end).clamp(1, totalPages);
        for (var p = lo; p <= hi; p++) {
          if (seen.add(p - 1)) result.add(p - 1);
        }
      } else {
        final page = int.tryParse(token);
        if (page != null && page >= 1 && page <= totalPages) {
          if (seen.add(page - 1)) result.add(page - 1);
        }
      }
    }
    return result;
  }

  /// Pure-Dart vector-preserving PDF merger (handles standard uncompressed &
  /// Flate-compressed indirect objects). Rejects encrypted PDFs cleanly.
  static Uint8List mergePdfs(List<Uint8List> documents) {
    if (documents.isEmpty) {
      throw const InvalidFileException('Select at least one PDF to merge.');
    }
    if (documents.length == 1) {
      validatePdf(documents.first);
      return documents.first;
    }

    final parsedDocs = <_ParsedPdf>[];
    for (final bytes in documents) {
      final info = inspect(bytes);
      if (info.isEncrypted) {
        throw const EncryptedFileException(
          'One or more PDFs are password-protected. Unlock them before merging.',
        );
      }
      final parsed = _parsePdfObjects(bytes);
      if (parsed.pageObjNumbers.isEmpty) {
        throw const InvalidFileException(
          'Unable to locate page objects in one of the selected PDFs.',
        );
      }
      parsedDocs.add(parsed);
    }

    return _assemblePdf(
      sources: parsedDocs
          .map((d) => _PdfSlice(d, List<int>.generate(d.pageObjNumbers.length, (i) => i)))
          .toList(),
    );
  }

  /// Extracts specific 0-based [pageIndices] from a single PDF while preserving
  /// vector text and graphics.
  static Uint8List splitPdf(Uint8List bytes, List<int> pageIndices) {
    final info = inspect(bytes);
    if (info.isEncrypted) {
      throw const EncryptedFileException(
        'Cannot split a password-protected PDF without unlocking it first.',
      );
    }
    if (pageIndices.isEmpty) {
      throw const InvalidFileException('Select at least one valid page to extract.');
    }
    final parsed = _parsePdfObjects(bytes);
    if (parsed.pageObjNumbers.isEmpty) {
      throw const InvalidFileException('Could not parse pages from this PDF.');
    }
    final valid = pageIndices
        .where((i) => i >= 0 && i < parsed.pageObjNumbers.length)
        .toList();
    if (valid.isEmpty) {
      throw const InvalidFileException('Selected page numbers are out of range.');
    }
    return _assemblePdf(sources: [_PdfSlice(parsed, valid)]);
  }

  /// Rotates all (or specified) pages by [angleDegrees] (multiple of 90).
  static Uint8List rotatePdf(
    Uint8List bytes, {
    int angleDegrees = 90,
  }) {
    final info = inspect(bytes);
    if (info.isEncrypted) {
      throw const EncryptedFileException('Cannot rotate an encrypted PDF.');
    }
    final parsed = _parsePdfObjects(bytes);
    if (parsed.pageObjNumbers.isEmpty) {
      throw const InvalidFileException('Could not parse pages from this PDF.');
    }
    return _assemblePdf(
      sources: [
        _PdfSlice(
          parsed,
          List<int>.generate(parsed.pageObjNumbers.length, (i) => i),
          rotateDelta: angleDegrees,
        ),
      ],
    );
  }

  /// Adds a diagonal text watermark and/or page numbers to every page.
  static Uint8List stampPdf(
    Uint8List bytes, {
    String? watermarkText,
    bool addPageNumbers = false,
  }) {
    final info = inspect(bytes);
    if (info.isEncrypted) {
      throw const EncryptedFileException('Cannot stamp an encrypted PDF.');
    }
    final parsed = _parsePdfObjects(bytes);
    if (parsed.pageObjNumbers.isEmpty) {
      throw const InvalidFileException('Could not parse pages from this PDF.');
    }
    return _assemblePdf(
      sources: [
        _PdfSlice(
          parsed,
          List<int>.generate(parsed.pageObjNumbers.length, (i) => i),
          watermarkText: watermarkText,
          addPageNumbers: addPageNumbers,
        ),
      ],
    );
  }

  /// Losslessly optimizes PDF by re-flating uncompressed streams and rebuilding
  /// a compact cross-reference table.
  static Uint8List optimizePdfLossless(Uint8List bytes) {
    final info = inspect(bytes);
    if (info.isEncrypted) {
      throw const EncryptedFileException('Cannot optimize an encrypted PDF.');
    }
    final parsed = _parsePdfObjects(bytes);
    if (parsed.pageObjNumbers.isEmpty) {
      return bytes;
    }
    final rebuilt = _assemblePdf(
      sources: [
        _PdfSlice(
          parsed,
          List<int>.generate(parsed.pageObjNumbers.length, (i) => i),
          recompressStreams: true,
        ),
      ],
    );
    return rebuilt.length <= bytes.length ? rebuilt : bytes;
  }

  /// Wraps already rasterized page JPEG images into a compact compressed PDF.
  static Future<Uint8List> buildCompressedFromImages(
    List<Uint8List> pageJpegs,
    List<({double width, double height})> pageSizesPt,
  ) async {
    final doc = pw.Document(creator: 'Office360 Compressor');
    for (var i = 0; i < pageJpegs.length; i++) {
      final sz = i < pageSizesPt.length
          ? PdfPageFormat(pageSizesPt[i].width, pageSizesPt[i].height)
          : PdfPageFormat.a4;
      final mem = pw.MemoryImage(pageJpegs[i]);
      doc.addPage(
        pw.Page(
          pageFormat: sz,
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.Image(mem, fit: pw.BoxFit.fill),
        ),
      );
    }
    return doc.save();
  }

  // --- Internal minimal pure-Dart PDF object graph rebuilder ---

  static _ParsedPdf _parsePdfObjects(Uint8List bytes) {
    final text = latin1.decode(bytes, allowInvalid: true);
    final objects = <int, Uint8List>{};
    final pageObjNumbers = <int>[];
    final objRegex = RegExp(r'(^|[\r\n])(\d+)\s+0\s+obj\b', multiLine: true);

    final matches = objRegex.allMatches(text).toList();
    for (var i = 0; i < matches.length; i++) {
      final m = matches[i];
      final objNum = int.parse(m.group(2)!);
      final bodyStart = m.end;
      final endObjIdx = text.indexOf('endobj', bodyStart);
      if (endObjIdx == -1) continue;
      final slice = bytes.sublist(bodyStart, endObjIdx);
      objects[objNum] = slice;

      final sliceStr = text.substring(bodyStart, endObjIdx);
      if (RegExp(r'/Type\s*/Page(?!s)\b').hasMatch(sliceStr) &&
          !sliceStr.contains('/Kids')) {
        pageObjNumbers.add(objNum);
      }
    }

    // Order pages cleanly if a /Pages Kids array is present.
    final kidsOrder = <int>[];
    for (final entry in objects.entries) {
      final s = latin1.decode(entry.value, allowInvalid: true);
      if (RegExp(r'/Type\s*/Pages\b').hasMatch(s)) {
        final kidsMatch = RegExp(r'/Kids\s*\[([^\]]*)\]').firstMatch(s);
        if (kidsMatch != null) {
          for (final ref
              in RegExp(r'(\d+)\s+0\s+R').allMatches(kidsMatch.group(1)!)) {
            final n = int.parse(ref.group(1)!);
            if (pageObjNumbers.contains(n) && !kidsOrder.contains(n)) {
              kidsOrder.add(n);
            }
          }
        }
      }
    }
    final orderedPages =
        kidsOrder.isNotEmpty ? kidsOrder : pageObjNumbers;

    return _ParsedPdf(objects: objects, pageObjNumbers: orderedPages);
  }

  static Uint8List _assemblePdf({required List<_PdfSlice> sources}) {
    final buffer = BytesBuilder(copy: false);
    void writeAscii(String s) => buffer.add(latin1.encode(s));

    writeAscii('%PDF-1.4\n%\xE2\xE3\xCF\xD3\n');

    final offsets = <int, int>{};
    // Reserve 1 = Catalog, 2 = Pages root
    var nextId = 3;
    final outputPageIds = <int>[];
    final pendingObjects = <int, Uint8List>{};

    var globalPageNum = 0;
    final totalPages = sources.fold<int>(0, (acc, s) => acc + s.indices.length);

    for (final slice in sources) {
      final src = slice.pdf;
      final idMap = <int, int>{};

      // Assign new IDs for all non-root objects used by this source.
      final neededIds = <int>{};
      final queue = <int>[];
      for (final idx in slice.indices) {
        final pid = src.pageObjNumbers[idx];
        if (neededIds.add(pid)) queue.add(pid);
      }

      while (queue.isNotEmpty) {
        final current = queue.removeLast();
        final raw = src.objects[current];
        if (raw == null) continue;
        final str = latin1.decode(raw, allowInvalid: true);
        // Strip parent reference traversal to avoid pulling entire old /Pages tree.
        final withoutParent = str.replaceAll(RegExp(r'/Parent\s+\d+\s+0\s+R'), '');
        for (final m in RegExp(r'(\d+)\s+0\s+R').allMatches(withoutParent)) {
          final refId = int.parse(m.group(1)!);
          if (refId != current &&
              src.objects.containsKey(refId) &&
              neededIds.add(refId)) {
            // Skip foreign /Pages or /Catalog objects.
            final refStr = latin1.decode(src.objects[refId]!, allowInvalid: true);
            if (RegExp(r'/Type\s*/(Catalog|Pages)\b').hasMatch(refStr)) continue;
            queue.add(refId);
          }
        }
      }

      for (final oldId in neededIds) {
        idMap[oldId] = nextId++;
      }

      // Optional shared overlay font id if watermarking/numbering.
      int? overlayFontId;
      if ((slice.watermarkText != null && slice.watermarkText!.trim().isNotEmpty) ||
          slice.addPageNumbers) {
        overlayFontId = nextId++;
        pendingObjects[overlayFontId] = latin1.encode(
          '\n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold >>\n',
        );
      }

      for (final oldId in neededIds) {
        final newId = idMap[oldId]!;
        var rawBytes = src.objects[oldId]!;
        final rawStr = latin1.decode(rawBytes, allowInvalid: true);

        if (rawStr.contains('stream') && rawStr.contains('endstream')) {
          final rewritten = _rewriteStreamObject(
            rawBytes,
            idMap,
            recompress: slice.recompressStreams,
          );
          pendingObjects[newId] = rewritten;
        } else {
          var dict = _remapRefs(rawStr, idMap);
          if (slice.pdf.pageObjNumbers.contains(oldId)) {
            // Point /Parent to our new unified Pages root (2 0 R).
            dict = dict.replaceAll(RegExp(r'/Parent\s+\d+\s+0\s+R'), '');
            dict = dict.replaceFirst('<<', '<< /Parent 2 0 R');

            if (slice.rotateDelta != 0) {
              final existing =
                  int.tryParse(RegExp(r'/Rotate\s+(-?\d+)').firstMatch(dict)?.group(1) ?? '0') ?? 0;
              final rotated = ((existing + slice.rotateDelta) % 360 + 360) % 360;
              dict = dict.replaceAll(RegExp(r'/Rotate\s+-?\d+'), '');
              dict = dict.replaceFirst('<<', '<< /Rotate $rotated');
            }

            if (overlayFontId != null) {
              globalPageNum++;
              final overlayStream = _buildOverlayStream(
                watermark: slice.watermarkText,
                pageLabel: slice.addPageNumbers
                    ? 'Page $globalPageNum / $totalPages'
                    : null,
              );
              final overlayId = nextId++;
              final compressed = const ZLibEncoder().encode(latin1.encode(overlayStream));
              final ob = BytesBuilder(copy: false)
                ..add(latin1.encode('\n<< /Length ${compressed.length} /Filter /FlateDecode >>\nstream\n'))
                ..add(compressed)
                ..add(latin1.encode('\nendstream\n'));
              pendingObjects[overlayId] = ob.toBytes();

              // Ensure /O360Font is referenced inside /Resources /Font.
              if (dict.contains('/Font <<')) {
                dict = dict.replaceFirst(
                  '/Font <<',
                  '/Font << /O360F $overlayFontId 0 R ',
                );
              } else if (dict.contains('/Resources <<')) {
                dict = dict.replaceFirst(
                  '/Resources <<',
                  '/Resources << /Font << /O360F $overlayFontId 0 R >> ',
                );
              } else {
                dict = dict.replaceFirst(
                  '<<',
                  '<< /Resources << /Font << /O360F $overlayFontId 0 R >> >> ',
                );
              }

              // Append overlay stream to /Contents array.
              final singleMatch =
                  RegExp(r'/Contents\s+(\d+\s+0\s+R)').firstMatch(dict);
              final arrayMatch =
                  RegExp(r'/Contents\s*\[([^\]]*)\]').firstMatch(dict);
              if (arrayMatch != null) {
                dict = dict.replaceFirst(
                  arrayMatch.group(0)!,
                  '/Contents [ ${arrayMatch.group(1)!} $overlayId 0 R ]',
                );
              } else if (singleMatch != null) {
                dict = dict.replaceFirst(
                  singleMatch.group(0)!,
                  '/Contents [ ${singleMatch.group(1)!} $overlayId 0 R ]',
                );
              } else {
                dict = dict.replaceFirst('<<', '<< /Contents [ $overlayId 0 R ] ');
              }
            }
          }
          pendingObjects[newId] = latin1.encode(dict);
        }
      }

      for (final idx in slice.indices) {
        final mapped = idMap[src.pageObjNumbers[idx]];
        if (mapped != null) outputPageIds.add(mapped);
      }
    }

    // Write Catalog (1) and Pages (2)
    offsets[1] = buffer.length;
    writeAscii('1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n');

    final kidsStr = outputPageIds.map((id) => '$id 0 R').join(' ');
    offsets[2] = buffer.length;
    writeAscii(
      '2 0 obj\n<< /Type /Pages /Kids [ $kidsStr ] /Count ${outputPageIds.length} >>\nendobj\n',
    );

    final sortedIds = pendingObjects.keys.toList()..sort();
    for (final id in sortedIds) {
      offsets[id] = buffer.length;
      writeAscii('$id 0 obj');
      buffer.add(pendingObjects[id]!);
      if (!pendingObjects[id]!.endsWith('\n'.codeUnits)) {
        writeAscii('\n');
      }
      writeAscii('endobj\n');
    }

    final xrefOffset = buffer.length;
    final totalObjCount = nextId;
    writeAscii('xref\n0 $totalObjCount\n');
    writeAscii('0000000000 65535 f \n');
    for (var i = 1; i < totalObjCount; i++) {
      final off = offsets[i] ?? 0;
      writeAscii('${off.toString().padLeft(10, '0')} 00000 n \n');
    }

    writeAscii(
      'trailer\n<< /Size $totalObjCount /Root 1 0 R >>\nstartxref\n$xrefOffset\n%%EOF\n',
    );
    return buffer.toBytes();
  }

  static Uint8List _rewriteStreamObject(
    Uint8List rawBytes,
    Map<int, int> idMap, {
    bool recompress = false,
  }) {
    final full = latin1.decode(rawBytes, allowInvalid: true);
    final streamIdx = full.indexOf('stream');
    final endStreamIdx = full.lastIndexOf('endstream');
    if (streamIdx == -1 || endStreamIdx == -1 || endStreamIdx <= streamIdx) {
      return latin1.encode(_remapRefs(full, idMap));
    }

    var dictPart = _remapRefs(full.substring(0, streamIdx), idMap);
    var dataStart = streamIdx + 'stream'.length;
    if (dataStart < rawBytes.length && rawBytes[dataStart] == 0x0D) dataStart++;
    if (dataStart < rawBytes.length && rawBytes[dataStart] == 0x0A) dataStart++;

    var dataEnd = endStreamIdx;
    while (dataEnd > dataStart &&
        (rawBytes[dataEnd - 1] == 0x0A || rawBytes[dataEnd - 1] == 0x0D)) {
      dataEnd--;
    }

    var payload = rawBytes.sublist(dataStart, dataEnd);
    if (recompress && !dictPart.contains('/Filter') && payload.length > 128) {
      final compressed = Uint8List.fromList(const ZLibEncoder().encode(payload));
      if (compressed.length + 24 < payload.length) {
        payload = compressed;
        dictPart = dictPart.replaceAll(RegExp(r'/Length\s+\d+'), '');
        dictPart = dictPart.replaceFirst(
          '<<',
          '<< /Filter /FlateDecode /Length ${payload.length} ',
        );
      }
    }

    final out = BytesBuilder(copy: false)
      ..add(latin1.encode(dictPart))
      ..add(latin1.encode('stream\n'))
      ..add(payload)
      ..add(latin1.encode('\nendstream\n'));
    return out.toBytes();
  }

  static String _remapRefs(String input, Map<int, int> idMap) {
    return input.replaceAllMapped(RegExp(r'(\d+)\s+0\s+R'), (m) {
      final oldId = int.parse(m.group(1)!);
      final mapped = idMap[oldId];
      return mapped != null ? '$mapped 0 R' : m.group(0)!;
    });
  }

  static String _buildOverlayStream({String? watermark, String? pageLabel}) {
    final sb = StringBuffer();
    if (watermark != null && watermark.trim().isNotEmpty) {
      final safe = watermark
          .trim()
          .replaceAll('\\', '\\\\')
          .replaceAll('(', '\\(')
          .replaceAll(')', '\\)');
      sb.writeln('q');
      sb.writeln('0.82 0.82 0.86 rg');
      sb.writeln('BT');
      sb.writeln('/O360F 40 Tf');
      sb.writeln('0.707 0.707 -0.707 0.707 150 280 Tm');
      sb.writeln('($safe) Tj');
      sb.writeln('ET');
      sb.writeln('Q');
    }
    if (pageLabel != null && pageLabel.isNotEmpty) {
      sb.writeln('q');
      sb.writeln('0.35 0.35 0.40 rg');
      sb.writeln('BT');
      sb.writeln('/O360F 9 Tf');
      sb.writeln('1 0 0 1 255 20 Tm');
      sb.writeln('($pageLabel) Tj');
      sb.writeln('ET');
      sb.writeln('Q');
    }
    return sb.toString();
  }
}

class _ParsedPdf {
  final Map<int, Uint8List> objects;
  final List<int> pageObjNumbers;
  const _ParsedPdf({required this.objects, required this.pageObjNumbers});
}

class _PdfSlice {
  final _ParsedPdf pdf;
  final List<int> indices;
  final int rotateDelta;
  final String? watermarkText;
  final bool addPageNumbers;
  final bool recompressStreams;

  const _PdfSlice(
    this.pdf,
    this.indices, {
    this.rotateDelta = 0,
    this.watermarkText,
    this.addPageNumbers = false,
    this.recompressStreams = false,
  });
}

extension on Uint8List {
  bool endsWith(List<int> suffix) {
    if (length < suffix.length) return false;
    for (var i = 0; i < suffix.length; i++) {
      if (this[length - suffix.length + i] != suffix[i]) return false;
    }
    return true;
  }
}
