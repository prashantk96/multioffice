import 'package:flutter_test/flutter_test.dart';
import 'package:office360/app/routes/app_routes.dart';
import 'package:office360/core/services/open_with_service.dart';

void main() {
  group('OpenWithPayload', () {
    test('extracts basename cleanly and preserves mimeType', () {
      final payload = OpenWithPayload.fromMap({
        'path': '/cache/open_with/12345_Report.pdf',
        'name': '../../secret/Quarterly Report.pdf',
        'mimeType': 'application/pdf',
      });
      expect(payload.name, 'Quarterly Report.pdf');
      expect(payload.path, '/cache/open_with/12345_Report.pdf');
      expect(payload.mimeType, 'application/pdf');
    });

    test('falls back to path basename when name is empty', () {
      final payload = OpenWithPayload.fromMap({
        'path': '/tmp/budget.xlsx',
        'name': '  ',
        'mimeType': '',
      });
      expect(payload.name, 'budget.xlsx');
      expect(payload.mimeType, isNull);
    });
  });

  group('OpenWithService.resolveRouteForFile', () {
    test('routes PDF files to PDF Reader', () {
      expect(
        OpenWithService.resolveRouteForFile('invoice.pdf'),
        AppRoutes.pdfReader,
      );
      expect(
        OpenWithService.resolveRouteForFile(
          'document_no_ext',
          mimeType: 'application/pdf',
        ),
        AppRoutes.pdfReader,
      );
    });

    test('routes Word and text document formats to Word Editor', () {
      for (final name in [
        'resume.docx',
        'notes.rtf',
        'page.html',
        'index.htm',
        'readme.md',
        'guide.markdown',
        'plain.txt',
      ]) {
        expect(
          OpenWithService.resolveRouteForFile(name),
          AppRoutes.wordEditor,
          reason: name,
        );
      }
      expect(
        OpenWithService.resolveRouteForFile(
          'file',
          mimeType:
              'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        ),
        AppRoutes.wordEditor,
      );
    });

    test('routes Excel and delimited spreadsheets to Spreadsheet Editor', () {
      for (final name in ['sales.xlsx', 'macro.xlsm', 'data.csv', 'tab.tsv']) {
        expect(
          OpenWithService.resolveRouteForFile(name),
          AppRoutes.spreadsheetEditor,
          reason: name,
        );
      }
      expect(
        OpenWithService.resolveRouteForFile(
          'sheet',
          mimeType: 'text/csv; charset=utf-8',
        ),
        AppRoutes.spreadsheetEditor,
      );
    });

    test('routes images, archives, and data text files properly', () {
      for (final name in [
        'photo.jpg',
        'scan.jpeg',
        'logo.png',
        'pic.webp',
        'raw.bmp',
        'doc.tiff',
        'ios.heic',
      ]) {
        expect(
          OpenWithService.resolveRouteForFile(name),
          AppRoutes.imageTools,
          reason: name,
        );
      }

      for (final name in ['bundle.zip', 'backup.tar', 'log.gz', 'pkg.tgz']) {
        expect(
          OpenWithService.resolveRouteForFile(name),
          AppRoutes.archiveTools,
          reason: name,
        );
      }

      for (final name in ['config.json', 'feed.xml', 'app.log']) {
        expect(
          OpenWithService.resolveRouteForFile(name),
          AppRoutes.textTools,
          reason: name,
        );
      }
    });

    test('returns null for unsupported binary/media files', () {
      expect(OpenWithService.resolveRouteForFile('installer.apk'), isNull);
      expect(OpenWithService.resolveRouteForFile('song.mp3'), isNull);
      expect(
        OpenWithService.resolveRouteForFile(
          'program.bin',
          mimeType: 'application/octet-stream',
        ),
        isNull,
      );
    });
  });
}
