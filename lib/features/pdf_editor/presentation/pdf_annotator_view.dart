import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../../../core/models/file_item.dart';
import '../../../core/processing/pdf_engine.dart';
import '../../../core/services/ad_service.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/labeled_tool_button.dart';
import '../../file_manager/controllers/file_manager_controller.dart';

/// PDF Page Organizer & Annotation Overlay Editor: reorder, duplicate, delete,
/// insert blank pages, rotate, add stamps/watermarks/page numbers, and save.
/// Explicitly distinguishes overlay annotations from native text reflow editing.
class PdfAnnotatorView extends StatefulWidget {
  const PdfAnnotatorView({super.key});

  @override
  State<PdfAnnotatorView> createState() => _PdfAnnotatorViewState();
}

class _PdfAnnotatorViewState extends State<PdfAnnotatorView> {
  final _filesCtrl = Get.find<FileManagerController>();
  String? _fileName;
  Uint8List? _pdfBytes;
  List<int> _pageOrder = []; // 0-based indices; -1 represents an inserted blank page
  final _stampCtrl = TextEditingController(text: 'APPROVED');
  bool _applyStamp = false;
  bool _addPageNumbers = true;
  int _rotateAll = 0;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final args = Get.arguments;
    if (args is Map && args['file'] is FileItem) {
      _loadItem(args['file'] as FileItem);
    } else {
      final firstPdf = _filesCtrl.activeFiles.where((f) => f.isPdf).firstOrNull;
      if (firstPdf != null) _loadItem(firstPdf);
    }
  }

  @override
  void dispose() {
    _stampCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadItem(FileItem item) async {
    try {
      final bytes = await _filesCtrl.readFileBytes(item);
      _openBytes(item.name, bytes);
    } catch (e) {
      Get.snackbar('PDF Error', e.toString());
    }
  }

  void _openBytes(String name, Uint8List bytes) {
    final info = PdfEngine.inspect(bytes);
    if (info.isEncrypted) {
      Get.snackbar('Encrypted PDF', 'Unlock this PDF before organizing or annotating.');
      return;
    }
    setState(() {
      _fileName = name;
      _pdfBytes = bytes;
      _pageOrder = List.generate(info.pageCount, (i) => i);
    });
  }

  Future<void> _pickPdf() async {
    final pf = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
      dialogTitle: 'Select PDF to Organize / Annotate',
    );
    if (pf == null) return;
    try {
      _openBytes(pf.name, await pf.readAsBytes());
    } catch (e) {
      Get.snackbar('Invalid PDF', e.toString());
    }
  }

  Future<void> _saveOrganizedPdf() async {
    final src = _pdfBytes;
    if (src == null || _pageOrder.isEmpty) return;
    final allowed = await AdService.confirmAndRunRewarded(
      context,
      actionLabel: 'Save Edited PDF',
    );
    if (!allowed || !mounted) return;
    setState(() => _busy = true);
    try {
      Uint8List result;
      if (_pageOrder.contains(-1)) {
        // Build a single blank A4 PDF and merge page-by-page in user order.
        final blankDoc = pw.Document()..addPage(pw.Page(pageFormat: PdfPageFormat.a4, build: (_) => pw.SizedBox()));
        final blankBytes = await blankDoc.save();
        final slices = <Uint8List>[];
        for (final idx in _pageOrder) {
          slices.add(idx == -1 ? blankBytes : PdfEngine.splitPdf(src, [idx]));
        }
        result = PdfEngine.mergePdfs(slices);
      } else {
        result = PdfEngine.splitPdf(src, _pageOrder);
      }

      if (_rotateAll != 0) {
        result = PdfEngine.rotatePdf(result, angleDegrees: _rotateAll);
      }
      if (_applyStamp || _addPageNumbers) {
        result = PdfEngine.stampPdf(
          result,
          watermarkText: _applyStamp ? _stampCtrl.text.trim() : null,
          addPageNumbers: _addPageNumbers,
        );
      }

      final saved = await _filesCtrl.saveGeneratedFile(
        bytes: result,
        filename: 'Annotated_${_fileName ?? 'document.pdf'}',
        folder: 'PDF Exports',
        tags: const ['annotated', 'pdf'],
      );
      Get.snackbar(
        'Saved PDF',
        '${saved.name} (${Formatters.fileSize(saved.sizeBytes)})',
      );
    } catch (e) {
      Get.snackbar('Save Failed', e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('PDF Editor & Annotate'),
        actions: [
          LabeledToolButton(
            icon: Icons.folder_open_rounded,
            label: 'Open PDF',
            onPressed: _pickPdf,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_busy) const LinearProgressIndicator(),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            color: Colors.blue.withValues(alpha: 0.10),
            child: const Text(
              'Adds overlay stamps, page numbers, rotation, reordering, blank pages, and deletions without modifying existing text streams.',
              style: TextStyle(fontSize: 11.5),
            ),
          ),
          Expanded(
            child: _pdfBytes == null
                ? Center(
                    child: FilledButton.icon(
                      onPressed: _pickPdf,
                      icon: const Icon(Icons.upload_file_rounded),
                      label: const Text('Open PDF to Edit'),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Text(
                        '${_fileName ?? 'PDF'} (${_pageOrder.length} pages)',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _pageOrder.asMap().entries.map((entry) {
                          final pos = entry.key;
                          final origIdx = entry.value;
                          final isBlank = origIdx == -1;
                          return Container(
                            width: 142,
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Theme.of(context).cardTheme.color,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: Theme.of(context).colorScheme.outlineVariant,
                              ),
                            ),
                            child: Column(
                              children: [
                                Icon(
                                  isBlank
                                      ? Icons.insert_drive_file_outlined
                                      : Icons.description_rounded,
                                  color: isBlank ? Colors.grey : Colors.red,
                                ),
                                Text(
                                  isBlank ? 'Blank Page' : 'Page ${origIdx + 1}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                                  children: [
                                    LabeledToolButton(
                                      icon: Icons.arrow_back_rounded,
                                      label: 'Move',
                                      iconSize: 16,
                                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                                      onPressed: pos == 0
                                          ? null
                                          : () => setState(() {
                                                final x = _pageOrder.removeAt(pos);
                                                _pageOrder.insert(pos - 1, x);
                                              }),
                                    ),
                                    LabeledToolButton(
                                      icon: Icons.copy_rounded,
                                      label: 'Copy',
                                      iconSize: 16,
                                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                                      onPressed: () => setState(
                                        () => _pageOrder.insert(pos + 1, origIdx),
                                      ),
                                    ),
                                    LabeledToolButton(
                                      icon: Icons.delete_outline_rounded,
                                      label: 'Delete',
                                      iconSize: 16,
                                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                                      onPressed: _pageOrder.length <= 1
                                          ? null
                                          : () => setState(
                                                () => _pageOrder.removeAt(pos),
                                              ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: () => setState(() => _pageOrder.add(-1)),
                        icon: const Icon(Icons.add_box_outlined, size: 18),
                        label: const Text('Insert Blank Page at End'),
                      ),
                      const SizedBox(height: 18),
                      SwitchListTile(
                        title: const Text('Apply Stamp / Watermark Overlay'),
                        value: _applyStamp,
                        onChanged: (v) => setState(() => _applyStamp = v),
                      ),
                      if (_applyStamp) ...[
                        TextField(
                          controller: _stampCtrl,
                          decoration: const InputDecoration(labelText: 'Stamp Text'),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          children: ['APPROVED', 'DRAFT', 'CONFIDENTIAL', 'PAID', 'COPY']
                              .map(
                                (s) => ActionChip(
                                  label: Text(s, style: const TextStyle(fontSize: 11.5)),
                                  onPressed: () => setState(() => _stampCtrl.text = s),
                                ),
                              )
                              .toList(),
                        ),
                      ],
                      SwitchListTile(
                        title: const Text('Add Page Numbers'),
                        value: _addPageNumbers,
                        onChanged: (v) => setState(() => _addPageNumbers = v),
                      ),
                      const SizedBox(height: 8),
                      SegmentedButton<int>(
                        segments: const [
                          ButtonSegment(value: 0, label: Text('0°')),
                          ButtonSegment(value: 90, label: Text('90°')),
                          ButtonSegment(value: 180, label: Text('180°')),
                          ButtonSegment(value: 270, label: Text('270°')),
                        ],
                        selected: {_rotateAll},
                        onSelectionChanged: (s) => setState(() => _rotateAll = s.first),
                      ),
                      const SizedBox(height: 20),
                      FilledButton.icon(
                        onPressed: _busy ? null : _saveOrganizedPdf,
                        icon: const Icon(Icons.save_rounded),
                        label: const Text('Save Edited PDF Copy'),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
