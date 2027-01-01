import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/processing/document_engine.dart';
import '../../../core/processing/image_engine.dart';
import '../../../core/processing/pdf_engine.dart';
import '../../../core/processing/spreadsheet_engine.dart';
import '../../../core/services/ad_service.dart';
import '../../../core/utils/formatters.dart';
import '../../file_manager/controllers/file_manager_controller.dart';

enum ConversionKind {
  docxToPdf('DOCX → PDF', ['docx'], 'pdf'),
  docxToHtml('DOCX → HTML', ['docx'], 'html'),
  docxToTxt('DOCX → TXT', ['docx'], 'txt'),
  mdToPdf('Markdown / TXT → PDF', ['md', 'txt'], 'pdf'),
  htmlToPdf('HTML → PDF', ['html', 'htm'], 'pdf'),
  csvToXlsx('CSV / TSV → XLSX', ['csv', 'tsv'], 'xlsx'),
  xlsxToCsv('XLSX → CSV', ['xlsx'], 'csv'),
  xlsxToPdf('XLSX → PDF', ['xlsx'], 'pdf'),
  imagesToPdf('Images → PDF', ['jpg', 'jpeg', 'png', 'bmp'], 'pdf'),
  imgToPng('Image → PNG', ['jpg', 'jpeg', 'webp', 'bmp', 'tif', 'tiff'], 'png'),
  imgToJpg('Image → JPG', ['png', 'webp', 'bmp', 'tif', 'tiff'], 'jpg');

  final String label;
  final List<String> inputs;
  final String outputExt;
  const ConversionKind(this.label, this.inputs, this.outputExt);
}

/// Offline Document Conversion Hub supporting batch conversion with live
/// progress indicators and clear fidelity notes.
class FileConverterView extends StatefulWidget {
  const FileConverterView({super.key});

  @override
  State<FileConverterView> createState() => _FileConverterViewState();
}

class _FileConverterViewState extends State<FileConverterView> {
  final _filesCtrl = Get.find<FileManagerController>();
  ConversionKind _kind = ConversionKind.docxToPdf;
  bool _busy = false;
  double _progress = 0;
  final List<String> _results = [];

