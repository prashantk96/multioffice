import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import '../../../core/processing/document_engine.dart';
import '../../../core/services/ad_service.dart';
import '../../file_manager/controllers/file_manager_controller.dart';

/// OCR & Extracted Text Workspace supporting English, Hindi, and Marathi
/// language model adapters (live ML Kit recognition on Android/iOS builds),
/// text cleanup, copy, and export to TXT / DOCX / PDF.
class OcrView extends StatefulWidget {
  const OcrView({super.key});

  @override
  State<OcrView> createState() => _OcrViewState();
}

class _OcrViewState extends State<OcrView> {
  final _filesCtrl = Get.find<FileManagerController>();
  final _textCtrl = TextEditingController();
  String _language = 'English';

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  void _cleanParagraphs() {
    final cleaned = _textCtrl.text
        .replaceAll(RegExp(r'\r\n|\r'), '\n')
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
    setState(() => _textCtrl.text = cleaned);
  }

  Future<void> _export(String ext) async {
    final text = _textCtrl.text.trim();
    if (text.isEmpty) {
      Get.snackbar('Empty Text', 'Enter or paste extracted text first.');
      return;
    }
    final allowed = await AdService.confirmAndRunRewarded(
      context,
      actionLabel: 'Export OCR ${ext.toUpperCase()}',
    );
    if (!allowed || !mounted) return;
    final doc = OfficeDocument(
      title: 'OCR_Extract_$_language',
      content: text,
    );
    Uint8List bytes;
    if (ext == 'pdf') {
      bytes = await DocumentEngine.exportPdf(doc);
    } else if (ext == 'docx') {
      bytes = DocumentEngine.exportDocx(doc);
    } else {
      bytes = Uint8List.fromList(utf8.encode(text));
    }
    final saved = await _filesCtrl.saveGeneratedFile(
      bytes: bytes,
      filename: 'OCR_${_language}_${DateTime.now().millisecondsSinceEpoch}.$ext',
      folder: 'OCR Exports',
      tags: ['ocr', ext],
    );
    Get.snackbar('Exported', saved.name);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('OCR & Text Extract'),
        actions: [
          IconButton(
            tooltip: 'Copy Text',
            icon: const Icon(Icons.copy_rounded),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: _textCtrl.text));
              Get.snackbar('Copied', 'Text copied to clipboard.');
            },
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: ListTile(
                leading: const Icon(Icons.document_scanner_rounded, color: Colors.indigo),
                title: const Text('On-Device OCR Adapter (EN / HI / MR)'),
                subtitle: const Text(
                  'Live camera/image ML Kit recognition (Latin & Devanagari scripts) is packaged in Android/iOS native builds. Use this editor to clean, edit, and export extracted text offline on all platforms.',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: ['English', 'Hindi (हिन्दी)', 'Marathi (मराठी)']
                  .map(
                    (lang) => ChoiceChip(
                      label: Text(lang),
                      selected: _language == lang,
                      onSelected: (_) => setState(() => _language = lang),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _textCtrl,
              minLines: 8,
              maxLines: 16,
              decoration: const InputDecoration(
                hintText: 'Paste recognized text here to clean & export...',
                alignLabelWithHint: true,
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _cleanParagraphs,
                  icon: const Icon(Icons.cleaning_services_rounded, size: 18),
                  label: const Text('Clean Paragraphs'),
                ),
                FilledButton.tonalIcon(
                  onPressed: () => _export('txt'),
                  icon: const Icon(Icons.text_snippet_rounded, size: 18),
                  label: const Text('Export TXT'),
                ),
                FilledButton.tonalIcon(
                  onPressed: () => _export('docx'),
                  icon: const Icon(Icons.description_rounded, size: 18),
                  label: const Text('Export DOCX'),
                ),
                FilledButton.icon(
                  onPressed: () => _export('pdf'),
                  icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
                  label: const Text('Export PDF'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
