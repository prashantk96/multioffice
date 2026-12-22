import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:office360/core/constants/tool_catalog.dart';
import 'package:office360/core/errors/app_exceptions.dart';
import 'package:office360/core/models/file_item.dart';
import 'package:office360/core/processing/archive_engine.dart';
import 'package:office360/core/processing/image_engine.dart';
import 'package:office360/core/processing/pdf_engine.dart';
import 'package:office360/core/utils/formatters.dart';

Uint8List _makeTestImage({int width = 320, int height = 240}) {
  final image = img.Image(width: width, height: height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      image.setPixelRgb(
        x,
        y,
        (x * 255 ~/ width),
        (y * 255 ~/ height),
        ((x + y) * 127 ~/ (width + height)),
      );
    }
  }
  return img.encodeJpg(image, quality: 92);
}

void main() {
  group('PdfEngine', () {
    test('creates valid welcome PDF with 3 pages', () async {
      final pdf = await PdfEngine.createWelcomePdf();
      final info = PdfEngine.inspect(pdf);
      expect(info.isEncrypted, isFalse);
      expect(info.pageCount, 3);
      expect(info.sizeBytes, greaterThan(500));
    });

    test('converts images to multi-page PDF', () async {
      final img1 = _makeTestImage(width: 200, height: 150);
      final img2 = _makeTestImage(width: 150, height: 200);
      final pdf = await PdfEngine.imagesToPdf(
        [img1, img2],
        addPageNumbers: true,
        title: 'Test Images',
      );
      final info = PdfEngine.inspect(pdf);
      expect(info.pageCount, 2);
      expect(info.isEncrypted, isFalse);
    });

    test('splits PDF pages by parsed range expression', () async {
      final welcome = await PdfEngine.createWelcomePdf();
      final indices = PdfEngine.parsePageRanges('1, 3', 3);
      expect(indices, [0, 2]);
      final split = PdfEngine.splitPdf(welcome, indices);
      final info = PdfEngine.inspect(split);
      expect(info.pageCount, 2);
    });

    test('merges two PDFs preserving combined page count', () async {
      final a = await PdfEngine.createWelcomePdf(); // 3 pages
      final b = await PdfEngine.textToPdf(title: 'Note', body: 'Hello Office360'); // 1 page
      final merged = PdfEngine.mergePdfs([a, b]);
      final info = PdfEngine.inspect(merged);
      expect(info.pageCount, 4);
    });

    test('rotates and stamps PDF with watermark and page numbers', () async {
      final a = await PdfEngine.createWelcomePdf();
      final rotated = PdfEngine.rotatePdf(a, angleDegrees: 90);
      expect(PdfEngine.inspect(rotated).pageCount, 3);
      expect(latin1.decode(rotated, allowInvalid: true), contains('/Rotate 90'));

      final stamped = PdfEngine.stampPdf(
        rotated,
        watermarkText: 'DRAFT',
        addPageNumbers: true,
      );
      expect(PdfEngine.inspect(stamped).pageCount, 3);
    });

    test('rejects invalid PDF bytes and flags encrypted PDFs', () {
      expect(
        () => PdfEngine.inspect(Uint8List.fromList(utf8.encode('not a pdf'))),
        throwsA(isA<InvalidFileException>()),
      );
      final fakeEncrypted = Uint8List.fromList(
        latin1.encode('%PDF-1.4\n1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n/Encrypt 5 0 R\n%%EOF'),
      );
      expect(PdfEngine.inspect(fakeEncrypted).isEncrypted, isTrue);
      expect(
        () => PdfEngine.mergePdfs([fakeEncrypted, fakeEncrypted]),
        throwsA(isA<EncryptedFileException>()),
      );
    });

    test('parsePageRanges handles bounds and duplicates', () {
      expect(PdfEngine.parsePageRanges('1-2, 2, 5, 0, 99', 5), [0, 1, 4]);
      expect(PdfEngine.parsePageRanges('', 3), [0, 1, 2]);
    });
  });

  group('ImageEngine', () {
    test('resizes image with fit, cropToFit, and fitWithPadding', () async {
      final src = _makeTestImage(width: 400, height: 200);

      final fit = await ImageEngine.resize(
        ImageResizeRequest(bytes: src, targetWidth: 200, targetHeight: 200),
      );
      expect(fit.width, 200);
      expect(fit.height, 100);

      final crop = await ImageEngine.resize(
        ImageResizeRequest(
          bytes: src,
          targetWidth: 120,
          targetHeight: 120,
          mode: ImageResizeMode.cropToFit,
        ),
      );
      expect(crop.width, 120);
      expect(crop.height, 120);

      final pad = await ImageEngine.resize(
        ImageResizeRequest(
          bytes: src,
          targetWidth: 200,
          targetHeight: 200,
          mode: ImageResizeMode.fitWithPadding,
        ),
      );
      expect(pad.width, 200);
      expect(pad.height, 200);
    });

    test('compresses image under target KB size', () async {
      final src = _makeTestImage(width: 640, height: 480);
      final res = await ImageEngine.compressToTarget(
        ImageCompressRequest(bytes: src, targetBytes: 20 * 1024),
      );
      expect(res.outputBytes, lessThanOrEqualTo(20 * 1024));
      expect(res.targetMet, isTrue);
    });

    test('applies 4-corner perspective crop and document filters', () async {
      final src = _makeTestImage(width: 240, height: 240);
      final res = await ImageEngine.enhanceDocument(
        DocumentEnhanceRequest(
          bytes: src,
          corners: const [
            NormalizedPoint(0.1, 0.1),
            NormalizedPoint(0.9, 0.12),
            NormalizedPoint(0.88, 0.9),
            NormalizedPoint(0.08, 0.88),
          ],
          filter: DocumentFilter.blackWhite,
          rotateTurns: 1,
        ),
      );
      expect(res.outputBytes, greaterThan(0));
      expect(res.width, lessThan(240));
    });

    test('throws InvalidFileException on corrupted image bytes', () async {
      expect(
        () => ImageEngine.readDimensions(Uint8List.fromList([1, 2, 3, 4])),
        throwsA(isA<InvalidFileException>()),
      );
    });

    test('auto-detects white document sheet on dark background', () async {
      final canvas = img.Image(width: 400, height: 300);
      img.fill(canvas, color: img.ColorRgb8(28, 32, 40)); // dark desk
      // Draw bright white paper sheet occupying x:60..340, y:45..255
      img.fillRect(
        canvas,
        x1: 60,
        y1: 45,
        x2: 340,
        y2: 255,
        color: img.ColorRgb8(245, 245, 240),
      );
      final bytes = img.encodeJpg(canvas, quality: 92);
      final detected = await ImageEngine.detectDocumentCorners(bytes);
      expect(detected.detected, isTrue);
      expect(detected.corners[0].x, inInclusiveRange(0.10, 0.22));
      expect(detected.corners[0].y, inInclusiveRange(0.10, 0.22));
      expect(detected.corners[2].x, inInclusiveRange(0.78, 0.90));
      expect(detected.corners[2].y, inInclusiveRange(0.78, 0.90));
    });

    test('returns full frame when image has uniform background', () async {
      final flat = img.Image(width: 200, height: 200);
      img.fill(flat, color: img.ColorRgb8(180, 180, 180));
      final detected = await ImageEngine.detectDocumentCorners(
        img.encodeJpg(flat, quality: 90),
      );
      expect(detected.detected, isFalse);
    });
  });

  group('ArchiveEngine', () {
    test('creates, inspects, and extracts safe ZIP archive', () {
      final files = {
        'hello.txt': Uint8List.fromList(utf8.encode('Office360 ZIP test')),
        'docs/info.txt': Uint8List.fromList(utf8.encode('Nested content')),
      };
      final zipBytes = ArchiveEngine.createZip(files);
      final entries = ArchiveEngine.inspectArchive(zipBytes, 'test.zip');
      expect(entries.length, 2);

      final extracted = ArchiveEngine.extractSafe(zipBytes, 'test.zip');
      expect(utf8.decode(extracted['hello.txt']!), 'Office360 ZIP test');
      expect(utf8.decode(extracted['docs/info.txt']!), 'Nested content');
    });

    test('blocks Zip-Slip path traversal attempts', () {
      final evil = Archive()
        ..addFile(ArchiveFile.bytes('../../etc/passwd', utf8.encode('boom')));
      final bytes = Uint8List.fromList(ZipEncoder().encode(evil));
      expect(
        () => ArchiveEngine.extractSafe(bytes, 'evil.zip'),
        throwsA(isA<UnsafeArchiveException>()),
      );
    });
  });

  group('Core Models & Utilities', () {
    test('Formatters format bytes, savings, and filenames cleanly', () {
      expect(Formatters.fileSize(512), '512 B');
      expect(Formatters.fileSize(2048), '2.0 KB');
      expect(Formatters.fileSize(2 * 1024 * 1024), '2.00 MB');
      expect(Formatters.percentSaved(1000, 250), '75.0% smaller');
      expect(Formatters.sanitizeFilename('a<b>c:d/e.pdf'), 'a_b_c_d_e.pdf');
    });

    test('FileItem round-trips via Map serialization', () {
      final now = DateTime(2026, 12, 22, 10, 30);
      final item = FileItem(
        id: 'id-1',
        name: 'report.pdf',
        path: '/tmp/report.pdf',
        folder: 'Work',
        extension: 'pdf',
        sizeBytes: 4096,
        mimeType: 'application/pdf',
        isPinned: true,
        tags: const ['work', 'q4'],
        createdAt: now,
        updatedAt: now,
      );
      final restored = FileItem.fromMap(item.toMap());
      expect(restored.id, item.id);
      expect(restored.isPdf, isTrue);
      expect(restored.isPinned, isTrue);
      expect(restored.tags, ['work', 'q4']);
    });

    test('ToolCatalog search finds real tools and has unique IDs', () {
      final ids = ToolCatalog.all.map((t) => t.id).toSet();
      expect(ids.length, ToolCatalog.all.length);
      expect(ToolCatalog.search('upi').any((t) => t.id == 'qr_tools'), isTrue);
      expect(ToolCatalog.search('merge').any((t) => t.id == 'pdf_merge'), isTrue);
    });
  });
}