  Future<void> _pickAndConvert() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: _kind.inputs,
      dialogTitle: 'Select Files (${_kind.label})',
    );
    if (files.isEmpty || !mounted) return;

    final allowed = await AdService.confirmAndRunRewarded(
      context,
      actionLabel: 'Convert ${_kind.label}',
    );
    if (!allowed || !mounted) return;

    setState(() {
      _busy = true;
      _progress = 0;
      _results.clear();
    });

    try {
      if (_kind == ConversionKind.imagesToPdf) {
        final imgs = <Uint8List>[];
        for (final pf in files) {
          imgs.add(await pf.readAsBytes());
        }
        final pdf = await PdfEngine.imagesToPdf(imgs, addPageNumbers: true);
        final saved = await _filesCtrl.saveGeneratedFile(
          bytes: pdf,
          filename: 'Converted_Images_${DateTime.now().millisecondsSinceEpoch}.pdf',
          folder: 'Converted',
          tags: const ['converted', 'pdf'],
        );
        _results.add('${saved.name} (${Formatters.fileSize(saved.sizeBytes)})');
      } else {
        for (var i = 0; i < files.length; i++) {
          final pf = files[i];
          final bytes = await pf.readAsBytes();
          final outBytes = await _convertSingle(pf.name, bytes);
          final base = pf.name.split('.').first;
          final saved = await _filesCtrl.saveGeneratedFile(
            bytes: outBytes,
            filename: '${base}_converted.${_kind.outputExt}',
            folder: 'Converted',
            tags: ['converted', _kind.outputExt],
          );
          _results.add('${saved.name} (${Formatters.fileSize(saved.sizeBytes)})');
          setState(() => _progress = (i + 1) / files.length);
        }
      }
      setState(() => _progress = 1.0);
    } catch (e) {
      Get.snackbar('Conversion Error', e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<Uint8List> _convertSingle(String name, Uint8List bytes) async {
    final title = name.split('.').first;
    switch (_kind) {
      case ConversionKind.docxToPdf:
        final doc = DocumentEngine.importDocx(bytes, title: title);
        return DocumentEngine.exportPdf(doc);
      case ConversionKind.docxToHtml:
        final doc = DocumentEngine.importDocx(bytes, title: title);
        return Uint8List.fromList(utf8.encode(DocumentEngine.exportHtml(doc)));
      case ConversionKind.docxToTxt:
        final doc = DocumentEngine.importDocx(bytes, title: title);
        return Uint8List.fromList(utf8.encode(doc.content));
      case ConversionKind.mdToPdf:
        final doc = OfficeDocument(
          title: title,
          content: utf8.decode(bytes, allowMalformed: true),
        );
        return DocumentEngine.exportPdf(doc);
      case ConversionKind.htmlToPdf:
        final doc = OfficeDocument(
          title: title,
          content: DocumentEngine.importHtml(
            utf8.decode(bytes, allowMalformed: true),
          ),
        );
        return DocumentEngine.exportPdf(doc);
      case ConversionKind.csvToXlsx:
        final delim = name.toLowerCase().endsWith('.tsv') ? '\t' : ',';
        final sheet = SpreadsheetIO.importDelimited(
          utf8.decode(bytes, allowMalformed: true),
          delimiter: delim,
        );
        return SpreadsheetIO.exportXlsx(WorkbookData(title: title, sheets: [sheet]));
      case ConversionKind.xlsxToCsv:
        final wb = SpreadsheetIO.importXlsx(bytes, title: title);
        final eng = FormulaEngine(wb);
        return Uint8List.fromList(
          utf8.encode(SpreadsheetIO.exportDelimited(wb.sheets.first, eng)),
        );
      case ConversionKind.xlsxToPdf:
        final wb = SpreadsheetIO.importXlsx(bytes, title: title);
        final eng = FormulaEngine(wb);
        return SpreadsheetIO.exportPdf(wb.sheets.first, eng);
      case ConversionKind.imgToPng:
        final res = await ImageEngine.resize(
          ImageResizeRequest(
            bytes: bytes,
            scalePercent: 100,
            format: ImageOutputFormat.png,
          ),
        );
        return res.bytes;
      case ConversionKind.imgToJpg:
        final res = await ImageEngine.resize(
          ImageResizeRequest(
            bytes: bytes,
            scalePercent: 100,
            format: ImageOutputFormat.jpg,
            quality: 90,
          ),
        );
        return res.bytes;
      case ConversionKind.imagesToPdf:
        return PdfEngine.imagesToPdf([bytes]);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Document Converter')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Card(
              child: ListTile(
                leading: Icon(Icons.info_outline_rounded, color: Colors.blue),
                title: Text('100% Offline Pure-Dart Conversions'),
                subtitle: Text(
                  'Complex layouts (floating shapes, SmartArt, macros, PDF→DOCX reflow) require native/server engines. Outputs save to the Converted folder.',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Select Conversion',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: ConversionKind.values
                  .map(
                    (k) => ChoiceChip(
                      label: Text(k.label),
                      selected: _kind == k,
                      onSelected: (_) => setState(() => _kind = k),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 20),
            if (_busy) ...[
              LinearProgressIndicator(value: _progress > 0 ? _progress : null),
              const SizedBox(height: 10),
            ],
            FilledButton.icon(
              onPressed: _busy ? null : _pickAndConvert,
              icon: const Icon(Icons.swap_horiz_rounded),
              label: Text('Pick Files & Convert (${_kind.label})'),
            ),
            if (_results.isNotEmpty) ...[
              const SizedBox(height: 18),
              const Text(
                'Converted Outputs',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              ..._results.map(
                (r) => Card(
                  child: ListTile(
                    leading: const Icon(Icons.check_circle_rounded, color: Colors.green),
                    title: Text(r),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
