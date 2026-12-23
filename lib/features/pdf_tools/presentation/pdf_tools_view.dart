import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import '../../../core/models/file_item.dart';
import '../../../core/processing/image_engine.dart';
import '../../../core/processing/pdf_engine.dart';
import '../../../core/services/ad_service.dart';
import '../../../core/services/share_service.dart';
import '../../../core/utils/formatters.dart';
import '../../file_manager/controllers/file_manager_controller.dart';

/// Complete PDF Utility Toolbox: Merge, Split, Compress, Image-to-PDF,
/// and Watermark / Page Numbers / Rotate.
class PdfToolsView extends StatefulWidget {
  const PdfToolsView({super.key});

  @override
  State<PdfToolsView> createState() => _PdfToolsViewState();
}

class _PdfToolsViewState extends State<PdfToolsView>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final _filesCtrl = Get.find<FileManagerController>();

  // Shared state
  bool _busy = false;
  FileItem? _lastOutput;
  String? _statusMessage;

  // Merge state
  final List<({String name, Uint8List bytes})> _mergeInputs = [];

  // Split state
  ({String name, Uint8List bytes, int pages})? _splitInput;
  final _splitRangeCtrl = TextEditingController(text: '1');

  // Compress state
  ({String name, Uint8List bytes, int pages})? _compressInput;
  PdfCompressionLevel _compressionLevel = PdfCompressionLevel.medium;
  int? _compressedSize;
  int? _originalSize;

  // Image-to-PDF state
  final List<({String name, Uint8List bytes})> _imageInputs = [];
  bool _imgPdfPageNumbers = true;
  bool _imgPdfFit = false;

  // Stamp/Rotate state
  ({String name, Uint8List bytes, int pages})? _stampInput;
  final _watermarkCtrl = TextEditingController(text: 'CONFIDENTIAL');
  bool _stampPageNumbers = true;
  int _rotateDegrees = 0;

  @override
  void initState() {
    super.initState();
    var initialTab = 0;
    final args = Get.arguments;
    if (args is Map && args['tab'] is int) {
      initialTab = (args['tab'] as int).clamp(0, 4);
    }
    _tabController = TabController(
      length: 5,
      vsync: this,
      initialIndex: initialTab,
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    _splitRangeCtrl.dispose();
    _watermarkCtrl.dispose();
    super.dispose();
  }

  Future<List<({String name, Uint8List bytes})>> _pickPdfs({
    bool multi = true,
  }) async {
    final files = multi
        ? await FilePicker.pickFiles(
            type: FileType.custom,
            allowedExtensions: const ['pdf'],
          )
        : [
            ?await FilePicker.pickFile(
              type: FileType.custom,
              allowedExtensions: const ['pdf'],
            ),
          ];
    final out = <({String name, Uint8List bytes})>[];
    for (final pf in files) {
      final bytes = await pf.readAsBytes();
      PdfEngine.validatePdf(bytes);
      out.add((name: pf.name, bytes: bytes));
    }
    return out;
  }

  Future<void> _addWorkspacePdf(void Function(String name, Uint8List bytes) onPicked) async {
    final pdfs = _filesCtrl.activeFiles.where((f) => f.isPdf).toList();
    if (pdfs.isEmpty) {
      Get.snackbar('No Workspace PDFs', 'Import a PDF first or pick from device.');
      return;
    }
    final chosen = await showModalBottomSheet<FileItem>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(
              title: Text(
                'Choose from Office360 Files',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            ...pdfs.map(
              (f) => ListTile(
                leading: const Icon(Icons.picture_as_pdf_rounded, color: Colors.red),
                title: Text(f.name),
                subtitle: Text(Formatters.fileSize(f.sizeBytes)),
                onTap: () => Navigator.pop(ctx, f),
              ),
            ),
          ],
        ),
      ),
    );
    if (chosen != null) {
      final bytes = await _filesCtrl.readFileBytes(chosen);
      onPicked(chosen.name, bytes);
    }
  }

  Future<void> _runMerge() async {
    if (_mergeInputs.length < 2) {
      Get.snackbar('Merge PDF', 'Add at least 2 PDF files to merge.');
      return;
    }
    final allowed = await AdService.confirmAndRunRewarded(
      context,
      actionLabel: 'Merge PDFs',
    );
    if (!allowed || !mounted) return;
    setState(() {
      _busy = true;
      _statusMessage = null;
    });
    try {
      final merged = PdfEngine.mergePdfs(
        _mergeInputs.map((e) => e.bytes).toList(),
      );
      final saved = await _filesCtrl.saveGeneratedFile(
        bytes: merged,
        filename: 'Merged_${DateTime.now().millisecondsSinceEpoch}.pdf',
        folder: 'PDF Exports',
        tags: const ['merged', 'pdf'],
      );
      setState(() {
        _lastOutput = saved;
        _statusMessage =
            'Merged ${_mergeInputs.length} PDFs → ${Formatters.fileSize(merged.length)}';
      });
    } catch (e) {
      Get.snackbar('Merge failed', e.toString());
    } finally {
      setState(() => _busy = false);
    }
  }

  Future<void> _runSplit() async {
    final input = _splitInput;
    if (input == null) {
      Get.snackbar('Split PDF', 'Select a PDF file first.');
      return;
    }
    final allowed = await AdService.confirmAndRunRewarded(
      context,
      actionLabel: 'Split PDF',
    );
    if (!allowed || !mounted) return;
    setState(() {
      _busy = true;
      _statusMessage = null;
    });
    try {
      final indices =
          PdfEngine.parsePageRanges(_splitRangeCtrl.text, input.pages);
      final split = PdfEngine.splitPdf(input.bytes, indices);
      final saved = await _filesCtrl.saveGeneratedFile(
        bytes: split,
        filename: 'Split_${input.name}',
        folder: 'PDF Exports',
        tags: const ['split', 'pdf'],
      );
      setState(() {
        _lastOutput = saved;
        _statusMessage =
            'Extracted ${indices.length} page(s) → ${Formatters.fileSize(split.length)}';
      });
    } catch (e) {
      Get.snackbar('Split failed', e.toString());
    } finally {
      setState(() => _busy = false);
    }
  }

  Future<void> _runCompress() async {
    final input = _compressInput;
    if (input == null) {
      Get.snackbar('Compress PDF', 'Select a PDF file first.');
      return;
    }
    final allowed = await AdService.confirmAndRunRewarded(
      context,
      actionLabel: 'Compress PDF',
    );
    if (!allowed || !mounted) return;
    setState(() {
      _busy = true;
      _statusMessage = null;
      _originalSize = input.bytes.length;
    });
    try {
      // 1. Lossless structural recompression (always safe & vector preserving).
      var best = PdfEngine.optimizePdfLossless(input.bytes);

      // 2. If Printing.raster is available on this platform, also try
      // resolution/JPEG recompression for medium/high compression savings.
      try {
        final jpegs = <Uint8List>[];
        final sizesPt = <({double width, double height})>[];
        await for (final raster
            in Printing.raster(input.bytes, dpi: _compressionLevel.dpi)) {
          final png = await raster.toPng();
          final reencoded = await ImageEngine.resize(
            ImageResizeRequest(
              bytes: png,
              scalePercent: 100,
              format: ImageOutputFormat.jpg,
              quality: _compressionLevel.jpegQuality,
            ),
          );
          jpegs.add(reencoded.bytes);
          sizesPt.add((
            width: raster.width * 72.0 / _compressionLevel.dpi,
            height: raster.height * 72.0 / _compressionLevel.dpi,
          ));
        }
        if (jpegs.isNotEmpty) {
          final rasterPdf =
              await PdfEngine.buildCompressedFromImages(jpegs, sizesPt);
          if (rasterPdf.length < best.length) {
            best = rasterPdf;
          }
        }
      } catch (_) {
        // Headless fallback keeps lossless pure-Dart result.
      }

      final saved = await _filesCtrl.saveGeneratedFile(
        bytes: best,
        filename: 'Compressed_${input.name}',
        folder: 'PDF Exports',
        tags: const ['compressed', 'pdf'],
      );
      setState(() {
        _lastOutput = saved;
        _compressedSize = best.length;
        _statusMessage =
            '${Formatters.fileSize(input.bytes.length)} → ${Formatters.fileSize(best.length)} (${Formatters.percentSaved(input.bytes.length, best.length)})';
      });
    } catch (e) {
      Get.snackbar('Compression failed', e.toString());
    } finally {
      setState(() => _busy = false);
    }
  }

  Future<void> _runImagesToPdf() async {
    if (_imageInputs.isEmpty) {
      Get.snackbar('Image to PDF', 'Add at least one image.');
      return;
    }
    final allowed = await AdService.confirmAndRunRewarded(
      context,
      actionLabel: 'Convert Images to PDF',
    );
    if (!allowed || !mounted) return;
    setState(() {
      _busy = true;
      _statusMessage = null;
    });
    try {
      final pdfBytes = await PdfEngine.imagesToPdf(
        _imageInputs.map((e) => e.bytes).toList(),
        pageFormat: PdfPageFormat.a4,
        fitImageToPage: _imgPdfFit,
        addPageNumbers: _imgPdfPageNumbers,
      );
      final saved = await _filesCtrl.saveGeneratedFile(
        bytes: pdfBytes,
        filename: 'Images_${DateTime.now().millisecondsSinceEpoch}.pdf',
        folder: 'PDF Exports',
        tags: const ['images', 'pdf'],
      );
      setState(() {
        _lastOutput = saved;
        _statusMessage =
            'Converted ${_imageInputs.length} image(s) → ${Formatters.fileSize(pdfBytes.length)}';
      });
    } catch (e) {
      Get.snackbar('Conversion failed', e.toString());
    } finally {
      setState(() => _busy = false);
    }
  }

  Future<void> _runStampRotate() async {
    final input = _stampInput;
    if (input == null) {
      Get.snackbar('Watermark & Pages', 'Select a PDF first.');
      return;
    }
    final allowed = await AdService.confirmAndRunRewarded(
      context,
      actionLabel: 'Save Watermarked PDF',
    );
    if (!allowed || !mounted) return;
    setState(() {
      _busy = true;
      _statusMessage = null;
    });
    try {
      var out = input.bytes;
      if (_rotateDegrees != 0) {
        out = PdfEngine.rotatePdf(out, angleDegrees: _rotateDegrees);
      }
      if (_watermarkCtrl.text.trim().isNotEmpty || _stampPageNumbers) {
        out = PdfEngine.stampPdf(
          out,
          watermarkText: _watermarkCtrl.text.trim(),
          addPageNumbers: _stampPageNumbers,
        );
      }
      final saved = await _filesCtrl.saveGeneratedFile(
        bytes: out,
        filename: 'Edited_${input.name}',
        folder: 'PDF Exports',
        tags: const ['watermark', 'pdf'],
      );
      setState(() {
        _lastOutput = saved;
        _statusMessage =
            'Updated PDF saved (${Formatters.fileSize(out.length)}).';
      });
    } catch (e) {
      Get.snackbar('Processing failed', e.toString());
    } finally {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('PDF Tools'),
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabs: const [
            Tab(icon: Icon(Icons.call_merge_rounded), text: 'Merge'),
            Tab(icon: Icon(Icons.call_split_rounded), text: 'Split'),
            Tab(icon: Icon(Icons.compress_rounded), text: 'Compress'),
            Tab(icon: Icon(Icons.add_photo_alternate_rounded), text: 'Img→PDF'),
            Tab(icon: Icon(Icons.branding_watermark_rounded), text: 'Stamp'),
          ],
        ),
      ),
      body: Column(
        children: [
          if (_busy) const LinearProgressIndicator(),
          if (_statusMessage != null && _lastOutput != null)
            _buildResultBanner(),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildMergeTab(),
                _buildSplitTab(),
                _buildCompressTab(),
                _buildImageToPdfTab(),
                _buildStampTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResultBanner() {
    final out = _lastOutput!;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.green.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.green.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          const Icon(Icons.check_circle_rounded, color: Colors.green),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  out.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(_statusMessage!, style: const TextStyle(fontSize: 12)),
              ],
            ),
          ),
          TextButton(
            onPressed: () => _filesCtrl.openFile(out),
            child: const Text('Open'),
          ),
          IconButton(
            icon: const Icon(Icons.share_rounded, size: 19),
            onPressed: () => ShareService.shareFile(out.path, text: out.name),
          ),
        ],
      ),
    );
  }

  Widget _buildMergeTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            FilledButton.tonalIcon(
              onPressed: () async {
                final picked = await _pickPdfs(multi: true);
                setState(() => _mergeInputs.addAll(picked));
              },
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add PDFs'),
            ),
            OutlinedButton.icon(
              onPressed: () => _addWorkspacePdf(
                (name, bytes) =>
                    setState(() => _mergeInputs.add((name: name, bytes: bytes))),
              ),
              icon: const Icon(Icons.folder_rounded),
              label: const Text('From Files'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (_mergeInputs.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Add 2 or more PDFs to merge them in order. Vector text and pages are preserved offline.',
                textAlign: TextAlign.center,
              ),
            ),
          )
        else
          ..._mergeInputs.asMap().entries.map(
                (entry) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Card(
                    child: ListTile(
                      leading: CircleAvatar(
                        child: Text('${entry.key + 1}'),
                      ),
                      title: Text(entry.value.name),
                      subtitle: Text(Formatters.fileSize(entry.value.bytes.length)),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (entry.key > 0)
                            IconButton(
                              icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                              onPressed: () {
                                setState(() {
                                  final item = _mergeInputs.removeAt(entry.key);
                                  _mergeInputs.insert(entry.key - 1, item);
                                });
                              },
                            ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () =>
                                setState(() => _mergeInputs.removeAt(entry.key)),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _busy ? null : _runMerge,
          icon: const Icon(Icons.call_merge_rounded),
          label: Text('Merge ${_mergeInputs.length} PDFs'),
        ),
      ],
    );
  }

  Widget _buildSplitTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _singlePdfPicker(
          selected: _splitInput,
          onPicked: (name, bytes) {
            final info = PdfEngine.inspect(bytes);
            setState(() {
              _splitInput = (name: name, bytes: bytes, pages: info.pageCount);
              _splitRangeCtrl.text =
                  info.pageCount > 1 ? '1-${info.pageCount}' : '1';
            });
          },
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _splitRangeCtrl,
          decoration: InputDecoration(
            labelText: 'Page Range to Extract',
            hintText: 'e.g. 1, 3-5',
            helperText: _splitInput != null
                ? 'Total pages detected: ${_splitInput!.pages}'
                : 'Select a PDF first',
          ),
        ),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: _busy ? null : _runSplit,
          icon: const Icon(Icons.call_split_rounded),
          label: const Text('Extract Pages'),
        ),
      ],
    );
  }

  Widget _buildCompressTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _singlePdfPicker(
          selected: _compressInput,
          onPicked: (name, bytes) {
            final info = PdfEngine.inspect(bytes);
            setState(() {
              _compressInput = (name: name, bytes: bytes, pages: info.pageCount);
              _originalSize = bytes.length;
              _compressedSize = null;
            });
          },
        ),
        const SizedBox(height: 16),
        const Text(
          'Compression Level',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        RadioGroup<PdfCompressionLevel>(
          groupValue: _compressionLevel,
          onChanged: (v) {
            if (v != null) setState(() => _compressionLevel = v);
          },
          child: Column(
            children: PdfCompressionLevel.values
                .map(
                  (lvl) => Card(
                    child: RadioListTile<PdfCompressionLevel>(
                      value: lvl,
                      title: Text(lvl.label),
                      subtitle: Text(
                        '${lvl.dpi.round()} DPI • JPEG quality ${lvl.jpegQuality}%',
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
        ),
        if (_originalSize != null && _compressedSize != null) ...[
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _metric('Original', Formatters.fileSize(_originalSize!)),
                  _metric('Compressed', Formatters.fileSize(_compressedSize!)),
                  _metric(
                    'Result',
                    Formatters.percentSaved(_originalSize!, _compressedSize!),
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 18),
        FilledButton.icon(
          onPressed: _busy ? null : _runCompress,
          icon: const Icon(Icons.compress_rounded),
          label: const Text('Compress PDF'),
        ),
      ],
    );
  }

  Widget _buildImageToPdfTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        FilledButton.tonalIcon(
          onPressed: () async {
            final files = await FilePicker.pickFiles(
              type: FileType.image,
              dialogTitle: 'Select Images for PDF',
            );
            for (final pf in files) {
              final bytes = await pf.readAsBytes();
              setState(() => _imageInputs.add((name: pf.name, bytes: bytes)));
            }
          },
          icon: const Icon(Icons.add_photo_alternate_rounded),
          label: const Text('Select Images'),
        ),
        const SizedBox(height: 12),
        SwitchListTile(
          title: const Text('Add Page Numbers'),
          value: _imgPdfPageNumbers,
          onChanged: (v) => setState(() => _imgPdfPageNumbers = v),
        ),
        SwitchListTile(
          title: const Text('Edge-to-Edge (No Margins)'),
          value: _imgPdfFit,
          onChanged: (v) => setState(() => _imgPdfFit = v),
        ),
        if (_imageInputs.isNotEmpty) ...[
          const SizedBox(height: 8),
          SizedBox(
            height: 112,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _imageInputs.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) => Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.memory(
                      _imageInputs[i].bytes,
                      width: 90,
                      height: 110,
                      fit: BoxFit.cover,
                    ),
                  ),
                  Positioned(
                    top: 4,
                    right: 4,
                    child: InkWell(
                      onTap: () => setState(() => _imageInputs.removeAt(i)),
                      child: const CircleAvatar(
                        radius: 11,
                        backgroundColor: Colors.black54,
                        child: Icon(Icons.close, size: 13, color: Colors.white),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 18),
        FilledButton.icon(
          onPressed: _busy ? null : _runImagesToPdf,
          icon: const Icon(Icons.picture_as_pdf_rounded),
          label: Text('Create PDF (${_imageInputs.length} images)'),
        ),
      ],
    );
  }

  Widget _buildStampTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _singlePdfPicker(
          selected: _stampInput,
          onPicked: (name, bytes) {
            final info = PdfEngine.inspect(bytes);
            setState(() {
              _stampInput = (name: name, bytes: bytes, pages: info.pageCount);
            });
          },
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _watermarkCtrl,
          decoration: const InputDecoration(
            labelText: 'Diagonal Watermark Text (optional)',
            hintText: 'CONFIDENTIAL, DRAFT, etc.',
          ),
        ),
        const SizedBox(height: 12),
        SwitchListTile(
          title: const Text('Add Page Numbers'),
          value: _stampPageNumbers,
          onChanged: (v) => setState(() => _stampPageNumbers = v),
        ),
        const SizedBox(height: 8),
        const Text(
          'Rotate All Pages',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(value: 0, label: Text('0°')),
            ButtonSegment(value: 90, label: Text('90°')),
            ButtonSegment(value: 180, label: Text('180°')),
            ButtonSegment(value: 270, label: Text('270°')),
          ],
          selected: {_rotateDegrees},
          onSelectionChanged: (s) => setState(() => _rotateDegrees = s.first),
        ),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: _busy ? null : _runStampRotate,
          icon: const Icon(Icons.check_rounded),
          label: const Text('Apply & Save PDF'),
        ),
      ],
    );
  }

  Widget _singlePdfPicker({
    required ({String name, Uint8List bytes, int pages})? selected,
    required void Function(String name, Uint8List bytes) onPicked,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (selected != null)
              Row(
                children: [
                  const Icon(Icons.picture_as_pdf_rounded, color: Colors.red),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          selected.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          '${selected.pages} pages • ${Formatters.fileSize(selected.bytes.length)}',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ],
              )
            else
              const Text('No PDF selected yet.'),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () async {
                    try {
                      final picked = await _pickPdfs(multi: false);
                      if (picked.isNotEmpty) {
                        onPicked(picked.first.name, picked.first.bytes);
                      }
                    } catch (e) {
                      Get.snackbar('Invalid PDF', e.toString());
                    }
                  },
                  icon: const Icon(Icons.upload_file_rounded, size: 18),
                  label: const Text('Pick PDF'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _addWorkspacePdf(onPicked),
                  icon: const Icon(Icons.folder_rounded, size: 18),
                  label: const Text('From Files'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _metric(String label, String value) => Column(
        children: [
          Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
          ),
          Text(label, style: const TextStyle(fontSize: 11.5)),
        ],
      );
}
