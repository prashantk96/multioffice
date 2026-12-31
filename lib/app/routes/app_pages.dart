import 'package:get/get.dart';
import '../../features/archive_tools/presentation/archive_tools_view.dart';
import '../../features/background_remover/presentation/background_remover_view.dart';
import '../../features/calculators/presentation/calculators_view.dart';
import '../../features/dashboard/presentation/adaptive_shell_view.dart';
import '../../features/dashboard/presentation/global_search_view.dart';
import '../../features/document_scanner/presentation/document_scanner_view.dart';
import '../../features/file_converter/presentation/file_converter_view.dart';
import '../../features/image_tools/presentation/image_tools_view.dart';
import '../../features/notes/presentation/notes_view.dart';
import '../../features/ocr/presentation/ocr_view.dart';
import '../../features/pdf_editor/presentation/pdf_annotator_view.dart';
import '../../features/pdf_reader/presentation/pdf_reader_view.dart';
import '../../features/pdf_tools/presentation/pdf_tools_view.dart';
import '../../features/qr_barcode/presentation/qr_barcode_view.dart';
import '../../features/signature/presentation/signature_view.dart';
import '../../features/spreadsheet_editor/presentation/spreadsheet_editor_view.dart';
import '../../features/text_tools/presentation/text_tools_view.dart';
import '../../features/word_editor/presentation/word_editor_view.dart';
import 'app_routes.dart';

/// GetX route table for Office360.
abstract final class AppPages {
  static final List<GetPage<dynamic>> pages = [
    GetPage(name: AppRoutes.shell, page: () => const AdaptiveShellView()),
    GetPage(name: AppRoutes.globalSearch, page: () => const GlobalSearchView()),
    GetPage(name: AppRoutes.pdfReader, page: () => const PdfReaderView()),
    GetPage(name: AppRoutes.pdfTools, page: () => const PdfToolsView()),
    GetPage(name: AppRoutes.pdfEditor, page: () => const PdfAnnotatorView()),
    GetPage(name: AppRoutes.imageTools, page: () => const ImageToolsView()),
    GetPage(
      name: AppRoutes.documentScanner,
      page: () => const DocumentScannerView(),
    ),
    GetPage(name: AppRoutes.qrBarcode, page: () => const QrBarcodeView()),
    GetPage(name: AppRoutes.archiveTools, page: () => const ArchiveToolsView()),
    GetPage(name: AppRoutes.notes, page: () => const NotesView()),
    GetPage(name: AppRoutes.calculators, page: () => const CalculatorsView()),
    GetPage(name: AppRoutes.textTools, page: () => const TextToolsView()),
    // Phase 2 — Document Productivity
    GetPage(name: AppRoutes.wordEditor, page: () => const WordEditorView()),
    GetPage(
      name: AppRoutes.spreadsheetEditor,
      page: () => const SpreadsheetEditorView(),
    ),
    GetPage(name: AppRoutes.signature, page: () => const SignatureView()),
    GetPage(
      name: AppRoutes.fileConverter,
      page: () => const FileConverterView(),
    ),
    GetPage(name: AppRoutes.ocr, page: () => const OcrView()),
    GetPage(
      name: AppRoutes.backgroundRemover,
      page: () => const BackgroundRemoverView(),
    ),
  ];
}
