import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:pdf/pdf.dart';
import '../../../core/processing/image_engine.dart';
import '../../../core/processing/pdf_engine.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/empty_state_view.dart';
import '../../file_manager/controllers/file_manager_controller.dart';

class _ScannedPage {
  final Uint8List originalBytes;
  Uint8List processedBytes;
  List<NormalizedPoint> corners;
  DocumentFilter filter;
  double brightness;
  double contrast;
  int rotateTurns;

  _ScannedPage({required this.originalBytes})
      : processedBytes = originalBytes,
        corners = const [
          NormalizedPoint(0, 0),
          NormalizedPoint(1, 0),
          NormalizedPoint(1, 1),
          NormalizedPoint(0, 1),
        ],
        filter = DocumentFilter.autoEnhance,
        brightness = 0.0,
        contrast = 1.0,
        rotateTurns = 0;
}

/// Offline Document Scanner supporting multi-page import, interactive
/// 4-corner perspective cropping, document enhancement filters, brightness/
/// contrast tuning, page reordering, and PDF/JPG export.
class DocumentScannerView extends StatefulWidget {
  const DocumentScannerView({super.key});

  @override
  State<DocumentScannerView> createState() => _DocumentScannerViewState();
}

class _DocumentScannerViewState extends State<DocumentScannerView> {
  final _filesCtrl = Get.find<FileManagerController>();
  static const _scanModes = [
    'Document',
    'ID Card',
    'Receipt',
    'Invoice',
    'Book',
    'Whiteboard',
    'Certificate',
    'Notes',
  ];

  String _mode = 'Document';
  final List<_ScannedPage> _pages = [];
  int _activeIndex = 0;
  bool _cropMode = false;
  bool _busy = false;

  _ScannedPage? get _active =>
      _pages.isEmpty ? null : _pages[_activeIndex.clamp(0, _pages.length - 1)];

  Future<void> _importImages() async {
    final files = await FilePicker.pickFiles(
      type: FileType.image,
      dialogTitle: 'Import Document Pages',
    );
    if (files.isEmpty) return;
    setState(() => _busy = true);
    try {
      for (final pf in files) {
        final bytes = await pf.readAsBytes();
        final page = _ScannedPage(originalBytes: bytes);
        final enhanced = await ImageEngine.enhanceDocument(
          DocumentEnhanceRequest(
            bytes: bytes,
            filter: page.filter,
          ),
        );
        page.processedBytes = enhanced.bytes;
        _pages.add(page);
      }
      _activeIndex = _pages.length - 1;
    } catch (e) {
      Get.snackbar('Import error', e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _applyCurrentEnhancement() async {
    final page = _active;
    if (page == null) return;
    setState(() => _busy = true);
    try {
      final result = await ImageEngine.enhanceDocument(
        DocumentEnhanceRequest(
          bytes: page.originalBytes,
          corners: page.corners,
          filter: page.filter,
          brightness: page.brightness,
          contrast: page.contrast,
          rotateTurns: page.rotateTurns,
        ),
      );
      setState(() {
        page.processedBytes = result.bytes;
        _cropMode = false;
      });
    } catch (e) {
      Get.snackbar('Enhancement failed', e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportPdf() async {
    if (_pages.isEmpty) return;
    setState(() => _busy = true);
    try {
      final pdfBytes = await PdfEngine.imagesToPdf(
        _pages.map((p) => p.processedBytes).toList(),
        pageFormat: PdfPageFormat.a4,
        margin: 12,
        title: 'Scan $_mode',
      );
      final saved = await _filesCtrl.saveGeneratedFile(
        bytes: pdfBytes,
        filename: 'Scan_${_mode}_${DateTime.now().millisecondsSinceEpoch}.pdf',
        folder: 'Scans',
        tags: ['scan', _mode.toLowerCase()],
      );
      Get.snackbar(
        'Scan Saved',
        '${saved.name} (${Formatters.fileSize(saved.sizeBytes)})',
      );
      await _filesCtrl.openFile(saved);
    } catch (e) {
      Get.snackbar('Export failed', e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportJpg() async {
    final page = _active;
    if (page == null) return;
    final saved = await _filesCtrl.saveGeneratedFile(
      bytes: page.processedBytes,
      filename: 'Scan_${_mode}_p${_activeIndex + 1}_${DateTime.now().millisecondsSinceEpoch}.jpg',
      folder: 'Scans',
      tags: ['scan', 'image'],
    );
    Get.snackbar(
      'Image Saved',
      '${saved.name} (${Formatters.fileSize(saved.sizeBytes)})',
    );
  }

  @override
  Widget build(BuildContext context) {
    final page = _active;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Document Scanner'),
        actions: [
          IconButton(
            tooltip: 'Add Pages',
            icon: const Icon(Icons.add_photo_alternate_rounded),
            onPressed: _importImages,
          ),
          if (_pages.isNotEmpty)
            PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'pdf') _exportPdf();
                if (v == 'jpg') _exportJpg();
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'pdf',
                  child: Text('Save All as PDF (${_pages.length} pages)'),
                ),
                const PopupMenuItem(
                  value: 'jpg',
                  child: Text('Save Current Page as JPG'),
                ),
              ],
            ),
        ],
      ),
      body: Column(
        children: [
          // Mode strip
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              children: _scanModes
                  .map(
                    (m) => Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(m),
                        selected: _mode == m,
                        onSelected: (_) => setState(() => _mode = m),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
          if (_busy) const LinearProgressIndicator(),
          Expanded(
            child: page == null
                ? EmptyStateView(
                    icon: Icons.document_scanner_rounded,
                    title: 'Scan or Import Pages',
                    subtitle:
                        'Import photos from gallery/files to apply 4-corner perspective crop, shadow cleanup, B&W enhancement, and export multi-page PDF.\n\n(Live camera edge detection adapter is available on Android/iOS builds.)',
                    actionLabel: 'Import Page Images',
                    onAction: _importImages,
                  )
                : Column(
                    children: [
                      // Main preview or 4-corner crop editor
                      Expanded(
                        child: Container(
                          margin: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.black87,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(18),
                            child: _cropMode
                                ? _FourCornerCropper(
                                    imageBytes: page.originalBytes,
                                    corners: page.corners,
                                    onChanged: (next) =>
                                        setState(() => page.corners = next),
                                  )
                                : InteractiveViewer(
                                    maxScale: 4,
                                    child: Center(
                                      child: Image.memory(
                                        page.processedBytes,
                                        fit: BoxFit.contain,
                                      ),
                                    ),
                                  ),
                          ),
                        ),
                      ),

                      // Page strip
                      if (_pages.length > 1)
                        SizedBox(
                          height: 70,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            itemCount: _pages.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 8),
                            itemBuilder: (_, i) {
                              final selected = i == _activeIndex;
                              return InkWell(
                                onTap: () => setState(() {
                                  _activeIndex = i;
                                  _cropMode = false;
                                }),
                                child: Container(
                                  width: 54,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: selected
                                          ? Theme.of(context)
                                              .colorScheme
                                              .primary
                                          : Colors.transparent,
                                      width: 2.5,
                                    ),
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: Image.memory(
                                      _pages[i].processedBytes,
                                      fit: BoxFit.cover,
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),

                      // Toolbar
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              FilterChip(
                                avatar: const Icon(Icons.crop_rounded, size: 17),
                                label: Text(
                                  _cropMode ? 'Cancel Crop' : '4-Corner Crop',
                                ),
                                selected: _cropMode,
                                onSelected: (sel) =>
                                    setState(() => _cropMode = sel),
                              ),
                              if (_cropMode) ...[
                                const SizedBox(width: 8),
                                FilledButton.tonal(
                                  onPressed: _applyCurrentEnhancement,
                                  child: const Text('Apply Crop'),
                                ),
                              ],
                              const SizedBox(width: 8),
                              ActionChip(
                                avatar: const Icon(
                                  Icons.rotate_right_rounded,
                                  size: 17,
                                ),
                                label: const Text('Rotate 90°'),
                                onPressed: () {
                                  page.rotateTurns = (page.rotateTurns + 1) % 4;
                                  _applyCurrentEnhancement();
                                },
                              ),
                              const SizedBox(width: 8),
                              ActionChip(
                                avatar: const Icon(
                                  Icons.tune_rounded,
                                  size: 17,
                                ),
                                label: const Text('Adjust'),
                                onPressed: () => _showAdjustSheet(page),
                              ),
                              const SizedBox(width: 8),
                              ActionChip(
                                avatar: const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 17,
                                ),
                                label: const Text('Remove'),
                                onPressed: () {
                                  setState(() {
                                    _pages.removeAt(_activeIndex);
                                    if (_activeIndex >= _pages.length &&
                                        _pages.isNotEmpty) {
                                      _activeIndex = _pages.length - 1;
                                    }
                                  });
                                },
                              ),
                            ],
                          ),
                        ),
                      ),

                      // Filters strip
                      SizedBox(
                        height: 44,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          children: DocumentFilter.values
                              .map(
                                (f) => Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: ChoiceChip(
                                    label: Text(f.label),
                                    selected: page.filter == f,
                                    onSelected: (_) {
                                      page.filter = f;
                                      _applyCurrentEnhancement();
                                    },
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      ),

                      SafeArea(
                        top: false,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                          child: Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: _busy ? null : _exportJpg,
                                  icon: const Icon(Icons.image_rounded, size: 18),
                                  label: const Text('Save JPG'),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: FilledButton.icon(
                                  onPressed: _busy ? null : _exportPdf,
                                  icon: const Icon(
                                    Icons.picture_as_pdf_rounded,
                                    size: 18,
                                  ),
                                  label: Text('Export PDF (${_pages.length})'),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  void _showAdjustSheet(_ScannedPage page) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Brightness: ${(page.brightness * 100).round()}%',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Slider(
                  value: page.brightness,
                  min: -0.5,
                  max: 0.5,
                  onChanged: (v) => setModalState(() => page.brightness = v),
                ),
                Text(
                  'Contrast: ${(page.contrast * 100).round()}%',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Slider(
                  value: page.contrast,
                  min: 0.5,
                  max: 2.0,
                  onChanged: (v) => setModalState(() => page.contrast = v),
                ),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _applyCurrentEnhancement();
                  },
                  child: const Text('Apply Adjustments'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FourCornerCropper extends StatefulWidget {
  final Uint8List imageBytes;
  final List<NormalizedPoint> corners;
  final ValueChanged<List<NormalizedPoint>> onChanged;

  const _FourCornerCropper({
    required this.imageBytes,
    required this.corners,
    required this.onChanged,
  });

  @override
  State<_FourCornerCropper> createState() => _FourCornerCropperState();
}

class _FourCornerCropperState extends State<_FourCornerCropper> {
  int? _dragging;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        return GestureDetector(
          onPanStart: (details) {
            final pos = details.localPosition;
            var bestIdx = -1;
            var bestDist = 44.0;
            for (var i = 0; i < 4; i++) {
              final pt = Offset(
                widget.corners[i].x * w,
                widget.corners[i].y * h,
              );
              final d = (pt - pos).distance;
              if (d < bestDist) {
                bestDist = d;
                bestIdx = i;
              }
            }
            _dragging = bestIdx >= 0 ? bestIdx : null;
          },
          onPanUpdate: (details) {
            final idx = _dragging;
            if (idx == null) return;
            final nx = (details.localPosition.dx / w).clamp(0.0, 1.0);
            final ny = (details.localPosition.dy / h).clamp(0.0, 1.0);
            final next = List<NormalizedPoint>.from(widget.corners);
            next[idx] = NormalizedPoint(nx, ny);
            widget.onChanged(next);
          },
          onPanEnd: (_) => _dragging = null,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.memory(widget.imageBytes, fit: BoxFit.fill),
              CustomPaint(
                painter: _QuadOverlayPainter(
                  corners: widget.corners,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _QuadOverlayPainter extends CustomPainter {
  final List<NormalizedPoint> corners;
  final Color color;

  _QuadOverlayPainter({required this.corners, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    if (corners.length != 4) return;
    final pts =
        corners.map((c) => Offset(c.x * size.width, c.y * size.height)).toList();

    final path = Path()
      ..moveTo(pts[0].dx, pts[0].dy)
      ..lineTo(pts[1].dx, pts[1].dy)
      ..lineTo(pts[2].dx, pts[2].dy)
      ..lineTo(pts[3].dx, pts[3].dy)
      ..close();

    canvas.drawPath(
      path,
      Paint()
        ..color = color.withValues(alpha: 0.18)
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.8,
    );

    for (final pt in pts) {
      canvas.drawCircle(pt, 12, Paint()..color = Colors.white);
      canvas.drawCircle(pt, 9, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant _QuadOverlayPainter oldDelegate) => true;
}
